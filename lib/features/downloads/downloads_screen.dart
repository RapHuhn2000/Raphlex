import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/db/tables.dart';
import '../../state/providers.dart';
import '../../ui/nav.dart';
import '../../ui/theme/raphlex_theme.dart';
import '../../ui/widgets/common.dart';
import '../../ui/widgets/filter_field.dart';
import '../../ui/widgets/focusable.dart';
import '../../ui/widgets/hub_chip.dart';
import '../../ui/widgets/net_image.dart';
import '../../ui/widgets/tv_text_gate.dart';
import '../nas/nas_library_body.dart';
import '../nas/nas_screen.dart';
import '../nas/nas_server.dart';
import '../nas/nas_service.dart';
import '../player/play_item.dart';
import '../player/player_screen.dart';
import '../recordings/recordings_screen.dart';
import 'download_manager.dart';
import 'download_widgets.dart';

enum _Cat { recordings, movies, series }

void _playDownload(BuildContext context, DownloadTask t) {
  pushPage(
    context,
    PlayerScreen(
      queue: PlayQueue([
        PlayItem(
          url: t.url,
          title: t.title,
          subtitle: t.subtitle,
          kind: t.kind,
          itemId: t.itemId,
          seriesId: t.seriesId,
          poster: t.poster,
          extension: t.extension,
        ),
      ], 0),
    ),
  );
}

Future<void> _confirmRemoveDownload(BuildContext context, WidgetRef ref, DownloadTask t) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Download löschen?'),
      content: Text(
        '„${t.title}${t.subtitle != null ? ' · ${t.subtitle}' : ''}“ wird '
        '${t.nasId != null ? 'vom NAS' : 'vom Gerät'} entfernt.',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Abbrechen')),
        FilledButton(
          autofocus: true,
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Löschen'),
        ),
      ],
    ),
  );
  if (ok == true) await ref.read(downloadsProvider.notifier).remove(t);
}

/// Übersicht der Downloads, Aufnahmen und NAS-Inhalte des aktiven Profils.
/// Oben: Lokal oder NAS, darunter Aufnahmen, Filme oder Serien.
class DownloadsScreen extends ConsumerStatefulWidget {
  const DownloadsScreen({super.key});

