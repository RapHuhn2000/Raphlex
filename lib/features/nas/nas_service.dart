import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:dart_smb2/dart_smb2.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'nas_library.dart';
import 'nas_server.dart';

/// Verbindungen zu NAS-Freigaben plus ein kleiner lokaler HTTP-Server,
/// über den der Player Dateien von der Freigabe streamt (mit Range/Spulen).
///
/// Der HTTP-Server lauscht nur auf 127.0.0.1 und verlangt ein zufälliges
/// Token, andere Geräte im Netz kommen also nicht daran.
class NasService {
  NasService(this._servers);

  final List<NasServer> Function() _servers;
  final Map<String, ({String key, Future<Smb2Pool> pool})> _pools = {};
  HttpServer? _http;
  final String _token = _randomToken();

  static const _chunk = 1 << 20; // 1 MiB, passt in eine einzige Anfrage ans NAS
  static const _connections = 4;
  static const _readsAhead = 8; // zwei je Verbindung, damit keine auf Nachschub wartet

  static String _randomToken() {
    final r = Random.secure();
    return List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }

  static String _key(NasServer s) =>
      [s.host, s.share, s.user, s.password, s.domain].join('\u0000');

  /// Verbindung zur Freigabe (wird wiederverwendet, bis sich die Daten ändern).
  Future<Smb2Pool> pool(NasServer s) {
    final key = _key(s);
    final cached = _pools[s.id];
    if (cached != null && cached.key == key) return cached.pool;
    if (cached != null) unawaited(_close(cached.pool));
    final future = Smb2Pool.connect(
      host: s.host,
      share: s.share,
      user: s.user.isEmpty ? null : s.user,
      password: s.password.isEmpty ? null : s.password,
      domain: s.domain.isEmpty ? null : s.domain,
      // Jeder hat eine eigene Verbindung: So laufen die vorausgeschickten Lese-Anfragen
      // der Wiedergabe wirklich gleichzeitig.
      workers: _connections,
      timeout: const Duration(seconds: 15),
    );
    _pools[s.id] = (key: key, pool: future);
    // Fehlgeschlagene Verbindungen nicht cachen, damit "Erneut versuchen" klappt.
    future.catchError((Object _) {
      if (_pools[s.id]?.pool == future) _pools.remove(s.id);
      return future;
    });
    return future;
  }

  Future<void> _close(Future<Smb2Pool> f) async {
    try {
      await (await f).disconnect();
    } catch (_) {}
  }

  Future<void> forget(String serverId) async {
    final p = _pools.remove(serverId);
    if (p != null) await _close(p.pool);
  }

  /// Inhalt eines Ordners: zuerst Ordner, dann Videos, jeweils alphabetisch.
  /// Versteckte Einträge (`.xyz`, `@eaDir`, `#recycle`) werden ausgeblendet.
  Future<List<Smb2DirEntry>> list(NasServer s, String path) async {
    final entries = await (await pool(s)).listDirectory(path);
    bool hidden(String n) =>
        n == '.' || n == '..' || n.startsWith('.') || n.startsWith('@') || n.startsWith('#') ||
        n == r'$RECYCLE.BIN' || n == 'System Volume Information';
    final dirs = entries.where((e) => e.isDirectory && !hidden(e.name)).toList();
    final videos = entries.where((e) => e.isFile && !hidden(e.name) && isNasVideo(e.name)).toList();
    int byName(Smb2DirEntry a, Smb2DirEntry b) =>
        a.name.toLowerCase().compareTo(b.name.toLowerCase());
    return [...dirs..sort(byName), ...videos..sort(byName)];
  }

  /// Lokale URL, unter der der Player die Datei [path] abspielen kann.
  Future<String> streamUrl(NasServer s, String path) async {
    await ready();
    return urlFor(s.id, path);
  }

  /// Startet den lokalen HTTP-Server (für [urlFor]).
  Future<void> ready() => _ensureHttp();

  /// Wie [streamUrl], aber synchron – nur nach [ready] aufrufen.
  String urlFor(String serverId, String path) {
    final http = _http!;
    final segments = path.split('/').where((p) => p.isNotEmpty).map(Uri.encodeComponent);
    return 'http://127.0.0.1:${http.port}/$_token/${Uri.encodeComponent(serverId)}/${segments.join('/')}';
  }

