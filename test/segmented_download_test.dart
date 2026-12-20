import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:raphlex/features/downloads/segmented_download.dart';

enum _Mode { normal, ignoreRange, rejectSecond }

void main() {
  late HttpServer server;
  late Directory dir;
  final payload = Uint8List.fromList(List<int>.generate(300000, (i) => i % 251));
  var mode = _Mode.normal;

  setUp(() async {
    mode = _Mode.normal;
    // Zähler gehört zu genau diesem Server, damit späte Aufräumarbeiten alter Tests nicht stören.
    var open = 0;
    dir = await Directory.systemTemp.createTemp('raphlex_seg');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      open++;
      try {
        if (mode == _Mode.rejectSecond && open > 1) {
          req.response.statusCode = HttpStatus.serviceUnavailable;
          await req.response.close();
          return;
        }
        final range = req.headers.value('range');
        var start = 0;
        var end = payload.length - 1;
        if (range != null && mode != _Mode.ignoreRange) {
          final m = RegExp(r'bytes=(\d+)-(\d*)').firstMatch(range)!;
          start = int.parse(m.group(1)!);
          if (m.group(2)!.isNotEmpty) end = int.parse(m.group(2)!);
          req.response.statusCode = HttpStatus.partialContent;
          req.response.headers.set('content-range', 'bytes $start-$end/${payload.length}');
        }
        req.response.contentLength = end - start + 1;
        // Langsam senden, damit die Steuerung Zeit hat, weitere Verbindungen zu versuchen.
        for (var at = start; at <= end; at += 20000) {
          final to = at + 20000 > end + 1 ? end + 1 : at + 20000;
          req.response.add(payload.sublist(at, to));
          await req.response.flush();
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
        await req.response.close();
      } catch (_) {
        // Client hat die Verbindung geschlossen.
      } finally {
        open--;
      }
    });
  });

  tearDown(() async {
    await server.close(force: true);
    await dir.delete(recursive: true);
  });

  Future<(SegmentedDownload, File)> run({required int maxConnections}) async {
    final dio = Dio();
    final url = 'http://127.0.0.1:${server.port}/file.mkv';
    final first = await dio.get<ResponseBody>(url,
        options: Options(responseType: ResponseType.stream));
    final file = File('${dir.path}/out.bin');
    final raf = await file.open(mode: FileMode.write);
    final engine = SegmentedDownload(
      dio: dio,
      url: url,
      total: payload.length,
      cancel: CancelToken(),
      segments: [DownloadSegment(0, payload.length)],
      maxConnections: maxConnections,
      firstBody: first.data,
      write: (offset, data) async {
        await raf.setPosition(offset);
        await raf.writeFrom(data);
      },
      tick: const Duration(milliseconds: 100),
      minSplit: 40000,
      blockSize: 16000,
    );
    await engine.run();
    await raf.close();
    return (engine, file);
  }

  test('lädt mit mehreren Verbindungen und die Datei stimmt', () async {
    final (engine, file) = await run(maxConnections: 4);
    expect(await file.readAsBytes(), payload);
    expect(engine.complete, isTrue);
    expect(engine.peak, greaterThan(1));
  });

  test('mit einer Verbindung bleibt es bei einer', () async {
    final (engine, file) = await run(maxConnections: 1);
    expect(await file.readAsBytes(), payload);
    expect(engine.peak, 1);
  });

  test('Server ohne Teilabrufe: bleibt bei einer Verbindung, Datei stimmt', () async {
    mode = _Mode.ignoreRange;
    final (engine, file) = await run(maxConnections: 4);
    expect(await file.readAsBytes(), payload);
    expect(engine.learnedLimit, 1);
  });

  test('Server lehnt zweite Verbindung ab: merkt sich das, Datei stimmt', () async {
    mode = _Mode.rejectSecond;
    final (engine, file) = await run(maxConnections: 4);
    expect(await file.readAsBytes(), payload);
    expect(engine.learnedLimit, 1);
  });

  test('Fortsetzen hält sich an die erlaubte Zahl der Verbindungen', () async {
    final dio = Dio();
    final file = File('${dir.path}/out.bin');
    final segments = [
      DownloadSegment(0, 100000, 30000),
      DownloadSegment(100000, 200000, 100000),
      DownloadSegment(200000, 300000, 250000),
    ];
    // Was schon geladen war, steht in der Datei; der Rest ist leer.
    final start = Uint8List(payload.length);
    for (final s in segments) {
      start.setRange(s.start, s.pos, payload, s.start);
    }
    await file.writeAsBytes(start);
    final raf = await file.open(mode: FileMode.append);
    final engine = SegmentedDownload(
      dio: dio,
      url: 'http://127.0.0.1:${server.port}/file.mkv',
      total: payload.length,
      cancel: CancelToken(),
      segments: segments,
      maxConnections: 1,
      write: (offset, data) async {
        await raf.setPosition(offset);
        await raf.writeFrom(data);
      },
      tick: const Duration(milliseconds: 100),
      blockSize: 16000,
    );
    await engine.run();
    await raf.close();
    expect(await file.readAsBytes(), payload);
    expect(engine.peak, 1);
  });

  test('Abschnitte lassen sich speichern und wieder lesen', () {
    final segs = [DownloadSegment(0, 100, 40), DownloadSegment(100, 300, 100)];
    final text = encodeSegments(segs);
    expect(text, '0:100:40,100:300:100');
    final back = decodeSegments(text, 300)!;
    expect(back.map((s) => s.pos), [40, 100]);
    // Lücke oder falsche Gesamtgröße: unbrauchbar.
    expect(decodeSegments('0:100:40,150:300:150', 300), isNull);
    expect(decodeSegments(text, 400), isNull);
    expect(decodeSegments('kaputt', 300), isNull);
  });
}
