import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/db/database.dart';
import '../../state/providers.dart';
import '../../ui/theme/raphlex_theme.dart';
import '../../ui/widgets/common.dart';
import '../../ui/widgets/focusable.dart';
import '../../ui/widgets/hub_chip.dart';
import '../nas/nas_server.dart';
import 'recordings.dart';
import '../../ui/widgets/tv_text_gate.dart';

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
              PageHeader(title: 'Aufnahmen'),
              Expanded(child: RecordingsBody()),
            ],
          ),
        ),
      );
}

/// Inhalt der Aufnahmen-Seite; [nas] filtert auf Aufnahmen auf dem NAS (true),
/// auf diesem Gerät (false) oder zeigt alle (null).
class RecordingsBody extends ConsumerWidget {
  const RecordingsBody({super.key, this.nas});

  final bool? nas;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(recordingsProvider);
    final list = nas == null ? all : [for (final r in all) if ((r.target != 'local') == nas) r];
    final ctrl = ref.read(recordingsProvider.notifier);
    final servers = ref.watch(nasServersProvider);
    final target = ctrl.target;
    final hasFinished = list.any((r) => !r.isActive);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('Neue Aufnahmen speichern auf:',
                  style: TextStyle(color: RaphlexColors.textSecondary)),
              HubChip(
                icon: Icons.smartphone_rounded,
                label: 'Dieses Gerät',
                selected: target == 'local',
                onPressed: () => ctrl.setTarget('local'),
              ),
              for (final s in servers)
                HubChip(
                  icon: Icons.dns_rounded,
                  label: s.label,
                  selected: target == s.id,
                  onPressed: () => ctrl.setTarget(s.id),
                ),
              if (target != 'local')
                OutlinedButton.icon(
                  onPressed: () => _editFolder(context, ctrl),
                  icon: const Icon(Icons.folder_rounded),
                  label: Text('Ordner: ${ctrl.nasFolder}'),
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
              ? const MessageView(
                  icon: Icons.fiber_manual_record_outlined,
                  message: 'Noch keine Aufnahmen vorgemerkt.',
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

  Future<void> _editFolder(BuildContext context, RecordingsController ctrl) async {
    final controller = TextEditingController(text: ctrl.nasFolder);
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Ordner auf dem NAS'),
        content: TvTextGate(autofocus: true, child: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'z. B. Aufnahmen oder Videos/TV'),
          onSubmitted: (v) => Navigator.pop(context, v),
        )),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen')),
          FilledButton(
              onPressed: () => Navigator.pop(context, controller.text), child: const Text('Speichern')),
        ],
      ),
    );
    if (value != null) await ctrl.setTarget(ctrl.target, nasFolder: value.trim());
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
