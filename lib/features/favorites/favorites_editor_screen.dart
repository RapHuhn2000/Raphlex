import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/db/database.dart';
import '../../state/providers.dart';
import '../../ui/theme/raphlex_theme.dart';
import '../../ui/widgets/category_panel.dart';
import '../../ui/widgets/common.dart';
import '../../ui/widgets/filter_field.dart';
import '../../ui/widgets/focusable.dart';
import '../../ui/widgets/pin_dialog.dart';
import '../live/channel_logos.dart';
import '../../ui/widgets/tv_text_gate.dart';

final _favoriteFolderMapProvider = StreamProvider.autoDispose<Map<String, int?>>((ref) {
  final id = ref.watch(activeProfileIdProvider);
  if (id == null) return Stream.value(const {});
  return ref.watch(databaseProvider).watchFavoriteFolderMap(id, ContentKind.live);
});

/// Bearbeiten-Modus für Sender-Favoriten: oben Ziel-Ordner wählen,
/// links Kategorie aufklappen, Sender antippen = hinzufügen/entfernen.
class FavoritesEditorScreen extends ConsumerStatefulWidget {
  const FavoritesEditorScreen({super.key, this.initialFolderId, this.startSorting = false});

  final int? initialFolderId;

  /// Öffnet direkt die Ansicht zum Sortieren der Favoriten.
  final bool startSorting;

  @override
  ConsumerState<FavoritesEditorScreen> createState() => _FavoritesEditorScreenState();
}

class _FavoritesEditorScreenState extends ConsumerState<FavoritesEditorScreen> {
  int? _target; // null = Favoriten ohne Ordner
  String _categoryId = VirtualCategory.all;
  String _categoryName = 'Alle Sender';
  List<LiveChannelRow> _channels = const [];
  bool _loading = true;
  bool _narrowCats = true;
  String _query = '';
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _target = widget.initialFolderId;
    if (widget.startSorting || widget.initialFolderId != null) {
      _categoryId = VirtualCategory.favorites;
      _categoryName = 'Favoriten';
      _narrowCats = false;
    }
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  int? get _profileId => ref.read(activeProfileIdProvider);

  Future<void> _load() async {
    final profileId = _profileId;
    if (profileId == null) return;
    setState(() => _loading = true);
    final db = ref.read(databaseProvider);
    final query = _query;
    final rows = query.isNotEmpty
        ? await db.searchLive(profileId, query, limit: 300)
        : switch (_categoryId) {
            VirtualCategory.favorites => await db.favoriteLiveChannels(profileId),
            VirtualCategory.all => await db.liveChannelsIn(profileId, null),
            _ => await db.liveChannelsIn(profileId, _categoryId),
          };
    if (!mounted || query != _query) return;
    setState(() {
      _channels = rows;
      _loading = false;
    });
  }

