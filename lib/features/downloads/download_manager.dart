import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dart_smb2/dart_smb2.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../data/db/tables.dart';
import '../../data/xtream/xtream_client.dart';
import '../nas/nas_library_store.dart';
import '../nas/nas_server.dart';
import '../nas/nas_service.dart';
import '../../state/settings.dart';
import '../player/play_item.dart';
import 'segmented_download.dart';

enum DownloadStatus { queued, running, paused, done, failed }

/// Ein Film oder eine Episode zum Offline-Ansehen.
class DownloadTask {
  const DownloadTask({
    required this.profileId,
    required this.kind,
    required this.itemId,
    required this.title,
    required this.url,
    required this.extension,
    required this.fileName,
    this.subtitle,
    this.poster,
    this.thumb,
    this.seriesId,
    this.status = DownloadStatus.queued,
    this.received = 0,
    this.total = 0,
    this.error,
    this.addedAt,
    this.dir,
    this.nasId,
    this.segments,
  });

  final int profileId;
  final int kind;
  final String itemId;
  final String title;
  final String? subtitle;
  final String? poster;

  /// Bild der einzelnen Folge (sonst das Serien-Cover).
  final String? thumb;
  final int? seriesId;
  final String url;
  final String extension;
  final String fileName;
  final DownloadStatus status;
  final int received;
  final int total;
  final String? error;
  final DateTime? addedAt;

  /// Ordner, in den dieser Download geschrieben wird (beim Einreihen festgelegt).
  /// Bei [nasId] ein Pfad innerhalb der NAS-Freigabe.
  final String? dir;

  /// Gesetzt, wenn der Download auf ein NAS geschrieben wird.
  final String? nasId;

  /// Abschnitte beim Laden mit mehreren Verbindungen (`start:ende:geschrieben,…`), sonst null.
  final String? segments;

  String get key => keyFor(profileId, kind, itemId);
  static String keyFor(int profileId, int kind, String itemId) => '$profileId:$kind:$itemId';

  double? get progress => total > 0 ? (received / total).clamp(0.0, 1.0) : null;
  bool get isDone => status == DownloadStatus.done;
  bool get isActive => status == DownloadStatus.running || status == DownloadStatus.queued;

  DownloadTask copyWith(
          {DownloadStatus? status,
          int? received,
          int? total,
          String? Function()? error,
          String? dir,
          String? nasId,
          String? Function()? segments}) =>
      DownloadTask(
        profileId: profileId,
        kind: kind,
        itemId: itemId,
        title: title,
        subtitle: subtitle,
        poster: poster,
        thumb: thumb,
        seriesId: seriesId,
        url: url,
        extension: extension,
        fileName: fileName,
        status: status ?? this.status,
        received: received ?? this.received,
        total: total ?? this.total,
        error: error != null ? error() : this.error,
        addedAt: addedAt,
        dir: dir ?? this.dir,
        nasId: nasId ?? this.nasId,
        segments: segments != null ? segments() : this.segments,
      );

  Map<String, Object?> toJson() => {
        'profileId': profileId,
        'kind': kind,
        'itemId': itemId,
        'title': title,
        'subtitle': subtitle,
        'poster': poster,
        'thumb': thumb,
        'seriesId': seriesId,
        'url': url,
        'extension': extension,
        'fileName': fileName,
        'status': status.name,
        'received': received,
        'total': total,
        'error': error,
        'addedAt': addedAt?.toIso8601String(),
        'dir': dir,
        'nasId': nasId,
        'segs': segments,
      };

  factory DownloadTask.fromJson(Map<String, Object?> j) => DownloadTask(
        profileId: j['profileId'] as int,
        kind: j['kind'] as int,
        itemId: j['itemId'] as String,
        title: j['title'] as String,
        subtitle: j['subtitle'] as String?,
        poster: j['poster'] as String?,
        thumb: j['thumb'] as String?,
        seriesId: j['seriesId'] as int?,
        url: j['url'] as String,
        extension: j['extension'] as String,
        fileName: j['fileName'] as String,
        status: DownloadStatus.values.asNameMap()[j['status']] ?? DownloadStatus.failed,
        received: (j['received'] as int?) ?? 0,
        total: (j['total'] as int?) ?? 0,
        error: j['error'] as String?,
        addedAt: DateTime.tryParse((j['addedAt'] as String?) ?? ''),
        dir: j['dir'] as String?,
        nasId: j['nasId'] as String?,
        segments: j['segs'] as String?,
      );

