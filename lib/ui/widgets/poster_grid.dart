import 'package:material_ui/material_ui.dart';

import '../../data/db/database.dart';
import '../theme/raphlex_theme.dart';
import 'focusable.dart';
import 'net_image.dart';

class PosterData {
  const PosterData({
    required this.title,
    required this.image,
    this.rating,
    this.progress,
    this.favorite = false,
  });

  final String title;
  final String? image;
  final double? rating;
  final double? progress;
  final bool favorite;
}

/// Cover-Gitter (2:3) für Filme und Serien.
class PosterGrid extends StatelessWidget {
  const PosterGrid({
    super.key,
    required this.items,
    required this.onPressed,
    this.onLongPress,
    this.autofocusFirst = true,
    this.maxExtent = 170,
  });

  final List<PosterData> items;
  final ValueChanged<int> onPressed;
  final ValueChanged<int>? onLongPress;
  final bool autofocusFirst;
  final double maxExtent;

  @override
  Widget build(BuildContext context) {
    return FocusTraversalGroup(
      child: GridView.builder(
        padding: const EdgeInsets.fromLTRB(12, 8, 24, 32),
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: maxExtent,
          childAspectRatio: 2 / 3.55,
          crossAxisSpacing: 16,
          mainAxisSpacing: 18,
        ),
        itemCount: items.length,
        itemBuilder: (context, i) => PosterTile(
          data: items[i],
          autofocus: autofocusFirst && i == 0,
          onPressed: () => onPressed(i),
          onLongPress: onLongPress == null ? null : () => onLongPress!(i),
        ),
      ),
    );
  }
}

class PosterTile extends StatelessWidget {
  const PosterTile({
    super.key,
    required this.data,
    required this.onPressed,
    this.onLongPress,
    this.autofocus = false,
  });

  final PosterData data;
  final VoidCallback onPressed;
  final VoidCallback? onLongPress;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Focusable(
            autofocus: autofocus,
            onPressed: onPressed,
            onLongPress: onLongPress,
            borderRadius: BorderRadius.circular(10),
            focusScale: 1.07,
            child: Stack(
              fit: StackFit.expand,
              children: [
                NetImage(data.image,
                    cacheWidth: 220,
                    placeholderIcon: Icons.movie_outlined,
                    placeholderLabel: data.title),
                if (data.rating != null && data.rating! > 0)
                  Positioned(
                    top: 6,
                    left: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.7),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.star_rounded, size: 12, color: RaphlexColors.warning),
                          const SizedBox(width: 2),
                          Text(data.rating!.toStringAsFixed(1),
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                  ),
                if (data.favorite)
                  const Positioned(
                    top: 6,
                    right: 6,
                    child: Icon(Icons.favorite_rounded, size: 18, color: RaphlexColors.accentSoft),
                  ),
                if (data.progress != null)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: LinearProgressIndicator(
                      value: data.progress,
                      minHeight: 4,
                      color: RaphlexColors.accent,
                      backgroundColor: Colors.black54,
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(data.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
      ],
    );
  }
}

extension CatalogSortLabel on CatalogSort {
  String get label => switch (this) {
        CatalogSort.server => 'Standard',
        CatalogSort.newest => 'Neueste',
        CatalogSort.rating => 'Bewertung',
        CatalogSort.nameAsc => 'A–Z',
      };
}
