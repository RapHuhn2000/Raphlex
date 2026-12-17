import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/db/database.dart';
import '../../data/xtream/xtream_models.dart';
import '../../state/providers.dart';
import '../../ui/nav.dart';
import '../../ui/theme/raphlex_theme.dart';
import '../../ui/widgets/common.dart';
import '../../ui/widgets/detail_scaffold.dart';
import '../../ui/widgets/focusable.dart';
import '../../ui/widgets/net_image.dart';
import '../downloads/download_widgets.dart';
import '../player/play_item.dart';
import '../player/player_screen.dart';

final seriesInfoProvider =
    FutureProvider.autoDispose.family<XtreamSeriesInfo?, int>((ref, id) async {
  final client = ref.watch(activeClientProvider);
  if (client == null) return null;
  return client.getSeriesInfo(id);
});

final _seriesProgressProvider = StreamProvider.autoDispose
    .family<Map<String, WatchProgressRow>, int>((ref, seriesId) {
  final profileId = ref.watch(activeProfileIdProvider);
  if (profileId == null) return Stream.value(const {});
  return ref.watch(databaseProvider).watchProgressForSeries(profileId, seriesId);
});

/// Startet eine Episode mit allen folgenden Episoden als Auto-Next-Warteschlange.
/// Abspielbarer Eintrag für eine Episode.
PlayItem episodeItem(XtreamCredentials creds, SeriesRow series, XtreamEpisode e) => PlayItem(
      url: creds.episodeUrl(e.id, e.extension),
      title: series.name,
      subtitle: 'S${e.season.toString().padLeft(2, '0')}E${e.episodeNumber.toString().padLeft(2, '0')} · ${e.title}',
      kind: ContentKind.episode,
      itemId: e.id,
      seriesId: series.seriesId,
      poster: series.cover,
      thumb: e.image,
      extension: e.extension,
    );

Future<void> playEpisode(
  BuildContext context,
  WidgetRef ref,
  SeriesRow series,
  XtreamSeriesInfo info,
  XtreamEpisode episode, {
  Duration? start,
}) async {
  final creds = ref.read(activeCredentialsProvider);
  if (creds == null) return;
  final all = info.allEpisodes;
  final index = all.indexWhere((e) => e.id == episode.id);
  await pushPage(
    context,
    PlayerScreen(
      queue: PlayQueue(
        [
          for (final e in all) episodeItem(creds, series, e),
        ],
        index < 0 ? 0 : index,
        startPosition: start,
      ),
    ),
  );
}

class SeriesDetailScreen extends ConsumerStatefulWidget {
  const SeriesDetailScreen({super.key, required this.series});

  final SeriesRow series;

  @override
  ConsumerState<SeriesDetailScreen> createState() => _SeriesDetailScreenState();
}

class _SeriesDetailScreenState extends ConsumerState<SeriesDetailScreen> {
  int? _season;