  /// Aus einem abspielbaren Eintrag (Film/Episode) ableiten.
  factory DownloadTask.fromPlayItem(int profileId, PlayItem item) {
    final base = [item.title, if (item.subtitle != null) item.subtitle!]
        .join(' - ')
        .replaceAll(RegExp(r'[\\/:*?"<>|]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final short = base.length > 90 ? base.substring(0, 90).trim() : base;
    return DownloadTask(
      profileId: profileId,
      kind: item.kind,
      itemId: item.itemId,
      title: item.title,
      subtitle: item.subtitle,
      poster: item.poster,
      thumb: item.thumb,
      seriesId: item.seriesId,
      url: item.url,
      extension: item.extension,
      fileName: '$short [${item.itemId}].${item.extension}',
      addedAt: DateTime.now(),
    );
  }
}

/// Ordnernamen ohne verbotene Zeichen.
String _folderName(String s) {
  final n = s.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]+'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  final cut = n.length > 80 ? n.substring(0, 80).trim() : n;
  return cut.isEmpty ? 'Unbenannt' : cut.replaceAll(RegExp(r'\.+$'), '');
}

/// Unterordner eines Downloads: Film → [Titel]; Folge → [Serie, Staffel N].
List<String> downloadSubfolders(DownloadTask task) {
  final name = _folderName(task.title);
  if (task.kind != ContentKind.episode) return [name];
  final m = RegExp(r'^S(\d+)E\d+', caseSensitive: false).firstMatch(task.subtitle ?? '');
  final season = m == null ? null : int.tryParse(m.group(1)!);
  return [name, if (season != null) season == 0 ? 'Specials' : 'Staffel $season'];
}

/// Standard-Ordner für Downloads. Android: app-eigener externer Speicher (keine Berechtigung nötig),
/// Desktop: Downloads/Raphlex.
Future<Directory> defaultDownloadDirectory() async {
  Directory? base;
  if (Platform.isAndroid) {
    base = await getExternalStorageDirectory();
  } else if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    final dl = await getDownloadsDirectory();
    if (dl != null) base = Directory(p.join(dl.path, 'Raphlex'));
  }
  base ??= Directory(p.join((await getApplicationDocumentsDirectory()).path, 'Raphlex'));
  return Directory(p.join(base.path, 'Downloads'));
}

/// Vorschlag für einen öffentlichen Ordner (Android: Movies/Raphlex), sonst null.
String? publicMoviesDirectory() =>
    Platform.isAndroid ? '/storage/emulated/0/Movies/Raphlex' : null;

/// Prüft, ob in [dir] geschrieben werden kann (legt den Ordner bei Bedarf an).
Future<bool> isWritableDirectory(String dir) async {
  try {
    final d = Directory(dir);
    await d.create(recursive: true);
    final probe = File(p.join(d.path, '.raphlex_probe'));
    await probe.writeAsString('ok', flush: true);
    await probe.delete();
    return true;
  } catch (_) {
    return false;
  }
}

/// Dateigröße laut Server, null wenn er sie nicht nennt. Holt nur das erste Byte.
/// Antworten, bei denen weitere Anfragen die Sperre nur verlängern würden.
bool isRefusal(int? status) => status == 401 || status == 403 || status == 429;

/// Schickt Größen-Abfragen einzeln und mit Abstand zum Anbieter. Lehnt er ab, ist für eine
/// Weile Ruhe, damit die App nicht gesperrt wird.
class SizeGate {
  SizeGate({this.spacing = const Duration(milliseconds: 800), this.cooldown = const Duration(minutes: 10)});

  final Duration spacing;
  final Duration cooldown;
  Future<void> _tail = Future<void>.value();
  DateTime? _last;
  DateTime? _blockedUntil;

  bool get blocked => _blockedUntil != null && DateTime.now().isBefore(_blockedUntil!);

  void refused() => _blockedUntil = DateTime.now().add(cooldown);

  /// Führt [request] aus, sobald es an der Reihe ist. [wanted] wird erst dann gefragt: Was
  /// inzwischen niemand mehr sehen will (weitergescrollt), wird gar nicht erst abgefragt.
  Future<int?> run(Future<int?> Function() request, {bool Function()? wanted}) {
    final result = _tail.then((_) async {
      if (blocked || !(wanted?.call() ?? true)) return null;
      final last = _last;
      if (last != null) {
        final wait = spacing - DateTime.now().difference(last);
        if (wait > Duration.zero) await Future<void>.delayed(wait);
      }
      try {
        return await request();
      } finally {
        _last = DateTime.now();
      }
    });
    _tail = result.then((_) {}, onError: (_) {});
    return result;
  }
}

Future<int?> fetchFileSize(String url, {void Function()? onRefused}) async {
  final dio = Dio(BaseOptions(
    headers: {'User-Agent': XtreamClient.userAgent},
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 15),
  ));
  try {
    final resp = await dio.get<ResponseBody>(url,
        options: Options(responseType: ResponseType.stream, headers: {'Range': 'bytes=0-0'}));
    // Verbindung sofort wieder freigeben, auch wenn der Server alles schicken will.
    await resp.data?.stream.listen(null).cancel();
    final size = resp.statusCode == 206
        ? int.tryParse(resp.headers.value('content-range')?.split('/').last ?? '')
        : int.tryParse(resp.headers.value(Headers.contentLengthHeader) ?? '');
    return size != null && size > 0 ? size : null;
  } on DioException catch (e) {
    if (isRefusal(e.response?.statusCode)) onRefused?.call();
    return null;
  } catch (_) {
    return null;
  } finally {
    dio.close(force: true);
  }
}

/// Verwaltet die Download-Warteschlange (nacheinander, fortsetzbar per HTTP-Range).
class DownloadController extends Notifier<List<DownloadTask>> {
  static const _kPrefs = 'downloads.v1';
  static const kCustomDir = 'downloads.dir';
  static const kConnections = 'downloads.connections';
  static const kTarget = 'downloads.target';
  static const kNasFolder = 'downloads.nasFolder'; // bis 1.8.1: ein Oberordner
  static const kAskTarget = 'downloads.askTarget';
  static const kNasMovies = 'downloads.nasMovies';
  static const kNasSeries = 'downloads.nasSeries';

  final Dio _dio = Dio(BaseOptions(
    headers: {'User-Agent': XtreamClient.userAgent},
    connectTimeout: const Duration(seconds: 20),
    receiveTimeout: const Duration(seconds: 60),
    followRedirects: true,
  ));
  CancelToken? _cancel;
  String? _runningKey;

