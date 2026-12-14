import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/settings.dart';
import 'remote_page.dart';

/// Navigator der App – damit die Fernbedienung „Zurück“ und „Start“ auslösen kann.
final rootNavigatorKey = GlobalKey<NavigatorState>();

/// Tasten, die das Handy senden darf.
const remoteKeys = <String, (LogicalKeyboardKey, PhysicalKeyboardKey)>{
  'up': (LogicalKeyboardKey.arrowUp, PhysicalKeyboardKey.arrowUp),
  'down': (LogicalKeyboardKey.arrowDown, PhysicalKeyboardKey.arrowDown),
  'left': (LogicalKeyboardKey.arrowLeft, PhysicalKeyboardKey.arrowLeft),
  'right': (LogicalKeyboardKey.arrowRight, PhysicalKeyboardKey.arrowRight),
  'ok': (LogicalKeyboardKey.select, PhysicalKeyboardKey.select),
  'playpause': (LogicalKeyboardKey.mediaPlayPause, PhysicalKeyboardKey.mediaPlayPause),
  'ff': (LogicalKeyboardKey.mediaFastForward, PhysicalKeyboardKey.mediaFastForward),
  'rew': (LogicalKeyboardKey.mediaRewind, PhysicalKeyboardKey.mediaRewind),
  'chup': (LogicalKeyboardKey.channelUp, PhysicalKeyboardKey.channelUp),
  'chdown': (LogicalKeyboardKey.channelDown, PhysicalKeyboardKey.channelDown),
  'menu': (LogicalKeyboardKey.contextMenu, PhysicalKeyboardKey.contextMenu),
};

/// Löst Befehle der Fernbedienung in der App aus (wie echte Tastendrücke).
class RemoteInput {
  const RemoteInput();

  bool key(String name) {
    final k = remoteKeys[name];
    if (k == null) return false;
    _press(k.$1, k.$2);
    return true;
  }

  // Flutter leitet Tasten an den Fokus bisher nur über den KeyMessage-Weg
  // weiter (FocusManager.registerGlobalHandlers), daher die alte Schnittstelle.
  // ignore_for_file: deprecated_member_use
  void _press(LogicalKeyboardKey logical, PhysicalKeyboardKey physical) {
    final ts = Duration(microseconds: DateTime.now().microsecondsSinceEpoch);
    final handler = ServicesBinding.instance.keyEventManager.keyMessageHandler;
    for (final event in <KeyEvent>[
      KeyDownEvent(physicalKey: physical, logicalKey: logical, timeStamp: ts),
      KeyUpEvent(physicalKey: physical, logicalKey: logical, timeStamp: ts),
    ]) {
      final handled = HardwareKeyboard.instance.handleKeyEvent(event);
      if (!handled) handler?.call(KeyMessage([event], null));
    }
  }

  /// „Zurück“ wie die Zurück-Taste (berücksichtigt PopScope).
  Future<void> back() async => rootNavigatorKey.currentState?.maybePop();

  /// Zur Startseite.
  void home() => rootNavigatorKey.currentState?.popUntil((r) => r.isFirst);

  /// Text ins fokussierte Eingabefeld schreiben (ersetzt den Inhalt).
  bool text(String value) {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx is! Element) return false;
    EditableTextState? found;
    if (ctx is StatefulElement && ctx.state is EditableTextState) {
      found = ctx.state as EditableTextState;
    }
    found ??= ctx.findAncestorStateOfType<EditableTextState>();
    if (found == null) {
      void visit(Element e) {
        if (found != null) return;
        if (e is StatefulElement && e.state is EditableTextState) {
          found = e.state as EditableTextState;
          return;
        }
        e.visitChildren(visit);
      }

      ctx.visitChildren(visit);
    }
    final s = found;
    if (s == null) return false;
    s.userUpdateTextEditingValue(
      TextEditingValue(text: value, selection: TextSelection.collapsed(offset: value.length)),
      SelectionChangedCause.keyboard,
    );
    return true;
  }
}

@immutable
class RemoteState {
  const RemoteState({
    this.enabled = false,
    this.running = false,
    this.addresses = const [],
    this.port,
    this.pin = '',
    this.error,
  });

  final bool enabled;
  final bool running;
  final List<String> addresses;
  final int? port;
  final String pin;
  final String? error;

  List<String> get urls => [for (final a in addresses) 'http://$a:$port'];
}

/// Kleiner Webserver im Heimnetz: Das Handy öffnet die Adresse im Browser
/// und steuert die App wie mit der Fernbedienung (geschützt durch eine PIN).
class RemoteController extends Notifier<RemoteState> {
  static const kEnabled = 'remote.enabled';
  static const kPin = 'remote.pin';
  static const basePort = 8765;

