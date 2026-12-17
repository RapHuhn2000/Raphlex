import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/db/tables.dart';
import '../../ui/nav.dart';
import '../../ui/theme/raphlex_theme.dart';
import '../../ui/widgets/common.dart';
import '../../ui/widgets/detail_scaffold.dart';
import '../../ui/widgets/filter_field.dart';
import '../../ui/widgets/focusable.dart';
import '../../ui/widgets/net_image.dart';
import '../../ui/widgets/poster_grid.dart';
import '../player/play_item.dart';
import '../player/player_screen.dart';
import 'nas_library.dart';
import 'nas_library_store.dart';
import 'nas_screen.dart';
import 'nas_server.dart';

typedef _UrlFor = String Function(String serverId, String path);

PlayItem _item(
  _UrlFor url,
  NasServer s,
  String path,
  String title, {
  String? subtitle,
  String? poster,
}) {
  final dot = path.lastIndexOf('.');
  return PlayItem(
    url: url(s.id, path),
    title: title,
    subtitle: subtitle,
    poster: poster,
    kind: ContentKind.nas,
    itemId: 'nas:${s.id}/$path',
    extension: dot > 0 ? path.substring(dot + 1) : 'mkv',
  );
}

/// Mediathek einer Freigabe: Filme und Serien als Cover-Gitter.
class NasLibraryScreen extends ConsumerStatefulWidget {
  const NasLibraryScreen({super.key, required this.server, this.initialShows = false});

  final NasServer server;

  /// Startet im Reiter „Serien“.
  final bool initialShows;

  @override
  ConsumerState<NasLibraryScreen> createState() => _NasLibraryScreenState();
}

class _NasLibraryScreenState extends ConsumerState<NasLibraryScreen> {
  late bool _shows = widget.initialShows;
  String _query = '';

  Future<void> _scan() async {
    final lib = await ref.read(nasScanProvider.notifier).scan(widget.server);
    if (!mounted || lib == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Eingelesen: ${lib.movies.length} Filme, ${lib.shows.length} Serien')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.server;
    final libAsync = ref.watch(nasLibraryProvider(s.id));
    final progress = ref.watch(nasScanProvider)[s.id];
    final scanning = progress != null && progress.error == null;
    final url = ref.watch(nasUrlProvider).value;
    final lib = libAsync.value;

    Widget body;
    if (libAsync.isLoading || url == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (lib == null) {
      body = scanning
          ? _ScanProgress(progress: progress)
          : MessageView(
              icon: Icons.video_library_outlined,
              message:
                  progress?.error ??
                  'Die Mediathek wurde noch nicht eingelesen.\n'
                      'Raphlex durchsucht dabei alle Ordner der Freigabe nach Filmen und Serien '
                      'und nutzt vorhandene Cover und .nfo-Dateien.',
              action: FilledButton.icon(
                autofocus: true,
                onPressed: _scan,
                icon: const Icon(Icons.travel_explore_rounded),
                label: const Text('Jetzt einlesen'),
              ),
            );
    } else {
      bool hit(String title, int? year, String? genre) =>
          matchesFilter('$title ${year ?? ''} ${genre ?? ''}', _query);
      final shows = lib.shows.where((x) => hit(x.title, x.year, x.genre)).toList();
      final movies = lib.movies.where((x) => hit(x.title, x.year, x.genre)).toList();
      final wideHeader = MediaQuery.sizeOf(context).width >= 700;
      final filter = FilterField(
        hint: _shows ? 'Serien durchsuchen …' : 'Filme durchsuchen …',
        width: wideHeader ? 280 : double.infinity,
        onChanged: (v) => setState(() => _query = v),
      );
      final items = _shows
          ? [
              for (final show in shows)
                PosterData(
                  title: show.title,
                  image: show.poster == null ? null : url(s.id, show.poster!),
                  rating: show.rating,
                ),
            ]
          : [
              for (final m in movies)
                PosterData(
                  title: m.title,
                  image: m.poster == null ? null : url(s.id, m.poster!),
                  rating: m.rating,
                ),
            ];
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: FocusTraversalGroup(
              child: Row(
                children: [
                  _Chip(
                    label: 'Filme (${lib.movies.length})',
                    selected: !_shows,
                    onPressed: () => setState(() => _shows = false),
                  ),
                  const SizedBox(width: 10),
                  _Chip(
                    label: 'Serien (${lib.shows.length})',
                    selected: _shows,
                    onPressed: () => setState(() => _shows = true),
                  ),
                  const Spacer(),
                  if (wideHeader) ...[filter, const SizedBox(width: 12)],
                  if (scanning)
                    Flexible(
                      child: Text(
                        'Lese ein … ${progress.found} Videos',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: RaphlexColors.textSecondary),
                      ),
                    )
                  else if (progress?.error != null)
                    Flexible(
                      child: Text(
                        progress!.error!,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: RaphlexColors.accentSoft),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (!wideHeader) Padding(padding: const EdgeInsets.fromLTRB(24, 0, 24, 8), child: filter),
          Expanded(
            child: items.isEmpty && _query.trim().isNotEmpty
                ? const MessageView(icon: Icons.search_off_rounded, message: 'Keine Treffer.')
                : items.isEmpty
                ? MessageView(
                    icon: _shows ? Icons.tv_off_rounded : Icons.movie_filter_outlined,
                    message: _shows
                        ? 'Keine Serien gefunden.\nFolgen werden an Namen wie „S01E02“ erkannt.'
                        : 'Keine Filme gefunden.',
                  )
                : PosterGrid(
                    items: items,
                    autofocusFirst: false,
                    onPressed: (i) => pushPage(
                      context,
                      _shows
                          ? NasShowScreen(server: s, show: shows[i])
                          : NasMovieScreen(server: s, movie: movies[i]),
                    ),
                  ),
          ),
        ],
      );
    }

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PageHeader(
              title: s.label,
              actions: [
                IconButton(
                  tooltip: 'Ordner durchsuchen',
                  icon: const Icon(Icons.folder_open_rounded),
                  onPressed: () => pushPage(context, NasFolderScreen(server: s, path: '')),
                ),
                if (lib != null)
                  IconButton(
                    tooltip: 'Neu einlesen',
                    icon: scanning
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.sync_rounded),
                    onPressed: scanning ? null : _scan,
                  ),
              ],
            ),
            Expanded(child: body),
          ],
        ),
      ),
    );
  }
}

