import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:raphlex/data/db/database.dart';
import 'package:raphlex/features/downloads/download_manager.dart';
import 'package:raphlex/features/player/play_item.dart';
import 'package:raphlex/state/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late HttpServer server;
  late Directory dir;
  final payload = List<int>.generate(300000, (i) => i % 251);

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('raphlex_dl');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final range = req.headers.value('range');
      var start = 0;
      if (range != null) {
        start = int.parse(RegExp(r'bytes=(\d+)-').firstMatch(range)!.group(1)!);
        req.response.statusCode = HttpStatus.partialContent;
        req.response.headers
            .set('content-range', 'bytes $start-${payload.length - 1}/${payload.length}');
      }
      req.response.contentLength = payload.length - start;
      req.response.add(payload.sublist(start));
      await req.response.close();
    });
  });

  tearDown(() async {
    await server.close(force: true);
    await dir.delete(recursive: true);
  });

  Future<ProviderContainer> container() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final c = ProviderContainer(overrides: [sharedPreferencesProvider.overrideWithValue(prefs)]);
    c.read(downloadsProvider.notifier).resolveDirectory = () async => dir;
    return c;
  }

  PlayItem item(String id) => PlayItem(
        url: 'http://127.0.0.1:${server.port}/movie/u/p/$id.mkv',
        title: 'Film: Test/1',
        kind: ContentKind.movie,
        itemId: id,
        extension: 'mkv',
      );

  Future<void> waitFor(bool Function() cond) async {
    for (var i = 0; i < 200 && !cond(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  test('lädt Datei vollständig und liefert lokalen Pfad', () async {
    final c = await container();
    addTearDown(c.dispose);
    final ctl = c.read(downloadsProvider.notifier);
    ctl.enqueue(DownloadTask.fromPlayItem(1, item('7')));
    await waitFor(() => c.read(downloadsProvider).singleOrNull?.isDone ?? false);
    final t = c.read(downloadsProvider).single;
    expect(t.status, DownloadStatus.done);
    expect(t.total, payload.length);
    expect(t.fileName, isNot(contains('/')));
    final path = await ctl.localFile(1, ContentKind.movie, '7');
    expect(path, isNotNull);
    expect(File(path!).readAsBytesSync(), payload);
  });

  test('setzt Teil-Download per Range fort', () async {
    final c = await container();
    addTearDown(c.dispose);
    final ctl = c.read(downloadsProvider.notifier);
    final task = DownloadTask.fromPlayItem(1, item('8'));
    File('${dir.path}/${task.fileName}.part').writeAsBytesSync(payload.sublist(0, 1000));
    ctl.enqueue(task);
    await waitFor(() => c.read(downloadsProvider).singleOrNull?.isDone ?? false);
    final path = await ctl.localFile(1, ContentKind.movie, '8');
    expect(File(path!).readAsBytesSync(), payload);
  });

  test('Entfernen löscht Datei und Eintrag', () async {
    final c = await container();
    addTearDown(c.dispose);
    final ctl = c.read(downloadsProvider.notifier);
    ctl.enqueue(DownloadTask.fromPlayItem(1, item('9')));
    await waitFor(() => c.read(downloadsProvider).singleOrNull?.isDone ?? false);
    final path = (await ctl.localFile(1, ContentKind.movie, '9'))!;
    await ctl.remove(c.read(downloadsProvider).single);
    expect(c.read(downloadsProvider), isEmpty);
    expect(File(path).existsSync(), isFalse);
  });

  test('lädt mehrere Folgen in der Reihenfolge und legt keine doppelt an', () async {
    final c = await container();
    addTearDown(c.dispose);
    final ctl = c.read(downloadsProvider.notifier);
    final tasks = [for (final id in ['21', '22', '23']) DownloadTask.fromPlayItem(1, item(id))];
    await ctl.enqueueAll(tasks);
    await ctl.enqueueAll(tasks);
    await waitFor(() => c.read(downloadsProvider).every((t) => t.isDone));
    expect(c.read(downloadsProvider).map((t) => t.itemId), ['21', '22', '23']);
    expect(c.read(downloadsProvider).every((t) => t.isDone), isTrue);
  });

  test('nennt die Dateigröße, ohne die Datei zu laden', () async {
    expect(await fetchFileSize(item('31').url), payload.length);
  });

  test('eigener Download-Ordner wird für neue Downloads verwendet', () async {
    final c = await container();
    addTearDown(c.dispose);
    final ctl = c.read(downloadsProvider.notifier);
    final custom = '${dir.path}/eigen';
    expect(await ctl.setCustomDirectory(custom), isTrue);
    ctl.enqueue(DownloadTask.fromPlayItem(1, item('11')));
    await waitFor(() => c.read(downloadsProvider).singleOrNull?.isDone ?? false);
    final path = await ctl.localFile(1, ContentKind.movie, '11');
    expect(path, startsWith(custom));
    expect(await ctl.setCustomDirectory('/proc/raphlex-nicht-beschreibbar'), isFalse);
  });

  test('Größen-Abfragen laufen nacheinander und stoppen nach einer Ablehnung', () async {
    final gate = SizeGate(spacing: Duration.zero);
    var running = 0, most = 0, asked = 0;
    Future<int?> request(bool refuse) => gate.run(() async {
          asked++;
          running++;
          if (running > most) most = running;
          await Future<void>.delayed(const Duration(milliseconds: 5));
          running--;
          if (refuse) gate.refused();
          return refuse ? null : 1;
        });
    expect(await Future.wait([request(false), request(true), request(false), request(false)]),
        [1, null, null, null]);
    expect(most, 1);
    expect(asked, 2);
    expect(gate.blocked, isTrue);
  });
}
