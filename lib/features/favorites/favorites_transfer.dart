import 'dart:convert';

import '../../data/db/database.dart';

/// Sicherung der Favoriten (inkl. eigener Ordner) als JSON.
///
/// Sender-, Film- und Serien-IDs unterscheiden sich zwischen Anbietern und
/// Konten. Deshalb wird über den **Namen** abgeglichen – tolerant gegenüber
/// Länderpräfixen („DE: “, „[DE] “) und Qualitätsangaben („HD“, „FHD“, „4K“).
class FavoritesBackup {
  const FavoritesBackup({
    required this.exportedAt,
    required this.profileName,
    required this.folders,
    required this.items,
  });

  static const format = 'raphlex-favorites';
  static const version = 1;

  final DateTime exportedAt;
  final String profileName;
  final List<({int kind, String name})> folders;
  final List<({int kind, String name, String? folder})> items;

  Map<String, dynamic> toJson() => {
    'format': format,
    'version': version,
    'exportedAt': exportedAt.toIso8601String(),
    'profile': profileName,
    'folders': [
      for (final f in folders) {'kind': f.kind, 'name': f.name},
    ],
    'items': [
      for (final i in items) {'kind': i.kind, 'name': i.name, 'folder': ?i.folder},
    ],
  };

  String encode() => const JsonEncoder.withIndent('  ').convert(toJson());

  /// Wirft [FormatException], wenn der Text keine Raphlex-Favoriten enthält.
  static FavoritesBackup decode(String text) {
    final Object? j;
    try {
      j = jsonDecode(text);
    } catch (_) {
      throw const FormatException('Keine gültige Favoriten-Datei.');
    }
    if (j is! Map || j['format'] != format) {
      throw const FormatException('Keine gültige Favoriten-Datei.');
    }
    return FavoritesBackup(
      exportedAt: DateTime.tryParse(j['exportedAt'] as String? ?? '') ?? DateTime.now(),
      profileName: j['profile'] as String? ?? '',
      folders: [
        for (final f in (j['folders'] as List? ?? const []))
          if (f is Map && f['name'] is String)
            (kind: (f['kind'] as num?)?.toInt() ?? 0, name: f['name'] as String),
      ],
      items: [
        for (final i in (j['items'] as List? ?? const []))
          if (i is Map && i['name'] is String)
            (
              kind: (i['kind'] as num?)?.toInt() ?? 0,
              name: i['name'] as String,
              folder: i['folder'] as String?,
            ),
      ],
    );
  }
}

final _prefix = RegExp(
  r'^\s*(\[[a-z]{2,4}\]|\|?[a-z]{2,4}\s*[:|]|[a-z]{2,3}\s+-\s)\s*',
  caseSensitive: false,
);
final _quality = RegExp(
  r'\b(uhd|fhd|hd|sd|4k|8k|hevc|h265|1080p?|720p?|50fps|backup|raw)\b',
  caseSensitive: false,
);

/// Vergleichsschlüssel für Namen: „DE: Das Erste HD“ → „daserste“.
String favoriteKey(String name) {
  var s = name.trim();
  for (var i = 0; i < 2; i++) {
    s = s.replaceFirst(_prefix, '');
  }
  return s
      .toLowerCase()
      .replaceAll(_quality, ' ')
      .replaceAll('ä', 'ae')
      .replaceAll('ö', 'oe')
      .replaceAll('ü', 'ue')
      .replaceAll('ß', 'ss')
      .replaceAll(RegExp(r'[^a-z0-9]'), '');
}

/// Sicherung des Profils [profileId] erstellen.
Future<FavoritesBackup> buildFavoritesBackup(AppDatabase db, int profileId) async {
  final profile = await db.profileById(profileId);
  final folders = <({int kind, String name})>[
    for (final kind in const [ContentKind.live, ContentKind.movie, ContentKind.series])
      for (final f in await db.favoriteFolders_(profileId, kind)) (kind: kind, name: f.name),
  ];
  final items = await db.favoritesForExport(profileId);
  return FavoritesBackup(
    exportedAt: DateTime.now(),
    profileName: profile?.name ?? '',
    folders: folders,
    items: [for (final i in items) (kind: i.kind, name: i.name, folder: i.folder)],
  );
}

typedef FavoritesImportResult = ({int added, List<String> missing});

/// Favoriten aus [backup] in Profil [profileId] übernehmen (bestehende bleiben).
Future<FavoritesImportResult> applyFavoritesBackup(
  AppDatabase db,
  int profileId,
  FavoritesBackup backup,
) async {
  final folderIds = <(int, String), int>{};
  for (final f in backup.folders) {
    folderIds[(f.kind, f.name)] = await db.ensureFavoriteFolder(profileId, f.kind, f.name);
  }
  final exact = <int, Map<String, String>>{};
  final fuzzy = <int, Map<String, String>>{};
  Future<String?> find(int kind, String name) async {
    final byName = exact[kind] ??= await db.itemIdsByName(profileId, kind);
    final byKey = fuzzy[kind] ??= {
      for (final e in byName.entries)
        if (favoriteKey(e.key).isNotEmpty) favoriteKey(e.key): e.value,
    };
    return byName[name] ?? byKey[favoriteKey(name)];
  }

  var added = 0;
  final missing = <String>[];
  for (final item in backup.items) {
    final id = await find(item.kind, item.name);
    if (id == null) {
      missing.add(item.name);
      continue;
    }
    final folder = item.folder;
    final folderId = folder == null
        ? null
        : folderIds[(item.kind, folder)] ??= await db.ensureFavoriteFolder(
            profileId,
            item.kind,
            folder,
          );
    await db.setFavoriteFolder(profileId, item.kind, id, folderId);
    added++;
  }
  return (added: added, missing: missing);
}
