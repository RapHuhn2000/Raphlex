import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/db/database.dart';
import '../../state/providers.dart';
import '../../ui/nav.dart';
import '../../ui/theme/raphlex_theme.dart';
import '../../ui/widgets/common.dart';
import '../../ui/widgets/filter_field.dart';
import '../../ui/widgets/focusable.dart';
import '../../ui/widgets/hub_chip.dart';
import '../../ui/widgets/net_image.dart';
import '../downloads/storage_dialog.dart';
import '../nas/nas_server.dart';
import '../nas/nas_service.dart';
import '../player/play_item.dart';
import '../player/player_screen.dart';
import 'record_now_dialog.dart';
import 'recordings.dart';

/// Sendung aus dem TV-Guide zur Aufnahme vormerken.
Future<void> scheduleRecording(
  BuildContext context,
  WidgetRef ref,
  LiveChannelRow channel,
  EpgProgramRow program,
) async {
  final profileId = ref.read(activeProfileIdProvider);
  if (profileId == null) return;
  if (!await confirmEnoughSpace(context, ref, program.stop.difference(program.start)) ||
      !context.mounted) {
    return;
  }
  final ctrl = ref.read(recordingsProvider.notifier);
  final added = ctrl.schedule(
    profileId: profileId,
    streamId: channel.streamId,
    channelName: channel.name,
    title: program.title,
    start: program.start,
    stop: program.stop,
    poster: channel.icon,
  );
  if (!context.mounted) return;
  final where = recordingTargetLabel(ref, ctrl.target);
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(added
        ? 'Aufnahme vorgemerkt: ${program.title} (${formatTime(program.start)}), Ziel: $where'
        : 'Diese Sendung ist schon vorgemerkt.'),
  ));
}

String recordingTargetLabel(WidgetRef ref, String target) {
  if (target == 'local') return 'dieses Gerät';
  final s = ref.read(nasServersProvider).where((s) => s.id == target).firstOrNull;
  return s == null ? 'NAS (nicht mehr vorhanden)' : 'NAS „${s.name}“';
}

/// Wiedergabestand je Aufnahme (Eintrags-ID → Stand), zum Anzeigen von „Weiter bei …“.
final _recProgressProvider =
    FutureProvider.autoDispose<Map<String, WatchProgressRow>>((ref) async {
  final profileId = ref.watch(activeProfileIdProvider);
  if (profileId == null) return const {};
  final rows = await ref.watch(databaseProvider).recordingProgress(profileId);
  return {for (final r in rows) r.itemId: r};
});

/// Übersicht der geplanten, laufenden und fertigen Aufnahmen.
class RecordingsScreen extends StatelessWidget {
  const RecordingsScreen({super.key});

  @override
  Widget build(BuildContext context) => const Scaffold(
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(title: 'Aufnahmen', actions: [StorageButton()]),
              Expanded(child: RecordingsBody()),
            ],
          ),
        ),
      );
}

/// Inhalt der Aufnahmen-Seite; [nas] filtert auf Aufnahmen auf dem NAS (true),
/// auf diesem Gerät (false) oder zeigt alle (null).
class RecordingsBody extends ConsumerStatefulWidget {
  const RecordingsBody({super.key, this.nas});

  final bool? nas;

  @override
  ConsumerState<RecordingsBody> createState() => _RecordingsBodyState();
}

class _RecordingsBodyState extends ConsumerState<RecordingsBody> {
  String _query = '';
  RecordingStatus? _status; // null = alle

