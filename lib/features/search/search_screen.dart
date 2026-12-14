import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/db/database.dart';
import '../../state/providers.dart';
import '../../state/settings.dart';
import '../../ui/nav.dart';
import '../../ui/theme/raphlex_theme.dart';
import '../../ui/widgets/common.dart';
import '../../ui/widgets/focusable.dart';
import '../../ui/widgets/poster_grid.dart';
import '../live/channel_logos.dart';
import '../live/live_items.dart';
import '../player/play_item.dart';
import '../player/player_screen.dart';
import '../series/series_detail_screen.dart';
import '../vod/movie_detail_screen.dart';
import '../../ui/widgets/tv_text_gate.dart';

/// Globale Echtzeit-Suche über Live-TV, Filme und Serien.
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _controller = TextEditingController();
  Timer? _debounce;
  String _query = '';
  List<LiveChannelRow> _live = const [];
  List<MovieRow> _movies = const [];
  List<SeriesRow> _series = const [];
  bool _searching = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () => _search(value.trim()));
  }

  Future<void> _search(String q) async {
    final profileId = ref.read(activeProfileIdProvider);
    if (profileId == null) return;
    setState(() {
      _query = q;
      _searching = q.length >= 2;
    });
    if (q.length < 2) {
      setState(() {
        _live = const [];
        _movies = const [];
        _series = const [];
      });
      return;
    }
    final db = ref.read(databaseProvider);
    final results = await Future.wait([
      db.searchLive(profileId, q),
      db.searchMovies(profileId, q),
      db.searchSeries(profileId, q),
    ]);
    if (!mounted || q != _query) return;
    setState(() {
      _live = results[0] as List<LiveChannelRow>;
      _movies = results[1] as List<MovieRow>;
      _series = results[2] as List<SeriesRow>;
      _searching = false;
    });
  }

  void _playLive(int index) {
    final creds = ref.read(activeCredentialsProvider);
    if (creds == null) return;
    final format = ref.read(settingsProvider).liveFormat;
    pushPage(
      context,
      PlayerScreen(
        queue: PlayQueue([for (final c in _live) liveItem(c, creds, format)], index),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasResults = _live.isNotEmpty || _movies.isNotEmpty || _series.isNotEmpty;
    return Scaffold(
      body: BackKeyScope(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PageHeader(title: 'Suche'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: TvTextGate(autofocus: true, child: TextField(
                  controller: _controller,
                  autofocus: true,
                  onChanged: _onChanged,
                  onSubmitted: (v) => _search(v.trim()),
                  textInputAction: TextInputAction.search,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search_rounded),
                    hintText: 'Sender, Filme oder Serien suchen …',
                  ),
                )),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: _searching
                    ? const LoadingView()
                    : !hasResults
                        ? MessageView(
                            icon: Icons.search_rounded,
                            message: _query.length < 2
                                ? 'Mindestens 2 Zeichen eingeben'
                                : 'Keine Treffer für „$_query“')
                        : ListView(
                            padding: const EdgeInsets.only(bottom: 32),
                            children: [
                              if (_live.isNotEmpty)
                                _Section(
                                  title: 'Live-TV (${_live.length})',
                                  height: 110,
                                  itemCount: _live.length,
                                  itemBuilder: (i) => SizedBox(
                                    width: 150,
                                    child: Focusable(
                                      onPressed: () => _playLive(i),
                                      child: Container(
                                        color: RaphlexColors.surface,
                                        padding: const EdgeInsets.all(8),
                                        child: Column(
                                          children: [
                                            Expanded(
                                              child: ChannelLogo(
                                                  name: _live[i].name,
                                                  icon: _live[i].icon,
                                                  cacheWidth: 120),
                                            ),
                                            const SizedBox(height: 4),
                                            Text(_live[i].name,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(fontSize: 12)),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              if (_movies.isNotEmpty)
                                _Section(
                                  title: 'Filme (${_movies.length})',
                                  height: 260,
                                  itemCount: _movies.length,
                                  itemBuilder: (i) => SizedBox(
                                    width: 140,
                                    child: PosterTile(
                                      data: PosterData(
                                          title: _movies[i].name,
                                          image: _movies[i].icon,
                                          rating: _movies[i].rating),
                                      onPressed: () => pushPage(
                                          context, MovieDetailScreen(movie: _movies[i])),
                                    ),
                                  ),
                                ),
                              if (_series.isNotEmpty)
                                _Section(
                                  title: 'Serien (${_series.length})',
                                  height: 260,
                                  itemCount: _series.length,
                                  itemBuilder: (i) => SizedBox(
                                    width: 140,
                                    child: PosterTile(
                                      data: PosterData(
                                          title: _series[i].name,
                                          image: _series[i].cover,
                                          rating: _series[i].rating),
                                      onPressed: () => pushPage(
                                          context, SeriesDetailScreen(series: _series[i])),
                                    ),
                                  ),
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

class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.height,
    required this.itemCount,
    required this.itemBuilder,
  });

  final String title;
  final double height;
  final int itemCount;
  final Widget Function(int) itemBuilder;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 10),
          child: Text(title,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        ),
        SizedBox(
          height: height,
          child: FocusTraversalGroup(
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
              scrollDirection: Axis.horizontal,
              itemCount: itemCount,
              separatorBuilder: (_, _) => const SizedBox(width: 14),
              itemBuilder: (_, i) => itemBuilder(i),
            ),
          ),
        ),
      ],
    );
  }
}