  /// Wie viele Verbindungen pro Datei höchstens gleichzeitig laden dürfen (1 = wie früher).
  int get connections =>
      (ref.read(sharedPreferencesProvider).getInt(kConnections) ?? 1).clamp(1, 4);

  Future<void> setConnections(int value) async {
    await ref.read(sharedPreferencesProvider).setInt(kConnections, value.clamp(1, 4));
    state = [...state];
  }

  /// Was ein Anbieter nachweislich an Verbindungen zulässt (gilt, bis die App neu startet).
  final Map<String, int> _hostLimit = {};

  /// Wie oft ein abgebrochener Download schon von selbst neu gestartet wurde.
  final Map<String, int> _autoRetries = {};
  final Map<String, Timer> _retryTimers = {};

  /// Standardordner; für Tests überschreibbar.
  Future<Directory> Function() resolveDirectory = defaultDownloadDirectory;

  /// Vom Nutzer gewählter Ordner oder null (= Standard).
  String? get customDirectory => ref.read(sharedPreferencesProvider).getString(kCustomDir);

  /// Ordner für neue Downloads.
  Future<String> currentDirectory() async =>
      customDirectory ?? (await resolveDirectory()).path;

  /// Ziel für neue Downloads: `local` oder die ID eines NAS.
  String get target => ref.read(sharedPreferencesProvider).getString(kTarget) ?? 'local';

  /// Ordner auf dem NAS für Filme. Ohne Wahl: `<alter Oberordner>/Filme`.
  String get nasMovieFolder =>
      ref.read(sharedPreferencesProvider).getString(kNasMovies) ?? '$_legacyNasBase/Filme';

  /// Ordner auf dem NAS für Serien (darin ein Unterordner je Serie).
  String get nasSeriesFolder =>
      ref.read(sharedPreferencesProvider).getString(kNasSeries) ?? '$_legacyNasBase/Serien';

  String get _legacyNasBase =>
      ref.read(sharedPreferencesProvider).getString(kNasFolder) ?? 'Raphlex';

  /// Vor dem Herunterladen fragen, ob lokal oder aufs NAS (nur wenn ein NAS eingerichtet ist).
  bool get askTarget => ref.read(sharedPreferencesProvider).getBool(kAskTarget) ?? true;

  Future<void> setAskTarget(bool value) async {
    await ref.read(sharedPreferencesProvider).setBool(kAskTarget, value);
    state = [...state];
  }

  Future<void> setTarget(String target) async {
    await ref.read(sharedPreferencesProvider).setString(kTarget, target);
    state = [...state];
  }

  Future<void> setNasFolder({required bool series, required String folder}) async {
    await ref.read(sharedPreferencesProvider).setString(series ? kNasSeries : kNasMovies, folder.trim());
    state = [...state];
  }

  /// Wohin [task] geschrieben wird: lokaler Ordner oder Ordner auf dem gewählten NAS.
  Future<({String dir, String? nasId})> _destination(DownloadTask task) async {
    final id = target;
    if (id != 'local' && ref.read(nasServersProvider).any((s) => s.id == id)) {
      final isSeries = task.kind == ContentKind.episode;
      final base = (isSeries ? nasSeriesFolder : nasMovieFolder)
          .replaceAll('\\', '/')
          .replaceAll(RegExp(r'^/+|/+$'), '');
      // Jeder Film bekommt einen eigenen Ordner, jede Serie einen mit Unterordner je Staffel.
      final dir = [if (base.isNotEmpty) base, ...downloadSubfolders(task)];
      return (dir: dir.join('/'), nasId: id);
    }
    final root = await currentDirectory();
    final sub = downloadSubfolders(task);
    return (
      dir: p.joinAll([root, task.kind == ContentKind.episode ? 'Serien' : 'Filme', ...sub]),
      nasId: null
    );
  }

  /// Neuen Ordner setzen ([path] null = Standard). Bestehende Downloads bleiben, wo sie sind.
  Future<bool> setCustomDirectory(String? path) async {
    final prefs = ref.read(sharedPreferencesProvider);
    if (path == null) {
      await prefs.remove(kCustomDir);
      state = [...state];
      return true;
    }
    if (!await isWritableDirectory(path)) return false;
    await prefs.setString(kCustomDir, path);
    state = [...state];
    return true;
  }

  @override
  List<DownloadTask> build() {
    final raw = ref.watch(sharedPreferencesProvider).getString(_kPrefs);
    var list = <DownloadTask>[];
    if (raw != null) {
      try {
        list = [
          for (final e in jsonDecode(raw) as List) DownloadTask.fromJson((e as Map).cast<String, Object?>())
        ];
      } catch (_) {}
    }
    // Abgebrochene Läufe (App beendet) wieder einreihen.
    list = [
      for (final t in list)
        t.status == DownloadStatus.running ? t.copyWith(status: DownloadStatus.queued) : t
    ];
    ref.onDispose(() => _cancel?.cancel());
    if (list.any((t) => t.status == DownloadStatus.queued)) {
      Future.microtask(_pump);
    }
    return list;
  }

  DownloadTask? find(int profileId, int kind, String itemId) {
    final key = DownloadTask.keyFor(profileId, kind, itemId);
    for (final t in state) {
      if (t.key == key) return t;
    }
    return null;
  }

