import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/db/database.dart';
import '../../state/providers.dart';
import '../device.dart';
import '../theme/raphlex_theme.dart';
import 'category_panel.dart';
import 'common.dart';
import 'focusable.dart';
import 'net_image.dart';
import 'poster_grid.dart';

/// Neueste Filme (für die Reihe „Neu hinzugefügt“).
final newestMoviesProvider = FutureProvider.autoDispose<List<MovieRow>>((ref) async {
  final id = ref.watch(activeProfileIdProvider);
  if (id == null) return const [];
  return ref.watch(databaseProvider).moviesIn(id, null, CatalogSort.newest, limit: 24);
});

/// Neueste Serien (für die Reihe „Neu hinzugefügt“).
final newestSeriesProvider = FutureProvider.autoDispose<List<SeriesRow>>((ref) async {
  final id = ref.watch(activeProfileIdProvider);
  if (id == null) return const [];
  return ref.watch(databaseProvider).seriesIn(id, null, CatalogSort.newest, limit: 24);
});

/// Startansicht eines Bereichs (Filme, Serien) im Streaming-Stil: Weitersehen als breite
/// Karten, neue Titel als Cover-Reihe, darunter farbige Kategorie-Kacheln.
class BrowseHome extends ConsumerWidget {
  const BrowseHome({
    super.key,
    required this.title,
    required this.colors,
    required this.continueItems,
    required this.onContinue,
    required this.onRemoveContinue,
    required this.newest,
    required this.onNewest,
    required this.categories,
    required this.onCategory,
    required this.onAll,
    required this.onFavorites,
  });

  final String title;
  final List<Color> colors;
  final List<WatchProgressRow> continueItems;
  final ValueChanged<WatchProgressRow> onContinue;
  final ValueChanged<WatchProgressRow> onRemoveContinue;
  final List<PosterData> newest;
  final ValueChanged<int> onNewest;
  final List<CategoryRow> categories;
  final ValueChanged<CategoryRow> onCategory;
  final VoidCallback onAll;
  final VoidCallback onFavorites;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tv = isTvDevice(context);
    final prefix = commonCategoryPrefix([for (final c in categories) c.name]);
    final hasContinue = continueItems.isNotEmpty;
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PageHeader(title: title),
            Expanded(
              child: FocusTraversalGroup(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(24, 0, 0, 32),
                  children: [
                    if (hasContinue) ...[
                      const _RowTitle('Weitersehen'),
                      SizedBox(
                        height: 168,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.only(right: 24, top: 6, bottom: 6),
                          itemCount: continueItems.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 14),
                          itemBuilder: (context, i) => _ContinueTile(
                            item: continueItems[i],
                            autofocus: tv && i == 0,
                            onPressed: () => onContinue(continueItems[i]),
                            onLongPress: () => onRemoveContinue(continueItems[i]),
                          ),
                        ),
                      ),
                    ],
                    if (newest.isNotEmpty) ...[
                      const _RowTitle('Neu hinzugefügt'),
                      SizedBox(
                        height: 248,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.only(right: 24, top: 6, bottom: 6),
                          itemCount: newest.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 14),
                          itemBuilder: (context, i) => SizedBox(
                            width: 142,
                            child: PosterTile(
                              data: newest[i],
                              autofocus: tv && !hasContinue && i == 0,
                              onPressed: () => onNewest(i),
                            ),
                          ),
                        ),
                      ),
                    ],
                    const _RowTitle('Kategorien'),
                    SizedBox(
                      height: 72,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.only(right: 24, top: 4, bottom: 4),
                        children: [
                          _CategoryChip(
                            label: 'Alle',
                            icon: Icons.apps_rounded,
                            colors: colors,
                            autofocus: tv && !hasContinue && newest.isEmpty,
                            onPressed: onAll,
                          ),
                          _CategoryChip(
                            label: 'Favoriten',
                            icon: Icons.star_rounded,
                            colors: colors,
                            onPressed: onFavorites,
                          ),
                          for (var i = 0; i < categories.length; i++)
                            _CategoryChip(
                              label: cleanCategoryName(categories[i].name, prefix: prefix),
                              icon: categories[i].locked ? Icons.lock_rounded : null,
                              colors: _shift(colors, i),
                              onPressed: () => onCategory(categories[i]),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Variiert die Kachelfarbe leicht, damit die Reihe lebendig wirkt.
  static List<Color> _shift(List<Color> base, int i) {
    HSLColor tweak(Color c) {
      final h = HSLColor.fromColor(c);
      return h.withHue((h.hue + (i % 6) * 12) % 360);
    }

    return [tweak(base.first).toColor(), tweak(base.last).toColor()];
  }
}

class _RowTitle extends StatelessWidget {
  const _RowTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(0, 18, 0, 8),
        child: Text(text, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
      );
}

class _ContinueTile extends StatelessWidget {
  const _ContinueTile({
    required this.item,
    required this.onPressed,
    required this.onLongPress,
    this.autofocus = false,
  });

  final WatchProgressRow item;
  final VoidCallback onPressed;
  final VoidCallback onLongPress;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final ratio = item.durationMs <= 0 ? 0.0 : (item.positionMs / item.durationMs).clamp(0.0, 1.0);
    return SizedBox(
      width: 268,
      child: Focusable(
        autofocus: autofocus,
        onPressed: onPressed,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(14),
        focusScale: 1.05,
        child: Stack(
          fit: StackFit.expand,
          children: [
            NetImage(item.poster, cacheWidth: 360, placeholderLabel: item.title),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Color(0xEE000000)],
                  stops: [0.4, 1],
                ),
              ),
            ),
            Positioned(
              left: 12,
              right: 12,
              bottom: 14,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                  if (item.subtitle != null)
                    Text(item.subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: RaphlexColors.textSecondary, fontSize: 12)),
                ],
              ),
            ),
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
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    required this.label,
    required this.colors,
    required this.onPressed,
    this.icon,
    this.autofocus = false,
  });

  final String label;
  final IconData? icon;
  final List<Color> colors;
  final VoidCallback onPressed;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(right: 12),
        child: SizedBox(
          width: 190,
          child: Focusable(
            autofocus: autofocus,
            onPressed: onPressed,
            borderRadius: BorderRadius.circular(14),
            focusScale: 1.05,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    colors.first.withValues(alpha: 0.85),
                    colors.last.withValues(alpha: 0.85),
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
              child: Row(
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 22, color: Colors.white),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w700, color: Colors.white),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}
