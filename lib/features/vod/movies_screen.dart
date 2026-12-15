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
import 'movie_detail_screen.dart';

class MoviesScreen extends ConsumerStatefulWidget {
  const MoviesScreen({super.key});

  @override
  ConsumerState<MoviesScreen> createState() => _MoviesScreenState();
}

class _MoviesScreenState extends ConsumerState<MoviesScreen> {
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
