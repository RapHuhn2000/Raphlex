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
import 'series_detail_screen.dart';

/// Serien: Startansicht mit Reihen, links die Kategorien.
class SeriesScreen extends StatelessWidget {
  const SeriesScreen({super.key});

  @override
  Widget build(BuildContext context) => const SeriesCatalogScreen();
}

class SeriesCatalogScreen extends ConsumerStatefulWidget {
  const SeriesCatalogScreen({super.key, this.initialCategoryId, this.initialCategoryName});

  /// Vorgewählte Kategorie (aus der Startansicht), sonst „Alle“.
  final String? initialCategoryId;
  final String? initialCategoryName;

  @override
  ConsumerState<SeriesCatalogScreen> createState() => _SeriesScreenState();
}

class _SeriesScreenState extends ConsumerState<SeriesCatalogScreen> {
  String _categoryId = VirtualCategory.home;
  String _categoryName = 'Start';
  CatalogSort _sort = CatalogSort.newest;
  List<SeriesRow> _series = const [];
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
    final query = _query;
    if (_categoryId == VirtualCategory.home && query.isEmpty) {
      // Startansicht: Reihen statt Gitter, nichts zu laden.
      setState(() => _loading = false);
      return;
    }
    setState(() => _loading = true);
    final db = ref.read(databaseProvider);
    final rows = query.isNotEmpty
        ? await db.searchSeries(profileId, query, limit: 300)
        : switch (_categoryId) {
            VirtualCategory.favorites => await db.favoriteSeries(profileId),
            VirtualCategory.all => await db.seriesIn(profileId, null, _sort, limit: 3000),
            _ => await db.seriesIn(profileId, _categoryId, _sort),
          };
    if (mounted && query == _query) {
      setState(() {
        _series = rows;
        _loading = false;
      });
    }
  }

  Future<void> _toggleFavorite(SeriesRow s) async {
    final profileId = ref.read(activeProfileIdProvider);
    if (profileId == null) return;
    await ref.read(databaseProvider).toggleFavorite(profileId, ContentKind.series, '${s.seriesId}');
    if (_categoryId == VirtualCategory.favorites) await _load();
  }

  static String? _year(String? date) {
    if (date == null || date.length < 4) return null;
    final y = date.substring(0, 4);
    return int.tryParse(y) == null ? null : y;
  }

  /// Reihen der Startansicht: Weitersehen, Neu hinzugefügt, Kategorien.
  Widget _home(BuildContext context) {
    final profileId = ref.watch(activeProfileIdProvider);
    final cont = (ref.watch(continueWatchingProvider).value ?? const <WatchProgressRow>[])
        .where((r) => r.kind != ContentKind.movie)
        .toList();
    final newest = ref.watch(newestSeriesProvider).value ?? const <SeriesRow>[];
    final categories = ref.watch(categoriesProvider(ContentKind.series)).value ?? const <CategoryRow>[];
    return BrowseRows(
      colors: const [Color(0xFF2DD4BF), Color(0xFF22C55E)],
      continueItems: cont,
      onContinue: (p) {
        if (profileId != null) resumeWatching(context, ref, p, profileId);
      },
      onRemoveContinue: (p) =>
          ref.read(databaseProvider).deleteProgress(p.profileId, p.kind, p.itemId),
      newest: [
        for (final s in newest)
          PosterData(title: s.name, image: s.cover, rating: s.rating, subtitle: _year(s.releaseDate)),
      ],
      onNewest: (i) => pushPage(context, SeriesDetailScreen(series: newest[i])),
      categories: categories,
      onCategory: (row) async {
        if (row.locked && !await verifyPin(context, ref)) return;
        if (!mounted) return;
        setState(() {
          _categoryId = row.categoryId;
          _categoryName = row.name;
          _narrowCats = false;
        });
        await _load();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final categories = ref.watch(categoriesProvider(ContentKind.series)).value ?? const [];
    final favs = ref.watch(favoriteIdsProvider(ContentKind.series)).value ?? const {};
    final progress = ref.watch(posterProgressProvider).value?.series ?? const <String, double>{};
    return CatalogLayout(
      title: 'Serien',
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
        for (final s in _series)
          PosterData(
            title: s.name,
            image: s.cover,
            rating: s.rating,
            favorite: favs.contains('${s.seriesId}'),
            progress: progress['${s.seriesId}'],
            subtitle: _year(s.releaseDate),
          ),
      ],
      onItem: (i) => pushPage(context, SeriesDetailScreen(series: _series[i])),
      onItemLongPress: (i) => _toggleFavorite(_series[i]),
      showCategoriesNarrow: _narrowCats,
      onNarrowBack: () => setState(() => _narrowCats = true),
      onSearch: _onSearch,
      searchHint: 'Serien suchen …',
      searching: _query.isNotEmpty,
      home: _home(context),
      emptyText: _categoryId == VirtualCategory.favorites
          ? 'Noch keine Lieblingsserien.\nMenü-Taste / langes Drücken auf einem Cover.'
          : 'Keine Serien in dieser Kategorie.',
    );
  }
}