  @override
  ConsumerState<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends ConsumerState<DownloadsScreen> {
  String _query = '';
  bool _nas = false;
  _Cat _cat = _Cat.movies;
  String? _serverId;

  bool _isCat(DownloadTask t, _Cat c) =>
      c == _Cat.series ? t.kind == ContentKind.episode : t.kind != ContentKind.episode;

  Future<void> _editFolder(BuildContext context, DownloadController ctl, NasServer server) async {
    final value = await showDialog<String>(
      context: context,
      builder: (_) => _NasFolderDialog(server: server, current: ctl.nasFolder),
    );
    if (value != null) await ctl.setNasFolder(value);
  }

  @override
  Widget build(BuildContext context) {
    final profileId = ref.watch(activeProfileIdProvider);
    final servers = ref.watch(nasServersProvider);
    final server = servers.where((s) => s.id == _serverId).firstOrNull ?? servers.firstOrNull;
    final mine = ref.watch(downloadsProvider).where((t) => t.profileId == profileId).toList();
    final used = mine.where((t) => t.isDone && t.nasId == null).fold<int>(0, (a, t) => a + t.total);

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PageHeader(
              title: 'Downloads',
              actions: [
                if (used > 0)
                  Text(
                    '${formatBytes(used)} belegt',
                    style: const TextStyle(color: RaphlexColors.textSecondary),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 10),
              child: FocusTraversalGroup(
                child: Row(
                  children: [
                    HubChip(
                      icon: Icons.smartphone_rounded,
                      label: 'Lokal',
                      selected: !_nas,
                      big: true,
                      autofocus: !_nas,
                      onPressed: () => setState(() => _nas = false),
                    ),
                    const SizedBox(width: 10),
                    HubChip(
                      icon: Icons.dns_rounded,
                      label: 'NAS',
                      selected: _nas,
                      big: true,
                      autofocus: _nas,
                      onPressed: () => setState(() => _nas = true),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 10),
              child: FocusTraversalGroup(
                child: Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final (cat, icon, label) in const [
                      (_Cat.recordings, Icons.fiber_manual_record_rounded, 'Aufnahmen'),
                      (_Cat.movies, Icons.movie_rounded, 'Filme'),
                      (_Cat.series, Icons.tv_rounded, 'Serien'),
                    ])
                      HubChip(
                        icon: icon,
                        label: label,
                        selected: _cat == cat,
                        onPressed: () => setState(() => _cat = cat),
                      ),
                  ],
                ),
              ),
            ),
            Expanded(child: _body(context, mine, servers, server)),
          ],
        ),
      ),
    );
  }

  Widget _body(
    BuildContext context,
    List<DownloadTask> mine,
    List<NasServer> servers,
    NasServer? server,
  ) {
    if (_nas && server == null) {
      return MessageView(
        icon: Icons.dns_outlined,
        message: 'Noch kein NAS eingerichtet.\n'
            'Über „NAS hinzufügen“ kannst du dein NAS im Netzwerk suchen und verbinden. '
            'Danach lassen sich Downloads und Aufnahmen darauf speichern.',
        action: FilledButton.icon(
          onPressed: () => showNasEditor(context, ref),
          icon: const Icon(Icons.add_rounded),
          label: const Text('NAS hinzufügen'),
        ),
      );
    }
    final ctl = ref.read(downloadsProvider.notifier);
    final nasTasks = server == null ? const <DownloadTask>[] : [for (final t in mine) if (t.nasId == server.id) t];
    final Widget content;
    if (_cat == _Cat.recordings) {
      content = RecordingsBody(nas: _nas);
    } else if (_nas) {
      content = NasLibraryBody(
        key: ValueKey('${server!.id}-${_cat.name}'),
        server: server,
        shows: _cat == _Cat.series,
      );
    } else {
      final local = [
        for (final t in mine)
          if (t.nasId == null && _isCat(t, _cat)) t
      ];
      final shown = [for (final t in local) if (matchesFilter('${t.title} ${t.subtitle ?? ''}', _query)) t];
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (local.length > 3)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: FilterField(
                hint: 'Downloads durchsuchen …',
                width: double.infinity,
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
          Expanded(
            child: DownloadListView(
              tasks: shown,
              emptyMessage: local.isEmpty
                  ? 'Noch keine Downloads.\n'
                      'Bei Filmen und Serien-Folgen auf „Herunterladen“ tippen, um sie offline anzusehen.'
                  : 'Keine Treffer.',
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_nas && server != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final s in servers)
                  HubChip(
                    icon: Icons.dns_rounded,
                    label: s.label,
                    selected: s.id == server.id,
                    onPressed: () => setState(() => _serverId = s.id),
                  ),
                OutlinedButton.icon(
                  onPressed: () => showNasEditor(context, ref),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Hinzufügen'),
                ),
                OutlinedButton.icon(
                  onPressed: () => pushPage(context, const NasScreen()),
                  icon: const Icon(Icons.settings_rounded),
                  label: const Text('Verwalten'),
                ),
                if (_cat != _Cat.recordings && nasTasks.isNotEmpty)
                  OutlinedButton.icon(
                    onPressed: () => pushPage(context, _NasDownloadsPage(server: server)),
                    icon: const Icon(Icons.download_done_rounded),
                    label: Text('Downloads auf dem NAS (${nasTasks.length})'),
                  ),
              ],
            ),
          ),
        if (_cat != _Cat.recordings)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text('Neue Downloads speichern auf:',
                    style: TextStyle(color: RaphlexColors.textSecondary)),
                HubChip(
                  icon: Icons.smartphone_rounded,
                  label: 'Dieses Gerät',
                  selected: ctl.target == 'local',
                  onPressed: () => ctl.setTarget('local'),
                ),
                for (final s in servers)
                  HubChip(
                    icon: Icons.dns_rounded,
                    label: s.label,
                    selected: ctl.target == s.id,
                    onPressed: () => ctl.setTarget(s.id),
                  ),
                if (servers.any((s) => s.id == ctl.target))
                  OutlinedButton.icon(
                    onPressed: () => _editFolder(
                        context, ctl, servers.firstWhere((s) => s.id == ctl.target)),
                    icon: const Icon(Icons.folder_rounded),
                    label: Text('Ordner: ${ctl.nasFolder.isEmpty ? '(Hauptordner)' : ctl.nasFolder}'),
                  ),
              ],
            ),
          ),
        Expanded(child: content),
      ],
    );
  }
}

/// Ordner für NAS-Downloads: vorhandene Ordner antippen oder einen neuen Namen
/// eintippen (der Ordner wird beim ersten Download angelegt).
class _NasFolderDialog extends ConsumerStatefulWidget {
  const _NasFolderDialog({required this.server, required this.current});

  final NasServer server;
  final String current;

  @override
  ConsumerState<_NasFolderDialog> createState() => _NasFolderDialogState();
}

class _NasFolderDialogState extends ConsumerState<_NasFolderDialog> {
  late final _controller = TextEditingController(text: widget.current);
  List<String>? _folders;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final entries = await ref.read(nasServiceProvider).list(widget.server, '');
      if (!mounted) return;
      setState(() => _folders = [for (final e in entries) if (e.isDirectory) e.name]);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _folders = const [];
        _error = nasErrorText(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final folders = _folders;
    return AlertDialog(
      title: const Text('Ordner auf dem NAS'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TvTextGate(
                autofocus: true,
                child: TextField(
                  controller: _controller,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Ordnername',
                    hintText: 'z. B. Filme oder Videos/Downloads',
                    helperText: 'Neue Ordner werden automatisch angelegt',
                  ),
                  onSubmitted: (v) => Navigator.pop(context, v),
                ),
              ),
              const SizedBox(height: 16),
              if (folders == null)
                const Center(child: CircularProgressIndicator())
              else if (folders.isNotEmpty) ...[
                const Text('Vorhandene Ordner:',
                    style: TextStyle(color: RaphlexColors.textSecondary)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final f in folders)
                      HubChip(
                        icon: Icons.folder_rounded,
                        label: f,
                        selected: _controller.text.trim() == f,
                        onPressed: () => setState(() => _controller.text = f),
                      ),
                  ],
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: const TextStyle(color: RaphlexColors.accentSoft)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen')),
        FilledButton(
            onPressed: () => Navigator.pop(context, _controller.text), child: const Text('Übernehmen')),
      ],
    );
  }
}