  void _onSearch(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      setState(() => _query = q.trim());
      _load();
    });
  }

  Future<void> _selectCategory(CategoryRow? row) async {
    if (row == null) return;
    if (row.locked && !await verifyPin(context, ref)) return;
    setState(() {
      _categoryId = row.categoryId;
      _categoryName = row.name.trim();
      _narrowCats = false;
    });
    await _load();
  }

  /// Sender in der Ziel-Liste verschieben (Ziehen oder Pfeile) und Reihenfolge speichern.
  Future<void> _reorder(List<LiveChannelRow> shown, int from, int to) async {
    final profileId = _profileId;
    if (profileId == null) return;
    if (to > from) to -= 1;
    if (from == to || from < 0 || to < 0 || from >= shown.length || to >= shown.length) return;
    final next = [...shown];
    next.insert(to, next.removeAt(from));
    final order = {for (var i = 0; i < next.length; i++) next[i].streamId: i};
    setState(() {
      _channels = [
        ...next,
        ..._channels.where((c) => !order.containsKey(c.streamId)),
      ];
    });
    await ref
        .read(databaseProvider)
        .reorderFavorites(profileId, ContentKind.live, [for (final c in next) '${c.streamId}']);
  }

  /// Sender aus der gewählten Liste entfernen (er ist danach kein Favorit mehr).
  Future<void> _remove(LiveChannelRow c) async {
    final profileId = _profileId;
    if (profileId == null) return;
    setState(() => _channels = [for (final x in _channels) if (x.streamId != c.streamId) x]);
    await ref.read(databaseProvider).removeFavorite(profileId, ContentKind.live, '${c.streamId}');
  }

  /// Tippen: in den Ziel-Ordner legen; liegt er schon dort, wieder entfernen.
  Future<void> _toggle(LiveChannelRow c, Map<String, int?> favs) async {
    final profileId = _profileId;
    if (profileId == null) return;
    final db = ref.read(databaseProvider);
    final id = '${c.streamId}';
    final inTarget = favs.containsKey(id) && favs[id] == _target;
    if (inTarget) {
      await db.removeFavorite(profileId, ContentKind.live, id);
    } else {
      await db.setFavoriteFolder(profileId, ContentKind.live, id, _target);
    }
  }

  Future<void> _newFolder() async {
    final profileId = _profileId;
    if (profileId == null) return;
    final name = await _askName(context, 'Neuer Ordner', '');
    if (name == null || name.isEmpty) return;
    final id = await ref
        .read(databaseProvider)
        .ensureFavoriteFolder(profileId, ContentKind.live, name);
    if (mounted) setState(() => _target = id);
  }

  Future<void> _folderMenu(FavoriteFolderRow f) async {
    final action = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(f.name),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, 'rename'),
            child: const Row(
              children: [Icon(Icons.edit_rounded), SizedBox(width: 12), Text('Umbenennen')],
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, 'delete'),
            child: const Row(
              children: [
                Icon(Icons.delete_outline_rounded),
                SizedBox(width: 12),
                Text('Ordner löschen (Sender bleiben Favoriten)'),
              ],
            ),
          ),
        ],
      ),
    );
    if (!mounted) return;
    final db = ref.read(databaseProvider);
    if (action == 'rename') {
      final name = await _askName(context, 'Ordner umbenennen', f.name);
      if (name != null && name.isNotEmpty) await db.renameFavoriteFolder(f.id, name);
    } else if (action == 'delete') {
      await db.deleteFavoriteFolder(f.id);
      if (mounted && _target == f.id) setState(() => _target = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final categories = ref.watch(categoriesProvider(ContentKind.live)).value ?? const [];
    final foldersAsync = ref.watch(favoriteFoldersProvider(ContentKind.live));
    final folders = foldersAsync.value ?? const <FavoriteFolderRow>[];
    final favs = ref.watch(_favoriteFolderMapProvider).value ?? const <String, int?>{};
    final folderNames = {for (final f in folders) f.id: f.name};
    final target = foldersAsync.hasValue && !folderNames.containsKey(_target) ? null : _target;
    final targetName = target == null ? 'Favoriten' : (folderNames[target] ?? 'Ordner');
    final inTargetCount = favs.values.where((v) => v == target).length;

    final width = MediaQuery.sizeOf(context).width;
    final narrow = width < 700;

    // In „Favoriten“ (ohne Suche) lässt sich die Reihenfolge der gewählten Liste ändern.
    final reorderMode = _categoryId == VirtualCategory.favorites && _query.isEmpty;
    final shown = reorderMode
        ? [
            for (final c in _channels)
              if (favs.containsKey('${c.streamId}') && favs['${c.streamId}'] == target) c,
          ]
        : _channels;

    final list = _loading
        ? const LoadingView()
        : reorderMode && shown.isNotEmpty
        ? ReorderableList(
            padding: const EdgeInsets.fromLTRB(8, 0, 24, 24),
            itemCount: shown.length,
            onReorder: (from, to) => _reorder(shown, from, to),
            itemBuilder: (context, i) {
              final c = shown[i];
              return KeyedSubtree(
                key: ValueKey(c.streamId),
                child: _SortRow(
                  channel: c,
                  index: i,
                  count: shown.length,
                  onUp: () => _reorder(shown, i, i - 1),
                  onDown: () => _reorder(shown, i, i + 2),
                  onRemove: () => _remove(c),
                ),
              );
            },
          )
        : _channels.isEmpty
        ? MessageView(
            icon: Icons.tv_off_rounded,
            message: _query.isNotEmpty
                ? 'Kein Sender gefunden.'
                : 'Keine Sender in dieser Kategorie.',
          )
        : ListView.builder(
            padding: const EdgeInsets.fromLTRB(8, 0, 24, 24),
            itemCount: _channels.length,
            itemBuilder: (context, i) {
              final c = _channels[i];
              final id = '${c.streamId}';
              final isFav = favs.containsKey(id);
              final inTarget = isFav && favs[id] == target;
              final elsewhere = isFav && !inTarget
                  ? (favs[id] == null ? 'Favoriten' : folderNames[favs[id]] ?? 'Ordner')
                  : null;
              return _ChannelToggleRow(
                channel: c,
                inTarget: inTarget,
                elsewhere: elsewhere,
                autofocus: i == 0 && (!narrow || !_narrowCats),
                onPressed: () {
                  _target = target;
                  _toggle(c, favs);
                },
              );
            },
          );

    return PopScope(
      canPop: !(narrow && !_narrowCats && _query.isEmpty),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _narrowCats = true);
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: 'Favoriten bearbeiten',
                actions: [
                  if (!narrow)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: FilterField(hint: 'Sender suchen …', width: 240, onChanged: _onSearch),
                    ),
                  FilledButton.icon(
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.check_rounded),
                    label: const Text('Fertig'),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 6),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () {
                        setState(() {
                          _categoryId = VirtualCategory.favorites;
                          _categoryName = 'Favoriten';
                          _narrowCats = false;
                          _query = '';
                        });
                        _load();
                      },
                      icon: const Icon(Icons.edit_note_rounded),
                      label: const Text('Liste bearbeiten'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () {
                        setState(() {
                          _categoryId = VirtualCategory.all;
                          _categoryName = 'Alle Sender';
                          _narrowCats = false;
                          _query = '';
                        });
                        _load();
                      },
                      icon: const Icon(Icons.add_circle_outline_rounded),
                      label: const Text('Sender hinzufügen'),
                    ),
                  ],
                ),
              ),
              SizedBox(
                height: 48,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  children: [
                    const Center(
                      child: Padding(
                        padding: EdgeInsets.only(right: 10),
                        child: Text(
                          'Hinzufügen zu:',
                          style: TextStyle(color: RaphlexColors.textSecondary),
                        ),
                      ),
                    ),
                    _FolderChip(
                      label: 'Favoriten',
                      icon: Icons.star_rounded,
                      selected: target == null,
                      onPressed: () => setState(() => _target = null),
                    ),
                    for (final f in folders)
                      _FolderChip(
                        label: f.name,
                        icon: Icons.folder_rounded,
                        selected: target == f.id,
                        onPressed: () => setState(() => _target = f.id),
                        onLongPress: () => _folderMenu(f),
                      ),
                    _FolderChip(
                      label: 'Neuer Ordner',
                      icon: Icons.create_new_folder_outlined,
                      selected: false,
                      onPressed: _newFolder,
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 6, 24, 8),
                child: Text(
                  reorderMode
                      ? '„$targetName“ bearbeiten: am Griff rechts ziehen oder die Pfeile nutzen, mit dem Papierkorb entfernen. '
                          'Neue Sender: oben „Sender hinzufügen“. Liste oben wählen. '
                          '($inTargetCount drin).'
                      : 'Sender antippen: zu „$targetName“ hinzufügen, nochmal antippen: entfernen '
                          '($inTargetCount drin). Ordner lange drücken: umbenennen oder löschen. '
                          'Verschieben und löschen: oben „Liste bearbeiten“.',
                  style: const TextStyle(color: RaphlexColors.textSecondary, fontSize: 13),
                ),
              ),
              if (narrow)
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                  child: FilterField(
                    hint: 'Sender suchen …',
                    width: double.infinity,
                    onChanged: _onSearch,
                  ),
                ),
              Expanded(
                child: narrow
                    ? (_narrowCats && _query.isEmpty
                          ? CategoryPanel(
                              width: width,
                              categories: categories,
                              selected: _categoryId,
                              onSelected: _selectCategory,
                            )
                          : list)
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          CategoryPanel(
                            width: 260,
                            categories: categories,
                            selected: _categoryId,
                            onSelected: _selectCategory,
                            autofocusSelected: false,
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(8, 0, 24, 8),
                                  child: Text(
                                    _query.isNotEmpty ? 'Suche: $_query' : _categoryName,
                                    style: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                Expanded(child: list),
                              ],
                            ),
                          ),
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

