import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../data/db/database.dart';
import '../../state/providers.dart';
import '../../ui/theme/raphlex_theme.dart';
import '../../ui/widgets/common.dart';
import '../../ui/nav.dart';
import '../../ui/widgets/focusable.dart';
import '../settings/settings_screen.dart';
import 'favorites_editor_screen.dart';
import 'favorites_share_ui.dart';
import 'favorites_transfer.dart';
import '../../ui/widgets/tv_text_gate.dart';

/// Ordner der automatischen Favoriten-Sicherungen (eine Datei pro Profil).
Future<Directory> favoritesBackupDir() async =>
    Directory(p.join((await getApplicationDocumentsDirectory()).path, 'Raphlex', 'Favoriten'));

/// Lädt eine Favoriten-Datei von [url]. Dropbox-Links werden direkt geladen.
Future<String> downloadFavoritesText(String url) async {
  var u = Uri.tryParse(url.trim());
  if (u == null || !(u.isScheme('http') || u.isScheme('https'))) {
    throw const FormatException('Bitte einen Link mit http:// oder https:// eingeben.');
  }
  if (u.host.endsWith('dropbox.com')) {
    u = u.replace(queryParameters: {...u.queryParameters, 'dl': '1'});
  }
  final res = await Dio().getUri<List<int>>(
    u,
    options: Options(responseType: ResponseType.bytes, receiveTimeout: const Duration(seconds: 30)),
  );
  return utf8.decode(res.data ?? const [], allowMalformed: true);
}

String _safe(String s) => s.replaceAll(RegExp(r'[^\w\- ]'), '_').trim();

/// Schreibt still eine Sicherung der Favoriten des Profils (beim App-Start).
Future<void> autoBackupFavorites(AppDatabase db, int profileId) async {
  try {
    final backup = await buildFavoritesBackup(db, profileId);
    if (backup.items.isEmpty && backup.folders.isEmpty) return;
    final dir = await favoritesBackupDir();
    await dir.create(recursive: true);
    final name = _safe(backup.profileName.isEmpty ? 'Profil $profileId' : backup.profileName);
    await File(p.join(dir.path, '$name.json')).writeAsString(backup.encode());
  } catch (_) {
    // Sicherung ist ein Komfort – Fehler nicht stören lassen.
  }
}

/// Favoriten-Ordner verwalten, sichern, wiederherstellen und übertragen.
class FavoritesScreen extends ConsumerWidget {
  const FavoritesScreen({super.key});

  void _toast(BuildContext context, String msg) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

