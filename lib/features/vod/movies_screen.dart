import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/db/database.dart';
import '../../state/providers.dart';
import '../../ui/nav.dart';
import '../../ui/widgets/catalog_layout.dart';
import '../../ui/widgets/category_panel.dart';
import '../../ui/widgets/pin_dialog.dart';
import '../../ui/widgets/poster_grid.dart';
import '../../ui/widgets/browse_home.dart';
import '../browse/resume.dart';
import 'movie_detail_screen.dart';

class MoviesCatalogScreen extends ConsumerStatefulWidget {
  const MoviesCatalogScreen({super.key, this.initialCategoryId, this.initialCategoryName});

  /// Vorgewählte Kategorie (aus der Startansicht), sonst „Alle“.
  final String? initialCategoryId;
  final String? initialCategoryName;

  @override
  ConsumerState<MoviesCatalogScreen> createState() => _MoviesScreenState();
}

class _MoviesScreenState extends ConsumerState<MoviesCatalogScreen> {
  String _categoryId = VirtualCategory.all;
  String _categoryName = 'Alle';
  CatalogSort _sort = CatalogSort.newest;
  List<MovieRow> _movies = const [];
  bool _loading = true;
  bool _narrowCats = true;
  String _query = '';
  Timer? _searchDebounce;

  @override
  void dispose() {
    _searchDebounce?.cancel();
    super.dispose();
  }

  void _onSearch(String q) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      setState(() => _query = q.trim());
      _load();
    });
  }

  @override
  void initState() {
    super.initState();
    if (widget.initialCategoryId != null) {
      _categoryId = widget.initialCategoryId!;
      _categoryName = widget.initialCategoryName ?? _categoryName;
      _narrowCats = false;
    }
    _load();
  }

  Future<void> _load() async {
    final profileId = ref.read(activeProfileIdProvider);
    if (profileId == null) return;
    setState(() => _loading = true);
    final db = ref.read(databaseProvider);
    final query = _query;
    final rows = query.isNotEmpty
        ? await db.searchMovies(profileId, query, limit: 300)
        : switch (_categoryId) {
            VirtualCategory.favorites => await db.favoriteMovies(profileId),
            VirtualCategory.all => await db.moviesIn(profileId, null, _sort, limit: 3000),
            _ => await db.moviesIn(profileId, _categoryId, _sort),
          };
    if (mounted && query == _query) {
      setState(() {
        _movies = rows;
        _loading = false;
      });
    }
  }

  Future<void> _toggleFavorite(MovieRow m) async {
    final profileId = ref.read(activeProfileIdProvider);
    if (profileId == null) return;
    await ref.read(databaseProvider).toggleFavorite(profileId, ContentKind.movie, '${m.streamId}');
    if (_categoryId == VirtualCategory.favorites) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final categories = ref.watch(categoriesProvider(ContentKind.movie)).value ?? const [];
    final favs = ref.watch(favoriteIdsProvider(ContentKind.movie)).value ?? const {};
    final progress = ref.watch(posterProgressProvider).value?.movies ?? const <String, double>{};
    return CatalogLayout(
      title: 'Filme',
      categories: categories,
      selectedCategory: _categoryId,
      selectedCategoryName: _categoryName,
      onCategory: (row) async {
        if (row == null) return;
        if (row.locked && !await verifyPin(context, ref)) return;
        setState(() {
          _categoryId = row.categoryId;
          _categoryName = row.name;
          _narrowCats = false;
        });
        await _load();
      },
      sort: _sort,
      onSort: (s) {
        setState(() => _sort = s);
        _load();
      },
      loading: _loading,
      items: [
        for (final m in _movies)
          PosterData(
            title: m.name,
            image: m.icon,
            rating: m.rating,
            favorite: favs.contains('${m.streamId}'),
            progress: progress['${m.streamId}'],
          ),
      ],
      onItem: (i) => pushPage(context, MovieDetailScreen(movie: _movies[i])),
      onItemLongPress: (i) => _toggleFavorite(_movies[i]),
      showCategoriesNarrow: _narrowCats,
      onNarrowBack: () => setState(() => _narrowCats = true),
      onSearch: _onSearch,
      searchHint: 'Filme suchen …',
      searching: _query.isNotEmpty,
      emptyText: _categoryId == VirtualCategory.favorites
          ? 'Noch keine Lieblingsfilme.\nMenü-Taste / langes Drücken auf einem Cover.'
          : 'Keine Filme in dieser Kategorie.',
    );
  }
}

/// Startansicht von „Filme“: Weitersehen, Neu hinzugefügt und Kategorien als Reihen.
class MoviesScreen extends ConsumerWidget {
  const MoviesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileId = ref.watch(activeProfileIdProvider);
    final cont = (ref.watch(continueWatchingProvider).value ?? const <WatchProgressRow>[])
        .where((r) => r.kind == ContentKind.movie)
        .toList();
    final newest = ref.watch(newestMoviesProvider).value ?? const <MovieRow>[];
    final categories = ref.watch(categoriesProvider(ContentKind.movie)).value ?? const <CategoryRow>[];
    return BrowseHome(
      title: 'Filme',
      colors: const [Color(0xFFF472B6), Color(0xFFA855F7)],
      continueItems: cont,
      onContinue: (p) {
        if (profileId != null) resumeWatching(context, ref, p, profileId);
      },
      onRemoveContinue: (p) => ref.read(databaseProvider).deleteProgress(p.profileId, p.kind, p.itemId),
      newest: [
        for (final m in newest) PosterData(title: m.name, image: m.icon, rating: m.rating),
      ],
      onNewest: (i) => pushPage(context, MovieDetailScreen(movie: newest[i])),
      categories: categories,
      onCategory: (row) async {
        if (row.locked && !await verifyPin(context, ref)) return;
        if (!context.mounted) return;
        pushPage(context, MoviesCatalogScreen(initialCategoryId: row.categoryId, initialCategoryName: row.name));
      },
      onAll: () => pushPage(context, const MoviesCatalogScreen()),
      onFavorites: () => pushPage(
          context, const MoviesCatalogScreen(initialCategoryId: VirtualCategory.favorites, initialCategoryName: 'Favoriten')),
    );
  }
}
