import '../../data/db/database.dart';

/// Ein abspielbarer Eintrag (Live-Sender, Catch-up, Film oder Episode).
class PlayItem {
  const PlayItem({
    required this.url,
    required this.title,
    required this.kind,
    required this.itemId,
    this.subtitle,
    this.poster,
    this.thumb,
    this.seriesId,
    this.extension = 'ts',
    this.channel,
    this.isCatchup = false,
  });

  final String url;
  final String title;
  final String? subtitle;
  final String? poster;

  /// Bild der einzelnen Folge, falls vorhanden.
  final String? thumb;

  /// [ContentKind.live], [ContentKind.movie] oder [ContentKind.episode].
  final int kind;
  final String itemId;
  final int? seriesId;
  final String extension;

  /// Gesetzt für Live/Catch-up (Logo, EPG-ID, Zapping).
  final LiveChannelRow? channel;
  final bool isCatchup;

  bool get isLive => kind == ContentKind.live && !isCatchup;
  bool get tracksProgress =>
      kind == ContentKind.movie || kind == ContentKind.episode;
}

/// Wiedergabeliste: Sender zum Zappen oder Episoden für Auto-Next.
class PlayQueue {
  const PlayQueue(this.items, this.index, {this.startPosition});

  final List<PlayItem> items;
  final int index;

  /// Startposition des ersten Eintrags (Weitersehen).
  final Duration? startPosition;

  PlayItem get current => items[index];
}