  /// Spielt eine fertige Aufnahme ab (lokale Datei oder Datei auf dem NAS);
  /// bei mehreren Teilen (Verbindungsabbruch) als Wiedergabeliste.
  Future<void> _play(Recording r) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final items = <PlayItem>[];
      final server = r.target == 'local'
          ? null
          : ref.read(nasServersProvider).where((s) => s.id == r.target).firstOrNull;
      if (r.target != 'local' && server == null) throw StateError('NAS nicht mehr eingerichtet');
      for (var i = 0; i < r.files.length; i++) {
        final file = r.files[i];
        String url;
        if (server == null) {
          url = Uri.file(file).toString();
        } else {
          final prefix = '${server.name}/';
          final path = (file.startsWith(prefix) ? file.substring(prefix.length) : file)
              .replaceAll('\\', '/')
              .replaceAll(RegExp(r'^/+'), '');
          url = await ref.read(nasServiceProvider).streamUrl(server, path);
        }
        items.add(PlayItem(
          url: url,
          title: r.title,
          subtitle: r.files.length > 1 ? 'Teil ${i + 1} von ${r.files.length}' : r.channelName,
          kind: ContentKind.movie,
          itemId: 'rec-${r.id}-$i',
          poster: r.poster,
          extension: 'ts',
        ));
      }
      if (!mounted) return;
      await pushPage(context, PlayerScreen(queue: PlayQueue(items, 0)));
      if (mounted) ref.invalidate(_recProgressProvider);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Aufnahme lässt sich nicht öffnen: ${recordingErrorText(e)}')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final nas = widget.nas;
    final all = ref.watch(recordingsProvider);
    final byTarget = nas == null ? all : [for (final r in all) if ((r.target != 'local') == nas) r];
    final list = [
      for (final r in byTarget)
        if ((_status == null || r.status == _status) &&
            matchesFilter('${r.title} ${r.channelName}', _query))
          r
    ];
    final ctrl = ref.read(recordingsProvider.notifier);
    final watched = ref.watch(_recProgressProvider).value ?? const <String, WatchProgressRow>{};
    final hasFinished = list.any((r) => !r.isActive);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 10),
          child: FilterField(
            hint: 'Aufnahmen durchsuchen …',
            width: double.infinity,
            onChanged: (v) => setState(() => _query = v),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
          child: FocusTraversalGroup(
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.icon(
                  onPressed: () => newRecordingMenu(context, ref),
                  icon: const Icon(Icons.fiber_manual_record_rounded, color: Colors.redAccent),
                  label: const Text('Neue Aufnahme'),
                ),
                for (final (status, label) in const <(RecordingStatus?, String)>[
                  (null, 'Alle'),
                  (RecordingStatus.scheduled, 'Geplant'),
                  (RecordingStatus.recording, 'Läuft'),
                  (RecordingStatus.done, 'Fertig'),
                ])
                  HubChip(
                    label: label,
                    selected: _status == status,
                    onPressed: () => setState(() => _status = status),
                  ),
                if (hasFinished)
                  OutlinedButton.icon(
                    onPressed: ctrl.clearFinished,
                    icon: const Icon(Icons.cleaning_services_rounded),
                    label: const Text('Erledigte entfernen'),
                  ),
              ],
            ),
          ),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(24, 0, 24, 12),
          child: Text(
            'Vormerken: im TV-Guide eine Sendung lange drücken und „Aufnehmen“ wählen. '
            'Die App muss zur Sendezeit laufen (auch im Hintergrund).',
            style: TextStyle(color: RaphlexColors.textSecondary, fontSize: 13),
          ),
        ),
        Expanded(
          child: list.isEmpty
              ? MessageView(
                  icon: Icons.fiber_manual_record_outlined,
                  message: byTarget.isEmpty
                      ? 'Noch keine Aufnahmen.\nTippe oben auf „Neue Aufnahme“ oder im Live-Player auf „Aufnehmen“.'
                      : 'Keine Treffer.',
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                  itemCount: list.length,
                  itemBuilder: (context, i) => _RecordingRow(
                    recording: list[i],
                    autofocus: i == 0,
                    targetLabel: recordingTargetLabel(ref, list[i].target),
                    watched: watched['rec-${list[i].id}-0'],
                    onPlay: list[i].status == RecordingStatus.done && list[i].files.isNotEmpty
                        ? () => _play(list[i])
                        : null,
                    onCancel: () => ctrl.cancel(list[i].id),
                    onRemove: () => ctrl.remove(list[i].id),
                  ),
                ),
        ),
      ],
    );
  }
}

/// Wie weit die Sendezeit einer laufenden Aufnahme schon ist (0 bis 1).
double? _timeRatio(Recording r) {
  final total = r.stop.difference(r.start).inSeconds;
  if (total <= 0) return null;
  return (DateTime.now().difference(r.start).inSeconds / total).clamp(0.0, 1.0);
}

