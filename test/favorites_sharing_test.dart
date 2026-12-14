import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:raphlex/data/db/database.dart';
import 'package:raphlex/features/favorites/favorites_share.dart';
import 'package:raphlex/features/favorites/favorites_sync.dart';
import 'package:raphlex/features/favorites/favorites_transfer.dart';

class _MemStore implements SyncStore {
  final files = <String, String>{};
  @override
  Future<String?> read(String name) async => files[name];
  @override
  Future<void> write(String name, String content) async => files[name] = content;
}

/// Ein „Gerät“ mit eigener Datenbank und derselben Senderliste.
Future<(AppDatabase, int)> _device(List<String> channels) async {
  final db = AppDatabase(NativeDatabase.memory());
  final id = await db.insertProfile(ProfilesCompanion.insert(
      name: 'Tim', serverUrl: 'http://x.invalid', username: 'tim', password: 'p'));
  await db.replaceLiveChannels(id, [
    for (var i = 0; i < channels.length; i++)
      LiveChannelsCompanion.insert(
          profileId: id, streamId: i + 1, number: i + 1, name: channels[i], position: i),
  ]);
  return (db, id);
}

Future<Set<String>> _favNames(AppDatabase db, int id) async =>
    (await db.favoriteLiveChannels(id)).map((c) => c.name).toSet();

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  const channels = ['Das Erste', 'ZDF', 'Sky Sport 1', 'RTL', 'Kika'];

  test('NAS-Abgleich: PC ändert, Fire TV übernimmt, Fire TV ändert, PC übernimmt', () async {
    final store = _MemStore();
    final (pc, pcId) = await _device(channels);
    final (tv, tvId) = await _device(channels);
    addTearDown(pc.close);
    addTearDown(tv.close);
    final pcState = FavoritesSyncState();
    final tvState = FavoritesSyncState();
    final file = syncFileName('tim');

    Future<SyncOutcome> sync(AppDatabase db, int id, FavoritesSyncState st) =>
        syncFavorites(db: db, profileId: id, store: store, fileName: file, state: st);

    // PC legt Favoriten mit Ordner an.
    final sport = await pc.ensureFavoriteFolder(pcId, ContentKind.live, 'Sport');
    await pc.setFavoriteFolder(pcId, ContentKind.live, '3', sport);
    await pc.toggleFavorite(pcId, ContentKind.live, '1');
    pcState.dirty = true;
    expect(await sync(pc, pcId, pcState), SyncOutcome.uploaded);

    // Fire TV startet: übernimmt alles inkl. Ordner.
    expect(await sync(tv, tvId, tvState), SyncOutcome.downloaded);
    expect(await _favNames(tv, tvId), {'Das Erste', 'Sky Sport 1'});
    expect((await tv.favoriteFolders_(tvId, ContentKind.live)).single.name, 'Sport');

    // Nochmal: nichts zu tun (kein Hin und Her).
    expect(await sync(tv, tvId, tvState), SyncOutcome.unchanged);
    expect(await sync(pc, pcId, pcState), SyncOutcome.unchanged);

    // Fire TV entfernt „Das Erste“ und fügt RTL hinzu.
    await tv.removeFavorite(tvId, ContentKind.live, '1');
    await tv.toggleFavorite(tvId, ContentKind.live, '4');
    tvState.dirty = true;
    await Future<void>.delayed(const Duration(milliseconds: 5));
    expect(await sync(tv, tvId, tvState), SyncOutcome.uploaded);

    // PC übernimmt die Änderung (auch das Entfernen).
    expect(await sync(pc, pcId, pcState), SyncOutcome.downloaded);
    expect(await _favNames(pc, pcId), {'RTL', 'Sky Sport 1'});
  });

  test('Neues Gerät mit leerer Liste überschreibt nichts', () async {
    final store = _MemStore();
    final (pc, pcId) = await _device(channels);
    final (phone, phoneId) = await _device(channels);
    addTearDown(pc.close);
    addTearDown(phone.close);
    await pc.toggleFavorite(pcId, ContentKind.live, '2');
    final file = syncFileName('tim');
    await syncFavorites(
        db: pc,
        profileId: pcId,
        store: store,
        fileName: file,
        state: FavoritesSyncState(dirty: true));
    final out = await syncFavorites(
        db: phone, profileId: phoneId, store: store, fileName: file, state: FavoritesSyncState());
    expect(out, SyncOutcome.downloaded);
    expect(await _favNames(phone, phoneId), {'ZDF'});
  });

  test('Im WLAN: Gerät finden, mit PIN holen, falsche PIN abgelehnt', () async {
    final (pc, pcId) = await _device(channels);
    final (phone, phoneId) = await _device(channels);
    addTearDown(pc.close);
    addTearDown(phone.close);
    final kids = await pc.ensureFavoriteFolder(pcId, ContentKind.live, 'Kinder');
    await pc.setFavoriteFolder(pcId, ContentKind.live, '5', kids);

    const port = 28771;
    final server = await FavoritesShareServer.start(
      name: 'PC · Tim',
      load: () => buildFavoritesBackup(pc, pcId),
      pin: '4711',
      discoveryPort: port,
    );
    addTearDown(server.stop);

    final found = await discoverShareDevices(
      timeout: const Duration(milliseconds: 600),
      targets: [InternetAddress.loopbackIPv4],
      discoveryPort: port,
    );
    expect(found.map((d) => d.name), ['PC · Tim']);
    final d = found.single;

    await expectLater(fetchSharedFavorites(d.address, d.port, '0000'),
        throwsA(isA<ShareException>().having((e) => e.message, 'message', 'Falsche PIN.')));

    final backup = await fetchSharedFavorites(d.address, d.port, '4711');
    final r = await applyFavoritesBackup(phone, phoneId, backup);
    expect(r.added, 1);
    final folder = (await phone.favoriteFolders_(phoneId, ContentKind.live)).single;
    expect(folder.name, 'Kinder');
    expect((await phone.favoriteLiveChannels(phoneId, folderId: folder.id)).single.name, 'Kika');
  });
}