  Future<String> filePath(DownloadTask t) async {
    if (t.nasId != null) return '${t.dir}/${t.fileName}';
    final dir = t.dir ?? (await resolveDirectory()).path;
    return p.join(dir, t.fileName);
  }

  /// Lokale Datei, wenn fertig heruntergeladen und vorhanden.
  Future<String?> localFile(int profileId, int kind, String itemId) async {
    final t = find(profileId, kind, itemId);
    if (t == null || !t.isDone) return null;
    if (t.nasId != null) {
      // Vom NAS über den lokalen Stream-Server; ist es nicht erreichbar, gilt der normale Stream.
      final server = ref.read(nasServersProvider).where((s) => s.id == t.nasId).firstOrNull;
      if (server == null) return null;
      final service = ref.read(nasServiceProvider);
      final nasPath = await filePath(t);
      try {
        if (!await (await service.pool(server)).exists(nasPath)) return null;
        return await service.streamUrl(server, nasPath);
      } catch (_) {
        return null;
      }
    }
    final path = await filePath(t);
    return File(path).existsSync() ? path : null;
  }

  /// Entfernt fertige Downloads aus der Liste, deren Datei nicht mehr existiert (z. B. weil sie
  /// außerhalb der App gelöscht wurde), damit man sie wieder laden kann. Die Datei selbst wird
  /// nie angefasst. Ist ein Speicherort gerade nicht erreichbar (NAS aus, Laufwerk fehlt),
  /// bleibt der Eintrag, wo er ist. Mit [only] werden nur diese Downloads geprüft.
  /// Liefert die Zahl der entfernten Einträge.
  Future<int> pruneMissing({Iterable<DownloadTask>? only}) async {
    final keys = only?.map((t) => t.key).toSet();
    final done = [
      for (final t in state)
        if (t.isDone && (keys == null || keys.contains(t.key))) t
    ];
    final gone = <String>{};
    final byNas = <String, List<DownloadTask>>{};
    for (final t in done) {
      if (t.nasId != null) {
        byNas.putIfAbsent(t.nasId!, () => []).add(t);
        continue;
      }
      try {
        final f = File(await filePath(t));
        // Fehlt schon der Ordner (z. B. SD-Karte nicht eingelegt), lieber nichts entfernen.
        if (f.parent.existsSync() && !f.existsSync()) gone.add(t.key);
      } catch (_) {}
    }
    for (final e in byNas.entries) {
      final server = ref.read(nasServersProvider).where((s) => s.id == e.key).firstOrNull;
      if (server == null) continue;
      try {
        final pool = await ref.read(nasServiceProvider).pool(server);
        for (final t in e.value) {
          if (!await pool.exists(await filePath(t))) gone.add(t.key);
        }
      } catch (_) {
        // NAS nicht erreichbar: nichts entfernen.
      }
    }
    if (gone.isEmpty || !ref.mounted) return 0;
    _set([
      for (final x in state)
        if (!gone.contains(x.key)) x
    ]);
    return gone.length;
  }

  void enqueue(DownloadTask task) {
    final existing = find(task.profileId, task.kind, task.itemId);
    if (existing != null) {
      if (existing.status == DownloadStatus.failed || existing.status == DownloadStatus.paused) {
        _replace(existing.copyWith(status: DownloadStatus.queued, error: () => null));
        _pump();
      }
      return;
    }
    () async {
      final d = await _destination(task);
      _set([...state, task.copyWith(dir: d.dir, nasId: d.nasId)]);
      unawaited(_pump());
    }();
  }

  /// Reiht mehrere Einträge in der gegebenen Reihenfolge ein (z. B. eine Staffel).
  /// Pausierte und fehlgeschlagene werden fortgesetzt, vorhandene übersprungen.
  Future<void> enqueueAll(List<DownloadTask> tasks) async {
    final dest = {for (final t in tasks) t.key: await _destination(t)};
    if (!ref.mounted) return;
    final list = [...state];
    for (final task in tasks) {
      final i = list.indexWhere((t) => t.key == task.key);
      if (i < 0) {
        final d = dest[task.key]!;
        list.add(task.copyWith(dir: d.dir, nasId: d.nasId));
      } else if (list[i].status == DownloadStatus.failed || list[i].status == DownloadStatus.paused) {
        list[i] = list[i].copyWith(status: DownloadStatus.queued, error: () => null);
      }
    }
    _set(list);
    unawaited(_pump());
  }

  /// Pausiert alle wartenden oder laufenden Downloads mit einem dieser Schlüssel.
  void pauseAll(Set<String> keys) {
    if (keys.contains(_runningKey)) _cancel?.cancel('pause');
    _set([
      for (final t in state)
        keys.contains(t.key) && t.isActive ? t.copyWith(status: DownloadStatus.paused) : t
    ]);
  }

  void pause(DownloadTask t) {
    if (t.key == _runningKey) _cancel?.cancel('pause');
    _replace(t.copyWith(status: DownloadStatus.paused));
  }

  /// Nach einem Netzwerkfehler setzt die App den Download nach einer Minute selbst fort
  /// (höchstens 5-mal), damit ein kurzer Aussetzer ihn nicht dauerhaft stoppt.
  void _scheduleAutoRetry(String key) {
    final n = _autoRetries[key] ?? 0;
    if (n >= 5) return;
    _autoRetries[key] = n + 1;
    _retryTimers[key]?.cancel();
    _retryTimers[key] = Timer(const Duration(minutes: 1), () {
      if (!ref.mounted) return;
      final cur = _byKey(key);
      if (cur == null || cur.status != DownloadStatus.failed) return;
      _replace(cur.copyWith(status: DownloadStatus.queued, error: () => null));
      unawaited(_pump());
    });
  }