Future<String?> _askName(BuildContext context, String title, String initial) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TvTextGate(autofocus: true, child: TextField(
        controller: controller,
        autofocus: true,
        decoration: const InputDecoration(hintText: 'z. B. Fußball, Kinder, Nachrichten'),
        onSubmitted: (v) => Navigator.pop(context, v.trim()),
      )),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen')),
        FilledButton(
          onPressed: () => Navigator.pop(context, controller.text.trim()),
          child: const Text('OK'),
        ),
      ],
    ),
  );
}

class _FolderChip extends StatelessWidget {
  const _FolderChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onPressed,
    this.onLongPress,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onPressed;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8, top: 4, bottom: 4),
      child: Focusable(
        focusScale: 1.04,
        borderRadius: BorderRadius.circular(20),
        onPressed: onPressed,
        onLongPress: onLongPress,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? RaphlexColors.accent.withValues(alpha: 0.28) : RaphlexColors.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: selected ? RaphlexColors.accent : Colors.white12),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 18,
                color: selected ? RaphlexColors.accent : RaphlexColors.textSecondary,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(fontWeight: selected ? FontWeight.w800 : FontWeight.w500),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Zeile zum Sortieren: Logo, Name, Pfeile nach oben/unten und Ziehgriff.
class _SortRow extends StatelessWidget {
  const _SortRow({
    required this.channel,
    required this.index,
    required this.count,
    required this.onUp,
    required this.onDown,
    required this.onRemove,
  });

