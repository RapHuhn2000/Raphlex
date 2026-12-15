import 'package:material_ui/material_ui.dart';

import '../../data/db/database.dart';
import 'category_panel.dart';
import 'common.dart';
import 'filter_field.dart';
import 'poster_grid.dart';

/// Gemeinsames Layout für Filme & Serien: Kategorien links, Cover-Gitter rechts.
/// Auf schmalen Bildschirmen zweistufig (erst Kategorie, dann Gitter).
class CatalogLayout extends StatelessWidget {
  const CatalogLayout({
    super.key,
    required this.title,
    required this.categories,
    required this.selectedCategory,
    required this.selectedCategoryName,
    required this.onCategory,
    required this.sort,
    required this.onSort,
    required this.loading,
    required this.items,
    required this.onItem,
    required this.onItemLongPress,
    required this.showCategoriesNarrow,
    required this.onNarrowBack,
    required this.emptyText,
    this.onSearch,
    this.searchHint = 'Suchen …',
    this.searching = false,
    this.home,
  });

  /// Startansicht (Reihen); wird statt des Gitters gezeigt, solange „Start“ gewählt ist.
  final Widget? home;

  final String title;
  final List<CategoryRow> categories;
  final String selectedCategory;
  final String selectedCategoryName;
  final ValueChanged<CategoryRow?> onCategory;
  final CatalogSort sort;
  final ValueChanged<CatalogSort> onSort;
  final bool loading;
  final List<PosterData> items;
  final ValueChanged<int> onItem;
  final ValueChanged<int> onItemLongPress;
  final bool showCategoriesNarrow;
  final VoidCallback onNarrowBack;
  final String emptyText;

  /// Suche über alle Kategorien (null = kein Suchfeld).
  final ValueChanged<String>? onSearch;
  final String searchHint;

  /// Es wird gerade ein Suchergebnis angezeigt.
  final bool searching;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final narrow = width < 700;
    final showHome = home != null && selectedCategory == VirtualCategory.home && !searching;
    final grid = showHome
        ? home!
        : loading
        ? const LoadingView()
        : items.isEmpty
            ? MessageView(
                icon: searching ? Icons.search_off_rounded : Icons.movie_filter_outlined,
                message: searching ? 'Nichts gefunden.' : emptyText)
            : PosterGrid(
                items: items,
                onPressed: onItem,
                onLongPress: onItemLongPress,
                autofocusFirst: !narrow || !showCategoriesNarrow,
                maxExtent: width > 1600 ? 200 : (narrow ? 140 : 170),
              );

    return PopScope(
      canPop: !(narrow && !showCategoriesNarrow),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) onNarrowBack();
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: searching
                    ? '$title · Suche'
                    : (narrow && !showCategoriesNarrow ? selectedCategoryName : title),
                actions: [
                  if (onSearch != null && !narrow)
                    Padding(
                      padding: const EdgeInsets.only(right: 12),
                      child: FilterField(hint: searchHint, width: 280, onChanged: onSearch!),
                    ),
                  PopupMenuButton<CatalogSort>(
                    tooltip: 'Sortierung',
                    initialValue: sort,
                    onSelected: onSort,
                    itemBuilder: (_) => [
                      for (final s in CatalogSort.values)
                        PopupMenuItem(value: s, child: Text(s.label)),
                    ],
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.sort_rounded),
                          const SizedBox(width: 6),
                          Text(sort.label),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              if (onSearch != null && narrow)
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                  child: FilterField(hint: searchHint, width: double.infinity, onChanged: onSearch!),
                ),
              Expanded(
                child: narrow
                    ? (showCategoriesNarrow && !searching
                        ? CategoryPanel(
                            showHome: home != null,
                            width: width,
                            categories: categories,
                            selected: selectedCategory,
                            onSelected: onCategory,
                          )
                        : grid)
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          CategoryPanel(
                            showHome: home != null,
                            categories: categories,
                            selected: selectedCategory,
                            onSelected: onCategory,
                            autofocusSelected: false,
                          ),
                          Expanded(child: grid),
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
