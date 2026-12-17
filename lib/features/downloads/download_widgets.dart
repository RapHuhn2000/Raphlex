import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/db/tables.dart';
import '../../state/providers.dart';
import '../../ui/theme/raphlex_theme.dart';
import '../../ui/widgets/common.dart';
import '../../ui/widgets/detail_scaffold.dart';
import '../../ui/widgets/focusable.dart';
import '../../ui/widgets/hub_chip.dart';
import '../nas/nas_server.dart';
import '../player/play_item.dart';
import 'download_manager.dart';

/// Startet/pausiert/setzt einen Download für [item] fort (Toggle-Logik für Buttons).
Future<void> toggleDownload(
    BuildContext context, WidgetRef ref, PlayItem item, DownloadTask? task) async {
  final c = ref.read(downloadsProvider.notifier);
  final profileId = ref.read(activeProfileIdProvider);
  if (profileId == null) return;
  if (task == null) {
    if (!await chooseDownloadTarget(context, ref, series: item.kind == ContentKind.episode)) return;
    c.enqueue(DownloadTask.fromPlayItem(profileId, item));
  } else if (task.isActive) {
    c.pause(task);
  } else if (!task.isDone) {
    c.resume(task);
  } else {
    await _recheckDone(context, ref, item, task);
  }
}

/// Gilt als „heruntergeladen“: Prüft, ob die Datei noch da ist. Wurde sie gelöscht, wird der
/// Download wieder möglich und startet gleich neu.
Future<void> _recheckDone(
    BuildContext context, WidgetRef ref, PlayItem item, DownloadTask task) async {
  final removed = await ref.read(downloadsProvider.notifier).pruneMissing(only: [task]);
  if (!context.mounted) return;
  if (removed == 0) {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Schon heruntergeladen')));
    return;
  }
  await toggleDownload(context, ref, item, null);
}

/// Fragt vor einem neuen Download, ob er lokal oder aufs NAS soll. Ohne eingerichtetes NAS
/// oder bei „Nicht mehr fragen“ geht es sofort weiter. Der NAS-Ordner kommt aus den
/// Speicherort-Einstellungen. Gibt false zurück, wenn abgebrochen wurde.
Future<bool> chooseDownloadTarget(BuildContext context, WidgetRef ref, {required bool series}) async {
  final servers = ref.read(nasServersProvider);
  final c = ref.read(downloadsProvider.notifier);
  if (servers.isEmpty || !c.askTarget) return true;
  final folder = (series ? c.nasSeriesFolder : c.nasMovieFolder)
      .replaceAll('\\', '/')
      .replaceAll(RegExp(r'^/+|/+$'), '');
  var remember = false;
  final choice = await showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: const Text('Wohin herunterladen?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                HubChip(
                  icon: Icons.smartphone_rounded,
                  label: 'Dieses Gerät',
                  selected: c.target == 'local',
                  big: true,
                  autofocus: c.target == 'local' || !servers.any((s) => s.id == c.target),
                  onPressed: () => Navigator.pop(ctx, 'local'),
                ),
                for (final s in servers)
                  HubChip(
                    icon: Icons.dns_rounded,
                    label: s.label,
                    selected: c.target == s.id,
                    big: true,
                    autofocus: c.target == s.id,
                    onPressed: () => Navigator.pop(ctx, s.id),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              'Auf dem NAS: ${folder.isEmpty ? 'Hauptordner' : folder}'
              '${series ? ' (je Serie ein Unterordner)' : ''}\n'
              'Den Ordner änderst du über das Ordner-Symbol bei den Downloads.',
              style: const TextStyle(color: RaphlexColors.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 14),
            HubChip(
              icon: remember ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded,
              label: 'Auswahl merken, nicht mehr fragen',
              selected: remember,
              onPressed: () => setState(() => remember = !remember),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Abbrechen')),
        ],
      ),
    ),
  );
  if (choice == null) return false;
  await c.setTarget(choice);
  if (remember) await c.setAskTarget(false);
  return true;
}

String downloadLabel(DownloadTask? t) {
  if (t == null) return 'Herunterladen';
  switch (t.status) {
    case DownloadStatus.done:
      return 'Heruntergeladen';
    case DownloadStatus.queued:
      return 'Wartet …';
    case DownloadStatus.running:
      final p = t.progress;
      return p == null ? 'Lädt ${formatBytes(t.received)}' : 'Lädt ${(p * 100).round()} %';
    case DownloadStatus.paused:
      return 'Fortsetzen';
    case DownloadStatus.failed:
      return 'Erneut versuchen';
  }
}

IconData downloadIcon(DownloadTask? t) => switch (t?.status) {
      null => Icons.download_rounded,
      DownloadStatus.done => Icons.download_done_rounded,
      DownloadStatus.queued || DownloadStatus.running => Icons.pause_rounded,
      DownloadStatus.paused => Icons.play_arrow_rounded,
      DownloadStatus.failed => Icons.refresh_rounded,
    };

/// Großer Button für die Film-Detailseite.
class DownloadPill extends ConsumerWidget {
  const DownloadPill({super.key, required this.item});