  Future<HttpServer> _ensureHttp() async {
    final existing = _http;
    if (existing != null) return existing;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen(_handle, onError: (_) {});
    return _http = server;
  }

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    try {
      final seg = req.uri.pathSegments;
      if (seg.length < 3 || seg[0] != _token) {
        res.statusCode = HttpStatus.forbidden;
        return await res.close();
      }
      final server = _servers().where((s) => s.id == seg[1]).firstOrNull;
      if (server == null) {
        res.statusCode = HttpStatus.notFound;
        return await res.close();
      }
      final path = seg.sublist(2).join('/');
      final pool = await this.pool(server);
      final size = (await pool.stat(path)).size;

      final range = parseRange(req.headers.value(HttpHeaders.rangeHeader), size);
      res.headers
        ..set(HttpHeaders.acceptRangesHeader, 'bytes')
        ..contentType = _contentType(path);
      if (range == null && req.headers.value(HttpHeaders.rangeHeader) != null) {
        res.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        res.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$size');
        return await res.close();
      }
      final start = range?.start ?? 0;
      final end = range?.end ?? size - 1;
      if (range != null) {
        res.statusCode = HttpStatus.partialContent;
        res.headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-$end/$size');
      }
      res.contentLength = size == 0 ? 0 : end - start + 1;
      if (req.method == 'HEAD' || size == 0) return await res.close();

      await res.addStream(readAhead(
          (offset, length) => pool.readFileRange(path, offset: offset, length: length), start, end));
      await res.close();
    } catch (_) {
      try {
        res.statusCode = HttpStatus.internalServerError;
      } catch (_) {}
      try {
        await res.close();
      } catch (_) {}
    }
  }

  /// Liefert die Bytes [start] bis [end] der Reihe nach, hat dabei aber immer mehrere
  /// Anfragen gleichzeitig unterwegs. Einzeln nacheinander zu lesen bremst die Wiedergabe.
  static Stream<Uint8List> readAhead(
      Future<Uint8List> Function(int offset, int length) read, int start, int end,
      {int chunk = _chunk, int depth = _readsAhead}) async* {
    final queue = Queue<({Future<Uint8List> data, int length})>();
    var pos = start; // nächstes Byte, das ausgeliefert wird
    var next = start; // nächstes Byte, das angefragt wird
    while (pos <= end) {
      while (queue.length < depth && next <= end) {
        final length = min(chunk, end - next + 1);
        // Bricht der Player ab (Spulen), bleiben Anfragen offen; deren Fehler sind egal.
        final data = read(next, length)..ignore();
        queue.add((data: data, length: length));
        next += length;
      }
      final head = queue.removeFirst();
      final data = await head.data;
      if (data.isEmpty) break;
      yield data;
      pos += data.length;
      // Kam weniger als verlangt, passt das Vorausgelesene nicht mehr: ab hier neu anfragen.
      if (data.length < head.length) {
        queue.clear();
        next = pos;
      }
    }
  }

  static ContentType _contentType(String path) {
    final ext = path.split('.').last.toLowerCase();
    return switch (ext) {
      'jpg' || 'jpeg' => ContentType('image', 'jpeg'),
      'png' => ContentType('image', 'png'),
      'webp' => ContentType('image', 'webp'),
      'mp4' || 'm4v' => ContentType('video', 'mp4'),
      'mkv' => ContentType('video', 'x-matroska'),
      'webm' => ContentType('video', 'webm'),
      'avi' => ContentType('video', 'x-msvideo'),
      'mov' => ContentType('video', 'quicktime'),
      'ts' || 'm2ts' || 'mts' => ContentType('video', 'mp2t'),
      _ => ContentType('application', 'octet-stream'),
    };
  }

  /// Wertet einen `Range`-Header aus (`bytes=a-b`, `bytes=a-`, `bytes=-n`).
  /// `null`, wenn kein oder ein unerfüllbarer Bereich angefragt wurde.
  static ({int start, int end})? parseRange(String? header, int size) {
    if (header == null || size <= 0) return null;
    final m = RegExp(r'^bytes=(\d*)-(\d*)').firstMatch(header.trim());
    if (m == null) return null;
    final a = m.group(1)!, b = m.group(2)!;
    int start, end;
    if (a.isEmpty) {
      if (b.isEmpty) return null;
      final n = int.parse(b);
      if (n == 0) return null;
      start = max(0, size - n);
      end = size - 1;
    } else {
      start = int.parse(a);
      end = b.isEmpty ? size - 1 : min(int.parse(b), size - 1);
    }
    if (start >= size || start > end) return null;
    return (start: start, end: end);
  }

  Future<void> dispose() async {
    for (final p in _pools.values) {
      await _close(p.pool);
    }
    _pools.clear();
    await _http?.close(force: true);
    _http = null;
  }
}

final nasServiceProvider = Provider<NasService>((ref) {
  final service = NasService(() => ref.read(nasServersProvider));
  ref.onDispose(service.dispose);
  return service;
});

