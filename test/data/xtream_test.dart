import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:raphlex/data/epg/xmltv_parser.dart';
import 'package:raphlex/data/xtream/xtream_models.dart';

void main() {
  group('XtreamCredentials', () {
    test('normalisiert Server-URLs', () {
      String n(String s) => XtreamCredentials.normalizeServerUrl(s);
      expect(n('example.com:8080'), 'http://example.com:8080');
      expect(n('http://example.com:8080/'), 'http://example.com:8080');
      expect(n('https://tv.example.com/player_api.php'), 'https://tv.example.com');
      expect(n('http://a.b/sub/get.php'), 'http://a.b/sub');
      expect(() => n('://'), throwsFormatException);
    });

    test('baut Stream-URLs', () {
      final c = XtreamCredentials(
          serverUrl: 'host:8080', username: 'u s', password: 'p');
      expect(c.liveUrl(5), 'http://host:8080/live/u%20s/p/5.ts');
      expect(c.movieUrl(7, 'mkv'), 'http://host:8080/movie/u%20s/p/7.mkv');
      expect(c.episodeUrl('9', 'mp4'), 'http://host:8080/series/u%20s/p/9.mp4');
      expect(
        c.timeshiftUrl(
          streamId: 3,
          serverLocalStart: DateTime(2026, 12, 14, 20, 5),
          durationMinutes: 60,
        ),
        'http://host:8080/timeshift/u%20s/p/60/2026-12-14:20-05/3.ts',
      );
    });
  });

  test('Account-Info inkl. Server-Offset', () {
    final info = XtreamAccountInfo.fromJson({
      'user_info': {
        'auth': 1,
        'status': 'Active',
        'exp_date': '1800000000',
        'active_cons': '1',
        'max_connections': '2',
      },
      'server_info': {
        'timezone': 'Europe/Berlin',
        'timestamp_now': 1765738800, // 2025-12-14 19:00:00 UTC
        'time_now': '2025-12-14 20:00:00',
      },
    });
    expect(info.isActive, isTrue);
    expect(info.maxConnections, 2);
    expect(info.activeConnections, 1);
    expect(info.serverUtcOffset, const Duration(hours: 1));
  });

  test('Serien-Info gruppiert Staffeln', () {
    final info = XtreamSeriesInfo.fromJson({
      'info': {'plot': 'x'},
      'episodes': {
        '2': [
          {'id': '22', 'episode_num': 2, 'container_extension': 'mkv'},
          {'id': '21', 'episode_num': 1},
        ],
        '1': [
          {'id': '11', 'episode_num': '1'},
        ],
      },
    });
    expect(info.seasons.keys.toSet(), {1, 2});
    expect(info.allEpisodes.map((e) => e.id), ['11', '21', '22']);
  });

  test('Short-EPG dekodiert Base64', () {
    final e = XtreamEpgEntry.tryParse({
      'title': base64.encode(utf8.encode('Tagesschau')),
      'start_timestamp': '1765738800',
      'stop_timestamp': '1765739700',
    })!;
    expect(e.title, 'Tagesschau');
    expect(e.end.difference(e.start), const Duration(minutes: 15));
  });

  group('XMLTV', () {
    test('Datumsformat mit Offset', () {
      expect(XmltvParser.parseXmltvDate('20261214203000 +0100'),
          DateTime.utc(2026, 12, 14, 19, 30));
      expect(XmltvParser.parseXmltvDate('20261214203000'),
          DateTime.utc(2026, 12, 14, 20, 30));
    });

    test('Streaming-Parser filtert Zeitfenster', () async {
      const xml = '''<?xml version="1.0" encoding="UTF-8"?>
<tv>
  <channel id="ard.de"><display-name>ARD</display-name></channel>
  <programme start="20261214200000 +0000" stop="20261214201500 +0000" channel="ard.de">
    <title lang="de">Tagesschau</title><title lang="en">News</title>
    <desc lang="de"><![CDATA[Nachrichten & mehr]]></desc>
  </programme>
  <programme start="20261201200000 +0000" stop="20261201201500 +0000" channel="ard.de">
    <title>Alt</title>
  </programme>
</tv>''';
      final parser = XmltvParser(
        from: DateTime.utc(2026, 12, 14),
        to: DateTime.utc(2026, 12, 15),
      );
      final chunks =
          await parser.parse(Stream.value(utf8.encode(xml))).toList();
      final all = chunks.expand((c) => c).toList();
      expect(all, hasLength(1));
      expect(all.single.title, 'Tagesschau');
      expect(all.single.description, 'Nachrichten & mehr');
      expect(all.single.channelId, 'ard.de');
    });
  });
}
