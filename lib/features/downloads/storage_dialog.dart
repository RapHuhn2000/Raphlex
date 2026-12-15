import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../ui/theme/raphlex_theme.dart';
import '../../ui/widgets/hub_chip.dart';
import '../nas/nas_folder_dialog.dart';
import '../nas/nas_server.dart';
import '../nas/nas_service.dart';
import '../../ui/widgets/common.dart';
import '../recordings/recordings.dart';
import 'download_manager.dart';

/// Symbolknopf für die Kopfzeile: öffnet die Speicherort-Einstellungen.
class StorageButton extends StatelessWidget {
  const StorageButton({super.key});

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: 'Speicherort',
        icon: const Icon(Icons.folder_special_rounded),
        onPressed: () => showDialog<void>(
          context: context,
          builder: (_) => const StorageDialog(),
        ),
      );
}

/// Zeigt den freien Speicher einer NAS-Freigabe („Frei: 1,2 TB von 3,6 TB“).
class NasFreeSpaceText extends ConsumerWidget {
  const NasFreeSpaceText(this.serverId, {super.key});

  final String serverId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = ref.watch(nasFreeSpaceProvider(serverId)).value;
    if (v == null) return const SizedBox.shrink();
    return Text(
      'Frei: ${formatBytes(v.free)} von ${formatBytes(v.total)}',
      style: const TextStyle(color: RaphlexColors.textSecondary, fontSize: 13),
    );
  }
}

/// Wohin neue Downloads und Aufnahmen gespeichert werden (Gerät oder NAS-Ordner).
class StorageDialog extends ConsumerWidget {
  const StorageDialog({super.key});

  static String _short(String p) {
    final clean = p.replaceAll('\\', '/').replaceAll(RegExp(r'^/+|/+$'), '');
    return clean.isEmpty ? 'Hauptordner' : clean;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final servers = ref.watch(nasServersProvider);
    ref.watch(downloadsProvider);
    ref.watch(recordingsProvider);
    final dl = ref.read(downloadsProvider.notifier);
    final rec = ref.read(recordingsProvider.notifier);

    NasServer? find(String id) => servers.where((s) => s.id == id).firstOrNull;

    Widget targets(String current, Future<void> Function(String) set) => Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            HubChip(
              icon: Icons.smartphone_rounded,
              label: 'Dieses Gerät',
              selected: current == 'local',
              onPressed: () => set('local'),
            ),
            for (final s in servers)
              HubChip(
                icon: Icons.dns_rounded,
                label: s.label,
                selected: current == s.id,
                onPressed: () => set(s.id),
              ),
          ],
        );

    Widget folderButton(String label, String path, NasServer server, Future<void> Function(String) save) =>
        OutlinedButton.icon(
          onPressed: () async {
            final value = await pickNasFolder(context, server, initial: path);
            if (value != null) await save(value);
          },
          icon: const Icon(Icons.folder_rounded),
          label: Text('$label: ${_short(path)}'),
        );

    Widget heading(String text) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(text, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        );

    final dlServer = find(dl.target);
    final recServer = find(rec.target);

    return AlertDialog(
      title: const Text('Speicherort'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              heading('Downloads speichern auf'),
              targets(dl.target, dl.setTarget),
              if (dlServer != null) ...[
                const SizedBox(height: 6),
                NasFreeSpaceText(dlServer.id),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    folderButton('Filme', dl.nasMovieFolder, dlServer,
                        (v) => dl.setNasFolder(series: false, folder: v)),
                    folderButton('Serien', dl.nasSeriesFolder, dlServer,
                        (v) => dl.setNasFolder(series: true, folder: v)),
                  ],
                ),
              ],
              if (servers.isNotEmpty) ...[
                const SizedBox(height: 10),
                HubChip(
                  icon: dl.askTarget ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded,
                  label: 'Beim Herunterladen fragen',
                  selected: dl.askTarget,
                  onPressed: () => dl.setAskTarget(!dl.askTarget),
                ),
              ],
              const SizedBox(height: 22),
              heading('Aufnahmen speichern auf'),
              targets(rec.target, (t) => rec.setTarget(t)),
              if (recServer != null) ...[
                const SizedBox(height: 6),
                NasFreeSpaceText(recServer.id),
                const SizedBox(height: 10),
                folderButton('Aufnahmen', rec.nasFolder, recServer,
                    (v) => rec.setTarget(rec.target, nasFolder: v.trim())),
              ],
              if (servers.isEmpty) ...[
                const SizedBox(height: 16),
                const Text(
                  'Noch kein NAS eingerichtet. Unter „NAS“ lässt es sich hinzufügen.',
                  style: TextStyle(color: RaphlexColors.textSecondary),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        FilledButton(autofocus: true, onPressed: () => Navigator.pop(context), child: const Text('Fertig')),
      ],
    );
  }
}