class _ScanProgress extends StatelessWidget {
  const _ScanProgress({required this.progress});

  final NasScanProgress progress;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 20),
          Text(
            '${progress.found} Videos gefunden',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            progress.folder.isEmpty ? 'Hauptordner' : progress.folder,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: RaphlexColors.textSecondary),
          ),
        ],
      ),
    ),
  );
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.selected, required this.onPressed});

  final String label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Focusable(
    autofocus: selected,
    borderRadius: BorderRadius.circular(24),
    onPressed: onPressed,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
      color: selected ? RaphlexColors.accent : Colors.white.withValues(alpha: 0.1),
      child: Text(
        label,
        style: TextStyle(
          fontWeight: FontWeight.w700,
          color: selected ? Colors.black : Colors.white,
        ),
      ),
    ),
  );
}

/// Film-Details mit Abspielen.
class NasMovieScreen extends ConsumerWidget {
  const NasMovieScreen({super.key, required this.server, required this.movie});

  final NasServer server;
  final NasMovie movie;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = ref.watch(nasUrlProvider).value;
    final m = movie;
    String? img(String? path) => path == null || url == null ? null : url(server.id, path);
    return DetailScaffold(
      title: m.title,
      poster: img(m.poster),
      backdrop: img(m.fanart ?? m.poster),
      meta: [
        if (m.year != null) '${m.year}',
        if (m.runtime != null && m.runtime! > 0) '${m.runtime} Min.',
        if (m.rating != null && m.rating! > 0) '★ ${m.rating!.toStringAsFixed(1)}',
        if (m.genre != null) m.genre!,
        'NAS · ${server.label}',
      ],
      plot: m.plot,
      extra: [if (m.director != null) ('Regie', m.director!), ('Datei', m.path)],
      actions: [
        ActionPill(
          autofocus: true,
          primary: true,
          icon: Icons.play_arrow_rounded,
          label: 'Abspielen',
          onPressed: url == null
              ? null
              : () => pushPage(
                  context,
                  PlayerScreen(
                    queue: PlayQueue([
                      _item(url, server, m.path, m.title, poster: img(m.poster)),
                    ], 0),
                  ),
                ),
        ),
      ],
    );
  }
}