  @override
  Widget build(BuildContext context) {
    final s = widget.series;
    final infoAsync = ref.watch(seriesInfoProvider(s.seriesId));
    final progress = ref.watch(_seriesProgressProvider(s.seriesId)).value ?? const {};
    final favs = ref.watch(favoriteIdsProvider(ContentKind.series)).value ?? const {};
    final isFav = favs.contains('${s.seriesId}');
    final info = infoAsync.value;
    final seasons = info == null ? <int>[] : (info.seasons.keys.toList()..sort());
    final season = _season ?? (seasons.isEmpty ? null : seasons.first);

    // "Weitersehen": zuletzt gesehene Episode, sonst erste.
    XtreamEpisode? resumeEpisode;
    WatchProgressRow? resumeProgress;
    if (info != null && progress.isNotEmpty) {
      final latest = progress.values.reduce((a, b) => a.updatedAt.isAfter(b.updatedAt) ? a : b);
      final eps = info.allEpisodes;
      final idx = eps.indexWhere((e) => e.id == latest.itemId);
      if (idx >= 0) {
        final finished = latest.durationMs > 0 && latest.positionMs / latest.durationMs >= 0.92;
        if (finished && idx + 1 < eps.length) {
          resumeEpisode = eps[idx + 1];
        } else {
          resumeEpisode = eps[idx];
          resumeProgress = finished ? null : latest;
        }
      }
    }
    final first = info?.allEpisodes.isNotEmpty == true ? info!.allEpisodes.first : null;

    return DetailScaffold(
      title: s.name,
      poster: s.cover,
      backdrop: info?.backdrop,
      meta: [
        if ((info?.releaseDate ?? s.releaseDate) != null) (info?.releaseDate ?? s.releaseDate)!,
        if ((info?.rating ?? s.rating) != null && (info?.rating ?? s.rating)! > 0)
          '★ ${(info?.rating ?? s.rating)!.toStringAsFixed(1)}',
        if ((info?.genre ?? s.genre) != null) (info?.genre ?? s.genre)!,
        if (seasons.isNotEmpty) '${seasons.length} Staffel(n)',
        if (infoAsync.isLoading) 'Lade Episoden …',
        if (infoAsync.hasError) 'Episoden konnten nicht geladen werden',
      ],
      plot: info?.plot ?? s.plot,
      extra: [if (info?.cast != null) ('Besetzung', info!.cast!)],
      actions: [
        if (info != null && (resumeEpisode ?? first) != null)
          ActionPill(
            autofocus: true,
            primary: true,
            icon: Icons.play_arrow_rounded,
            label: resumeEpisode != null
                ? 'S${resumeEpisode.season} E${resumeEpisode.episodeNumber} ${resumeProgress != null ? 'fortsetzen' : 'abspielen'}'
                : 'Abspielen',
            onPressed: () => playEpisode(context, ref, s, info, (resumeEpisode ?? first)!,
                start: resumeProgress == null ? Duration.zero : null),
          ),
        ActionPill(
          autofocus: info == null,
          icon: isFav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
          label: isFav ? 'Favorit' : 'Merken',
          onPressed: () {
            final profileId = ref.read(activeProfileIdProvider);
            if (profileId == null) return;
            ref
                .read(databaseProvider)
                .toggleFavorite(profileId, ContentKind.series, '${s.seriesId}');
          },
        ),
      ],
      below: info == null || season == null
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FocusTraversalGroup(
                  child: SizedBox(
                    height: 52,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        for (final n in seasons)
                          Padding(
                            padding: const EdgeInsets.only(right: 10),
                            child: Focusable(
                              borderRadius: BorderRadius.circular(24),
                              onPressed: () => setState(() => _season = n),
                              onFocusChange: (f) {
                                if (f) setState(() => _season = n);
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                                color: n == season
                                    ? RaphlexColors.accent
                                    : Colors.white.withValues(alpha: 0.1),
                                child: Text('Staffel $n',
                                    style: const TextStyle(fontWeight: FontWeight.w700)),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                if (ref.watch(activeCredentialsProvider) case final c?
                    when (info.seasons[season]?.isNotEmpty ?? false)) ...[
                  const SizedBox(height: 12),
                  SeasonDownloadPill(
                    season: season,
                    items: [for (final e in info.seasons[season]!) episodeItem(c, s, e)],
                    durations: [for (final e in info.seasons[season]!) e.duration],
                  ),
                ],
                const SizedBox(height: 16),
                FocusTraversalGroup(
                  child: Column(
                    children: [
                      for (final e in info.seasons[season] ?? const <XtreamEpisode>[])
                        _EpisodeTile(
                          episode: e,
                          fallbackImage: s.cover,
                          progress: progress[e.id],
                          download: switch (ref.watch(activeCredentialsProvider)) {
                            final c? => DownloadIconButton(item: episodeItem(c, s, e)),
                            null => null,
                          },
                          onPressed: () => playEpisode(context, ref, s, info, e),
                        ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

class _EpisodeTile extends StatelessWidget {
  const _EpisodeTile(
      {required this.episode,
      required this.progress,
      required this.onPressed,
      this.download,
      this.fallbackImage});

  final XtreamEpisode episode;
  final WatchProgressRow? progress;
  final VoidCallback onPressed;
  final Widget? download;

  /// Bild der Serie, wenn der Anbieter kein Folgenbild liefert.
  final String? fallbackImage;

  @override
  Widget build(BuildContext context) {
    final p = progress;
    final ratio = p == null || p.durationMs <= 0 ? null : (p.positionMs / p.durationMs).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Focusable(
        focusScale: 1.02,
        borderRadius: BorderRadius.circular(12),
        onPressed: onPressed,
        child: Container(
          color: RaphlexColors.surface,
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(
                  width: 160,
                  height: 90,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      NetImage(episode.image ?? fallbackImage,
                          // Lädt das Folgenbild nicht, erscheint das Serienbild statt des Platzhalters.
                          fallbackUrl: fallbackImage,
                          cacheWidth: 200, placeholderIcon: Icons.play_circle_outline),
                      if (ratio != null)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: LinearProgressIndicator(
                            value: ratio,
                            minHeight: 4,
                            color: RaphlexColors.accent,
                            backgroundColor: Colors.black54,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${episode.episodeNumber}. ${episode.title}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    if (episode.duration != null)
                      Text('${episode.duration!.inMinutes} Min.',
                          style: const TextStyle(color: RaphlexColors.textSecondary)),
                    if (episode.plot != null)
                      Text(episode.plot!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: RaphlexColors.textSecondary)),
                  ],
                ),
              ),
              if (ratio != null && ratio >= 0.92)
                const Icon(Icons.check_circle_rounded, color: RaphlexColors.success)
              else if (p != null)
                Text(formatDuration(Duration(milliseconds: p.positionMs)),
                    style: const TextStyle(color: RaphlexColors.textSecondary)),
              if (download != null) ...[const SizedBox(width: 8), download!],
            ],
          ),
        ),
      ),
    );
  }
}