  Future<String?> _askName(BuildContext context, {String initial = '', required String title}) {
    final c = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TvTextGate(autofocus: true, child: TextField(
          controller: c,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'z. B. Sport, Kinder, Nachrichten'),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        )),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Speichern')),
        ],
      ),
    );
  }

  /// Favoritenliste als Datei speichern („herunterladen“).
  Future<void> exportFile(BuildContext context, WidgetRef ref, int profileId) async {
    final backup = await buildFavoritesBackup(ref.read(databaseProvider), profileId);
    if (backup.items.isEmpty) {
      if (context.mounted) _toast(context, 'Noch keine Favoriten zum Sichern.');
      return;
    }
    final name = 'raphlex-favoriten-${_safe(backup.profileName)}.json'.replaceAll(' ', '-');
    try {
      final uri = await FilePicker.saveFile(
        fileName: name,
        bytes: Uint8List.fromList(utf8.encode(backup.encode())),
        mimeType: 'application/json',
        dialogTitle: 'Favoriten sichern',
      );
      if (uri != null && context.mounted) {
        _toast(context, '${backup.items.length} Favoriten gesichert.');
      }
    } catch (e) {
      if (context.mounted) _toast(context, 'Speichern fehlgeschlagen: $e');
    }
  }

  /// Favoritenliste aus Datei, Link oder automatischer Sicherung laden („hochladen“).
  Future<void> importFile(BuildContext context, WidgetRef ref, int profileId) async {
    // Auswahl: automatische Sicherungen der Profile oder eigene Datei.
    final dir = await favoritesBackupDir();
    final auto = await dir.exists()
        ? (await dir
              .list()
              .where((e) => e is File && e.path.endsWith('.json'))
              .cast<File>()
              .toList())
        : <File>[];
    if (!context.mounted) return;
    final choice = await showDialog<Object>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Favoriten einspielen'),
        children: [
          for (final f in auto)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, f),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.history_rounded),
                title: Text(p.basenameWithoutExtension(f.path)),
                subtitle: Text('Automatische Sicherung · ${formatDate(f.lastModifiedSync())}'),
              ),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 'file'),
            child: const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.file_open_rounded),
              title: Text('Datei wählen …'),
              subtitle: Text('z. B. vom NAS oder USB-Stick'),
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 'url'),
            child: const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.link_rounded),
              title: Text('Aus dem Internet laden …'),
              subtitle: Text('Link zur Datei, z. B. Dropbox, OneDrive oder eigener Server'),
            ),
          ),
        ],
      ),
    );
    if (choice == null || !context.mounted) return;
    String text;
    try {
      if (choice is File) {
        text = await choice.readAsString();
      } else if (choice == 'url') {
        final url = await _askUrl(context);
        if (url == null || !context.mounted) return;
        text = await downloadFavoritesText(url);
      } else {
        final files = await FilePicker.pickFiles(
          dialogTitle: 'Favoriten-Datei wählen',
          type: FileType.custom,
          allowedExtensions: const ['json'],
        );
        if (files.isEmpty) return;
        text = utf8.decode(await files.first.readAsBytes(), allowMalformed: true);
      }
      final backup = FavoritesBackup.decode(text);
      final r = await applyFavoritesBackup(ref.read(databaseProvider), profileId, backup);
      if (!context.mounted) return;
      _showResult(context, r);
    } catch (e) {
      if (context.mounted) {
        _toast(context, e is FormatException ? e.message : 'Einspielen fehlgeschlagen: $e');
      }
    }
  }

  Future<String?> _askUrl(BuildContext context) {
    final c = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Favoritenliste aus dem Internet'),
        content: TvTextGate(
          autofocus: true,
          child: TextField(
            controller: c,
            autofocus: true,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(hintText: 'https://…/raphlex-favoriten.json'),
            onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Laden')),
        ],
      ),
    ).whenComplete(c.dispose);
  }

  Future<void> _transfer(BuildContext context, WidgetRef ref, int profileId) async {
    final db = ref.read(databaseProvider);
    final others = (await db.allProfiles()).where((x) => x.id != profileId).toList();
    if (!context.mounted) return;
    if (others.isEmpty) {
      _toast(context, 'Es gibt kein weiteres Profil. Lege zuerst ein zweites Konto an.');
      return;
    }
    final target = await showDialog<ProfileRow>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Auf welches Profil übertragen?'),
        children: [
          for (final o in others)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, o),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.person_rounded),
                title: Text(o.name),
                subtitle: Text(o.serverUrl, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ),
        ],
      ),
    );
    if (target == null) return;
    final backup = await buildFavoritesBackup(db, profileId);
    final r = await applyFavoritesBackup(db, target.id, backup);
    if (context.mounted) _showResult(context, r, target: target.name);
  }

  void _showResult(BuildContext context, FavoritesImportResult r, {String? target}) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(target == null ? 'Favoriten eingespielt' : 'Auf „$target“ übertragen'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${r.added} Favoriten übernommen.'),
              if (r.missing.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  '${r.missing.length} nicht gefunden (beim Anbieter anders benannt oder nicht vorhanden):',
                  style: const TextStyle(color: RaphlexColors.textSecondary),
                ),
                const SizedBox(height: 6),
                Text(
                  r.missing.take(12).join(', ') + (r.missing.length > 12 ? ' …' : ''),
                  style: const TextStyle(color: RaphlexColors.textSecondary, fontSize: 13),
                ),
                if (target != null)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      'Tipp: Das Zielprofil einmal synchronisieren, dann erneut übertragen.',
                      style: TextStyle(color: RaphlexColors.textSecondary, fontSize: 13),
                    ),
                  ),
              ],
            ],
          ),
        ),
        actions: [
          FilledButton(
            autofocus: true,
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileId = ref.watch(activeProfileIdProvider);
    final db = ref.watch(databaseProvider);
    return Scaffold(
      body: BackKeyScope(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: 'Favoriten',
                actions: [
                  FilledButton.icon(
                    autofocus: true,
                    onPressed: () => pushPage(context, const FavoritesEditorScreen()),
                    icon: const Icon(Icons.edit_note_rounded),
                    label: const Text('Bearbeiten'),
                  ),
                ],
              ),
              Expanded(
                child: profileId == null
                    ? const SizedBox()
                    : Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 760),
                          child: StreamBuilder<List<FavoriteFolderRow>>(
                            stream: db.watchFavoriteFolders(profileId, ContentKind.live),
                            builder: (context, snap) {
                              final folders = snap.data ?? const <FavoriteFolderRow>[];
                              return ListView(
                                padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
                                children: [
                                  const _Section('Eigene Ordner für Sender'),
                                  for (final f in folders)
                                    SettingsTile(
                                      icon: Icons.folder_rounded,
                                      title: f.name,
                                      subtitle: 'Umbenennen oder löschen',
                                      onPressed: () => _folderMenu(context, db, f),
                                    ),
                                  SettingsTile(
                                    autofocus: true,
                                    icon: Icons.create_new_folder_rounded,
                                    title: 'Neuer Ordner',
                                    subtitle: 'Sender sortierst du im Live-TV per langem Drücken / Menü-Taste ein.',
                                    onPressed: () async {
                                      final name = await _askName(context, title: 'Neuer Ordner');
                                      if (name != null && name.trim().isNotEmpty) {
                                        await db.ensureFavoriteFolder(
                                          profileId,
                                          ContentKind.live,
                                          name.trim(),
                                        );
                                      }
                                    },
                                  ),
                                  const _Section('Sichern & übertragen'),
                                  SettingsTile(
                                    icon: Icons.save_alt_rounded,
                                    title: 'Als Datei sichern',
                                    subtitle: 'Favoriten und Ordner z. B. auf dem NAS oder USB-Stick ablegen',
                                    onPressed: () => exportFile(context, ref, profileId),
                                  ),
                                  SettingsTile(
                                    icon: Icons.restore_rounded,
                                    title: 'Sicherung einspielen',
                                    subtitle:
                                        'Aus einer Datei oder der automatischen Sicherung eines Profils – '
                                        'ideal nach einem Kontowechsel',
                                    onPressed: () => importFile(context, ref, profileId),
                                  ),
                                  const _Section('Zwischen Geräten teilen (PC, Fire TV, Handy)'),
                                  SettingsTile(
                                    icon: Icons.cloud_sync_rounded,
                                    title: 'Automatisch über NAS abgleichen',
                                    subtitle: favoritesSyncSubtitle(ref),
                                    onPressed: () => chooseFavoritesSyncServer(context, ref),
                                  ),
                                  SettingsTile(
                                    icon: Icons.cast_rounded,
                                    title: 'Für anderes Gerät freigeben',
                                    subtitle: 'Ohne NAS: dieses Gerät gibt seine Favoriten im WLAN frei (mit PIN)',
                                    onPressed: () => showShareFavoritesDialog(context, profileId),
                                  ),
                                  SettingsTile(
                                    icon: Icons.download_for_offline_rounded,
                                    title: 'Von anderem Gerät holen',
                                    subtitle: 'Findet freigegebene Raphlex-Geräte im WLAN und übernimmt deren Favoriten',
                                    onPressed: () async {
                                      try {
                                        final r = await fetchFavoritesFromDevice(
                                          context,
                                          ref,
                                          profileId,
                                        );
                                        if (r != null && context.mounted) _showResult(context, r);
                                      } catch (e) {
                                        if (context.mounted) _toast(context, '$e');
                                      }
                                    },
                                  ),
                                  const _Section('Profile'),
                                  SettingsTile(
                                    icon: Icons.swap_horiz_rounded,
                                    title: 'Auf anderes Profil übertragen',
                                    subtitle:
                                        'Sender, Filme und Serien werden über den Namen zugeordnet',
                                    onPressed: () => _transfer(context, ref, profileId),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _folderMenu(BuildContext context, AppDatabase db, FavoriteFolderRow f) async {
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(f.name),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 'rename'),
            child: const ListTile(leading: Icon(Icons.edit_rounded), title: Text('Umbenennen')),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 'delete'),
            child: const ListTile(
              leading: Icon(Icons.delete_outline_rounded),
              title: Text('Ordner löschen'),
              subtitle: Text('Die Sender bleiben Favoriten'),
            ),
          ),
        ],
      ),
    );
    if (!context.mounted) return;
    if (action == 'rename') {
      final name = await _askName(context, initial: f.name, title: 'Ordner umbenennen');
      if (name != null && name.trim().isNotEmpty) await db.renameFavoriteFolder(f.id, name.trim());
    } else if (action == 'delete') {
      await db.deleteFavoriteFolder(f.id);
    }
  }
}

class _Section extends StatelessWidget {
  const _Section(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 20, 4, 10),
    child: Text(
      text.toUpperCase(),
      style: const TextStyle(
        color: RaphlexColors.accentSoft,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.4,
        fontSize: 13,
      ),
    ),
  );
}