String _clock(Duration d) {
  String two(int v) => v.toString().padLeft(2, '0');
  final h = d.inHours;
  return h > 0 ? '$h:${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}' : '${two(d.inMinutes)}:${two(d.inSeconds % 60)}';
}

class _RecordingRow extends StatelessWidget {
  const _RecordingRow({
    required this.recording,
    required this.targetLabel,
    required this.onCancel,
    required this.onRemove,
    this.onPlay,
    this.watched,
    this.autofocus = false,
  });

  final VoidCallback? onPlay;

  /// Bisheriger Wiedergabestand (nur fertige Aufnahmen).
  final WatchProgressRow? watched;

  final Recording recording;
  final String targetLabel;
  final VoidCallback onCancel;
  final VoidCallback onRemove;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final r = recording;
    final (icon, color, status) = switch (r.status) {
      RecordingStatus.scheduled => (Icons.schedule_rounded, RaphlexColors.textSecondary, 'Geplant'),
      RecordingStatus.recording => (
          Icons.fiber_manual_record_rounded,
          Colors.redAccent,
          'Nimmt auf · ${formatBytes(r.bytes)}'
        ),
      RecordingStatus.done => (
          Icons.check_circle_rounded,
          Colors.greenAccent,
          'Fertig · ${formatBytes(r.bytes)}'
        ),
      RecordingStatus.failed => (
          Icons.error_outline_rounded,
          Colors.orangeAccent,
          'Fehlgeschlagen${r.error != null ? ' · ${r.error}' : ''}'
        ),
      RecordingStatus.cancelled => (Icons.block_rounded, RaphlexColors.textSecondary, 'Abgebrochen'),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Focusable(
        autofocus: autofocus,
        focusScale: 1.01,
        onPressed: r.isActive ? onCancel : (onPlay ?? onRemove),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: RaphlexColors.surface,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              if (r.poster != null && r.poster!.startsWith('http')) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(
                    width: 64,
                    height: 64,
                    child: NetImage(r.poster, cacheWidth: 128, placeholderIcon: Icons.tv_rounded),
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Icon(icon, color: color, size: 28),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(r.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text(
                      '${r.channelName} · ${formatDate(r.start)} ${formatTime(r.start)}–${formatTime(r.stop)} · $targetLabel',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: RaphlexColors.textSecondary),
                    ),
                    const SizedBox(height: 2),
                    Text(status,
                        maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: color)),
                    if (r.status == RecordingStatus.recording) ...[
                      const SizedBox(height: 6),
                      LinearProgressIndicator(value: _timeRatio(r), minHeight: 4),
                    ],
                    if (watched != null && watched!.durationMs > 0 && r.status == RecordingStatus.done) ...[
                      const SizedBox(height: 6),
                      LinearProgressIndicator(
                        value: (watched!.positionMs / watched!.durationMs).clamp(0.0, 1.0),
                        minHeight: 4,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        watched!.positionMs / watched!.durationMs > 0.92
                            ? 'Gesehen'
                            : 'Weiter bei ${_clock(Duration(milliseconds: watched!.positionMs))}',
                        style: const TextStyle(color: RaphlexColors.textSecondary, fontSize: 12),
                      ),
                    ],
                    if (r.note != null)
                      Text(r.note!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.orangeAccent, fontSize: 12)),
                    if (r.files.isNotEmpty)
                      Text(r.files.join('\n'),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: RaphlexColors.textSecondary, fontSize: 12)),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              if (onPlay != null) ...[
                const Icon(Icons.play_circle_fill_rounded, size: 34, color: RaphlexColors.accent),
                const SizedBox(width: 10),
                Focusable(
                  borderRadius: BorderRadius.circular(20),
                  focusScale: 1.12,
                  onPressed: onRemove,
                  child: const Padding(
                    padding: EdgeInsets.all(8),
                    child: Icon(Icons.delete_outline_rounded, color: RaphlexColors.textSecondary),
                  ),
                ),
              ] else
                Text(r.isActive ? 'Abbrechen' : 'Entfernen',
                    style: const TextStyle(color: RaphlexColors.textSecondary)),
            ],
          ),
        ),
      ),
    );
  }
}
