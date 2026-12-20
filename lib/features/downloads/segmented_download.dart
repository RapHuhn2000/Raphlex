import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dio/dio.dart';

/// Ein Abschnitt einer Datei, der über eine eigene Verbindung geladen wird.
class DownloadSegment {
  DownloadSegment(this.start, this.end, [int? pos])
      : pos = pos ?? start,
        fetched = pos ?? start;

  final int start;
  int end;

  /// Bis hierher ist alles sicher geschrieben.
  int pos;

  /// Bis hierher ist alles aus dem Netz gelesen (mindestens [pos]).
  int fetched;
  bool active = false;

  int get remaining => end - fetched;
  bool get isDone => pos >= end;
}

String encodeSegments(List<DownloadSegment> s) =>
    s.map((e) => '${e.start}:${e.end}:${e.pos}').join(',');

/// Liest gespeicherte Abschnitte; null, wenn sie unstimmig sind.
List<DownloadSegment>? decodeSegments(String? raw, int total) {
  if (raw == null || raw.isEmpty || total <= 0) return null;
  try {
    final list = <DownloadSegment>[];
    for (final part in raw.split(',')) {
      final v = part.split(':').map(int.parse).toList();
      if (v.length != 3) return null;
      final (start, end, pos) = (v[0], v[1], v[2]);
      if (start < 0 || end > total || start >= end || pos < start || pos > end) return null;
      list.add(DownloadSegment(start, end, pos));
    }
    if (list.isEmpty) return null;
    list.sort((a, b) => a.start.compareTo(b.start));
    // Die Abschnitte müssen die ganze Datei lückenlos abdecken.
    var next = 0;
    for (final s in list) {
      if (s.start != next) return null;
      next = s.end;
    }
    return next == total ? list : null;
  } catch (_) {
    return null;
  }
}

class _NoRange implements Exception {
  const _NoRange();
}

/// Lädt eine Datei in mehreren Abschnitten gleichzeitig und schreibt sie an die richtige Stelle.
///
/// Sie startet mit einer Verbindung und nimmt alle paar Sekunden eine weitere dazu, solange das
/// Gesamttempo dadurch spürbar steigt. Lehnt der Server eine zusätzliche Verbindung ab oder
/// kennt er keine Teilabrufe, bleibt es bei den vorhandenen und die Abschnitte werden
/// zusammengelegt.
class SegmentedDownload {
  SegmentedDownload({
    required this.dio,
    required this.url,
    required this.total,
    required this.write,
    required this.cancel,
    required this.segments,
    required this.maxConnections,
    this.firstBody,
    this.onProgress,
    this.tick = const Duration(seconds: 5),
    this.minSplit = 24 * 1024 * 1024,
    this.blockSize = 2 * 1024 * 1024,
  });

  final Dio dio;
  final String url;
  final int total;

  /// Schreibt [data] ab [offset] in die Zieldatei. Wird nie gleichzeitig aufgerufen.
  final Future<void> Function(int offset, Uint8List data) write;
  final CancelToken cancel;
  final List<DownloadSegment> segments;
  final int maxConnections;

  /// Bereits geöffnete Antwort für den ersten Abschnitt (spart eine Anfrage).
  final ResponseBody? firstBody;
  final void Function()? onProgress;
  final Duration tick;
  final int minSplit;
  final int blockSize;

  /// Zahl der Verbindungen, die der Server nachweislich zulässt (nach einer Ablehnung).
  int? learnedLimit;

  /// Höchste Zahl gleichzeitiger Verbindungen in diesem Lauf.
  int peak = 0;

  int _active = 0;
  int _target = 0;
  bool _stop = false;
  bool _locked = false;
  bool _evaluating = false;
  double _bestSpeed = 0;
  int _lastCount = 0;
  Object? _error;
  late final Completer<void> _done;
  Future<void> _writeChain = Future<void>.value();

  int get received => segments.fold(0, (a, s) => a + (s.fetched - s.start));
  String get encoded => encodeSegments(segments);
  bool get complete => segments.every((s) => s.isDone);

  Future<void> run() {
    _done = Completer<void>();
    final open = segments.where((s) => !s.isDone).toList();
    if (open.isEmpty) {
      _done.complete();
      return _done.future;
    }
    _locked = _limit <= 1;
    // Beim Fortsetzen gibt es mehrere offene Abschnitte: nur so viele zugleich wie erlaubt,
    // die übrigen kommen nacheinander dran.
    final starting = open.take(_limit).toList();
    _target = starting.length;
    var first = true;
    for (final s in starting) {
      _start(s, body: first ? firstBody : null);
      first = false;
    }
    _lastCount = received;
    final timer = Timer.periodic(tick, (_) => _evaluate());
    return _done.future.whenComplete(timer.cancel);
  }

  int get _limit => math.max(1, math.min(maxConnections, learnedLimit ?? maxConnections));

  Future<void> _write(int offset, Uint8List data) {
    // Alle Schreibvorgänge nacheinander, die NAS-Verbindung bekommt nie zwei gleichzeitig.
    final next = _writeChain.then((_) => write(offset, data));
    _writeChain = next.then((_) {}, onError: (Object _) {});
    return next;
  }

  void _start(DownloadSegment s, {ResponseBody? body, bool probe = false}) {
    s.active = true;
    _active++;
    peak = math.max(peak, _active);
    unawaited(_worker(s, body, probe).whenComplete(() {
      s.active = false;
      _active--;
      _afterWorker();
    }));
  }

