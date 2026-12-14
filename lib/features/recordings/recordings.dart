import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dart_smb2/dart_smb2.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../data/xtream/xtream_client.dart';
import '../../data/xtream/xtream_models.dart';
import '../../state/providers.dart';
import '../../state/settings.dart';
import '../downloads/download_manager.dart';
import '../nas/nas_server.dart';
import '../nas/nas_service.dart';

enum RecordingStatus { scheduled, recording, done, failed, cancelled }

/// Eine geplante oder laufende Aufnahme.
class Recording {
  const Recording({
    required this.id,
    required this.profileId,
    required this.streamId,
    required this.channelName,
    required this.title,
    required this.start,
    required this.stop,
    required this.target,
    this.status = RecordingStatus.scheduled,
    this.files = const [],
    this.bytes = 0,
    this.error,
  });

  final String id;
  final int profileId;
  final int streamId;
  final String channelName;
  final String title;
  final DateTime start;
  final DateTime stop;

  /// `local` oder die ID eines NAS-Servers.
  final String target;
  final RecordingStatus status;

  /// Geschriebene Dateien (mehrere, wenn der Stream zwischendurch abriss).
  final List<String> files;
  final int bytes;
  final String? error;

  bool get isActive => status == RecordingStatus.scheduled || status == RecordingStatus.recording;

  Recording copyWith({
    RecordingStatus? status,
    List<String>? files,
    int? bytes,
    String? Function()? error,
  }) =>
      Recording(
        id: id,
        profileId: profileId,
        streamId: streamId,
        channelName: channelName,
        title: title,
        start: start,
        stop: stop,
        target: target,
        status: status ?? this.status,
        files: files ?? this.files,
        bytes: bytes ?? this.bytes,
        error: error != null ? error() : this.error,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'profileId': profileId,
        'streamId': streamId,
        'channel': channelName,
        'title': title,
        'start': start.toIso8601String(),
        'stop': stop.toIso8601String(),
        'target': target,
        'status': status.name,
        'files': files,
        'bytes': bytes,
        'error': ?error,
      };

  static Recording fromJson(Map<String, dynamic> j) => Recording(
        id: j['id'] as String,
        profileId: (j['profileId'] as num).toInt(),
        streamId: (j['streamId'] as num).toInt(),
        channelName: j['channel'] as String? ?? '',
        title: j['title'] as String? ?? '',
        start: DateTime.parse(j['start'] as String),
        stop: DateTime.parse(j['stop'] as String),
        target: j['target'] as String? ?? 'local',
        status: RecordingStatus.values
            .firstWhere((s) => s.name == j['status'], orElse: () => RecordingStatus.failed),
        files: (j['files'] as List? ?? const []).cast<String>(),
        bytes: (j['bytes'] as num?)?.toInt() ?? 0,
        error: j['error'] as String?,
      );
}

/// Vorlauf und Nachlauf, damit nichts abgeschnitten wird.
const recordingLeadIn = Duration(minutes: 2);
const recordingLeadOut = Duration(minutes: 5);

/// Dateiname: „ZDF - Tatort - 2026-12-14 2015.ts“ (ohne verbotene Zeichen).
String recordingFileName(Recording r, {int part = 1}) {
  String two(int v) => v.toString().padLeft(2, '0');
  final s = r.start;
  final date = '${s.year}-${two(s.month)}-${two(s.day)} ${two(s.hour)}${two(s.minute)}';
  final base = '${r.channelName} - ${r.title} - $date'
      .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  final short = base.length > 140 ? base.substring(0, 140).trim() : base;
  return part > 1 ? '$short ($part).ts' : '$short.ts';
}

/// Ziel einer Aufnahme: lokal oder NAS.
abstract class RecordingSink {
  /// Schreibt [data] nach [name] und liefert den vollständigen Pfad.
  Future<String> write(String name, Stream<Uint8List> data);
}

class LocalRecordingSink implements RecordingSink {
  LocalRecordingSink(this.dir);
  final String dir;

  @override
  Future<String> write(String name, Stream<Uint8List> data) async {
    await Directory(dir).create(recursive: true);
    final path = p.join(dir, name);
    final out = File(path).openWrite();
    try {
      await out.addStream(data);
    } finally {
      await out.close();
    }
    return path;
  }
}

class NasRecordingSink implements RecordingSink {
  NasRecordingSink(this.pool, this.folder, this.label);
  final Smb2Pool pool;
  final String folder;
  final String label;

  @override
  Future<String> write(String name, Stream<Uint8List> data) async {
    final dir = folder.replaceAll('\\', '/').replaceAll(RegExp(r'^/+|/+$'), '');
    if (dir.isNotEmpty) await pool.mkdir(dir, recursive: true);
    final path = dir.isEmpty ? name : '$dir/$name';
    await pool.streamWrite(path, data);
    return '$label/$path';
  }
}