  void resume(DownloadTask t) {
    _autoRetries.remove(t.key); // von Hand gestartet: Zähler zurücksetzen
    _replace(t.copyWith(status: DownloadStatus.queued, error: () => null));
    _pump();
  }

  Future<void> remove(DownloadTask t) async {
    if (t.key == _runningKey) _cancel?.cancel('remove');
    _set([for (final x in state) if (x.key != t.key) x]);
    if (t.nasId != null) {
      try {
        final server = ref.read(nasServersProvider).where((s) => s.id == t.nasId).firstOrNull;
        if (server != null) await (await ref.read(nasServiceProvider).pool(server)).deleteFile(await filePath(t));
      } catch (_) {}
      return;
    }
    try {
      final f = File(await filePath(t));
      if (f.existsSync()) await f.delete();
      final part = File('${f.path}.part');
      if (part.existsSync()) await part.delete();
      // Leeren Film-/Serienordner mit aufräumen (nur wenn wirklich nichts mehr darin liegt).
      var dir = f.parent;
      for (var i = 0; i < 2; i++) {
        if (dir.existsSync() && dir.listSync().isEmpty && _isOwnFolder(dir.path)) {
          await dir.delete();
          dir = dir.parent;
        } else {
          break;
        }
      }
    } catch (_) {}
  }

  /// Nur Ordner, die die App selbst angelegt hat (unterhalb von „Filme“ oder „Serien“).
  bool _isOwnFolder(String path) {
    final parts = p.split(path);
    final i = parts.lastIndexWhere((s) => s == 'Filme' || s == 'Serien');
    return i >= 0 && i < parts.length - 1;
  }

  int get usedBytes => state.where((t) => t.isDone).fold(0, (a, t) => a + t.total);

  // ------------------------------------------------------------ intern

  void _set(List<DownloadTask> list) {
    if (!ref.mounted) return;
    state = list;
    ref.read(sharedPreferencesProvider).setString(_kPrefs, jsonEncode([for (final t in list) t.toJson()]));
  }

  void _replace(DownloadTask t, {bool persist = true}) {
    if (!ref.mounted) return;
    final list = [for (final x in state) x.key == t.key ? t : x];
    if (persist) {
      _set(list);
    } else {
      state = list;
    }
  }

  DownloadTask? _byKey(String key) {
    if (!ref.mounted) return null;
    for (final t in state) {
      if (t.key == key) return t;
    }
    return null;
  }

  Future<void> _pump() async {
    if (_runningKey != null || !ref.mounted) return;
    final next = state.where((t) => t.status == DownloadStatus.queued).firstOrNull;
    if (next == null) return;
    _runningKey = next.key;
    try {
      await _run(next);
    } finally {
      _runningKey = null;
      _cancel = null;
    }
    unawaited(_pump());
  }

  /// Schreibt den Download direkt auf das NAS. Fortsetzen beginnt von vorn.
  Timer? _rescanTimer;

  // Geschwindigkeit je Download (geglättet), nur zur Anzeige.
  final Map<String, ({DateTime t, int bytes, double speed})> _speed = {};

  void _trackSpeed(String key, int received) {
    final now = DateTime.now();
    final s = _speed[key];
    if (s == null || received < s.bytes) {
      _speed[key] = (t: now, bytes: received, speed: 0);
      return;
    }
    final ms = now.difference(s.t).inMilliseconds;
    if (ms < 700) return;
    final inst = (received - s.bytes) * 1000 / ms;
    _speed[key] = (t: now, bytes: received, speed: s.speed == 0 ? inst : s.speed * 0.6 + inst * 0.4);
  }

  /// Aktuelle Geschwindigkeit in Byte/s oder null, wenn der Download nicht läuft.
  double? speedOf(DownloadTask t) {
    if (t.status != DownloadStatus.running) return null;
    final v = _speed[t.key]?.speed ?? 0;
    return v > 0 ? v : null;
  }

  /// Legt Bilder neben die Datei, damit die NAS-Mediathek Cover zeigt: bei Filmen das Titelbild,
  /// bei Folgen das Serien-Cover im Serienordner und ein Bild je Folge neben der Folge.
  /// Danach wird die Mediathek kurz darauf neu eingelesen.
  Future<void> _afterNasDownload(
      DownloadTask task, NasServer server, Smb2Pool pool, String posterDir, String fileDir) async {
    final isSeries = task.kind == ContentKind.episode;
    final base = task.fileName.contains('.')
        ? task.fileName.substring(0, task.fileName.lastIndexOf('.'))
        : task.fileName;
    final images = <({String? url, String stem, String dir})>[
      if (isSeries) ...[
        (url: task.poster, stem: 'poster', dir: posterDir),
        (url: task.thumb ?? task.poster, stem: '$base-thumb', dir: fileDir),
      ] else
        (url: task.poster, stem: '$base-poster', dir: fileDir),
    ];
    for (final img in images) {
      try {
        final url = img.url;
        if (url == null || !url.startsWith('http')) continue;
        String join(String name) => img.dir.isEmpty ? name : '${img.dir}/$name';
        var present = false;
        for (final ext in const ['jpg', 'jpeg', 'png', 'webp']) {
          if (await pool.exists(join('${img.stem}.$ext'))) {
            present = true;
            break;
          }
        }
        if (present) continue;
        final res = await _dio.get<List<int>>(url, options: Options(responseType: ResponseType.bytes));
        final bytes = Uint8List.fromList(res.data ?? const []);
        if (bytes.isEmpty) continue;
        final lower = url.toLowerCase().split('?').first;
        final ext = lower.endsWith('.png') ? 'png' : (lower.endsWith('.webp') ? 'webp' : 'jpg');
        await pool.streamWrite(join('${img.stem}.$ext'), Stream.value(bytes), length: bytes.length);
      } catch (_) {
        // Bilder sind nur eine Zugabe, der Download gilt trotzdem als fertig.
      }
    }
    _scheduleRescan(server);
  }