  final LiveChannelRow channel;
  final int index;
  final int count;
  final VoidCallback onUp;
  final VoidCallback onDown;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: RaphlexColors.surface,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 32,
              child: Text('${index + 1}', style: const TextStyle(color: RaphlexColors.textSecondary)),
            ),
            SizedBox(
              width: 52,
              height: 36,
              child: ChannelLogo(name: channel.name, icon: channel.icon, cacheWidth: 80),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                channel.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
            ),
            IconButton(
              tooltip: 'Nach oben',
              onPressed: index > 0 ? onUp : null,
              icon: const Icon(Icons.keyboard_arrow_up_rounded),
            ),
            IconButton(
              tooltip: 'Aus der Liste entfernen',
              onPressed: onRemove,
              icon: const Icon(Icons.delete_outline_rounded, color: RaphlexColors.warning),
            ),
            IconButton(
              tooltip: 'Nach unten',
              onPressed: index < count - 1 ? onDown : null,
              icon: const Icon(Icons.keyboard_arrow_down_rounded),
            ),
            // Zum Verschieben anfassen und ziehen (sofort, ohne langes Drücken).
            ReorderableDragStartListener(
              index: index,
              child: const MouseRegion(
                cursor: SystemMouseCursors.grab,
                child: Padding(
                  padding: EdgeInsets.all(8),
                  child: Icon(Icons.drag_indicator_rounded, color: Colors.white70, size: 28),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChannelToggleRow extends StatelessWidget {
  const _ChannelToggleRow({
    required this.channel,
    required this.inTarget,
    required this.elsewhere,
    required this.onPressed,
    this.autofocus = false,
  });

  final LiveChannelRow channel;
  final bool inTarget;
  final String? elsewhere;
  final VoidCallback onPressed;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Focusable(
        autofocus: autofocus,
        focusScale: 1.01,
        borderRadius: BorderRadius.circular(12),
        onPressed: onPressed,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: inTarget ? RaphlexColors.accent.withValues(alpha: 0.14) : RaphlexColors.surface,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 52,
                height: 36,
                child: ChannelLogo(name: channel.name, icon: channel.icon, cacheWidth: 80),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      channel.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                    ),
                    if (elsewhere != null)
                      Text(
                        'liegt in „$elsewhere“, antippen verschiebt hierher',
                        style: const TextStyle(color: RaphlexColors.textSecondary, fontSize: 12),
                      ),
                  ],
                ),
              ),
              Icon(
                inTarget ? Icons.check_circle_rounded : Icons.add_circle_outline_rounded,
                color: inTarget ? RaphlexColors.accent : Colors.white38,
                size: 28,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