  final PlayItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileId = ref.watch(activeProfileIdProvider);
    // Nur neu zeichnen, wenn sich genau dieser Download ändert (nicht bei jedem anderen).
    final task = ref.watch(
        downloadsProvider.select((l) => l.forItem(profileId, item.kind, item.itemId)));
    // Vor dem Laden den Server fragen, danach ist die Größe bekannt.
    final bytes = task == null ? ref.watch(fileSizeProvider(item.url)).value : task.total;
    final size = bytes != null && bytes > 0 ? ' · ${formatBytes(bytes)}' : '';
    return ActionPill(
      icon: downloadIcon(task),
      label: '${downloadLabel(task)}$size',
      onPressed: () => toggleDownload(context, ref, item, task),
    );
  }
}

/// Lädt alle Episoden einer Staffel herunter; läuft es schon, pausiert er sie.
class SeasonDownloadPill extends ConsumerWidget {
  const SeasonDownloadPill(
      {super.key, required this.season, required this.items, required this.durations});

  final int season;
  final List<PlayItem> items;

  /// Laufzeit je Episode (für die Schätzung der Staffelgröße).
  final List<Duration?> durations;

  /// Nur die erste Folge wird abgefragt, der Rest hochgerechnet: nach Laufzeit,
  /// wenn alle bekannt sind, sonst nach Anzahl.
  int _estimate(int firstBytes) {
    final first = durations.first?.inSeconds ?? 0;
    if (first <= 0 || durations.any((d) => d == null)) return firstBytes * items.length;
    final total = durations.fold(0, (sum, d) => sum + d!.inSeconds);
    return (firstBytes * (total / first)).round();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileId = ref.watch(activeProfileIdProvider);
    final downloads = ref.watch(downloadsProvider);
    final tasks = [for (final i in items) downloads.forItem(profileId, i.kind, i.itemId)];
    final done = tasks.where((t) => t?.isDone == true).length;
    final active = tasks.where((t) => t?.isActive == true).length;
    final complete = done == items.length;
    var size = '';
    if (complete) {
      size = ' · ${formatBytes(tasks.fold(0, (sum, t) => sum + t!.total))}';
    } else if (active == 0) {
      final first = ref.watch(fileSizeProvider(items.first.url)).value;
      if (first != null) size = ' · ca. ${formatBytes(_estimate(first))}';
    }
    return ActionPill(
      icon: complete
          ? Icons.download_done_rounded
          : active > 0
              ? Icons.pause_rounded
              : Icons.download_rounded,
      label: complete
          ? 'Staffel $season heruntergeladen$size'
          : active > 0
              ? 'Staffel $season pausieren ($done/${items.length})'
              : 'Staffel $season herunterladen$size',
      onPressed: profileId == null
          ? null
          : () async {
              if (complete) {
                // Alles „heruntergeladen“: prüfen, ob die Dateien noch da sind.
                final removed = await ref
                    .read(downloadsProvider.notifier)
                    .pruneMissing(only: [for (final t in tasks) ?t]);
                if (removed == 0 && context.mounted) {
                  ScaffoldMessenger.of(context)
                      .showSnackBar(const SnackBar(content: Text('Schon heruntergeladen')));
                }
                return;
              }
              final c = ref.read(downloadsProvider.notifier);
              final wanted = [for (final i in items) DownloadTask.fromPlayItem(profileId, i)];
              if (active > 0) {
                c.pauseAll({for (final t in wanted) t.key});
              } else {
                if (!await chooseDownloadTarget(context, ref, series: true)) return;
                c.enqueueAll(wanted);
              }
            },
    );
  }
}

/// Kompakter Download-Knopf (Episodenliste).
class DownloadIconButton extends ConsumerWidget {
  const DownloadIconButton({super.key, required this.item});

  final PlayItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileId = ref.watch(activeProfileIdProvider);
    // Nur neu zeichnen, wenn sich genau dieser Download ändert (nicht bei jedem anderen).
    final task = ref.watch(
        downloadsProvider.select((l) => l.forItem(profileId, item.kind, item.itemId)));
    final p = task?.status == DownloadStatus.running ? task!.progress : null;
    // Größe: beim fertigen/laufenden Download bekannt, sonst beim Server erfragen.
    final bytes = task != null && task.total > 0 ? task.total : ref.watch(fileSizeProvider(item.url)).value;
    final button = Tooltip(
      message: downloadLabel(task),
      child: Focusable(
        borderRadius: BorderRadius.circular(24),
        focusScale: 1.12,
        onPressed: () => toggleDownload(context, ref, item, task),
        child: SizedBox(
          width: 44,
          height: 44,
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (task?.isActive == true)
                SizedBox(
                  width: 36,
                  height: 36,
                  child: CircularProgressIndicator(
                    value: p,
                    strokeWidth: 3,
                    color: RaphlexColors.accent,
                    backgroundColor: Colors.white12,
                  ),
                ),
              Icon(
                downloadIcon(task),
                size: 22,
                color: task?.isDone == true ? RaphlexColors.success : Colors.white,
              ),
            ],
          ),
        ),
      ),
    );
    if (bytes == null || bytes <= 0) return button;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(formatBytes(bytes),
            style: const TextStyle(color: RaphlexColors.textSecondary, fontSize: 12)),
        const SizedBox(width: 6),
        button,
      ],
    );
  }
}
