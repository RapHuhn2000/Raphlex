import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:raphlex/data/db/database.dart';
import 'package:raphlex/features/favorites/favorites_transfer.dart';

Future<int> _profile(AppDatabase db, String name, List<String> channels) async {
  final id = await db.insertProfile(ProfilesCompanion.insert(
      name: name, serverUrl: 'http://x.invalid', username: 'u', password: 'p'));
  await db.replaceLiveChannels(id, [
    for (var i = 0; i < channels.length; i++)
      LiveChannelsCompanion.insert(
          profileId: id, streamId: (name.length * 100) + i, number: i + 1, name: channels[i], position: i),
  ]);
  return id;
}

void main() {
  test('Namensabgleich ignoriert Präfixe und Qualität', () {
    expect(favoriteKey('DE: Das Erste HD'), favoriteKey('Das Erste'));
    expect(favoriteKey('[DE] ZDF FHD'), favoriteKey('ZDF'));
    expect(favoriteKey('DE | Sky Sport Bundesliga 1 UHD'), favoriteKey('Sky Sport Bundesliga 1'));
    expect(favoriteKey('ProSieben'), isNot(favoriteKey('Sat.1')));
  });

  test('Favoriten mit Ordnern sichern und auf anderes Profil übertragen', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final a = await _profile(db, 'Alt', ['DE: Das Erste HD', 'DE: ZDF HD', 'DE: Sky Sport 1 HD', 'DE: Kika']);
    final b = await _profile(db, 'Neuer Anbieter', ['Das Erste', 'ZDF', 'Sky Sport 1', 'RTL']);

    final sport = await db.ensureFavoriteFolder(a, ContentKind.live, 'Sport');
    await db.toggleFavorite(a, ContentKind.live, '${3 * 100}'); // Das Erste
    await db.setFavoriteFolder(a, ContentKind.live, '${3 * 100 + 2}', sport); // Sky Sport
    await db.toggleFavorite(a, ContentKind.live, '${3 * 100 + 3}'); // Kika (fehlt bei b)

    final backup = FavoritesBackup.decode((await buildFavoritesBackup(db, a)).encode());
    expect(backup.items.length, 3);
    expect(backup.folders.single.name, 'Sport');

    final r = await applyFavoritesBackup(db, b, backup);
    expect(r.added, 2);
    expect(r.missing, ['DE: Kika']);

    final folders = await db.favoriteFolders_(b, ContentKind.live);
    expect(folders.single.name, 'Sport');
    final inSport = await db.favoriteLiveChannels(b, folderId: folders.single.id);
    expect(inSport.map((c) => c.name), ['Sky Sport 1']);
    expect((await db.favoriteLiveChannels(b)).map((c) => c.name).toSet(), {'Das Erste', 'Sky Sport 1'});

    // Ordner löschen: Favorit bleibt erhalten.
    await db.deleteFavoriteFolder(folders.single.id);
    expect((await db.favoriteLiveChannels(b)).length, 2);
  });

  test('Ungültige Datei wird abgelehnt', () {
    expect(() => FavoritesBackup.decode('{"foo":1}'), throwsFormatException);
    expect(() => FavoritesBackup.decode('kein json'), throwsFormatException);
  });

  test('Migration von Schema 1 behält Favoriten', () async {
    final file = File('${Directory.systemTemp.createTempSync('rx').path}/db.sqlite');
    // Schema 1 nachbauen: aktuelles Schema anlegen, dann zurückbauen.
    final db1 = AppDatabase(NativeDatabase(file));
    final p = await _profile(db1, 'X', ['A']);
    await db1.toggleFavorite(p, ContentKind.live, '100');
    for (final sql in [
      'PRAGMA foreign_keys = OFF',
      'CREATE TABLE fav_old AS SELECT profile_id, kind, item_id, added_at FROM favorites',
      'DROP TABLE favorites',
      'DROP TABLE favorite_folders',
      'CREATE TABLE favorites (profile_id INTEGER NOT NULL, kind INTEGER NOT NULL, '
          'item_id TEXT NOT NULL, added_at INTEGER NOT NULL DEFAULT (CAST(strftime(\'%s\', CURRENT_TIMESTAMP) AS INTEGER)), PRIMARY KEY (profile_id, kind, item_id))',
      'INSERT INTO favorites (profile_id, kind, item_id, added_at) '
          'SELECT profile_id, kind, item_id, COALESCE(added_at, 0) FROM fav_old',
      'DROP TABLE fav_old',
      'PRAGMA user_version = 1',
    ]) {
      await db1.customStatement(sql);
    }
    await db1.close();

    final db2 = AppDatabase(NativeDatabase(file));
    addTearDown(db2.close);
    expect((await db2.favoriteLiveChannels(p)).single.name, 'A');
    final f = await db2.ensureFavoriteFolder(p, ContentKind.live, 'Neu');
    await db2.setFavoriteFolder(p, ContentKind.live, '100', f);
    expect((await db2.favoriteLiveChannels(p, folderId: f)).length, 1);
  });
}