  /// Mehrere fertige Folgen hintereinander lösen nur einen Scan aus.
  void _scheduleRescan(NasServer server) {
    _rescanTimer?.cancel();
    _rescanTimer = Timer(const Duration(seconds: 20), () async {
      if (!ref.mounted) return;
      final scan = ref.read(nasScanProvider.notifier);
      if (scan.isScanning(server.id)) {
        _scheduleRescan(server);
        return;
      }
      await scan.scan(server);
    });
  }

  /// Lädt [segs] mit mehreren Verbindungen und schreibt sie an ihre Stelle auf dem NAS.
  Future<void> _runNasSegments(
      DownloadTask task, Smb2Pool pool, String path, List<DownloadSegment> segs, int total,
      {required bool fresh, ResponseBody? firstBody}) async {
    final handle = await pool.openFileWrite(path, truncate: fresh);
    final host = Uri.tryParse(task.url)?.host ?? '';
    var lastSave = DateTime.now();
    var lastUi = DateTime.fromMillisecondsSinceEpoch(0);
    late final SegmentedDownload engine;
    engine = SegmentedDownload(
      dio: _dio,
      url: task.url,
      total: total,
      cancel: _cancel!,
      segments: segs,
      maxConnections: connections,
      firstBody: firstBody,
      write: (offset, data) => pool.writeToHandle(handle, data, offset: offset),
      onProgress: () {
        final now = DateTime.now();
        if (now.difference(lastUi) < const Duration(milliseconds: 450)) return;
        lastUi = now;
        final received = engine.received;
        _trackSpeed(task.key, received);
        final persist = now.difference(lastSave) > const Duration(seconds: 5);
        if (persist) lastSave = now;
        final cur = _byKey(task.key);
        if (cur != null) {
          _replace(cur.copyWith(received: received, total: total, segments: () => engine.encoded),
              persist: persist);
        }
      },
    );
    final known = _hostLimit[host];
    if (known != null) engine.learnedLimit = known;
    try {
      await engine.run();
    } catch (_) {
      // Stand merken, damit nach Pause oder Fehler jeder Abschnitt dort weitermacht, wo er war.
      final cur = _byKey(task.key);
      if (cur != null) {
        _replace(cur.copyWith(
            received: segs.fold<int>(0, (a, s) => a + (s.pos - s.start)),
            total: total,
            segments: () => engine.encoded));
      }
      rethrow;
    } finally {
      final learned = engine.learnedLimit;
      if (learned != null) _hostLimit[host] = learned;
      try {
        await pool.closeHandle(handle);
      } catch (_) {}
    }
  }

  /// Prüft die fertige Datei auf dem NAS und schließt den Download ab.
  Future<void> _finishNas(DownloadTask task, NasServer server, Smb2Pool pool, String path,
      String posterDir, int total) async {
    final dir = task.dir ?? '';
    final cur = _byKey(task.key);
    if (cur == null) return; // entfernt
    if (await pool.fileSize(path) != total) {
      // Stimmt nicht: beim nächsten Versuch von vorn.
      _replace(cur.copyWith(received: 0, segments: () => null));
      throw const HttpException('Datei auf dem NAS unvollständig');
    }
    _replace(cur.copyWith(
        status: DownloadStatus.done, received: total, total: total, segments: () => null));
    _autoRetries.remove(task.key);
    unawaited(_afterNasDownload(task, server, pool, posterDir, dir));
  }

