import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'favorites_transfer.dart';

/// Favoriten direkt von Gerät zu Gerät im Heimnetz teilen – ohne NAS/Cloud.
///
/// Das gebende Gerät startet [FavoritesShareServer] (HTTP + PIN) und antwortet
/// auf Suchanfragen per UDP-Broadcast. Das holende Gerät findet es mit
/// [discoverShareDevices] und lädt die Liste mit [fetchSharedFavorites].
const shareDiscoveryPort = 8771;
const _discoverMessage = 'RAPHLEX_DISCOVER_V1';
const _answerPrefix = 'RAPHLEX_FAVS_V1|';

class ShareDevice {
  const ShareDevice(this.name, this.address, this.port);
  final String name;
  final String address;
  final int port;

  @override
  bool operator ==(Object other) =>
      other is ShareDevice && other.address == address && other.port == port;

  @override
  int get hashCode => Object.hash(address, port);
}

class FavoritesShareServer {
  FavoritesShareServer._(this._http, this._udp, this.pin, this.name);

  final HttpServer _http;
  final RawDatagramSocket? _udp;
  final String pin;
  final String name;
  int _failures = 0;

  int get port => _http.port;

  /// Startet die Freigabe. [load] liefert die aktuelle Favoriten-Sicherung.
  static Future<FavoritesShareServer> start({
    required String name,
    required Future<FavoritesBackup> Function() load,
    String? pin,
    int discoveryPort = shareDiscoveryPort,
  }) async {
    final http = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    RawDatagramSocket? udp;
    try {
      udp = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        discoveryPort,
        reuseAddress: true,
      );
    } catch (_) {
      // Port belegt (z. B. zweite Instanz) – dann nur manuelle Eingabe.
    }
    final server = FavoritesShareServer._(
      http,
      udp,
      pin ?? (Random.secure().nextInt(9000) + 1000).toString(),
      name,
    );
    http.listen((req) => server._handle(req, load), onError: (Object _) {});
    final socket = udp;
    socket?.listen((event) {
      if (event != RawSocketEvent.read) return;
      final d = socket.receive();
      if (d == null) return;
      if (utf8.decode(d.data, allowMalformed: true) != _discoverMessage) return;
      socket.send(utf8.encode('$_answerPrefix${server.port}|${server.name}'), d.address, d.port);
    });
    return server;
  }

  Future<void> _handle(HttpRequest req, Future<FavoritesBackup> Function() load) async {
    final res = req.response;
    try {
      if (req.uri.path != '/favorites') {
        res.statusCode = HttpStatus.notFound;
        return;
      }
      if (_failures >= 10) {
        res.statusCode = HttpStatus.tooManyRequests;
        return;
      }
      if (req.headers.value('x-raphlex-pin') != pin) {
        _failures++;
        await Future<void>.delayed(const Duration(milliseconds: 800));
        res.statusCode = HttpStatus.forbidden;
        return;
      }
      final backup = await load();
      res.headers.contentType = ContentType.json;
      res.write(backup.encode());
    } catch (_) {
      res.statusCode = HttpStatus.internalServerError;
    } finally {
      await res.close();
    }
  }

  Future<void> stop() async {
    _udp?.close();
    await _http.close(force: true);
  }
}

/// Raphlex-Geräte im Heimnetz suchen, die gerade Favoriten freigeben.
Future<List<ShareDevice>> discoverShareDevices({
  Duration timeout = const Duration(seconds: 2),
  List<InternetAddress>? targets,
  int discoveryPort = shareDiscoveryPort,
}) async {
  final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
  socket.broadcastEnabled = true;
  final found = <ShareDevice>{};
  final sub = socket.listen((event) {
    if (event != RawSocketEvent.read) return;
    final d = socket.receive();
    if (d == null) return;
    final text = utf8.decode(d.data, allowMalformed: true);
    if (!text.startsWith(_answerPrefix)) return;
    final parts = text.substring(_answerPrefix.length).split('|');
    final port = int.tryParse(parts.first);
    if (port == null) return;
    final name = parts.length > 1 ? parts.sublist(1).join('|') : d.address.address;
    found.add(ShareDevice(name, d.address.address, port));
  });
  final msg = utf8.encode(_discoverMessage);
  final addresses = targets ?? await _broadcastAddresses();
  for (var round = 0; round < 3; round++) {
    for (final a in addresses) {
      try {
        socket.send(msg, a, discoveryPort);
      } catch (_) {}
    }
    await Future<void>.delayed(timeout ~/ 3);
  }
  await sub.cancel();
  socket.close();
  return found.toList()..sort((a, b) => a.name.compareTo(b.name));
}

/// 255.255.255.255 plus die /24-Broadcast-Adressen der eigenen Netze
/// (manche Router leiten den allgemeinen Broadcast nicht weiter).
Future<List<InternetAddress>> _broadcastAddresses() async {
  final result = <String>{'255.255.255.255'};
  try {
    for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
      for (final a in i.addresses) {
        if (a.isLoopback) continue;
        final p = a.address.split('.');
        if (p.length == 4) result.add('${p[0]}.${p[1]}.${p[2]}.255');
      }
    }
  } catch (_) {}
  return [for (final r in result) InternetAddress(r)];
}

class ShareException implements Exception {
  ShareException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Favoriten von [address]:[port] mit [pin] laden.
Future<FavoritesBackup> fetchSharedFavorites(String address, int port, String pin) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
  try {
    final req = await client.get(address, port, '/favorites');
    req.headers.set('X-Raphlex-Pin', pin);
    final res = await req.close().timeout(const Duration(seconds: 15));
    final body = await utf8.decoder.bind(res).join();
    switch (res.statusCode) {
      case HttpStatus.ok:
        return FavoritesBackup.decode(body);
      case HttpStatus.forbidden:
        throw ShareException('Falsche PIN.');
      case HttpStatus.tooManyRequests:
        throw ShareException('Zu viele Fehlversuche – Freigabe am anderen Gerät neu starten.');
      default:
        throw ShareException('Das andere Gerät antwortet mit Fehler ${res.statusCode}.');
    }
  } on SocketException {
    throw ShareException('Gerät nicht erreichbar. Ist die Freigabe dort noch offen?');
  } on TimeoutException {
    throw ShareException('Zeitüberschreitung beim Laden.');
  } finally {
    client.close(force: true);
  }
}
