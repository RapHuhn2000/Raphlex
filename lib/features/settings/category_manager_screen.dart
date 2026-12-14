import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/db/database.dart';
import '../../state/providers.dart';
import '../../state/settings.dart';
import '../../ui/theme/raphlex_theme.dart';
import '../../ui/widgets/common.dart';
import '../../ui/widgets/focusable.dart';

/// Kategorien ausblenden oder mit PIN sperren.
class CategoryManagerScreen extends ConsumerStatefulWidget {
  const CategoryManagerScreen({super.key});

  @override
  ConsumerState<CategoryManagerScreen> createState() => _CategoryManagerScreenState();
}

class _CategoryManagerScreenState extends ConsumerState<CategoryManagerScreen> {
  int _kind = ContentKind.live;

  @override
  Widget build(BuildContext context) {
    final cats = ref.watch(allCategoriesProvider(_kind));
    final hasPin = ref.watch(settingsProvider).hasPin;
    return Scaffold(
      body: BackKeyScope(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PageHeader(title: 'Kategorien verwalten'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: FocusTraversalGroup(
                  child: Wrap(
                    spacing: 10,
                    children: [
                      for (final (kind, label) in const [
                        (ContentKind.live, 'Live-TV'),
                        (ContentKind.movie, 'Filme'),
                        (ContentKind.series, 'Serien'),
                      ])
                        Focusable(
                          autofocus: kind == ContentKind.live,
                          borderRadius: BorderRadius.circular(24),
                          onPressed: () => setState(() => _kind = kind),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                            color: kind == _kind
                                ? RaphlexColors.accent
                                : Colors.white.withValues(alpha: 0.1),
                            child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (!hasPin)
                const Padding(
                  padding: EdgeInsets.fromLTRB(24, 12, 24, 0),
                  child: Text(
                    'Hinweis: Ohne PIN sind gesperrte Kategorien nur ausgeblendet. PIN unter Einstellungen festlegen.',
                    style: TextStyle(color: RaphlexColors.warning),
                  ),
                ),
              const SizedBox(height: 12),
              Expanded(
                child: cats.when(
                  loading: () => const LoadingView(),
                  error: (e, _) => MessageView(icon: Icons.error_outline, message: '$e'),
                  data: (list) => list.isEmpty
                      ? const MessageView(
                          icon: Icons.category_outlined,
                          message: 'Keine Kategorien – erst synchronisieren.')
                      : FocusTraversalGroup(
                          child: ListView.builder(
                            padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
                            itemCount: list.length,
                            itemBuilder: (context, i) => _CategoryTile(category: list[i]),
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CategoryTile extends ConsumerWidget {
  const _CategoryTile({required this.category});

  final CategoryRow category;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.read(databaseProvider);
    final c = category;
    Future<void> set({bool? hidden, bool? locked}) =>
        db.setCategoryFlags(c.profileId, c.kind, c.categoryId, hidden: hidden, locked: locked);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Container(
        decoration: BoxDecoration(
          color: RaphlexColors.surface,
          borderRadius: BorderRadius.circular(10),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Row(
          children: [
            Expanded(
              child: Text(c.name,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: c.hidden ? Colors.white38 : RaphlexColors.textPrimary,
                    decoration: c.hidden ? TextDecoration.lineThrough : null,
                  )),
            ),
            _Toggle(
              icon: c.hidden ? Icons.visibility_off_rounded : Icons.visibility_rounded,
              label: c.hidden ? 'Ausgeblendet' : 'Sichtbar',
              active: c.hidden,
              onPressed: () => set(hidden: !c.hidden),
            ),
            const SizedBox(width: 8),
            _Toggle(
              icon: c.locked ? Icons.lock_rounded : Icons.lock_open_rounded,
              label: c.locked ? 'Gesperrt' : 'Offen',
              active: c.locked,
              onPressed: () => set(locked: !c.locked),
            ),
          ],
        ),
      ),
    );
  }
}

class _Toggle extends StatelessWidget {
  const _Toggle({
    required this.icon,
    required this.label,
    required this.active,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Focusable(
      focusScale: 1.05,
      borderRadius: BorderRadius.circular(20),
      onPressed: onPressed,
      child: Container(
        width: 150,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        color: active
            ? RaphlexColors.accent.withValues(alpha: 0.3)
            : Colors.white.withValues(alpha: 0.08),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18),
            const SizedBox(width: 6),
            Text(label),
          ],
        ),
      ),
    );
  }
}
