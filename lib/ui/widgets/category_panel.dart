import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/db/database.dart';
import '../device.dart';
import '../theme/raphlex_theme.dart';
import 'focusable.dart';

/// Virtuelle Kategorien.
abstract final class VirtualCategory {
  static const all = '__all__';
  static const favorites = '__fav__';

  /// Startansicht mit Reihen (Weitersehen, Neu hinzugefügt).
  static const home = '__home__';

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
    this.showHome = false,
  });

  /// Zeigt oben den Eintrag „Start“.
  final bool showHome;

  /// Eigene Favoriten-Ordner, erscheinen eingerückt unter „Favoriten“.
  final List<(int id, String name)> folders;

  final List<CategoryRow> categories;
  final String selected;
  final ValueChanged<CategoryRow?> onSelected;
  final bool autofocusSelected;
  final double width;

  @override
  Widget build(BuildContext context) {
    final prefix = commonCategoryPrefix([for (final c in categories) c.name]);
    final entries = <(String, String, IconData?, CategoryRow?)>[
      if (showHome) (VirtualCategory.home, 'Start', Icons.home_rounded, null),
      (VirtualCategory.favorites, 'Favoriten', Icons.star_rounded, null),
      for (final (id, name) in folders)
        (VirtualCategory.folder(id), '   $name', Icons.folder_rounded, null),
      (VirtualCategory.all, 'Alle', Icons.apps_rounded, null),
      for (final c in categories)
        (
          c.categoryId,
          cleanCategoryName(c.name, prefix: prefix),
          c.locked ? Icons.lock_rounded : null,
          c,
        ),
    ];
    return Consumer(
      builder: (context, ref, _) {
        final tv = ref.watch(deviceTypeProvider) == DeviceType.tv;
        return SizedBox(
          width: width,
          child: FocusTraversalGroup(
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 4, 8, 24),
              itemCount: entries.length,
              itemExtent: tv ? 60 : 56,
              itemBuilder: (context, i) {
                final (id, name, icon, row) = entries[i];
                final isSelected = id == selected;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: _CategoryTile(
                    name: name,
                    icon: icon,
                    selected: isSelected,
                    large: tv,
                    autofocus: autofocusSelected && isSelected,
                    onPressed: () => onSelected(row ?? _virtual(id, name)),
                  ),
                );
              },
            ),
          ),
        );
      },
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

/// Eintrag der Kategorienliste.
///
/// * markiert (Fokus): hell hinterlegt, dunkle Schrift
/// * geöffnet: farbiger Balken links, fette Schrift
class _CategoryTile extends StatefulWidget {
  const _CategoryTile({
    required this.name,
    required this.icon,
    required this.selected,
    required this.large,
    required this.autofocus,
    required this.onPressed,
  });

  final String name;
  final IconData? icon;
  final bool selected;
  final bool large;
  final bool autofocus;
  final VoidCallback onPressed;

  @override
  State<_CategoryTile> createState() => _CategoryTileState();
}

class _CategoryTileState extends State<_CategoryTile> {
  bool _focused = false;

  static const _onFocus = Color(0xFF0A0718);

  @override
  Widget build(BuildContext context) {
    final sel = widget.selected;
    final fg = _focused
        ? _onFocus
        : (sel ? RaphlexColors.textPrimary : RaphlexColors.textPrimary.withValues(alpha: 0.78));
    return Focusable(
      autofocus: widget.autofocus,
      focusScale: 1.0,
      showBorder: false,
      borderRadius: BorderRadius.circular(10),
      onFocusChange: (f) => setState(() => _focused = f),
      onPressed: widget.onPressed,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        decoration: BoxDecoration(
          color: _focused
              ? RaphlexColors.focus
              : (sel ? RaphlexColors.accent.withValues(alpha: 0.16) : Colors.transparent),
        ),
        child: Row(
          children: [
            Container(
              width: 4,
              margin: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(
                color: sel && !_focused ? RaphlexColors.accent : Colors.transparent,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 10),
            if (widget.icon != null) ...[
              Icon(widget.icon, size: widget.large ? 20 : 18, color: fg),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Text(
                widget.name,
                // Auf dem TV passen lange Genre-Namen so in zwei Zeilen.
                maxLines: widget.large ? 2 : 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: widget.large ? 14.5 : 14,
                  height: widget.large ? 1.2 : null,
                  fontWeight: sel || _focused ? FontWeight.w700 : FontWeight.w500,
                  color: fg,
                ),
              ),
            ),
            const SizedBox(width: 10),
          ],
        ),
      ),
    );
  }
}

