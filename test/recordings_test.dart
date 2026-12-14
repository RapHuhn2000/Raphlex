import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dart_smb2/dart_smb2.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:raphlex/features/recordings/recordings.dart';

/// Kleiner „Live-Stream“: schickt alle 50 ms 1 KB; die erste Verbindung
/// bricht nach [dropAfter] Paketen ab.
Future<HttpServer> _fakeStream({int dropAfter = 1 << 30}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  var connections = 0;
  server.listen((req) async {
    connections++;
    final drop = connections == 1 ? dropAfter : 1 << 30;
    req.response.headers.contentType = ContentType('video', 'mp2t');
    req.response.bufferOutput = false;
    try {
      for (var i = 0; i < drop; i++) {
        req.response.add(Uint8List(1024)..fillRange(0, 1024, i % 256));
        await req.response.flush();
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      final socket = await req.response.detachSocket();
      socket.destroy();
    } catch (_) {}
  });
  return server;
}

Recording _rec() => Recording(
      id: '1',
      profileId: 1,
      streamId: 42,
      channelName: 'DE: Das Erste HD',
      title: 'Tatort: Wer/Was?',
      start: DateTime(2026, 12, 14, 20, 15),
      stop: DateTime(2026, 12, 14, 21, 45),
      target: 'local',
    );

void main() {
  test('Dateiname ohne verbotene Zeichen', () {
    expect(recordingFileName(_rec()), 'DE Das Erste HD - Tatort Wer Was - 2026-12-14 2015.ts');
    expect(recordingFileName(_rec(), part: 2), endsWith('2015 (2).ts'));
  });

  test('JSON hin und zurück', () {
    final r = _rec().copyWith(status: RecordingStatus.done, files: ['a.ts'], bytes: 5);
    final back = Recording.fromJson(r.toJson());
    expect(back.status, RecordingStatus.done);
    expect(back.files, ['a.ts']);
    expect(back.start, r.start);
    expect(back.title, r.title);
  });

  test('Aufnahme läuft bis zur Endzeit und setzt nach Abbruch neu an', () async {
    final server = await _fakeStream(dropAfter: 8);
    final dir = await Directory.systemTemp.createTemp('rec');
    addTearDown(() async {
      await server.close(force: true);
      await dir.delete(recursive: true);
    });
    final recorder = Recorder(
        retryDelay: const Duration(milliseconds: 100),
        stallTimeout: const Duration(milliseconds: 300));
    final result = await recorder.run(
      url: 'http://127.0.0.1:${server.port}/live/u/p/42.ts',
      until: DateTime.now().add(const Duration(milliseconds: 2000)),
      sink: LocalRecordingSink(dir.path),
      fileName: (part) => recordingFileName(_rec(), part: part),
    );
    expect(result.files, hasLength(2));
    var sum = 0;
    for (final f in result.files) {
      sum += await File(f).length();
    }
    expect(sum, result.bytes);
    expect(result.bytes, greaterThan(10 * 1024));
  });

  test('Stopp beendet die Aufnahme sofort', () async {
    final server = await _fakeStream();
    final dir = await Directory.systemTemp.createTemp('rec');
    addTearDown(() async {
      await server.close(force: true);
      await dir.delete(recursive: true);
    });
    final recorder = Recorder();
    Timer(const Duration(milliseconds: 400), recorder.stop);
    final sw = Stopwatch()..start();
    final result = await recorder.run(
      url: 'http://127.0.0.1:${server.port}/x.ts',
      until: DateTime.now().add(const Duration(minutes: 5)),
      sink: LocalRecordingSink(dir.path),
      fileName: (part) => 'x$part.ts',
    );
    expect(sw.elapsed, lessThan(const Duration(seconds: 3)));
    expect(result.files, hasLength(1));
  });

  test('Ohne Stream schlägt die Aufnahme mit Fehler fehl', () async {
    final dir = await Directory.systemTemp.createTemp('rec');
    addTearDown(() => dir.delete(recursive: true));
    final recorder = Recorder(retryDelay: const Duration(milliseconds: 50));
    await expectLater(
      recorder.run(
        url: 'http://127.0.0.1:1/x.ts',
        until: DateTime.now().add(const Duration(milliseconds: 400)),
        sink: LocalRecordingSink(dir.path),
        fileName: (part) => 'x$part.ts',
      ),
      throwsA(anything),
    );
  });

  // Gegen einen echten SMB-Server nur mit NAS_TEST_HOST/SHARE/USER/PASSWORD.
  final env = Platform.environment;
  test('Aufnahme direkt aufs NAS', () async {
    final server = await _fakeStream();
    addTearDown(() => server.close(force: true));
    final pool = await Smb2Pool.connect(
      host: env['NAS_TEST_HOST']!,
      share: env['NAS_TEST_SHARE']!,
      user: env['NAS_TEST_USER'],
      password: env['NAS_TEST_PASSWORD'],
      workers: 2,
    );
    addTearDown(pool.disconnect);
    final result = await Recorder().run(
      url: 'http://127.0.0.1:${server.port}/x.ts',
      until: DateTime.now().add(const Duration(milliseconds: 800)),
      sink: NasRecordingSink(pool, 'Aufnahmen/Test', 'NAS'),
      fileName: (_) => 'probe.ts',
    );
    expect(result.files, ['NAS/Aufnahmen/Test/probe.ts']);
    expect(await pool.fileSize('Aufnahmen/Test/probe.ts'), result.bytes);
    await pool.deleteFile('Aufnahmen/Test/probe.ts');
  }, skip: env['NAS_TEST_HOST'] == null ? 'kein Test-NAS' : false);
}
