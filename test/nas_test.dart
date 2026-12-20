import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:raphlex/features/nas/nas_library.dart';
import 'package:raphlex/features/nas/nas_server.dart';
import 'package:raphlex/features/nas/nas_service.dart';
import 'package:raphlex/state/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('liest voraus und liefert trotzdem alles in der richtigen Reihenfolge', () async {
    final file = Uint8List.fromList(List.generate(1000, (i) => i % 251));
    for (final shortCall in [-1, 2]) {
      var running = 0, most = 0, calls = 0;
      Future<Uint8List> read(int offset, int length) async {
        final call = calls++;
        running++;
        if (running > most) most = running;
        // Spätere Anfragen antworten teils früher.
        await Future<void>.delayed(Duration(milliseconds: (7 - call % 5) * 2));
        running--;
        final n = call == shortCall ? length ~/ 2 : length;
        return Uint8List.sublistView(file, offset, offset + n);
      }

      final got = await NasService.readAhead(read, 5, 994, chunk: 64, depth: 4)
          .expand((part) => part)
          .toList();
      expect(got, file.sublist(5, 995));
      // Nach einer zu kurzen Antwort laufen kurz noch die verworfenen Anfragen mit.
      if (shortCall < 0) expect(most, 4);
    }
  });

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

  test('Titel aus Dateinamen', () {
    expect(cleanTitle('Der.Film.2019.German.1080p.BluRay.x264.mkv'), (title: 'Der Film', year: 2019));
    expect(cleanTitle('Blade Runner 2049 (2017).mkv'), (title: 'Blade Runner 2049', year: 2017));
    expect(cleanTitle('Inception.mkv'), (title: 'Inception', year: null));
    expect(parseEpisode('Dark.S02E05.German.mkv')?.season, 2);
    expect(parseEpisode('dark 1x07.mkv')?.episode, 7);
    expect(parseEpisode('2001 A Space Odyssey.mkv'), isNull);
  });

  test('Mediathek: Filme und Serien wie bei Kodi', () async {
    final fs = _MapFs({
      'Filme/Inception (2010)/Inception.mkv': '',
      'Filme/Inception (2010)/poster.jpg': '',
      'Filme/Inception (2010)/fanart.jpg': '',
      'Filme/Inception (2010)/movie.nfo':
          '<?xml version="1.0"?><movie><title>Inception</title><year>2010</year>'
              '<plot>Traum im Traum.</plot><genre>Sci-Fi</genre><genre>Action</genre>'
              '<ratings><rating name="imdb"><value>8.8</value></rating></ratings>'
              '<runtime>148</runtime></movie>',
      'Filme/Der.Pate.1972.German.1080p.mkv': '',
      'Filme/Der.Pate.1972.German.1080p-poster.jpg': '',
      'Filme/notiz.txt': '',
      'Serien/Dark/tvshow.nfo': '<tvshow><title>Dark</title><plot>Winden.</plot></tvshow>',
      'Serien/Dark/poster.jpg': '',
      'Serien/Dark/season02-poster.jpg': '',
      'Serien/Dark/Staffel 1/Dark.S01E01.Geheimnisse.mkv': '',
      'Serien/Dark/Staffel 1/Dark.S01E02.mkv': '',
      'Serien/Dark/Staffel 1/Dark.S01E02.nfo':
          '<episodedetails><title>Lügen</title><season>1</season><episode>2</episode></episodedetails>',
      'Serien/Dark/Staffel 1/Dark.S01E01.Geheimnisse-thumb.jpg': '',
      'Serien/Dark/Season 2/Dark.S02E01.mkv': '',
      'Serien/Dark/@eaDir/Dark.S01E01.mkv': '',
      'Lost.S01E01.Pilot.mkv': '',
    });
    final lib = await NasScanner(fs).scan();

    expect(lib.movies.map((m) => m.title), ['Der Pate', 'Inception']);
    final inception = lib.movies[1];
    expect(inception.year, 2010);
    expect(inception.rating, 8.8);
    expect(inception.genre, 'Sci-Fi, Action');
    expect(inception.runtime, 148);
    expect(inception.poster, 'Filme/Inception (2010)/poster.jpg');
    expect(inception.fanart, 'Filme/Inception (2010)/fanart.jpg');
    final pate = lib.movies[0];
    expect(pate.year, 1972);
    expect(pate.poster, 'Filme/Der.Pate.1972.German.1080p-poster.jpg');

    expect(lib.shows.map((s) => s.title), ['Dark', 'Lost']);
    final dark = lib.shows[0];
    expect(dark.plot, 'Winden.');
    expect(dark.poster, 'Serien/Dark/poster.jpg');
    expect(dark.seasons, [1, 2]);
    expect(dark.seasonPosters[2], 'Serien/Dark/season02-poster.jpg');
    expect(dark.episodes.map((e) => '${e.season}x${e.episode} ${e.title}'),
        ['1x1 Geheimnisse', '1x2 Lügen', '2x1 Folge 1']);
    expect(dark.episodes.first.thumb, 'Serien/Dark/Staffel 1/Dark.S01E01.Geheimnisse-thumb.jpg');
    expect(lib.shows[1].episodes.single.title, 'Pilot');

    final roundTrip = decodeLibrary(encodeLibrary(lib));
    expect(roundTrip.toJson(), lib.toJson());
  });

  test('Mediathek kennzeichnet Videos, die noch nicht fertig geladen sind', () async {
    final lib = await NasScanner(_MapFs({
      'Filme/Halb (2020)/Halb.mkv': '',
      'Filme/Halb (2020)/Halb.mkv.unfertig': '',
      'Filme/Ganz (2020)/Ganz.mkv': '',
      'Serien/Dark/Staffel 1/Dark.S01E01.mkv': '',
      'Serien/Dark/Staffel 1/Dark.S01E01.mkv.unfertig': '',
    })).scan();
    expect(lib.movies.map((m) => m.title), ['Ganz', 'Halb (unvollständig)']);
    expect(lib.shows.single.episodes.single.title, 'Folge 1 (unvollständig)');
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

class _MapFs implements NasFs {
  _MapFs(this.files);

  /// Pfad → Inhalt (Ordner ergeben sich aus den Pfaden).
  final Map<String, String> files;

  @override
  Future<List<NasFsEntry>> list(String path) async {
    final prefix = path.isEmpty ? '' : '$path/';
    final out = <String, bool>{};
    for (final f in files.keys.where((f) => f.startsWith(prefix))) {
      final rest = f.substring(prefix.length);
      final slash = rest.indexOf('/');
      if (slash < 0) {
        out[rest] = false;
      } else {
        out[rest.substring(0, slash)] = true;
      }
    }
    return [for (final e in out.entries) (name: e.key, isDirectory: e.value)];
  }

  @override
  Future<String> readText(String path) async => files[path]!;
}
