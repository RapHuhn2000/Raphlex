import 'package:material_ui/material_ui.dart';

import '../../data/db/database.dart';
import 'category_panel.dart';
import 'common.dart';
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
  });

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

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final narrow = width < 700;
    final grid = loading
        ? const LoadingView()
        : items.isEmpty
            ? MessageView(icon: Icons.movie_filter_outlined, message: emptyText)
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
                title: narrow && !showCategoriesNarrow ? selectedCategoryName : title,
                actions: [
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
              Expanded(
                child: narrow
                    ? (showCategoriesNarrow
                        ? CategoryPanel(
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
