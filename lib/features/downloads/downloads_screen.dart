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
import '../nas/nas_library_body.dart';
import '../nas/nas_screen.dart';
import '../nas/nas_server.dart';
import '../nas/nas_upload.dart';
import '../player/play_item.dart';
import '../player/player_screen.dart';
import '../recordings/recordings_screen.dart';
import 'download_manager.dart';
import 'download_widgets.dart';
import 'storage_dialog.dart';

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

/// Fragt nach und löscht dann alle [tasks] (laufende werden abgebrochen, Dateien entfernt).
Future<void> _confirmRemoveMany(
    BuildContext context, WidgetRef ref, List<DownloadTask> tasks) async {
  final running = tasks.where((t) => !t.isDone).length;
  final done = tasks.length - running;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('${tasks.length} Download${tasks.length == 1 ? '' : 's'} löschen?'),
      content: Text(
        [
          if (running > 0) '$running noch nicht fertige werden abgebrochen',
          if (done > 0) '$done fertige werden entfernt',
        ].join(', ') +
            '. Die Dateien werden vom Gerät bzw. NAS gelöscht. Das lässt sich nicht rückgängig machen.',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Abbrechen')),
        FilledButton(
          autofocus: true,
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Alle löschen'),
        ),
      ],
    ),
  );
  if (ok != true) return;
  final ctl = ref.read(downloadsProvider.notifier);
  for (final t in tasks) {
    await ctl.remove(t);
  }
}

/// Sammelaktionen für eine Liste: alle pausieren, alle fortsetzen, alle löschen.
class _BulkActions extends ConsumerWidget {
  const _BulkActions({required this.tasks, required this.deleteLabel});

  final List<DownloadTask> tasks;
  final String deleteLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (tasks.isEmpty) return const SizedBox.shrink();
    final ctl = ref.read(downloadsProvider.notifier);
    final active = tasks.where((t) => t.isActive).toList();
    final paused = tasks.where((t) => t.status == DownloadStatus.paused).toList();
    final compact = MediaQuery.sizeOf(context).width < 700;

