import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:raphlex/data/db/database.dart';

void main() {
  test('DB: Kategorien-Flags bleiben bei Sync erhalten, Sichtbarkeit', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final id = await db.insertProfile(ProfilesCompanion.insert(
        name: 'T', serverUrl: 'http://x', username: 'u', password: 'p'));
    final cats = [
      CategoriesCompanion.insert(
          profileId: id, kind: ContentKind.live, categoryId: '1', name: 'A', position: 0),
      CategoriesCompanion.insert(
          profileId: id, kind: ContentKind.live, categoryId: '2', name: 'B', position: 1),
    ];
    await db.replaceCategories(id, ContentKind.live, cats);
    await db.setCategoryFlags(id, ContentKind.live, '2', locked: true);
    await db.replaceCategories(id, ContentKind.live, cats);
    final rows = await db.watchCategories(id, ContentKind.live).first;
    expect(rows.firstWhere((c) => c.categoryId == '2').locked, isTrue);

    await db.replaceLiveChannels(id, [
      LiveChannelsCompanion.insert(
          profileId: id, streamId: 1, number: 1, name: 'A1', categoryId: const Value('1'), position: 0),
      LiveChannelsCompanion.insert(
          profileId: id, streamId: 2, number: 2, name: 'B1', categoryId: const Value('2'), position: 1),
      LiveChannelsCompanion.insert(
          profileId: id, streamId: 3, number: 3, name: 'Ohne', position: 2),
    ]);
    final all = await db.liveChannelsIn(id, null);
    expect(all.map((c) => c.name), ['A1', 'Ohne']);

    await db.toggleFavorite(id, ContentKind.live, '3');
    expect((await db.favoriteLiveChannels(id)).single.name, 'Ohne');
    await db.toggleFavorite(id, ContentKind.live, '3');
    expect(await db.favoriteLiveChannels(id), isEmpty);
  });
}