/// Liste von Downloads mit Abspielen, Pausieren und Löschen.
class DownloadListView extends ConsumerWidget {
  const DownloadListView({super.key, required this.tasks, required this.emptyMessage});

  final List<DownloadTask> tasks;
  final String emptyMessage;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (tasks.isEmpty) {
      return MessageView(icon: Icons.download_for_offline_outlined, message: emptyMessage);
    }
    final all = [...tasks]
      ..sort((a, b) => (b.addedAt ?? DateTime(0)).compareTo(a.addedAt ?? DateTime(0)));
    return FocusTraversalGroup(
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
        itemCount: all.length,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (context, i) {
          final t = all[i];
          return _DownloadRow(
            task: t,
            onPlay: t.isDone ? () => _playDownload(context, t) : null,
            onToggle: t.isDone
                ? null
                : () => t.isActive
                    ? ref.read(downloadsProvider.notifier).pause(t)
                    : ref.read(downloadsProvider.notifier).resume(t),
            onRemove: () => _confirmRemoveDownload(context, ref, t),
          );
        },
      ),
    );
  }
}

class _NasDownloadsPage extends ConsumerWidget {
  const _NasDownloadsPage({required this.server});

  final NasServer server;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileId = ref.watch(activeProfileIdProvider);
    final tasks = [
      for (final t in ref.watch(downloadsProvider))
        if (t.profileId == profileId && t.nasId == server.id) t
    ];
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PageHeader(title: 'Downloads auf ${server.label}'),
            Expanded(
              child: DownloadListView(tasks: tasks, emptyMessage: 'Keine Downloads auf diesem NAS.'),
            ),
          ],
        ),
      ),
    );
  }
}

class _DownloadRow extends StatelessWidget {
  const _DownloadRow({
    required this.task,
    required this.onPlay,
    required this.onToggle,
    required this.onRemove,
  });

  final DownloadTask task;
  final VoidCallback? onPlay;
  final VoidCallback? onToggle;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final t = task;
    final status = switch (t.status) {
      DownloadStatus.done => formatBytes(t.total),
      DownloadStatus.running =>
        t.total > 0
            ? '${formatBytes(t.received)} von ${formatBytes(t.total)}'
            : formatBytes(t.received),
      DownloadStatus.queued => 'In Warteschlange',
      DownloadStatus.paused => 'Pausiert · ${formatBytes(t.received)}',
      DownloadStatus.failed => t.error ?? 'Fehlgeschlagen',
    };
    return Focusable(
      focusScale: 1.02,
      borderRadius: BorderRadius.circular(16),
      onPressed: onPlay ?? onToggle,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: RaphlexColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 64,
                height: 92,
                child: NetImage(t.poster, cacheWidth: 120, placeholderIcon: Icons.movie_outlined),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    t.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                  if (t.subtitle != null)
                    Text(
                      t.subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: RaphlexColors.textSecondary),
                    ),
                  const SizedBox(height: 8),
                  if (!t.isDone)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: t.status == DownloadStatus.queued ? null : (t.progress ?? 0),
                          minHeight: 5,
                          color: t.status == DownloadStatus.failed
                              ? RaphlexColors.accentSoft
                              : RaphlexColors.accent,
                          backgroundColor: Colors.white12,
                        ),
                      ),
                    ),
                  Row(
                    children: [
                      if (t.isDone)
                        const Padding(
                          padding: EdgeInsets.only(right: 6),
                          child: Icon(
                            Icons.offline_pin_rounded,
                            size: 16,
                            color: RaphlexColors.success,
                          ),
                        ),
                      Flexible(
                        child: Text(
                          status,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: RaphlexColors.textSecondary, fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (onPlay != null)
              _RoundAction(icon: Icons.play_arrow_rounded, label: 'Abspielen', onPressed: onPlay!)
            else if (onToggle != null)
              _RoundAction(icon: downloadIcon(t), label: downloadLabel(t), onPressed: onToggle!),
            const SizedBox(width: 8),
            _RoundAction(icon: Icons.delete_outline_rounded, label: 'Löschen', onPressed: onRemove),
          ],
        ),
      ),
    );
  }
}

class _RoundAction extends StatelessWidget {
  const _RoundAction({required this.icon, required this.label, required this.onPressed});

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    child: Focusable(
      borderRadius: BorderRadius.circular(24),
      focusScale: 1.12,
      onPressed: onPressed,
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.08),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, size: 22),
      ),
    ),
  );
}
