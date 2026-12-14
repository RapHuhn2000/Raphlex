import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/providers.dart';
import '../../ui/nav.dart';
import '../../ui/theme/raphlex_theme.dart';
import '../../ui/widgets/common.dart';
import '../../ui/widgets/filter_field.dart';
import '../../ui/widgets/focusable.dart';
import '../../ui/widgets/net_image.dart';
import '../nas/nas_screen.dart';
import '../player/play_item.dart';
import '../player/player_screen.dart';
import '../recordings/recordings_screen.dart';
import 'download_manager.dart';
import 'download_widgets.dart';

/// Übersicht aller Downloads des aktiven Profils, inkl. Offline-Wiedergabe.
class DownloadsScreen extends ConsumerStatefulWidget {
  const DownloadsScreen({super.key});

  @override
  ConsumerState<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends ConsumerState<DownloadsScreen> {
  String _query = '';

  void _play(BuildContext context, DownloadTask t) {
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

  Future<void> _confirmRemove(BuildContext context, DownloadTask t) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Download löschen?'),
        content: Text(
          '„${t.title}${t.subtitle != null ? ' · ${t.subtitle}' : ''}“ wird vom Gerät entfernt.',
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

  @override
  Widget build(BuildContext context) {
    final profileId = ref.watch(activeProfileIdProvider);
    final mine = ref.watch(downloadsProvider).where((t) => t.profileId == profileId).toList();
    final all = mine.where((t) => matchesFilter('${t.title} ${t.subtitle ?? ''}', _query)).toList()
      ..sort((a, b) => (b.addedAt ?? DateTime(0)).compareTo(a.addedAt ?? DateTime(0)));
    final used = mine.where((t) => t.isDone).fold<int>(0, (a, t) => a + t.total);

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PageHeader(
              title: 'Downloads',
              actions: [
                if (used > 0)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Text(
                      '${formatBytes(used)} belegt',
                      style: const TextStyle(color: RaphlexColors.textSecondary),
                    ),
                  ),
                if (mine.length > 3 && MediaQuery.sizeOf(context).width >= 700)
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: FilterField(
                      hint: 'Downloads durchsuchen …',
                      width: 260,
                      onChanged: (v) => setState(() => _query = v),
                    ),
                  ),
                OutlinedButton.icon(
                  onPressed: () => pushPage(context, const RecordingsScreen()),
                  icon: const Icon(Icons.fiber_manual_record_rounded),
                  label: const Text('Aufnahmen'),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  autofocus: mine.isEmpty,
                  onPressed: () => pushPage(context, const NasScreen()),
                  icon: const Icon(Icons.dns_rounded),
                  label: const Text('NAS'),
                ),
              ],
            ),
            if (mine.length > 3 && MediaQuery.sizeOf(context).width < 700)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                child: FilterField(
                  hint: 'Downloads durchsuchen …',
                  width: double.infinity,
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
            Expanded(
              child: all.isEmpty && mine.isNotEmpty
                  ? const MessageView(icon: Icons.search_off_rounded, message: 'Keine Treffer.')
                  : all.isEmpty
                  ? const MessageView(
                      icon: Icons.download_for_offline_outlined,
                      message: 'Noch keine Downloads.\nBei Filmen und Serien-Folgen auf „Herunterladen“ tippen, um sie offline anzusehen.\nVideos vom eigenen NAS findest du oben unter „NAS“.',
                    )
                  : FocusTraversalGroup(
                      child: ListView.separated(
                        padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                        itemCount: all.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 12),
                        itemBuilder: (context, i) {
                          final t = all[i];
                          return _DownloadRow(
                            task: t,
                            autofocus: i == 0,
                            onPlay: t.isDone ? () => _play(context, t) : null,
                            onToggle: t.isDone
                                ? null
                                : () => t.isActive
                                      ? ref.read(downloadsProvider.notifier).pause(t)
                                      : ref.read(downloadsProvider.notifier).resume(t),
                            onRemove: () => _confirmRemove(context, t),
                          );
                        },
                      ),
                    ),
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
    this.autofocus = false,
  });

  final DownloadTask task;
  final VoidCallback? onPlay;
  final VoidCallback? onToggle;
  final VoidCallback onRemove;
  final bool autofocus;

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
      autofocus: autofocus,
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