  HttpServer? _server;
  final RemoteInput _input = const RemoteInput();
  final Map<String, int> _failures = {};

  @override
  RemoteState build() {
    ref.onDispose(() => _server?.close(force: true));
    final prefs = ref.read(sharedPreferencesProvider);
    var pin = prefs.getString(kPin);
    if (pin == null) {
      pin = _randomPin();
      prefs.setString(kPin, pin);
    }
    return RemoteState(enabled: prefs.getBool(kEnabled) ?? false, pin: pin);
  }

  static String _randomPin() => (Random.secure().nextInt(9000) + 1000).toString();

  Future<void> startIfEnabled() async {
    if (state.enabled && !state.running) await _start();
  }

  Future<void> setEnabled(bool on) async {
    await ref.read(sharedPreferencesProvider).setBool(kEnabled, on);
    await _server?.close(force: true);
    _server = null;
    state = RemoteState(enabled: on, pin: state.pin);
    if (on) await _start();
  }

  Future<void> newPin() async {
    final pin = _randomPin();
    await ref.read(sharedPreferencesProvider).setString(kPin, pin);
    state = RemoteState(
      enabled: state.enabled,
      running: state.running,
      addresses: state.addresses,
      port: state.port,
      pin: pin,
    );
  }

  Future<void> _start() async {
    try {
      HttpServer? server;
      for (var port = basePort; port < basePort + 10 && server == null; port++) {
        try {
          server = await HttpServer.bind(InternetAddress.anyIPv4, port);
        } on SocketException {
          // Port belegt – nächsten probieren.
        }
      }
      if (server == null) throw const SocketException('kein freier Port');
      _server = server;
      server.listen(_handle, onError: (Object _) {});
      state = RemoteState(
        enabled: true,
        running: true,
        addresses: await localAddresses(),
        port: server.port,
        pin: state.pin,
      );
    } catch (e) {
      state = RemoteState(enabled: true, pin: state.pin, error: 'Start fehlgeschlagen: $e');
    }
  }

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    res.headers.set('Cache-Control', 'no-store');
    try {
      final path = req.uri.path;
      if (req.method == 'GET' && (path == '/' || path == '/index.html')) {
        res.headers.contentType = ContentType.html;
        res.write(remotePageHtml);
        return;
      }
      if (req.method != 'POST' || !path.startsWith('/api/')) {
        res.statusCode = HttpStatus.notFound;
        return;
      }
      final ip = req.connectionInfo?.remoteAddress.address ?? '?';
      if ((_failures[ip] ?? 0) >= 10) {
        res.statusCode = HttpStatus.tooManyRequests;
        return;
      }
      if (req.headers.value('x-raphlex-pin') != state.pin) {
        _failures[ip] = (_failures[ip] ?? 0) + 1;
        await Future<void>.delayed(const Duration(milliseconds: 800));
        res.statusCode = HttpStatus.forbidden;
        return;
      }
      _failures.remove(ip);
      final body = await utf8.decoder.bind(req).join();
      final data =
          body.isEmpty ? const <String, dynamic>{} : jsonDecode(body) as Map<String, dynamic>;
      var ok = true;
      switch (path) {
        case '/api/ping':
          break;
        case '/api/key':
          ok = _input.key('${data['key']}');
        case '/api/back':
          unawaited(_input.back());
        case '/api/home':
          _input.home();
        case '/api/text':
          ok = _input.text('${data['text'] ?? ''}');
        default:
          ok = false;
      }
      res.headers.contentType = ContentType.json;
      res.statusCode = ok ? HttpStatus.ok : HttpStatus.unprocessableEntity;
      res.write(jsonEncode({'ok': ok}));
    } catch (_) {
      res.statusCode = HttpStatus.badRequest;
    } finally {
      await res.close();
    }
  }
}

/// IPv4-Adressen im Heimnetz (ohne Loopback), private Netze zuerst.
Future<List<String>> localAddresses() async {
  try {
    final list = await NetworkInterface.list(type: InternetAddressType.IPv4);
    final all = [
      for (final i in list)
        for (final a in i.addresses)
          if (!a.isLoopback) a.address,
    ];
    bool private(String a) =>
        a.startsWith('192.168.') ||
        a.startsWith('10.') ||
        RegExp(r'^172\.(1[6-9]|2\d|3[01])\.').hasMatch(a);
    all.sort((a, b) => (private(a) ? 0 : 1).compareTo(private(b) ? 0 : 1));
    return all;
  } catch (_) {
    return const [];
  }
}

final remoteProvider = NotifierProvider<RemoteController, RemoteState>(RemoteController.new);