const _superscripts = {
  '⁰': '0',
  '¹': '1',
  '²': '2',
  '³': '3',
  '⁴': '4',
  '⁵': '5',
  '⁶': '6',
  '⁷': '7',
  '⁸': '8',
  '⁹': '9',
  'ᴬ': 'A',
  'ᴮ': 'B',
  'ᴰ': 'D',
  'ᴱ': 'E',
  'ᴳ': 'G',
  'ᴴ': 'H',
  'ᴵ': 'I',
  'ᴶ': 'J',
  'ᴷ': 'K',
  'ᴸ': 'L',
  'ᴹ': 'M',
  'ᴺ': 'N',
  'ᴼ': 'O',
  'ᴾ': 'P',
  'ᴿ': 'R',
  'ᵀ': 'T',
  'ᵁ': 'U',
  'ⱽ': 'V',
  'ᵂ': 'W',
  'ᵃ': 'a',
  'ᵇ': 'b',
  'ᶜ': 'c',
  'ᵈ': 'd',
  'ᵉ': 'e',
  'ᶠ': 'f',
  'ᵍ': 'g',
  'ʰ': 'h',
  'ⁱ': 'i',
  'ʲ': 'j',
  'ᵏ': 'k',
  'ˡ': 'l',
  'ᵐ': 'm',
  'ⁿ': 'n',
  'ᵒ': 'o',
  'ᵖ': 'p',
  'ʳ': 'r',
  'ˢ': 's',
  'ᵗ': 't',
  'ᵘ': 'u',
  'ᵛ': 'v',
  'ʷ': 'w',
  'ˣ': 'x',
  'ʸ': 'y',
  'ᶻ': 'z',
  '⁺': '+',
  '⁻': '-',
};

final _prefixPattern = RegExp(r'^\s*([A-Za-z]{2,4})\s*[-|:•]\s*');

/// Länderkürzel wie „DE - “, das (fast) alle Kategorien tragen; sonst null.
String? commonCategoryPrefix(List<String> names) {
  if (names.length < 3) return null;
  final counts = <String, int>{};
  for (final n in names) {
    final m = _prefixPattern.firstMatch(n);
    if (m != null) counts.update(m.group(1)!.toUpperCase(), (v) => v + 1, ifAbsent: () => 1);
  }
  if (counts.isEmpty) return null;
  final best = counts.entries.reduce((a, b) => a.value >= b.value ? a : b);
  return best.value >= names.length * 0.8 ? best.key : null;
}

/// Lesbarer Kategoriename: hochgestellte Zeichen normal, gemeinsames
/// Länderkürzel [prefix] entfernt.
String cleanCategoryName(String name, {String? prefix}) {
  final buf = StringBuffer();
  String? last;
  for (final ch in name.characters) {
    final r = _superscripts[ch];
    if (r != null && last != null && last != ' ' && _superscripts[last] == null) buf.write(' ');
    buf.write(r ?? ch);
    last = ch;
  }
  var s = buf.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  if (prefix != null) {
    final m = _prefixPattern.firstMatch(s);
    if (m != null && m.group(1)!.toUpperCase() == prefix && s.length > m.end) {
      s = s.substring(m.end);
    }
  }
  return s;
}
