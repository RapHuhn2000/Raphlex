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
    return ActionPill(
      icon: downloadIcon(task),
      label: downloadLabel(task),
      onPressed: task?.isDone == true ? null : () => toggleDownload(ref, item, task),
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
