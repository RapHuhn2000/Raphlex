import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../downloads/download_manager.dart';
import 'nas_library_store.dart';
import 'nas_server.dart';
import 'nas_service.dart';

const _videoTypes = ['mkv', 'mp4', 'avi', 'mov', 'm4v', 'ts', 'wmv', 'webm', 'mpg', 'mpeg', 'flv'];
const _chunk = 4 * 1024 * 1024;

/// Lässt den Nutzer Videodateien wählen und legt sie im Film- oder Serienordner des NAS ab.
/// Bestehende Dateien werden nie überschrieben. Danach wird die Mediathek neu eingelesen,
/// damit die neuen Titel gleich erscheinen.
Future<void> uploadToNas(BuildContext context, WidgetRef ref, NasServer server,
    {required bool series}) async {
  final messenger = ScaffoldMessenger.of(context);
  void say(String text) => messenger.showSnackBar(SnackBar(content: Text(text)));

  final List<PlatformFile> files;
  try {
    files = await FilePicker.pickFiles(
      dialogTitle: series ? 'Serien-Dateien wählen' : 'Filme wählen',
      type: FileType.custom,
      allowedExtensions: _videoTypes,
      allowMultiple: true,
    );
  } catch (e) {
    say('Dateiauswahl nicht möglich: $e');
    return;
  }
  if (files.isEmpty || !context.mounted) return;

  final ctl = ref.read(downloadsProvider.notifier);
  final folder = (series ? ctl.nasSeriesFolder : ctl.nasMovieFolder)
      .replaceAll('\\', '/')
      .replaceAll(RegExp(r'^/+|/+$'), '');
  final progress = ValueNotifier<String>('Starte …');
  final fraction = ValueNotifier<double?>(null);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
        title: const Text('Hochladen aufs NAS'),
        content: ValueListenableBuilder<String>(
          valueListenable: progress,
          builder: (_, text, _) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(text),
              const SizedBox(height: 12),
              ValueListenableBuilder<double?>(
                valueListenable: fraction,
                builder: (_, v, _) => LinearProgressIndicator(value: v),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  var done = 0;
  final skipped = <String>[];
  final failed = <String>[];
  try {
    final pool = await ref.read(nasServiceProvider).pool(server);
    if (folder.isNotEmpty) await pool.mkdir(folder, recursive: true);
    for (var i = 0; i < files.length; i++) {
      final f = files[i];
      final name = f.name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      final path = folder.isEmpty ? name : '$folder/$name';
      progress.value = 'Datei ${i + 1} von ${files.length}: $name';
      fraction.value = null;
      var created = false;
      try {
        if (await pool.exists(path)) {
          skipped.add(name);
          continue;
        }
        final total = await f.length() ?? 0;
        final handle = await pool.openFileWrite(path, truncate: true);
        created = true;
        var offset = 0;
        try {
          final buf = BytesBuilder(copy: false);
          Future<void> flush() async {
            if (buf.isEmpty) return;
            final data = buf.takeBytes();
            await pool.writeToHandle(handle, data, offset: offset);
            offset += data.length;
            if (total > 0) fraction.value = (offset / total).clamp(0.0, 1.0);
          }

          await for (final part in f.readAsByteStream()) {
            buf.add(part);
            if (buf.length >= _chunk) await flush();
          }
          await flush();
        } finally {
          await pool.closeHandle(handle);
        }
        done++;
      } catch (_) {
        failed.add(name);
        // Nur die selbst angelegte, halb geschriebene Datei entfernen.
        if (created) {
          try {
            await pool.deleteFile(path);
          } catch (_) {}
        }
      }
    }
  } catch (e) {
    failed.add(nasErrorText(e));
  }
  if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
  progress.dispose();
  fraction.dispose();

  final parts = [
    if (done > 0) '$done hochgeladen',
    if (skipped.isNotEmpty) '${skipped.length} gab es schon',
    if (failed.isNotEmpty) '${failed.length} fehlgeschlagen',
  ];
  say(parts.isEmpty ? 'Nichts hochgeladen' : parts.join(', '));
  if (done > 0) await ref.read(nasScanProvider.notifier).scan(server);
}