/// Nimmt einen Live-Stream bis zu einer Uhrzeit auf. Reißt die Verbindung ab,
/// wird neu verbunden und in eine weitere Datei geschrieben.
class Recorder {
  Recorder({
    Dio? dio,
    this.retryDelay = const Duration(seconds: 5),
    this.stallTimeout = const Duration(seconds: 20),
  })
      : _dio = dio ??
            Dio(BaseOptions(
              headers: {'User-Agent': XtreamClient.userAgent},
              connectTimeout: const Duration(seconds: 20),
              receiveTimeout: const Duration(seconds: 30),
              followRedirects: true,
            ));

  final Dio _dio;
  final Duration retryDelay;

  /// Kommen so lange keine Daten, wird neu verbunden.
  final Duration stallTimeout;
  CancelToken? _cancel;
  void Function()? _finish;
  bool _stopped = false;

  void stop() {
    _stopped = true;
    _finish?.call();
    _cancel?.cancel();
  }

  Future<({List<String> files, int bytes})> run({
    required String url,
    required DateTime until,
    required RecordingSink sink,
    required String Function(int part) fileName,
    void Function(int bytes)? onProgress,
  }) async {
    final files = <String>[];
    var total = 0;
    var part = 1;
    Object? lastError;
    var failures = 0;
    while (!_stopped && DateTime.now().isBefore(until) && failures < 30) {
      final cancel = _cancel = CancelToken();
      final controller = StreamController<Uint8List>();
      var partBytes = 0;
      Timer? endTimer;
      Timer? watchdog;
      var lastData = DateTime.now();
      StreamSubscription<Uint8List>? sub;
      void finish() {
        endTimer?.cancel();
        watchdog?.cancel();
        sub?.cancel();
        if (!cancel.isCancelled) cancel.cancel();
        if (!controller.isClosed) controller.close();
      }

      _finish = finish;
      try {
        final res = await _dio.get<ResponseBody>(url,
            options: Options(responseType: ResponseType.stream), cancelToken: cancel);
        endTimer = Timer(until.difference(DateTime.now()), finish);
        lastData = DateTime.now();
        watchdog = Timer.periodic(stallTimeout ~/ 4, (_) {
          if (DateTime.now().difference(lastData) > stallTimeout) finish();
        });
        sub = res.data!.stream.listen(
          (chunk) {
            lastData = DateTime.now();
            partBytes += chunk.length;
            total += chunk.length;
            onProgress?.call(total);
            controller.add(chunk);
          },
          onError: (Object e) {
            lastError = e;
            finish();
          },
          onDone: finish,
          cancelOnError: true,
        );
        final path = await sink.write(fileName(part), controller.stream);
        if (partBytes > 0) {
          files.add(path);
          part++;
          failures = 0;
        } else {
          failures++;
        }
      } catch (e) {
        if (!_stopped) lastError = e;
        failures++;
        finish();
      }
      if (!_stopped && DateTime.now().isBefore(until)) {
        await Future<void>.delayed(retryDelay);
      }
    }
    _finish = null;
    if (files.isEmpty && !_stopped) {
      throw lastError ?? StateError('Keine Daten empfangen');
    }
    return (files: files, bytes: total);
  }
}

/// Verwaltet geplante Aufnahmen und startet sie zur richtigen Zeit.
/// Die App muss dafür laufen (auf dem Fire TV genügt der Hintergrund).
class RecordingsController extends Notifier<List<Recording>> {
  static const _kList = 'recordings.v1';
  static const kTarget = 'recordings.target';
  static const kNasFolder = 'recordings.nasFolder';

  Timer? _ticker;
  final Map<String, Recorder> _running = {};

  @override
  List<Recording> build() {
    ref.onDispose(() {
      _ticker?.cancel();
      for (final r in _running.values) {
        r.stop();
      }
    });
    final raw = ref.read(sharedPreferencesProvider).getString(_kList);
    var list = <Recording>[];
    if (raw != null) {
      try {
        list = [
          for (final e in jsonDecode(raw) as List) Recording.fromJson(e as Map<String, dynamic>),
        ];
      } catch (_) {}
    }
    // Nach einem Neustart: abgebrochene Aufnahmen weiterführen oder abschließen.
    final now = DateTime.now();
    return [
      for (final r in list)
        if (r.status != RecordingStatus.recording)
          r
        else if (r.stop.add(recordingLeadOut).isAfter(now))
          r.copyWith(status: RecordingStatus.scheduled)
        else
          r.copyWith(
            status: r.files.isEmpty ? RecordingStatus.failed : RecordingStatus.done,
            error: () => r.files.isEmpty ? 'App wurde während der Aufnahme beendet' : null,
          ),
    ];
  }

  /// Zeitgeber starten (einmal beim App-Start).
  void start() {
    _ticker ??= Timer.periodic(const Duration(seconds: 15), (_) => tick());
    tick();
  }

  String get target => ref.read(sharedPreferencesProvider).getString(kTarget) ?? 'local';
  String get nasFolder =>
      ref.read(sharedPreferencesProvider).getString(kNasFolder) ?? 'Aufnahmen';

  Future<void> setTarget(String target, {String? nasFolder}) async {
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setString(kTarget, target);
    if (nasFolder != null) await prefs.setString(kNasFolder, nasFolder);
    ref.notifyListeners();
  }

