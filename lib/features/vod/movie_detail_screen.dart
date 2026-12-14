import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/db/database.dart';
import '../../data/xtream/xtream_models.dart';
import '../../state/providers.dart';
import '../../ui/nav.dart';
import '../../ui/widgets/common.dart';
import '../../ui/widgets/detail_scaffold.dart';
import '../downloads/download_widgets.dart';
import '../player/play_item.dart';
import '../player/player_screen.dart';

final _vodInfoProvider =
    FutureProvider.autoDispose.family<XtreamVodInfo?, int>((ref, id) async {
  final client = ref.watch(activeClientProvider);
  if (client == null) return null;
  return client.getVodInfo(id);
});

final _movieProgressProvider =
    FutureProvider.autoDispose.family<WatchProgressRow?, int>((ref, id) async {
  final profileId = ref.watch(activeProfileIdProvider);
  if (profileId == null) return null;
  return ref.watch(databaseProvider).progressFor(profileId, ContentKind.movie, '$id');
});

class MovieDetailScreen extends ConsumerWidget {
  const MovieDetailScreen({super.key, required this.movie});

  final MovieRow movie;

  PlayItem? _item(WidgetRef ref, XtreamVodInfo? info) {
    final creds = ref.read(activeCredentialsProvider);
    if (creds == null) return null;
    final ext = info?.extension ?? movie.extension;
    return PlayItem(
      url: creds.movieUrl(movie.streamId, ext),
      title: movie.name,
      kind: ContentKind.movie,
      itemId: '${movie.streamId}',
      poster: movie.icon,
      extension: ext,
    );
  }

  Future<void> _play(BuildContext context, WidgetRef ref, XtreamVodInfo? info,
      {required bool fromStart}) async {
    final item = _item(ref, info);
    if (item == null) return;
    await pushPage(
      context,
      PlayerScreen(
        queue: PlayQueue(
          [item],
          0,
          startPosition: fromStart ? Duration.zero : null,
        ),
      ),
    );
    ref.invalidate(_movieProgressProvider(movie.streamId));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(_vodInfoProvider(movie.streamId));
    final progress = ref.watch(_movieProgressProvider(movie.streamId)).value;
    final favs = ref.watch(favoriteIdsProvider(ContentKind.movie)).value ?? const {};
    final isFav = favs.contains('${movie.streamId}');
    final details = info.value;
    final resume = progress != null &&
        progress.durationMs > 0 &&
        progress.positionMs / progress.durationMs < 0.92;

    return DetailScaffold(
      title: movie.name,
      poster: movie.icon,
      backdrop: details?.backdrop,
      meta: [
        if (details?.releaseDate != null) details!.releaseDate!,
        if (details?.duration != null) '${details!.duration!.inMinutes} Min.',
        if ((details?.rating ?? movie.rating) != null && (details?.rating ?? movie.rating)! > 0)
          '★ ${(details?.rating ?? movie.rating)!.toStringAsFixed(1)}',
        if (details?.genre != null) details!.genre!,
        if (info.isLoading) 'Lade Details …',
      ],
      plot: details?.plot,
      extra: [
        if (details?.director != null) ('Regie', details!.director!),
        if (details?.cast != null) ('Besetzung', details!.cast!),
      ],
      actions: [
        ActionPill(
          autofocus: true,
          primary: true,
          icon: Icons.play_arrow_rounded,
          label: resume
              ? 'Fortsetzen (${formatDuration(Duration(milliseconds: progress.positionMs))})'
              : 'Abspielen',
          onPressed: () => _play(context, ref, details, fromStart: false),
        ),
        if (resume)
          ActionPill(
            icon: Icons.replay_rounded,
            label: 'Von vorn',
            onPressed: () => _play(context, ref, details, fromStart: true),
          ),
        if (details?.trailerYoutubeId != null)
          ActionPill(
            icon: Icons.ondemand_video_rounded,
            label: 'Trailer',
            onPressed: () => launchUrl(
              Uri.parse('https://www.youtube.com/watch?v=${details!.trailerYoutubeId}'),
              mode: LaunchMode.externalApplication,
            ),
          ),
        if (_item(ref, details) case final item?) DownloadPill(item: item),
        ActionPill(
          icon: isFav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
          label: isFav ? 'Favorit' : 'Merken',
          onPressed: () {
            final profileId = ref.read(activeProfileIdProvider);
            if (profileId == null) return;
            ref
                .read(databaseProvider)
                .toggleFavorite(profileId, ContentKind.movie, '${movie.streamId}');
          },
        ),
      ],
    );
  }
}