  Future<void> _runNas(DownloadTask task) async {
    final server = ref.read(nasServersProvider).where((s) => s.id == task.nasId).firstOrNull;
    if (server == null) {
      _replace(task.copyWith(
          status: DownloadStatus.failed, error: () => 'NAS nicht mehr eingerichtet'));
      return;
    }
    _cancel = CancelToken();
    Smb2PoolHandle? handle;
    Smb2Pool? poolRef;
    Future<void>? inflight; // gerade laufender Schreibvorgang aufs NAS
    try {
      final pool = await ref.read(nasServiceProvider).pool(server);
      poolRef = pool;
      final dir = task.dir ?? '';
      if (dir.isNotEmpty) await pool.mkdir(dir, recursive: true);
      // Titelbild gleich beim Start ablegen, damit die Mediathek schon während des Downloads ein Cover zeigt.
      // Das Serien-Cover gehört in den Serienordner, nicht in den Staffelordner.
      final posterDir = task.kind == ContentKind.episode &&
              RegExp(r'(^|/)(Staffel \d+|Specials)$').hasMatch(dir)
          ? dir.substring(0, dir.lastIndexOf('/') < 0 ? 0 : dir.lastIndexOf('/'))
          : dir;
      unawaited(_afterNasDownload(task, server, pool, posterDir, dir));
      final path = dir.isEmpty ? task.fileName : '$dir/${task.fileName}';
      // Läuft der Download schon in Abschnitten (mehrere Verbindungen), dort weitermachen.
      final saved = decodeSegments(task.segments, task.total);
      if (saved != null && await pool.exists(path)) {
        final got = saved.fold<int>(0, (a, s) => a + (s.pos - s.start));
        _replace(task.copyWith(status: DownloadStatus.running, received: got, error: () => null));
        await _runNasSegments(task, pool, path, saved, task.total, fresh: false);
        await _finishNas(task, server, pool, path, posterDir, task.total);
        return;
      }
      // Nach einer Pause dort weitermachen, wo die Datei auf dem NAS aufhört.
      var have = 0;
      if (task.received > 0 && await pool.exists(path)) have = await pool.fileSize(path);
      _replace(task.copyWith(status: DownloadStatus.running, received: have, error: () => null));
      final resp = await _dio.get<ResponseBody>(
        task.url,
        cancelToken: _cancel,
        options: Options(
          responseType: ResponseType.stream,
          headers: {if (have > 0) 'Range': 'bytes=$have-'},
          validateStatus: (s) => s != null && s < 400,
        ),
      );
      if (resp.statusCode != 206) have = 0; // Server kann nicht fortsetzen: von vorn
      final len = int.tryParse(resp.headers.value(Headers.contentLengthHeader) ?? '') ?? -1;
      final total = len > 0 ? have + len : 0;
      // Vor dem Laden prüfen, ob auf dem NAS genug Platz ist (Reserve 50 MB).
      if (total > 0) {
        try {
          final v = await pool.statvfs('');
          final unit = v.fragmentSize > 0 ? v.fragmentSize : v.blockSize;
          final free = unit > 0 ? v.availableBlocks * unit : null;
          final need = total - have;
          if (free != null && v.totalBlocks > 0 && free < need + 50 * 1024 * 1024) {
            String gb(int b) => '${(b / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
            await resp.data!.stream.listen((_) {}).cancel();
            _replace(task.copyWith(
                status: DownloadStatus.failed,
                error: () => 'Zu wenig Platz auf dem NAS: frei ${gb(free)}, benötigt ${gb(need)}'));
            return;
          }
        } catch (_) {
          // Platz nicht abfragbar: einfach laden.
        }
      }
      if (have == 0 && total > 0 && connections > 1) {
        await _runNasSegments(task, pool, path, [DownloadSegment(0, total)], total,
            fresh: true, firstBody: resp.data);
        await _finishNas(task, server, pool, path, posterDir, total);
        return;
      }
      handle = await pool.openFileWrite(path, truncate: have == 0);
      var received = have;
      var written = have;
      final buffer = BytesBuilder(copy: false);
      // Schreibt Blöcke aufs NAS, während schon die nächsten Daten aus dem Netz kommen
      // (statt jedes Mal auf die Bestätigung zu warten). Höchstens ein Block ist unterwegs.
      Future<void> flush({bool wait = false}) async {
        if (buffer.isNotEmpty) {
          final data = buffer.takeBytes();
          final offset = written;
          written += data.length;
          await inflight; // vorherigen Block abwarten, so bleibt die Reihenfolge sicher
          final write = pool.writeToHandle(handle!, data, offset: offset);
          write.ignore(); // Fehler zeigen sich beim nächsten await
          inflight = write;
        }
        if (wait) await inflight;
      }

      var lastSave = DateTime.now();
      var lastUi = DateTime.fromMillisecondsSinceEpoch(0);
      await for (final chunk in resp.data!.stream) {
        buffer.add(chunk);
        received += chunk.length;
        _trackSpeed(task.key, received);
        final now = DateTime.now();
        if (buffer.length >= 4 * 1024 * 1024) await flush();
        if (now.difference(lastUi) < const Duration(milliseconds: 450)) continue;
        lastUi = now;
        final persist = now.difference(lastSave) > const Duration(seconds: 5);
        if (persist) lastSave = now;
        final cur = _byKey(task.key);
        if (cur != null) _replace(cur.copyWith(received: received, total: total), persist: persist);
      }
      await flush(wait: true);
      await pool.closeHandle(handle);
      handle = null;
      final cur = _byKey(task.key);
      if (cur == null) return; // entfernt
      if (total > 0 && received < total) throw const HttpException('Verbindung abgebrochen');
      // Sicherung: Die Datei auf dem NAS muss genau so groß sein wie das Empfangene.
      // Sonst gilt der Download als abgebrochen und setzt an der richtigen Stelle fort.
      final onNas = await pool.fileSize(path);
      if (onNas != received) {
        throw const HttpException('Datei auf dem NAS unvollständig');
      }
      _replace(cur.copyWith(status: DownloadStatus.done, received: received, total: received));
      _autoRetries.remove(task.key);
      unawaited(_afterNasDownload(task, server, pool, posterDir, dir));
    } catch (e) {
      if (handle != null) {
        try {
          await inflight;
        } catch (_) {}
        try {
          await poolRef?.closeHandle(handle);
        } catch (_) {}
      }
      final cur = _byKey(task.key);
      if (cur == null) return;
      if (_cancel?.isCancelled == true) {
        if (cur.status == DownloadStatus.running) _replace(cur.copyWith(status: DownloadStatus.paused));
        return;
      }
      _replace(cur.copyWith(
          status: DownloadStatus.failed,
          error: () => e is DioException
              ? (e.response?.statusCode != null
                  ? 'Server-Fehler ${e.response!.statusCode}'
                  : 'Netzwerkfehler')
              : nasErrorText(e)));
      final refused = e is DioException && isRefusal(e.response?.statusCode);
      if (!refused && (e is DioException || e is SocketException || e is HttpException)) {
        _scheduleAutoRetry(task.key);
      }
    }
  }