/// Sucht im eigenen Netz nach Geräten mit offenem SMB-Port (NAS, Windows-PC,
/// Router mit USB-Platte). Ohne [hosts] werden die Adressen .1 bis .254 der
/// Netze dieses Geräts geprüft. Das Ergebnis ist nach Adresse sortiert.
Future<List<String>> findSmbHosts({
  int port = 445,
  List<String>? hosts,
  Duration timeout = const Duration(milliseconds: 800),
}) async {
  final candidates = hosts ?? await _localSubnetHosts();
  final found = <String>[];
  for (var i = 0; i < candidates.length; i += 64) {
    await Future.wait([
      for (final host in candidates.skip(i).take(64))
        () async {
          try {
            final socket = await Socket.connect(host, port, timeout: timeout);
            socket.destroy();
            found.add(host);
          } catch (_) {}
        }(),
    ]);
  }
  List<int> key(String h) => [for (final p in h.split('.')) int.tryParse(p) ?? 0];
  found.sort((a, b) {
    final x = key(a), y = key(b);
    for (var i = 0; i < x.length && i < y.length; i++) {
      if (x[i] != y[i]) return x[i].compareTo(y[i]);
    }
    return 0;
  });
  return found;
}

Future<List<String>> _localSubnetHosts() async {
  final own = <String>{};
  final prefixes = <String>[];
  try {
    final nics = await NetworkInterface.list(type: InternetAddressType.IPv4);
    // WLAN und LAN zuerst, Mobilfunk und VPN (rmnet, tun, ccmni …) ganz weglassen.
    bool mobile(String n) => RegExp(r'^(rmnet|ccmni|tun|ppp|dummy|v4-)', caseSensitive: false).hasMatch(n);
    int rank(String n) => RegExp(r'^(wlan|wl|eth|en|wi-?fi|ethernet)', caseSensitive: false).hasMatch(n) ? 0 : 1;
    final usable = [for (final nic in nics) if (!mobile(nic.name)) nic]
      ..sort((a, b) => rank(a.name).compareTo(rank(b.name)));
    for (final nic in usable) {
      for (final a in nic.addresses) {
        final parts = a.address.split('.');
        if (parts.length != 4 || a.isLoopback || a.address.startsWith('169.254.')) continue;
        own.add(a.address);
        final prefix = parts.take(3).join('.');
        if (!prefixes.contains(prefix)) prefixes.add(prefix);
      }
    }
  } catch (_) {}
  return [
    for (final prefix in prefixes.take(2))
      for (var n = 1; n < 255; n++)
        if (!own.contains('$prefix.$n')) '$prefix.$n',
  ];
}

/// Verständliche Fehlermeldung für SMB-Fehler.
String nasErrorText(Object e) {
  if (e is Smb2Exception) {
    if (e.isAuthError) return 'Anmeldung fehlgeschlagen – Benutzername oder Passwort prüfen.';
    if (e.isNetworkFailure) return 'NAS nicht erreichbar – Adresse und Netzwerk prüfen.';
    return switch (e.type) {
      Smb2ErrorType.notFound => 'Freigabe oder Ordner nicht gefunden.',
      Smb2ErrorType.accessDenied => 'Kein Zugriff – Rechte des Benutzers auf dem NAS prüfen.',
      _ => 'NAS-Fehler: ${e.message}',
    };
  }
  return 'NAS-Fehler: $e';
}

/// [NasFs] über eine SMB-Freigabe (für den Mediathek-Scanner).
class SmbNasFs implements NasFs {
  SmbNasFs(this._pool);

  final Smb2Pool _pool;

  @override
  Future<List<NasFsEntry>> list(String path) async => [
        for (final e in await _pool.listDirectory(path))
          if (e.name != '.' && e.name != '..') (name: e.name, isDirectory: e.isDirectory),
      ];

  @override
  Future<String> readText(String path) async {
    final stat = await _pool.stat(path);
    if (stat.size > 512 * 1024) throw const FormatException('NFO zu groß');
    return utf8.decode(await _pool.readFile(path), allowMalformed: true);
  }
}

/// Freier und gesamter Speicher der Freigabe (Byte), `null` wenn nicht abfragbar.
final nasFreeSpaceProvider =
    FutureProvider.autoDispose.family<({int free, int total})?, String>((ref, serverId) async {
  final server = ref.watch(nasServersProvider).where((s) => s.id == serverId).firstOrNull;
  if (server == null) return null;
  try {
    final pool = await ref.read(nasServiceProvider).pool(server);
    final v = await pool.statvfs('');
    final unit = v.fragmentSize > 0 ? v.fragmentSize : v.blockSize;
    if (unit <= 0 || v.totalBlocks <= 0) return null;
    return (free: v.availableBlocks * unit, total: v.totalBlocks * unit);
  } catch (_) {
    return null;
  }
});
