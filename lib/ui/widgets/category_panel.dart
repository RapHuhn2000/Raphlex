import 'package:material_ui/material_ui.dart';

import '../../data/db/database.dart';
import '../theme/raphlex_theme.dart';
import 'focusable.dart';

/// Virtuelle Kategorien.
abstract final class VirtualCategory {
  static const all = '__all__';
  static const favorites = '__fav__';

  /// Eigener Favoriten-Ordner.
  static String folder(int id) => '__folder__$id';
  static int? folderId(String categoryId) =>
      categoryId.startsWith('__folder__') ? int.tryParse(categoryId.substring(10)) : null;
}

/// Vertikale Kategorienliste (Favoriten, Alle, Server-Kategorien).
class CategoryPanel extends StatelessWidget {
  const CategoryPanel({
    super.key,
    required this.categories,
    required this.selected,
    required this.onSelected,
    this.autofocusSelected = true,
    this.width = 280,
    this.folders = const [],
  });

  /// Eigene Favoriten-Ordner, erscheinen eingerückt unter „Favoriten“.
  final List<(int id, String name)> folders;

  final List<CategoryRow> categories;
  final String selected;
  final ValueChanged<CategoryRow?> onSelected;
  final bool autofocusSelected;
  final double width;

  @override
  Widget build(BuildContext context) {
    final entries = <(String, String, IconData?, CategoryRow?)>[
      (VirtualCategory.favorites, 'Favoriten', Icons.star_rounded, null),
      for (final (id, name) in folders)
        (VirtualCategory.folder(id), '   $name', Icons.folder_rounded, null),
      (VirtualCategory.all, 'Alle', Icons.apps_rounded, null),
      for (final c in categories)
        (c.categoryId, c.name, c.locked ? Icons.lock_rounded : null, c),
    ];
    return SizedBox(
      width: width,
      child: FocusTraversalGroup(
        child: ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 4, 8, 24),
          itemCount: entries.length,
          itemExtent: 56,
          itemBuilder: (context, i) {
            final (id, name, icon, row) = entries[i];
            final isSelected = id == selected;
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Focusable(
                autofocus: autofocusSelected && isSelected,
                focusScale: 1.02,
                borderRadius: BorderRadius.circular(10),
                onPressed: () => onSelected(row ?? _virtual(id, name)),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? RaphlexColors.accent.withValues(alpha: 0.22)
                        : Colors.transparent,
                  ),
                  child: Row(
                    children: [
                      if (icon != null) ...[
                        Icon(icon,
                            size: 18,
                            color: isSelected
                                ? RaphlexColors.accentSoft
                                : RaphlexColors.textSecondary),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight:
                                isSelected ? FontWeight.w700 : FontWeight.w500,
                            color: isSelected
                                ? RaphlexColors.textPrimary
                                : RaphlexColors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  static CategoryRow _virtual(String id, String name) => CategoryRow(
        profileId: -1,
        kind: -1,
        categoryId: id,
        name: name,
        position: -1,
        hidden: false,
        locked: false,
      );
}