  Future<void> _run(DownloadTask task) async {
    if (task.nasId != null) return _runNas(task);
    final path = await filePath(task);
    await Directory(p.dirname(path)).create(recursive: true);
    final part = File('$path.part');
    var have = part.existsSync() ? part.lengthSync() : 0;
    _replace(task.copyWith(status: DownloadStatus.running, received: have, error: () => null));
    _cancel = CancelToken();
    var lastSave = DateTime.now();
    try {
      final resp = await _dio.get<ResponseBody>(
        task.url,
        cancelToken: _cancel,
        options: Options(
          responseType: ResponseType.stream,
          headers: {if (have > 0) 'Range': 'bytes=$have-'},
          validateStatus: (s) => s != null && s < 400,
        ),
      );
      final body = resp.data!;
      final partial = resp.statusCode == 206;
      if (!partial) have = 0;
      final len = int.tryParse(resp.headers.value(Headers.contentLengthHeader) ?? '') ?? -1;
      final total = len > 0 ? have + len : 0;
      final sink = part.openWrite(mode: partial ? FileMode.append : FileMode.write);
      var received = have;
      try {
        var lastUi = DateTime.fromMillisecondsSinceEpoch(0);
        await for (final chunk in body.stream) {
          sink.add(chunk);
          received += chunk.length;
          _trackSpeed(task.key, received);
          // Anzeige nur etwa 2-mal pro Sekunde aktualisieren: Bei jedem Datenpaket die
          // Liste neu zu melden kostet auf dem Handy spürbar Geschwindigkeit.
          final now = DateTime.now();
          if (now.difference(lastUi) < const Duration(milliseconds: 450)) continue;
          lastUi = now;
          final cur = _byKey(task.key);
          if (cur == null) break;
          final persist = now.difference(lastSave) > const Duration(seconds: 5);
          if (persist) lastSave = now;
          _replace(cur.copyWith(received: received, total: total), persist: persist);
        }
      } finally {
        await sink.flush();
        await sink.close();
      }
      final cur = _byKey(task.key);
      if (cur == null) return; // entfernt
      if (total > 0 && received < total) {
        throw const HttpException('Verbindung abgebrochen');
      }
      final target = File(path);
      if (target.existsSync()) await target.delete();
      await part.rename(path);
      _replace(cur.copyWith(status: DownloadStatus.done, received: received, total: received));
      _autoRetries.remove(task.key);
    } on DioException catch (e) {
      final cur = _byKey(task.key);
      if (cur == null) return;
      if (CancelToken.isCancel(e)) {
        if (cur.status == DownloadStatus.running) {
          _replace(cur.copyWith(status: DownloadStatus.paused));
        }
        return;
      }
      _replace(cur.copyWith(
          status: DownloadStatus.failed,
          error: () => e.response?.statusCode != null
              ? 'Server-Fehler ${e.response!.statusCode}'
              : 'Netzwerkfehler'));
      // Bei einer Ablehnung nicht von selbst weiterprobieren.
      if (!isRefusal(e.response?.statusCode)) _scheduleAutoRetry(task.key);
    } catch (e) {
      final cur = _byKey(task.key);
      if (cur == null) return;
      _replace(cur.copyWith(status: DownloadStatus.failed, error: () => '$e'));
      if (e is SocketException || e is HttpException) _scheduleAutoRetry(task.key);
    }
  }
}

/// Gleicht beim Start die Liste mit den vorhandenen Dateien ab.
final downloadsPruneProvider = FutureProvider<void>((ref) async {
  await ref.read(downloadsProvider.notifier).pruneMissing();
});

final downloadsProvider =
    NotifierProvider<DownloadController, List<DownloadTask>>(DownloadController.new);

final sizeGateProvider = Provider<SizeGate>((ref) => SizeGate());

/// Schon bekannte Größen (Adresse → Bytes), damit nichts zweimal gefragt wird.
final _knownSizesProvider = Provider<Map<String, int>>((ref) => {});

final fileSizeProvider = FutureProvider.autoDispose.family<int?, String>((ref, url) async {
  final known = ref.watch(_knownSizesProvider);
  if (known[url] != null) return known[url];
  // Nicht nebenher fragen, während geladen wird: viele Anbieter erlauben nur eine Verbindung.
  // Mit watch statt read: Sobald die Downloads durch sind, wird die Größe nachgeholt.
  final busy = ref.watch(downloadsProvider.select((l) => l.any((t) => t.isActive)));
  if (busy) return null;
  final gate = ref.watch(sizeGateProvider);
  final size = await gate.run(
    () => fetchFileSize(url, onRefused: gate.refused),
    wanted: () => ref.mounted,
  );
  if (size != null) known[url] = size;
  return size;
});

extension DownloadLookup on List<DownloadTask> {
  DownloadTask? forItem(int? profileId, int kind, String itemId) {
    if (profileId == null) return null;
    final key = DownloadTask.keyFor(profileId, kind, itemId);
    for (final t in this) {
      if (t.key == key) return t;
    }
    return null;
  }
}