/// Menü für einen Sender (langes Drücken / Menü-Taste): Favorit + Ordner.
Future<bool> showChannelFavoriteMenu(
  BuildContext context,
  WidgetRef ref,
  int profileId,
  String itemId,
  String name,
) async {
  final db = ref.read(databaseProvider);
  final current = await db.favorite(profileId, ContentKind.live, itemId);
  final folders = await db.favoriteFolders_(profileId, ContentKind.live);
  if (!context.mounted) return false;
  final choice = await showDialog<Object>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: Text(name),
      children: [
        SimpleDialogOption(
          onPressed: () => Navigator.pop(ctx, 'toggle'),
          child: ListTile(
            leading: Icon(
              current == null ? Icons.star_border_rounded : Icons.star_rounded,
              color: RaphlexColors.warning,
            ),
            title: Text(current == null ? 'Zu Favoriten hinzufügen' : 'Aus Favoriten entfernen'),
          ),
        ),
        for (final f in folders)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, f),
            child: ListTile(
              leading: Icon(
                current?.folderId == f.id ? Icons.folder_rounded : Icons.folder_outlined,
              ),
              title: Text(
                current?.folderId == f.id ? '${f.name} (aktuell)' : 'In „${f.name}“ ablegen',
              ),
            ),
          ),
        if (current?.folderId != null)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 'nofolder'),
            child: const ListTile(
              leading: Icon(Icons.folder_off_outlined),
              title: Text('Aus Ordner nehmen'),
            ),
          ),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(ctx, 'new'),
          child: const ListTile(
            leading: Icon(Icons.create_new_folder_rounded),
            title: Text('Neuer Ordner …'),
          ),
        ),
      ],
    ),
  );
  if (choice == null || !context.mounted) return false;
  switch (choice) {
    case 'toggle':
      await db.toggleFavorite(profileId, ContentKind.live, itemId);
    case 'nofolder':
      await db.setFavoriteFolder(profileId, ContentKind.live, itemId, null);
    case 'new':
      final name = await const FavoritesScreen()._askName(context, title: 'Neuer Ordner');
      if (name == null || name.trim().isEmpty) return false;
      final id = await db.ensureFavoriteFolder(profileId, ContentKind.live, name.trim());
      await db.setFavoriteFolder(profileId, ContentKind.live, itemId, id);
    case final FavoriteFolderRow f:
      await db.setFavoriteFolder(profileId, ContentKind.live, itemId, f.id);
  }
  return true;
}
