import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../recordings/recordings.dart';
import 'nas_library.dart';
import 'nas_server.dart';
import 'nas_service.dart';

/// Ablageort der eingelesenen Mediathek (pro Server eine JSON-Datei).
/// In Tests überschreibbar.
final nasLibraryDirProvider = Provider<Future<Directory> Function()>(
  (ref) => () async => Directory(p.join((await getApplicationSupportDirectory()).path, 'nas')),
);

Future<File> _file(Ref ref, String serverId) async {
  final dir = await ref.read(nasLibraryDirProvider)();
  return File(p.join(dir.path, 'library_${serverId.replaceAll(RegExp(r'[^\w-]'), '_')}.json'));
}

/// Gespeicherte Mediathek eines Servers (`null` = noch nie eingelesen).
final nasLibraryProvider = FutureProvider.family<NasLibrary?, String>((ref, serverId) async {
  final f = await _file(ref, serverId);
  if (!await f.exists()) return null;
  try {
    return decodeLibrary(await f.readAsString());
  } catch (_) {
    return null;
  }
});

/// Liefert synchron die lokale Stream-URL zu einer Datei auf der Freigabe.
final nasUrlProvider = FutureProvider<String Function(String serverId, String path)>((ref) async {
  final service = ref.watch(nasServiceProvider);
  await service.ready();
  return service.urlFor;
});

class NasScanProgress {
  const NasScanProgress({this.found = 0, this.folder = '', this.error});
  final int found;
  final String folder;
  final String? error;
}

/// Laufende Einlesevorgänge (Server-ID → Fortschritt).
class NasScanController extends Notifier<Map<String, NasScanProgress>> {
  @override
  Map<String, NasScanProgress> build() => const {};

  bool isScanning(String id) => state.containsKey(id) && state[id]!.error == null;

  Future<NasLibrary?> scan(NasServer server) async {
    if (isScanning(server.id)) return null;
    state = {...state, server.id: const NasScanProgress()};
    try {
      final pool = await ref.read(nasServiceProvider).pool(server);
      // Der Aufnahmen-Ordner gehört nicht in die Film-/Serienliste.
      final recFolder = ref
          .read(recordingsProvider.notifier)
          .nasFolder
          .replaceAll('\\', '/')
          .replaceAll(RegExp(r'^/+|/+$'), '')
          .toLowerCase();
      final scanner = NasScanner(
        SmbNasFs(pool),
        skipFolders: {if (recFolder.isNotEmpty) recFolder},
        onProgress: (found, folder) {
          if (!ref.mounted) return;
          state = {...state, server.id: NasScanProgress(found: found, folder: folder)};
        },
      );
      final library = await scanner.scan();
      final f = await _file(ref, server.id);
      await f.parent.create(recursive: true);
      await f.writeAsString(encodeLibrary(library));
      if (!ref.mounted) return library;
      ref.invalidate(nasLibraryProvider(server.id));
      state = {...state}..remove(server.id);
      return library;
    } catch (e) {
      if (ref.mounted) {
        state = {...state, server.id: NasScanProgress(error: nasErrorText(e))};
      }
      return null;
    }
  }

  Future<void> deleteLibrary(String serverId) async {
    final f = await _file(ref, serverId);
    if (await f.exists()) await f.delete();
    ref.invalidate(nasLibraryProvider(serverId));
  }
}

final nasScanProvider =
    NotifierProvider<NasScanController, Map<String, NasScanProgress>>(NasScanController.new);
