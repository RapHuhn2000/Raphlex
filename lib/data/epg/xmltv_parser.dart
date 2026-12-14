import 'dart:convert';
import 'dart:io';

import 'package:xml/xml_events.dart';

/// Eine Sendung aus dem XMLTV-Feed (Zeiten in UTC).
class EpgProgramme {
  const EpgProgramme({
    required this.channelId,
    required this.start,
    required this.stop,
    required this.title,
    this.description,
  });

  final String channelId;
  final DateTime start;
  final DateTime stop;
  final String title;
  final String? description;
}

/// Streaming-Parser für XMLTV-Dateien.
///
/// Liest die Datei ereignisbasiert (kein DOM), damit auch 200-MB-Feeds auf
/// einem Fire TV Stick mit wenig RAM verarbeitet werden können. Nur Sendungen
/// innerhalb von [from]..[to] werden übernommen.
class XmltvParser {
  const XmltvParser({required this.from, required this.to});

  final DateTime from;
  final DateTime to;

  /// Parst [file] und liefert die Sendungen in Blöcken à [chunkSize].
  Stream<List<EpgProgramme>> parseFile(File file, {int chunkSize = 2000}) =>
      parse(file.openRead(), chunkSize: chunkSize);

  Stream<List<EpgProgramme>> parse(
    Stream<List<int>> bytes, {
    int chunkSize = 2000,
  }) async* {
    var buffer = <EpgProgramme>[];

    String? channel;
    DateTime? start;
    DateTime? stop;
    String? title;
    String? desc;
    String? currentTag;
    final text = StringBuffer();

    await for (final events in bytes
        .transform(const Utf8Decoder(allowMalformed: true))
        .toXmlEvents()
        .normalizeEvents()) {
      for (final event in events) {
        if (event is XmlStartElementEvent) {
          if (event.name == 'programme') {
            channel = null;
            start = null;
            stop = null;
            title = null;
            desc = null;
            for (final a in event.attributes) {
              switch (a.name) {
                case 'channel':
                  channel = a.value.trim();
                case 'start':
                  start = parseXmltvDate(a.value);
                case 'stop':
                  stop = parseXmltvDate(a.value);
              }
            }
            if (event.isSelfClosing) channel = null;
          } else if (channel != null &&
              (event.name == 'title' || event.name == 'desc')) {
            currentTag = event.name;
            text.clear();
          }
        } else if (event is XmlTextEvent && currentTag != null) {
          text.write(event.value);
        } else if (event is XmlCDATAEvent && currentTag != null) {
          text.write(event.value);
        } else if (event is XmlEndElementEvent) {
          if (event.name == currentTag) {
            final value = text.toString().trim();
            // Erste Sprachvariante gewinnt.
            if (currentTag == 'title') {
              title ??= value;
            } else {
              desc ??= value.isEmpty ? null : value;
            }
            currentTag = null;
          } else if (event.name == 'programme') {
            final c = channel;
            final s = start;
            final e = stop;
            if (c != null &&
                s != null &&
                e != null &&
                e.isAfter(from) &&
                s.isBefore(to)) {
              buffer.add(EpgProgramme(
                channelId: c,
                start: s,
                stop: e,
                title: _titleOr(title),
                description: desc,
              ));
              if (buffer.length >= chunkSize) {
                yield buffer;
                buffer = <EpgProgramme>[];
              }
            }
            channel = null;
          }
        }
      }
    }
    if (buffer.isNotEmpty) yield buffer;
  }

  static String _titleOr(String? title) =>
      (title == null || title.isEmpty) ? 'Ohne Titel' : title;

  /// `20261214203000 +0100` -> UTC. Fehlender Offset = UTC.
  static DateTime? parseXmltvDate(String raw) {
    final value = raw.trim();
    if (value.length < 12) return null;
    final y = int.tryParse(value.substring(0, 4));
    final mo = int.tryParse(value.substring(4, 6));
    final d = int.tryParse(value.substring(6, 8));
    final h = int.tryParse(value.substring(8, 10));
    final mi = int.tryParse(value.substring(10, 12));
    final sec = value.length >= 14 ? int.tryParse(value.substring(12, 14)) ?? 0 : 0;
    if (y == null || mo == null || d == null || h == null || mi == null) {
      return null;
    }
    var result = DateTime.utc(y, mo, d, h, mi, sec);
    final match = RegExp(r'([+-])(\d{2}):?(\d{2})$').firstMatch(value);
    if (match != null) {
      final sign = match.group(1) == '-' ? -1 : 1;
      final offset = Duration(
        hours: int.parse(match.group(2)!),
        minutes: int.parse(match.group(3)!),
      );
      result = result.subtract(offset * sign);
    }
    return result;
  }
}