  void _afterWorker() {
    if (_stop) {
      if (_active == 0) _finish();
      return;
    }
    if (_active < _limit) {
      final waiting = segments.where((s) => !s.isDone && !s.active).firstOrNull;
      if (waiting != null) {
        _start(waiting);
        return;
      }
    }
    if (_active > 0 && _active < _target) {
      // Ein Abschnitt ist fertig: den größten verbleibenden teilen, damit die Leitung ausgelastet bleibt.
      if (!_addConnection()) _target = _active;
    }
    if (_active == 0) _finish();
  }

  void _finish() {
    if (_done.isCompleted) return;
    if (_error != null) {
      _done.completeError(_error!);
    } else if (complete) {
      _done.complete();
    } else {
      _done.completeError(const HttpException('Verbindung abgebrochen'));
    }
  }

  void _fail(Object e) {
    _error ??= e;
    _stop = true;
  }

  /// Teilt den größten noch offenen Abschnitt und startet für die zweite Hälfte eine Verbindung.
  bool _addConnection() {
    final limit = math.min(maxConnections, learnedLimit ?? maxConnections);
    if (_active >= limit) return false;
    DownloadSegment? best;
    for (final s in segments) {
      if (s.isDone || !s.active) continue;
      if (best == null || s.remaining > best.remaining) best = s;
    }
    if (best == null || best.remaining < minSplit) return false;
    final mid = best.fetched + best.remaining ~/ 2;
    final added = DownloadSegment(mid, best.end);
    best.end = mid;
    segments.add(added);
    segments.sort((a, b) => a.start.compareTo(b.start));
    _target = math.max(_target, _active + 1);
    _start(added, probe: true);
    return true;
  }

  void _evaluate() {
    final speed = (received - _lastCount) * 1000 / tick.inMilliseconds;
    _lastCount = received;
    if (_stop || _locked || _done.isCompleted) return;
    if (_evaluating) {
      _evaluating = false;
      if (speed < _bestSpeed * 1.15) {
        // Die letzte Verbindung hat kaum etwas gebracht: hier ist die Grenze.
        _locked = true;
        return;
      }
    }
    _bestSpeed = math.max(_bestSpeed, speed);
    if (_active < math.min(maxConnections, learnedLimit ?? maxConnections)) {
      if (_addConnection()) {
        _evaluating = true;
      } else {
        _locked = true;
      }
    } else {
      _locked = true;
    }
  }

  Future<ResponseBody> _open(DownloadSegment s) async {
    final r = await dio.get<ResponseBody>(
      url,
      cancelToken: cancel,
      options: Options(
        responseType: ResponseType.stream,
        headers: {'Range': 'bytes=${s.fetched}-${s.end - 1}'},
        validateStatus: (c) => c != null && c < 400,
      ),
    );
    if (r.statusCode != HttpStatus.partialContent) {
      // Der Server kennt keine Teilabrufe: Antwort verwerfen.
      unawaited(r.data!.stream.listen((_) {}).cancel());
      throw const _NoRange();
    }
    return r.data!;
  }

  Future<void> _worker(DownloadSegment s, ResponseBody? first, bool probe) async {
    final buf = BytesBuilder(copy: false);
    Future<void>? inflight;
    var attempts = 0;
    var body = first;

    Future<void> flush() async {
      if (buf.isEmpty) return;
      final offset = s.fetched - buf.length;
      final data = buf.takeBytes();
      final prev = inflight;
      final job = () async {
        await prev;
        await _write(offset, data);
        s.pos = offset + data.length;
      }();
      job.ignore();
      inflight = job;
      // Vorherigen Block abwarten, so liegen höchstens zwei Blöcke je Verbindung im Speicher.
      if (prev != null) await prev;
    }

    try {
      while (s.fetched < s.end && !_stop && !cancel.isCancelled) {
        try {
          body ??= await _open(s);
          await for (final chunk in body.stream) {
            if (_stop || cancel.isCancelled) break;
            final room = s.end - s.fetched;
            if (room <= 0) break;
            final data = chunk.length > room ? Uint8List.sublistView(chunk, 0, room) : chunk;
            buf.add(data);
            s.fetched += data.length;
            if (buf.length >= blockSize) await flush();
            onProgress?.call();
            if (s.fetched >= s.end) break;
          }
          body = null;
          if (s.fetched < s.end && !_stop && !cancel.isCancelled) {
            throw const HttpException('Verbindung abgebrochen');
          }
          attempts = 0;
        } on _NoRange {
          rethrow;
        } catch (e) {
          if (cancel.isCancelled || _stop) rethrow;
          body = null;
          // Eine abgelehnte Zusatzverbindung ist kein Fehler des Downloads.
          if (probe && s.fetched == s.start) rethrow;
          if (++attempts > 3) rethrow;
          await Future<void>.delayed(Duration(seconds: 2 * attempts));
        }
      }
      await flush();
      await inflight;
    } catch (e) {
      try {
        await flush();
        await inflight;
      } catch (_) {}
      if (probe && s.fetched == s.start && !cancel.isCancelled && !_stop) {
        if (!_probeRejected(s)) _fail(e);
      } else if (!_stop || _error == null) {
        _fail(e);
      }
    }
  }

  /// Der Server hat die zusätzliche Verbindung abgelehnt: Abschnitt zurück an den Nachbarn.
  bool _probeRejected(DownloadSegment s) {
    _locked = true;
    _evaluating = false;
    learnedLimit = math.max(1, _active - 1);
    DownloadSegment? prev;
    for (final o in segments) {
      if (o.end == s.start) prev = o;
    }
    if (prev != null && prev.active && !prev.isDone) {
      prev.end = s.end;
      segments.remove(s);
      _target = math.max(1, _active - 1);
      return true;
    }
    // Kein laufender Nachbar mehr: dann bricht der Lauf ab und setzt später fort.
    return false;
  }
}