  void _set(List<Recording> list) {
    state = list;
    ref
        .read(sharedPreferencesProvider)
        .setString(_kList, jsonEncode([for (final r in list) r.toJson()]));
  }

  void _update(String id, Recording Function(Recording r) f) {
    _set([for (final r in state) r.id == id ? f(r) : r]);
  }

  /// Sendung vormerken. Liefert false, wenn sie schon vorgemerkt ist.
  bool schedule({
    required int profileId,
    required int streamId,
    required String channelName,
    required String title,
    required DateTime start,
    required DateTime stop,
  }) {
    if (isScheduled(streamId, start)) return false;
    final r = Recording(
      id: '${DateTime.now().microsecondsSinceEpoch}',
      profileId: profileId,
      streamId: streamId,
      channelName: channelName,
      title: title,
      start: start,
      stop: stop,
      target: target,
    );
    _set([...state, r]..sort((a, b) => a.start.compareTo(b.start)));
    tick();
    return true;
  }

  bool isScheduled(int streamId, DateTime start) =>
      state.any((r) => r.isActive && r.streamId == streamId && r.start == start);

  void cancel(String id) {
    _running.remove(id)?.stop();
    _update(id, (r) => r.copyWith(status: RecordingStatus.cancelled));
  }

  void remove(String id) {
    _running.remove(id)?.stop();
    _set([
      for (final r in state)
        if (r.id != id) r,
    ]);
  }

  void clearFinished() => _set([
        for (final r in state)
          if (r.isActive) r,
      ]);

  /// Fällige Aufnahmen starten.
  void tick() {
    final now = DateTime.now();
    for (final r in state) {
      if (r.status != RecordingStatus.scheduled || _running.containsKey(r.id)) continue;
      final from = r.start.subtract(recordingLeadIn);
      final until = r.stop.add(recordingLeadOut);
      if (!until.isAfter(now)) {
        _update(r.id, (x) => x.copyWith(status: RecordingStatus.failed, error: () => 'Verpasst'));
      } else if (!from.isAfter(now)) {
        unawaited(_record(r, until));
      }
    }
  }

  Future<RecordingSink> _sink(Recording r) async {
    if (r.target == 'local') {
      final base = await ref.read(downloadsProvider.notifier).currentDirectory();
      return LocalRecordingSink(p.join(base, 'Aufnahmen'));
    }
    final server = ref.read(nasServersProvider).where((s) => s.id == r.target).firstOrNull;
    if (server == null) throw StateError('NAS nicht mehr eingerichtet');
    final pool = await ref.read(nasServiceProvider).pool(server);
    return NasRecordingSink(pool, nasFolder, server.name);
  }

  Future<void> _record(Recording r, DateTime until) async {
    final recorder = Recorder();
    _running[r.id] = recorder;
    _update(r.id, (x) => x.copyWith(status: RecordingStatus.recording, error: () => null));
    _wakelock(true);
    var lastSave = DateTime.now();
    try {
      final profile = await ref.read(databaseProvider).profileById(r.profileId);
      if (profile == null) throw StateError('Profil nicht gefunden');
      final creds = XtreamCredentials(
        serverUrl: profile.serverUrl,
        username: profile.username,
        password: profile.password,
      );
      final format = ref.read(settingsProvider).liveFormat;
      final url = creds.liveUrl(r.streamId, extension: format.name);
      final sink = await _sink(r);
      final result = await recorder.run(
        url: url,
        until: until,
        sink: sink,
        fileName: (part) => recordingFileName(r, part: part + r.files.length),
        onProgress: (bytes) {
          if (DateTime.now().difference(lastSave) > const Duration(seconds: 5)) {
            lastSave = DateTime.now();
            _update(r.id, (x) => x.copyWith(bytes: r.bytes + bytes));
          }
        },
      );
      if (_running.containsKey(r.id)) {
        _update(
            r.id,
            (x) => x.copyWith(
                  status: RecordingStatus.done,
                  files: [...r.files, ...result.files],
                  bytes: r.bytes + result.bytes,
                ));
      }
    } catch (e) {
      if (_running.containsKey(r.id)) {
        _update(r.id,
            (x) => x.copyWith(status: RecordingStatus.failed, error: () => recordingErrorText(e)));
      }
    } finally {
      _running.remove(r.id);
      if (!state.any((x) => x.status == RecordingStatus.recording)) {
        _wakelock(false);
      }
    }
  }
}

/// Bildschirm wach halten, solange aufgenommen wird (Fehler der Plattform egal).
void _wakelock(bool on) {
  unawaited(WakelockPlus.toggle(enable: on).catchError((Object _) {}));
}

String recordingErrorText(Object e) {
  if (e is Smb2Exception) return nasErrorText(e);
  if (e is DioException) {
    final code = e.response?.statusCode;
    return code != null ? 'Server antwortet mit $code' : 'Keine Verbindung zum Sender';
  }
  if (e is StateError) return e.message;
  return e.toString();
}

final recordingsProvider =
    NotifierProvider<RecordingsController, List<Recording>>(RecordingsController.new);