    Widget action(IconData icon, String label, VoidCallback onPressed) => compact
        ? IconButton(tooltip: label, onPressed: onPressed, icon: Icon(icon))
        : Padding(
            padding: const EdgeInsets.only(left: 8),
            child: OutlinedButton.icon(onPressed: onPressed, icon: Icon(icon), label: Text(label)),
          );

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (active.isNotEmpty)
          action(Icons.pause_rounded, 'Alle pausieren',
              () => ctl.pauseAll({for (final t in active) t.key})),
        if (paused.isNotEmpty)
          action(Icons.play_arrow_rounded, 'Alle fortsetzen', () {
            for (final t in paused) {
              ctl.resume(t);
            }
          }),
        action(Icons.delete_sweep_rounded, deleteLabel, () => _confirmRemoveMany(context, ref, tasks)),
      ],
    );
  }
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

  @override
  void initState() {
    super.initState();
    // Beim Öffnen die Liste mit den vorhandenen Dateien abgleichen.
    Future.microtask(() {
      if (mounted) ref.read(downloadsProvider.notifier).pruneMissing();
    });
  }

  bool _isCat(DownloadTask t, _Cat c) =>
      c == _Cat.series ? t.kind == ContentKind.episode : t.kind != ContentKind.episode;

  @override
  Widget build(BuildContext context) {
    final profileId = ref.watch(activeProfileIdProvider);
    final servers = ref.watch(nasServersProvider);
    final server = servers.where((s) => s.id == _serverId).firstOrNull ?? servers.firstOrNull;
    final mine = ref.watch(downloadsProvider).where((t) => t.profileId == profileId).toList();
    final used = mine.where((t) => t.isDone && t.nasId == null).fold<int>(0, (a, t) => a + t.total);

    return Scaffold(
      body: SafeArea(
        // Kopfbereich (Titel, Fortschritt, Auswahl) scrollt mit der Liste weg und gibt Platz frei.
        child: NestedScrollView(
          headerSliverBuilder: (context, _) => [
            SliverToBoxAdapter(
              child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PageHeader(
              title: 'Downloads',
              actions: [
                const StorageButton(),
                if (used > 0)
                  Text(
                    '${formatBytes(used)} belegt',
                    style: const TextStyle(color: RaphlexColors.textSecondary),
                  ),
              ],
            ),
            _ProgressBanner(
              tasks: mine,
              speed: [
                for (final t in mine) ref.read(downloadsProvider.notifier).speedOf(t) ?? 0.0
              ].fold<double>(0, (a, b) => a + b),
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
          ],
        ),
            ),
            SliverToBoxAdapter(child: _nasBar(servers, server, mine)),
          ],
          body: _body(context, mine, servers, server),
        ),
      ),
    );
  }

  /// Leiste mit NAS-Auswahl, Speicherplatz und Verwalten (nur im NAS-Bereich).
  Widget _nasBar(List<NasServer> servers, NasServer? server, List<DownloadTask> mine) {
    if (!_nas || server == null) return const SizedBox.shrink();
    final nasTasks = [for (final t in mine) if (t.nasId == server.id) t];
    return Padding(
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
                NasFreeSpaceText(server.id),
                OutlinedButton.icon(
                  onPressed: () => showNasEditor(context, ref),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Hinzufügen'),
                ),
                if (_cat != _Cat.recordings)
                  OutlinedButton.icon(
                    onPressed: () => uploadToNas(context, ref, server, series: _cat == _Cat.series),
                    icon: const Icon(Icons.upload_rounded),
                    label: Text(_cat == _Cat.series ? 'Serien hochladen' : 'Filme hochladen'),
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
    return content;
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
            speed: ref.read(downloadsProvider.notifier).speedOf(t),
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

/// Zeigt oben, wie viele Downloads laufen und wie weit sie sind; Tippen öffnet die Liste.
class _ProgressBanner extends StatelessWidget {
  const _ProgressBanner({required this.tasks, required this.speed});

  final List<DownloadTask> tasks;

  /// Summe der Geschwindigkeiten aller laufenden Downloads in Byte/s.
  final double speed;

  @override
  Widget build(BuildContext context) {
    final running = [for (final t in tasks) if (t.isActive) t];
    if (running.isEmpty) return const SizedBox.shrink();
    final known = [for (final t in running) if (t.total > 0) t];
    final total = known.fold<int>(0, (a, t) => a + t.total);
    final received = known.fold<int>(0, (a, t) => a + t.received);
    final value = total > 0 ? (received / total).clamp(0.0, 1.0) : null;
    final label = running.length == 1
        ? 'Lädt: ${running.first.title}'
        : '${running.length} Downloads laufen';
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 10),
      child: Focusable(
        borderRadius: BorderRadius.circular(14),
        focusScale: 1.01,
        onPressed: () => pushPage(context, const _ActiveDownloadsPage()),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          color: RaphlexColors.surface,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.downloading_rounded, size: 20, color: RaphlexColors.accent),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                  Text(
                    [
                      if (speed > 0) '${formatBytes(speed.round())}/s',
                      if (value != null) '${(value * 100).round()} %',
                    ].join(' · '),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(width: 6),
                  const Icon(Icons.chevron_right_rounded, color: RaphlexColors.textSecondary),
                ],
              ),
              const SizedBox(height: 8),
              LinearProgressIndicator(value: value, minHeight: 4),
            ],
          ),
        ),
      ),
    );
  }
}

/// Alle laufenden, wartenden und pausierten Downloads (Gerät und NAS).
class _ActiveDownloadsPage extends ConsumerWidget {
  const _ActiveDownloadsPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileId = ref.watch(activeProfileIdProvider);
    final tasks = [
      for (final t in ref.watch(downloadsProvider))
        if (t.profileId == profileId && !t.isDone) t
    ];
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PageHeader(
              title: 'Laufende Downloads',
              actions: [_BulkActions(tasks: tasks, deleteLabel: 'Alle abbrechen')],
            ),
            Expanded(
              child: DownloadListView(tasks: tasks, emptyMessage: 'Keine laufenden Downloads.'),
            ),
          ],
        ),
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
            PageHeader(
              title: 'Downloads auf ${server.label}',
              actions: [_BulkActions(tasks: tasks, deleteLabel: 'Alle löschen')],
            ),
            Expanded(
              child: DownloadListView(tasks: tasks, emptyMessage: 'Keine Downloads auf diesem NAS.'),
            ),
          ],
        ),
      ),
    );
  }
}

String _speedText(double? speed) => speed == null ? '' : ' · ${formatBytes(speed.round())}/s';

class _DownloadRow extends StatelessWidget {
  const _DownloadRow({
    required this.task,
    required this.onPlay,
    required this.onToggle,
    required this.onRemove,
    this.speed,
  });

  /// Aktuelle Geschwindigkeit in Byte/s (nur bei laufenden Downloads).
  final double? speed;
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
            ? '${formatBytes(t.received)} von ${formatBytes(t.total)}${_speedText(speed)}'
            : '${formatBytes(t.received)}${_speedText(speed)}',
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