/// Macht aus einem Dateinamen wie „Serie - S01E02 - Titel [123]“ nur „Titel“.
String _cleanTitle(String title, String show) {
  var t = title.replaceAll(RegExp(r'\s*\[\d+\]\s*$'), '').trim();
  if (show.isNotEmpty && t.toLowerCase().startsWith(show.toLowerCase())) {
    t = t.substring(show.length).replaceFirst(RegExp(r'^[\s\-–·:]+'), '');
  }
  t = t.replaceFirst(RegExp(r'^S\d+\s*E\d+\s*[\-–·:]?\s*', caseSensitive: false), '').trim();
  return t.isEmpty ? title : t;
}

/// Serien-Details mit Staffeln und Folgen.
class NasShowScreen extends ConsumerStatefulWidget {
  const NasShowScreen({super.key, required this.server, required this.show});

  final NasServer server;
  final NasShow show;

  @override
  ConsumerState<NasShowScreen> createState() => _NasShowScreenState();
}

class _NasShowScreenState extends ConsumerState<NasShowScreen> {
  int? _season;

  void _play(_UrlFor url, List<NasEpisode> eps, int index) {
    final s = widget.server;
    final show = widget.show;
    pushPage(
      context,
      PlayerScreen(
        queue: PlayQueue([
          for (final e in eps)
            _item(
              url,
              s,
              e.path,
              e.title,
              subtitle: '${show.title} · S${e.season} E${e.episode}',
              poster: show.poster == null ? null : url(s.id, show.poster!),
            ),
        ], index),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final url = ref.watch(nasUrlProvider).value;
    final show = widget.show;
    final seasons = show.seasons;
    final season = _season ?? (seasons.isEmpty ? null : seasons.first);
    final eps = show.episodes.where((e) => e.season == season).toList();
    String? img(String? path) => path == null || url == null ? null : url(widget.server.id, path);

    return DetailScaffold(
      title: show.title,
      poster: img(show.seasonPosters[season] ?? show.poster),
      backdrop: img(show.fanart ?? show.poster),
      meta: [
        if (show.year != null) '${show.year}',
        if (show.rating != null && show.rating! > 0) '★ ${show.rating!.toStringAsFixed(1)}',
        if (show.genre != null) show.genre!,
        '${seasons.length} Staffel(n) · ${show.episodes.length} Folgen',
      ],
      plot: show.plot,
      actions: [
        ActionPill(
          autofocus: true,
          primary: true,
          icon: Icons.play_arrow_rounded,
          label: eps.isEmpty ? 'Abspielen' : 'S${eps.first.season} E${eps.first.episode} abspielen',
          onPressed: url == null || eps.isEmpty ? null : () => _play(url, eps, 0),
        ),
      ],
      below: season == null
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (seasons.length > 1)
                  FocusTraversalGroup(
                    child: SizedBox(
                      height: 52,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          for (final n in seasons)
                            Padding(
                              padding: const EdgeInsets.only(right: 10),
                              child: _Chip(
                                label: n == 0 ? 'Specials' : 'Staffel $n',
                                selected: n == season,
                                onPressed: () => setState(() => _season = n),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
                FocusTraversalGroup(
                  child: Column(
                    children: [
                      for (var i = 0; i < eps.length; i++)
                        _EpisodeRow(
                          episode: eps[i],
                          thumb: img(eps[i].thumb ?? show.seasonPosters[season] ?? show.poster),
                          showTitle: show.title,
                          onPressed: url == null ? null : () => _play(url, eps, i),
                        ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

class _EpisodeRow extends StatelessWidget {
  const _EpisodeRow(
      {required this.episode,
      required this.thumb,
      required this.onPressed,
      this.showTitle = ''});

  final String showTitle;
  final NasEpisode episode;
  final String? thumb;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final e = episode;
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
                  child: NetImage(
                    thumb,
                    cacheWidth: 200,
                    placeholderIcon: Icons.play_circle_outline,
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${e.episode}. ${_cleanTitle(e.title, showTitle)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                    if (e.runtime != null && e.runtime! > 0)
                      Text(
                        '${e.runtime} Min.',
                        style: const TextStyle(color: RaphlexColors.textSecondary),
                      ),
                    if (e.plot != null)
                      Text(
                        e.plot!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: RaphlexColors.textSecondary),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
