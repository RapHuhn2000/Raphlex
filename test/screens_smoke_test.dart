import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:raphlex/app.dart';
import 'package:raphlex/data/db/database.dart';
import 'package:raphlex/features/downloads/downloads_screen.dart';
import 'package:raphlex/features/epg/epg_guide_screen.dart';
import 'package:raphlex/features/live/live_tv_screen.dart';
import 'package:raphlex/features/favorites/favorites_editor_screen.dart';
import 'package:raphlex/features/recordings/recordings_screen.dart';
import 'package:raphlex/features/nas/nas_screen.dart';
import 'package:raphlex/features/profiles/login_screen.dart';
import 'package:raphlex/features/settings/settings_screen.dart';
import 'package:raphlex/features/series/series_screen.dart';
import 'package:raphlex/ui/widgets/category_panel.dart';
import 'package:raphlex/features/vod/movies_screen.dart';
import 'package:raphlex/state/providers.dart';
import 'package:raphlex/state/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<(AppDatabase, int)> _seed() async {
  final db = AppDatabase(NativeDatabase.memory());
  final id = await db.insertProfile(ProfilesCompanion.insert(
    name: 'Test',
    serverUrl: 'http://example.invalid:8080',
    username: 'u',
    password: 'p',
    lastSyncAt: Value(DateTime.now()),
    lastEpgSyncAt: Value(DateTime.now()),
    status: const Value('Active'),
  ));
  await db.replaceCategories(id, ContentKind.live, [
    CategoriesCompanion.insert(
        profileId: id, kind: ContentKind.live, categoryId: '1', name: 'Nachrichten', position: 0),
  ]);
  await db.replaceLiveChannels(id, [
    for (var i = 0; i < 20; i++)
      LiveChannelsCompanion.insert(
        profileId: id,
        streamId: i + 1,
        number: i + 1,
        name: 'Sender ${i + 1}',
        categoryId: const Value('1'),
        epgChannelId: Value('ch$i'),
        hasArchive: Value(i.isEven),
        archiveDays: const Value(3),
        position: i,
      ),
  ]);
  final now = DateTime.now();
  await db.replaceEpg(id, (insert) => insert([
        for (var i = 0; i < 20; i++)
          EpgProgramsCompanion.insert(
            profileId: id,
            channelId: 'ch$i',
            start: now.subtract(const Duration(minutes: 20)),
            stop: now.add(const Duration(minutes: 40)),
            title: 'Sendung $i',
          ),
      ]));
  await db.replaceMovies(id, [
    for (var i = 0; i < 12; i++)
      MoviesCompanion.insert(
        profileId: id,
        streamId: 100 + i,
        name: 'Film $i',
        extension: 'mkv',
        rating: Value(i / 2),
        position: i,
      ),
  ]);
  return (db, id);
}

Future<AppDatabase> _pump(WidgetTester tester, Widget home,
    {Size size = const Size(1000, 700)}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final (db, id) = await tester.runAsync(_seed) ?? (throw StateError('seed'));
  await prefs.setInt('activeProfileId', id);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      databaseProvider.overrideWithValue(db),
    ],
    child: RaphlexApp(home: home),
  ));
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 100));
  }
  return db;
}

/// Baum abbauen (stoppt Streams/Timer), dann DB schließen.
Future<void> _finish(WidgetTester tester, AppDatabase db) async {
  expect(tester.takeException(), isNull);
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
  await tester.runAsync(db.close);
}

