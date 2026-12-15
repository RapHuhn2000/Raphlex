import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../nas/nas_server.dart';
import '../settings/settings_screen.dart';
import 'download_manager.dart';
import 'storage_dialog.dart';
import '../../ui/widgets/tv_text_gate.dart';

final _downloadDirProvider = FutureProvider.autoDispose<String>((ref) {
  ref.watch(downloadsProvider);
  return ref.read(downloadsProvider.notifier).currentDirectory();
});

/// Einstellung „Download-Ordner“ mit Auswahl (Standard, Filme-Ordner, Ordner wählen, Pfad eingeben).
class DownloadFolderTile extends ConsumerWidget {
  const DownloadFolderTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dir = ref.watch(_downloadDirProvider).value;
    final ctl = ref.read(downloadsProvider.notifier);
    final custom = ctl.customDirectory != null;
    final nas = ref.watch(nasServersProvider).where((s) => s.id == ctl.target).firstOrNull;
    return SettingsTile(
      icon: Icons.folder_open_rounded,
      title: 'Download-Ordner',
      subtitle: nas != null
          ? 'NAS ${nas.label} · Filme: ${ctl.nasMovieFolder}'
          : dir == null
              ? '…'
              : '${custom ? '' : 'Standard · '}$dir',
      onPressed: () => _choose(context, ref),
    );
  }

  Future<void> _choose(BuildContext context, WidgetRef ref) async {
    final ctl = ref.read(downloadsProvider.notifier);
    final movies = publicMoviesDirectory();
    final hasNas = ref.read(nasServersProvider).isNotEmpty;
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Download-Ordner'),
        children: [
          if (hasNas)
            _option(ctx, 'nas', Icons.dns_rounded, 'Auf dem NAS speichern …',
                'NAS und Ordner für Filme und Serien wählen'),
          _option(ctx, 'default', Icons.home_rounded, 'Standard', 'App-Speicher, keine Berechtigung nötig'),
          if (movies != null)
            _option(ctx, 'movies', Icons.movie_rounded, 'Filme-Ordner', movies),
          if (!Platform.isAndroid)
            _option(ctx, 'pick', Icons.folder_rounded, 'Ordner wählen …', 'Im Dateimanager auswählen'),
          _option(ctx, 'manual', Icons.edit_rounded, 'Pfad eingeben …', 'z. B. Speicherkarte oder Netzlaufwerk'),
        ],
      ),
    );
    if (choice == null || !context.mounted) return;
    String? path;
    switch (choice) {
      case 'nas':
        await showDialog<void>(context: context, builder: (_) => const StorageDialog());
        return;
      case 'default':
        await ctl.setCustomDirectory(null);
        await ctl.setTarget('local');
        if (context.mounted) _toast(context, 'Standard-Ordner wird verwendet');
        return;
      case 'movies':
        path = movies;
      case 'pick':
        try {
          final uri = await FilePicker.pickDirectory(dialogTitle: 'Download-Ordner wählen');
          if (uri == null) return;
          path = uri.scheme == 'file' || uri.scheme.isEmpty ? uri.toFilePath() : null;
        } catch (_) {
          path = null;
        }
        if (path == null) {
          if (context.mounted) _toast(context, 'Ordner nicht nutzbar – bitte Pfad eingeben');
          return;
        }
      case 'manual':
        final current = await ctl.currentDirectory();
        if (!context.mounted) return;
        path = await _askPath(context, current);
    }
    if (path == null || path.trim().isEmpty || !context.mounted) return;
    final ok = await ctl.setCustomDirectory(path.trim());
    if (ok) await ctl.setTarget('local');
    if (!context.mounted) return;
    _toast(
      context,
      ok
          ? 'Neue Downloads landen in $path'
          : 'In diesen Ordner kann nicht geschrieben werden. Bitte einen anderen wählen.',
    );
  }

  Widget _option(BuildContext ctx, String value, IconData icon, String title, String sub) =>
      SimpleDialogOption(
        onPressed: () => Navigator.pop(ctx, value),
        child: ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(icon),
          title: Text(title),
          subtitle: Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis),
        ),
      );

  Future<String?> _askPath(BuildContext context, String current) {
    final c = TextEditingController(text: current);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Pfad eingeben'),
        content: TvTextGate(autofocus: true, child: TextField(
          controller: c,
          autofocus: true,
          decoration: const InputDecoration(hintText: '/pfad/zum/ordner'),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        )),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Übernehmen')),
        ],
      ),
    );
  }

  void _toast(BuildContext context, String msg) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
}
