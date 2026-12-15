import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/db/database.dart';
import '../../state/providers.dart';
import '../../ui/nav.dart';
import '../player/play_item.dart';
import '../player/player_screen.dart';
import '../series/series_detail_screen.dart';

/// Spielt einen angefangenen Film oder eine angefangene Folge an der gemerkten Stelle weiter.
Future<void> resumeWatching(
  BuildContext context,
  WidgetRef ref,
  WatchProgressRow p,
  int profileId,
) async {
  final creds = ref.read(activeCredentialsProvider);
  if (creds == null) return;
  if (p.kind == ContentKind.movie) {
    final id = int.tryParse(p.itemId);
    if (id == null) return;
    await pushPage(
      context,
      PlayerScreen(
        queue: PlayQueue([
          PlayItem(
            url: creds.movieUrl(id, p.extension),
            title: p.title,
            kind: ContentKind.movie,
            itemId: p.itemId,
            poster: p.poster,
            extension: p.extension,
          ),
        ], 0),
      ),
    );
    return;
  }
  final seriesId = p.seriesId;
  if (seriesId == null) return;
  final series = await ref.read(databaseProvider).seriesById(profileId, seriesId);
  if (series == null || !context.mounted) return;
  try {
    final info = await ref.read(seriesInfoProvider(seriesId).future);
    if (info == null || !context.mounted) return;
    final episode = info.allEpisodes.where((e) => e.id == p.itemId).firstOrNull;
    if (episode == null) {
      await pushPage(context, SeriesDetailScreen(series: series));
    } else {
      await playEpisode(context, ref, series, info, episode);
    }
  } on Object catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }
}