void main() {
  testWidgets('Live-TV listet Sender mit aktueller Sendung', (tester) async {
    final db = await _pump(tester, const LiveTvScreen());
    expect(find.text('Sender 1'), findsWidgets);
    expect(find.textContaining('Sendung 0'), findsWidgets);
    await _finish(tester, db);
  });

  testWidgets('TV-Guide zeigt Sendungen', (tester) async {
    final db = await _pump(tester, const EpgGuideScreen());
    expect(find.text('Sendung 0'), findsWidgets);
    await _finish(tester, db);
  });

  testWidgets('Filme-Gitter', (tester) async {
    final db = await _pump(
        tester,
        const MoviesCatalogScreen(
            initialCategoryId: VirtualCategory.all, initialCategoryName: 'Alle'));
    expect(find.text('Film 0'), findsWidgets);
    await _finish(tester, db);
  });

  testWidgets('Filme-Startansicht zeigt Reihen', (tester) async {
    final db = await _pump(tester, const MoviesScreen());
    expect(find.text('Kategorien'), findsOneWidget);
    await _finish(tester, db);
  });

  testWidgets('Favoriten bearbeiten: Ordner anlegen, Sender antippen', (tester) async {
    final db = await _pump(tester, const FavoritesEditorScreen(), size: const Size(1280, 720));
    expect(find.text('Sender 3'), findsOneWidget);
    await tester.tap(find.text('Sender 3'));
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    final profileId = (await tester.runAsync(() => db.select(db.profiles).get()))!.first.id;
    final fav = await tester.runAsync(() => db.favorite(profileId, ContentKind.live, '3'));
    expect(fav, isNotNull);
    expect(fav!.folderId, isNull);
    expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);

    // Nochmal antippen entfernt ihn wieder.
    await tester.tap(find.text('Sender 3'));
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(await tester.runAsync(() => db.favorite(profileId, ContentKind.live, '3')), isNull);
    await _finish(tester, db);
  });

  testWidgets('Live-TV-Suche findet Sender über alle Kategorien', (tester) async {
    final db = await _pump(tester, const LiveTvScreen());
    await tester.enterText(find.byType(TextField).first, 'Sender 17');
    await tester.pump(const Duration(milliseconds: 400));
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Live-TV · Suche'), findsOneWidget);
    expect(find.text('Sender 17'), findsWidgets);
    expect(find.text('Sender 3'), findsNothing);
    await _finish(tester, db);
  });

  testWidgets('Einstellungen', (tester) async {
    final db = await _pump(tester, const SettingsScreen());
    expect(find.text('Hardware-Decoder'), findsOneWidget);
    await _finish(tester, db);
  });

  testWidgets('Dashboard über RootGate', (tester) async {
    final db = await _pump(tester, const RootGate());
    expect(find.text('LIVE-TV'), findsOneWidget);
    expect(find.text('FILME'), findsOneWidget);
    expect(find.text('Downloads'), findsOneWidget);
    await _finish(tester, db);
  });

  // Fire TV / Android TV: 1080p bei devicePixelRatio 2 => 960x540 logisch.
  for (final (name, screen) in [
    ('Dashboard', const RootGate()),
    ('Filme', const MoviesScreen()),
    ('Filme-Katalog', const MoviesCatalogScreen()),
    ('Serien', const SeriesScreen()),
    ('TV-Guide', const EpgGuideScreen()),
    ('Einstellungen', const SettingsScreen()),
    ('Downloads', const DownloadsScreen()),
    ('NAS', const NasScreen()),
    ('Aufnahmen', const RecordingsScreen()),
    ('Favoriten bearbeiten', const FavoritesEditorScreen()),
  ]) {
    testWidgets('TV-Layout 960x540: $name ohne Overflow', (tester) async {
      final db = await _pump(tester, screen, size: const Size(960, 540));
      await _finish(tester, db);
    });
  }

  // Smartphone hochkant.
  for (final (name, screen) in [
    ('Dashboard', const RootGate()),
    ('Filme', const MoviesScreen()),
    ('Filme-Katalog', const MoviesCatalogScreen()),
    ('Serien', const SeriesScreen()),
    ('Live-TV', const LiveTvScreen()),
    ('Login', const LoginScreen()),
    ('Downloads', const DownloadsScreen()),
    ('NAS', const NasScreen()),
    ('Aufnahmen', const RecordingsScreen()),
    ('Favoriten bearbeiten', const FavoritesEditorScreen()),
  ]) {
    testWidgets('Phone-Layout 390x844: $name ohne Overflow', (tester) async {
      final db = await _pump(tester, screen, size: const Size(390, 844));
      await _finish(tester, db);
    });
  }
}
