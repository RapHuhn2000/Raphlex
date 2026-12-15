import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/db/database.dart';
import '../../state/providers.dart';
import '../../ui/theme/raphlex_theme.dart';
import '../../ui/widgets/common.dart';
import '../../ui/widgets/filter_field.dart';
import '../../ui/widgets/focusable.dart';
import '../downloads/storage_dialog.dart';
import '../nas/nas_server.dart';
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
  final ctrl = ref.read(recordingsProvider.notifier);
  final added = ctrl.schedule(
    profileId: profileId,
    streamId: channel.streamId,
    channelName: channel.name,
    title: program.title,
    start: program.start,
    stop: program.stop,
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

  @override
  Widget build(BuildContext context) {
    final nas = widget.nas;
    final all = ref.watch(recordingsProvider);
    final byTarget = nas == null ? all : [for (final r in all) if ((r.target != 'local') == nas) r];
    final list = [
      for (final r in byTarget)
        if (matchesFilter('${r.title} ${r.channelName}', _query)) r
    ];
    final ctrl = ref.read(recordingsProvider.notifier);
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
        if (hasFinished)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: ctrl.clearFinished,
                icon: const Icon(Icons.cleaning_services_rounded),
                label: const Text('Erledigte entfernen'),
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
                  message: byTarget.isEmpty ? 'Noch keine Aufnahmen vorgemerkt.' : 'Keine Treffer.',
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                  itemCount: list.length,
                  itemBuilder: (context, i) => _RecordingRow(
                    recording: list[i],
                    autofocus: i == 0,
                    targetLabel: recordingTargetLabel(ref, list[i].target),
                    onCancel: () => ctrl.cancel(list[i].id),
                    onRemove: () => ctrl.remove(list[i].id),
                  ),
                ),
        ),
      ],
    );
  }
}

class _RecordingRow extends StatelessWidget {
  const _RecordingRow({
    required this.recording,
    required this.targetLabel,
    required this.onCancel,
    required this.onRemove,
    this.autofocus = false,
  });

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
        onPressed: r.isActive ? onCancel : onRemove,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: RaphlexColors.surface,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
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
                    if (r.files.isNotEmpty)
                      Text(r.files.join('\n'),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: RaphlexColors.textSecondary, fontSize: 12)),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Text(r.isActive ? 'Abbrechen' : 'Entfernen',
                  style: const TextStyle(color: RaphlexColors.textSecondary)),
            ],
          ),
        ),
      ),
    );
  }
}
