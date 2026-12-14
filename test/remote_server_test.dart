import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:raphlex/features/remote/remote_control.dart';
import 'package:raphlex/state/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('Webserver: Seite ausliefern, PIN prüfen', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(overrides: [sharedPreferencesProvider.overrideWithValue(prefs)]);
    addTearDown(container.dispose);
    final ctrl = container.read(remoteProvider.notifier);
    await ctrl.setEnabled(true);
    final s = container.read(remoteProvider);
    expect(s.running, isTrue);
    expect(s.pin, matches(RegExp(r'^\d{4}$')));

    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    Future<HttpClientResponse> post(String path, String pin) async {
      final req = await client.post('127.0.0.1', s.port!, path);
      req.headers.set('X-Raphlex-Pin', pin);
      req.write(jsonEncode({}));
      return req.close();
    }

    final page = await (await client.get('127.0.0.1', s.port!, '/')).close();
    expect(page.statusCode, 200);
    expect(await utf8.decoder.bind(page).join(), contains('Raphlex Fernbedienung'));

    expect((await post('/api/ping', '0000x')).statusCode, 403);
    expect((await post('/api/ping', s.pin)).statusCode, 200);

    await ctrl.setEnabled(false);
    expect(container.read(remoteProvider).running, isFalse);
    expect(prefs.getBool(RemoteController.kEnabled), isFalse);
  });
}
