import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:raphlex/features/nas/nas_server.dart';
import 'package:raphlex/features/nas/nas_service.dart';
import 'package:raphlex/state/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('Adresse wird in Host und Freigabe zerlegt', () {
    expect(NasServer.parseAddress(r'\\192.168.1.10\Filme'), (host: '192.168.1.10', share: 'Filme'));
    expect(NasServer.parseAddress('smb://nas.local/Serien/'), (host: 'nas.local', share: 'Serien'));
    expect(NasServer.parseAddress('nas:445'), (host: 'nas:445', share: ''));
    expect(NasServer.parseAddress('  '), isNull);
  });

  test('Range-Header', () {
    expect(NasService.parseRange('bytes=0-', 100), (start: 0, end: 99));
    expect(NasService.parseRange('bytes=10-19', 100), (start: 10, end: 19));
    expect(NasService.parseRange('bytes=90-500', 100), (start: 90, end: 99));
    expect(NasService.parseRange('bytes=-10', 100), (start: 90, end: 99));
    expect(NasService.parseRange('bytes=100-', 100), isNull);
    expect(NasService.parseRange(null, 100), isNull);
  });

  test('Nur Videos werden als abspielbar erkannt', () {
    expect(isNasVideo('Film.MKV'), isTrue);
    expect(isNasVideo('folge.mp4'), isTrue);
    expect(isNasVideo('notiz.txt'), isFalse);
    expect(isNasVideo('ohne_endung'), isFalse);
  });

  test('Server werden gespeichert und wieder geladen', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final c = ProviderContainer(overrides: [sharedPreferencesProvider.overrideWithValue(prefs)]);
    addTearDown(c.dispose);
    const s = NasServer(id: 'a', name: 'NAS', host: 'nas', share: 'Filme', user: 'u', password: 'p');
    await c.read(nasServersProvider.notifier).upsert(s);
    final c2 = ProviderContainer(overrides: [sharedPreferencesProvider.overrideWithValue(prefs)]);
    addTearDown(c2.dispose);
    expect(c2.read(nasServersProvider).single.toJson(), s.toJson());
    await c2.read(nasServersProvider.notifier).remove('a');
    expect(c2.read(nasServersProvider), isEmpty);
  });

  // Ende-zu-Ende gegen einen echten SMB-Server, nur wenn einer konfiguriert ist:
  // NAS_TEST_HOST, NAS_TEST_SHARE, NAS_TEST_USER, NAS_TEST_PASSWORD, NAS_TEST_FILE.
  final env = Platform.environment;
  test('Ordner listen und Datei per lokalem HTTP-Server streamen', () async {
    final server = NasServer(
      id: 'it',
      name: '',
      host: env['NAS_TEST_HOST']!,
      share: env['NAS_TEST_SHARE']!,
      user: env['NAS_TEST_USER'] ?? '',
      password: env['NAS_TEST_PASSWORD'] ?? '',
    );
    final service = NasService(() => [server]);
    addTearDown(service.dispose);
    final file = env['NAS_TEST_FILE']!;

    final entries = await service.list(server, '');
    expect(entries.map((e) => e.name), contains(file));
    expect(entries.map((e) => e.name), isNot(contains('notiz.txt')));

    final size = entries.firstWhere((e) => e.name == file).size;
    final url = Uri.parse(await service.streamUrl(server, file));
    final client = HttpClient();
    addTearDown(client.close);

    final full = await (await client.getUrl(url)).close();
    expect(full.statusCode, 200);
    expect(await full.fold<int>(0, (a, b) => a + b.length), size);

    final req = await client.getUrl(url);
    req.headers.set(HttpHeaders.rangeHeader, 'bytes=100-199');
    final part = await req.close();
    expect(part.statusCode, 206);
    expect(part.headers.value(HttpHeaders.contentRangeHeader), 'bytes 100-199/$size');
    expect(await part.fold<int>(0, (a, b) => a + b.length), 100);

    final bad = await (await client.getUrl(url.replace(path: '/falsch${url.path}'))).close();
    expect(bad.statusCode, 403);
    await bad.drain<void>();
  }, skip: env['NAS_TEST_HOST'] == null ? 'kein Test-NAS konfiguriert' : false);
}
