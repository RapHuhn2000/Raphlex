import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/providers.dart';
import '../../ui/theme/raphlex_theme.dart';
import '../../ui/widgets/common.dart';
import '../../ui/widgets/detail_scaffold.dart';
import '../../ui/widgets/focusable.dart';
import '../player/play_item.dart';
import 'download_manager.dart';

/// Startet/pausiert/setzt einen Download für [item] fort (Toggle-Logik für Buttons).
void toggleDownload(WidgetRef ref, PlayItem item, DownloadTask? task) {
  final c = ref.read(downloadsProvider.notifier);
  final profileId = ref.read(activeProfileIdProvider);
  if (profileId == null) return;
  if (task == null) {
    c.enqueue(DownloadTask.fromPlayItem(profileId, item));
  } else if (task.isActive) {
    c.pause(task);
  } else if (!task.isDone) {
    c.resume(task);
  }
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
    final task = ref.watch(downloadsProvider).forItem(profileId, item.kind, item.itemId);
    // Vor dem Laden den Server fragen, danach ist die Größe bekannt.
    final bytes = task == null ? ref.watch(fileSizeProvider(item.url)).value : task.total;
    final size = bytes != null && bytes > 0 ? ' · ${formatBytes(bytes)}' : '';
    return ActionPill(
      icon: downloadIcon(task),
      label: '${downloadLabel(task)}$size',
      onPressed: task?.isDone == true ? null : () => toggleDownload(ref, item, task),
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
      onPressed: complete || profileId == null
          ? null
          : () {
              final c = ref.read(downloadsProvider.notifier);
              final wanted = [for (final i in items) DownloadTask.fromPlayItem(profileId, i)];
              if (active > 0) {
                c.pauseAll({for (final t in wanted) t.key});
              } else {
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
    final task = ref.watch(downloadsProvider).forItem(profileId, item.kind, item.itemId);
    final p = task?.status == DownloadStatus.running ? task!.progress : null;
    return Tooltip(
      message: downloadLabel(task),
      child: Focusable(
        borderRadius: BorderRadius.circular(24),
        focusScale: 1.12,
        onPressed: task?.isDone == true ? null : () => toggleDownload(ref, item, task),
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
  }
}
