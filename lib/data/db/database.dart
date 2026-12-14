import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:path_provider/path_provider.dart';

import 'tables.dart';

export 'tables.dart';

part 'database.g.dart';

/// Sortierung für Filme und Serien.
enum CatalogSort { server, newest, rating, nameAsc }

/// Lokale SQLite-Datenbank (drift).
///
/// Läuft auf nativen Plattformen in einem Hintergrund-Isolate, sodass auch
/// Bulk-Inserts von 50.000 Einträgen die UI nicht blockieren.
@DriftDatabase(tables: [
  Profiles,
  Categories,
  LiveChannels,
  Movies,
  SeriesItems,
  EpgPrograms,
  Favorites,
  WatchProgress,
])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _open());

  static QueryExecutor _open() => driftDatabase(
        name: 'raphlex',
        native: const DriftNativeOptions(
          databaseDirectory: getApplicationSupportDirectory,
        ),
      );

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        beforeOpen: (details) async {
          await customStatement('PRAGMA foreign_keys = ON');
          await customStatement('PRAGMA journal_mode = WAL');
          await customStatement('PRAGMA synchronous = NORMAL');
        },
      );

  // ----------------------------------------------------------------- Profile

  Stream<List<ProfileRow>> watchProfiles() =>
      (select(profiles)..orderBy([(p) => OrderingTerm.asc(p.name)])).watch();

  Future<List<ProfileRow>> allProfiles() => select(profiles).get();

  Future<ProfileRow?> profileById(int id) =>
      (select(profiles)..where((p) => p.id.equals(id))).getSingleOrNull();

  Stream<ProfileRow?> watchProfile(int id) =>
      (select(profiles)..where((p) => p.id.equals(id))).watchSingleOrNull();

  Future<int> insertProfile(ProfilesCompanion entry) =>
      into(profiles).insert(entry);

  Future<void> updateProfile(int id, ProfilesCompanion entry) =>
      (update(profiles)..where((p) => p.id.equals(id))).write(entry);

  Future<void> deleteProfile(int id) =>
      (delete(profiles)..where((p) => p.id.equals(id))).go();

  // -------------------------------------------------------------- Kategorien

  Stream<List<CategoryRow>> watchCategories(
    int profileId,
    int kind, {
    bool includeHidden = false,
  }) {
    final q = select(categories)
      ..where((c) => c.profileId.equals(profileId) & c.kind.equals(kind))
      ..orderBy([(c) => OrderingTerm.asc(c.position)]);
    if (!includeHidden) q.where((c) => c.hidden.equals(false));
    return q.watch();
  }

  Future<void> setCategoryFlags(
    int profileId,
    int kind,
    String categoryId, {
    bool? hidden,
    bool? locked,
  }) =>
      (update(categories)
            ..where((c) =>
                c.profileId.equals(profileId) &
                c.kind.equals(kind) &
                c.categoryId.equals(categoryId)))
          .write(CategoriesCompanion(
        hidden: hidden == null ? const Value.absent() : Value(hidden),
        locked: locked == null ? const Value.absent() : Value(locked),
      ));

  /// Ersetzt die Kategorien einer Art, behält aber Ausblenden/Sperre bei.
  Future<void> replaceCategories(
    int profileId,
    int kind,
    List<CategoriesCompanion> rows,
  ) =>
      transaction(() async {
        final existing = await (select(categories)
              ..where(
                  (c) => c.profileId.equals(profileId) & c.kind.equals(kind)))
            .get();
        final flags = {for (final c in existing) c.categoryId: c};
        await (delete(categories)
              ..where(
                  (c) => c.profileId.equals(profileId) & c.kind.equals(kind)))
            .go();
        await batch((b) {
          b.insertAll(categories, [
            for (final r in rows)
              r.copyWith(
                hidden: Value(flags[r.categoryId.value]?.hidden ?? false),
                locked: Value(flags[r.categoryId.value]?.locked ?? false),
              ),
          ]);
        });
      });

  // ---------------------------------------------------------------- Live-TV

  Future<void> replaceLiveChannels(
          int profileId, List<LiveChannelsCompanion> rows) =>
      transaction(() async {
        await (delete(liveChannels)
              ..where((c) => c.profileId.equals(profileId)))
            .go();
        await batch((b) => b.insertAll(liveChannels, rows));
      });

  /// Sender einer Kategorie (`null` = alle sichtbaren Kategorien).
  Future<List<LiveChannelRow>> liveChannelsIn(
      int profileId, String? categoryId) {
    final q = select(liveChannels)
      ..where((c) => c.profileId.equals(profileId))
      ..orderBy([(c) => OrderingTerm.asc(c.position)]);
    if (categoryId != null) {
      q.where((c) => c.categoryId.equals(categoryId));
    } else {
      q.where((c) => _visible(c.categoryId, profileId, ContentKind.live));
    }
    return q.get();
  }

  Future<List<LiveChannelRow>> favoriteLiveChannels(int profileId) {
    final q = select(liveChannels).join([
      innerJoin(
        favorites,
        favorites.profileId.equalsExp(liveChannels.profileId) &
            favorites.kind.equals(ContentKind.live) &
            favorites.itemId.equalsExp(liveChannels.streamId.cast<String>()),
      ),
    ])
      ..where(liveChannels.profileId.equals(profileId))
      ..orderBy([OrderingTerm.asc(favorites.addedAt)]);
    return q.map((r) => r.readTable(liveChannels)).get();
  }

  Future<LiveChannelRow?> liveChannel(int profileId, int streamId) =>
      (select(liveChannels)
            ..where((c) =>
                c.profileId.equals(profileId) & c.streamId.equals(streamId)))
          .getSingleOrNull();

  /// Sichtbar = Kategorie weder ausgeblendet noch gesperrt (oder ohne Kategorie).
  Expression<bool> _visible(
          GeneratedColumn<String> categoryColumn, int profileId, int kind) =>
      categoryColumn.isNull() |
      categoryColumn.isNotInQuery(selectOnly(categories)
        ..addColumns([categories.categoryId])
        ..where(categories.profileId.equals(profileId) &
            categories.kind.equals(kind) &
            (categories.hidden.equals(true) | categories.locked.equals(true))));

  // ------------------------------------------------------------------ Filme

  Future<void> replaceMovies(int profileId, List<MoviesCompanion> rows) =>
      transaction(() async {
        await (delete(movies)..where((m) => m.profileId.equals(profileId)))
            .go();
        await batch((b) => b.insertAll(movies, rows));
      });

  Future<List<MovieRow>> moviesIn(
    int profileId,
    String? categoryId,
    CatalogSort sort, {
    int limit = 5000,
  }) {
    final q = select(movies)..where((m) => m.profileId.equals(profileId));
    if (categoryId != null) {
      q.where((m) => m.categoryId.equals(categoryId));
    } else {
      q.where((m) => _visible(m.categoryId, profileId, ContentKind.movie));
    }
    q.orderBy([
      switch (sort) {
        CatalogSort.server => (m) => OrderingTerm.asc(m.position),
        CatalogSort.newest => (m) => OrderingTerm.desc(m.addedAt),
        CatalogSort.rating => (m) => OrderingTerm.desc(m.rating),
        CatalogSort.nameAsc => (m) => OrderingTerm.asc(m.name),
      },
    ]);
    q.limit(limit);
    return q.get();
  }

  Future<MovieRow?> movie(int profileId, int streamId) => (select(movies)
        ..where(
            (m) => m.profileId.equals(profileId) & m.streamId.equals(streamId)))
      .getSingleOrNull();

  // ----------------------------------------------------------------- Serien

  Future<void> replaceSeries(int profileId, List<SeriesItemsCompanion> rows) =>
      transaction(() async {
        await (delete(seriesItems)..where((s) => s.profileId.equals(profileId)))
            .go();
        await batch((b) => b.insertAll(seriesItems, rows));
      });

  Future<List<SeriesRow>> seriesIn(
    int profileId,
    String? categoryId,
    CatalogSort sort, {
    int limit = 5000,
  }) {
    final q = select(seriesItems)..where((s) => s.profileId.equals(profileId));
    if (categoryId != null) {
      q.where((s) => s.categoryId.equals(categoryId));
    } else {
      q.where((s) => _visible(s.categoryId, profileId, ContentKind.series));
    }
    q.orderBy([
      switch (sort) {
        CatalogSort.server => (s) => OrderingTerm.asc(s.position),
        CatalogSort.newest => (s) => OrderingTerm.desc(s.lastModified),
        CatalogSort.rating => (s) => OrderingTerm.desc(s.rating),
        CatalogSort.nameAsc => (s) => OrderingTerm.asc(s.name),
      },
    ]);
    q.limit(limit);
    return q.get();
  }

  Future<SeriesRow?> seriesById(int profileId, int seriesId) =>
      (select(seriesItems)
            ..where((s) =>
                s.profileId.equals(profileId) & s.seriesId.equals(seriesId)))
          .getSingleOrNull();

  // ------------------------------------------------------------------ Suche

  Future<List<LiveChannelRow>> searchLive(int profileId, String query,
          {int limit = 60}) =>
      (select(liveChannels)
            ..where((c) =>
                c.profileId.equals(profileId) &
                c.name.like('%$query%') &
                _visible(c.categoryId, profileId, ContentKind.live))
            ..orderBy([(c) => OrderingTerm.asc(c.position)])
            ..limit(limit))
          .get();

  Future<List<MovieRow>> searchMovies(int profileId, String query,
          {int limit = 60}) =>
      (select(movies)
            ..where((m) =>
                m.profileId.equals(profileId) &
                m.name.like('%$query%') &
                _visible(m.categoryId, profileId, ContentKind.movie))
            ..orderBy([(m) => OrderingTerm.desc(m.addedAt)])
            ..limit(limit))
          .get();

  Future<List<SeriesRow>> searchSeries(int profileId, String query,
          {int limit = 60}) =>
      (select(seriesItems)
            ..where((s) =>
                s.profileId.equals(profileId) &
                s.name.like('%$query%') &
                _visible(s.categoryId, profileId, ContentKind.series))
            ..orderBy([(s) => OrderingTerm.desc(s.lastModified)])
            ..limit(limit))
          .get();

  // -------------------------------------------------------------------- EPG

  Future<void> replaceEpg(
    int profileId,
    Future<void> Function(Future<void> Function(List<EpgProgramsCompanion>))
        producer,
  ) async {
    await (delete(epgPrograms)..where((e) => e.profileId.equals(profileId)))
        .go();
    await producer((chunk) => batch((b) => b.insertAll(epgPrograms, chunk)));
  }

  /// Laufende + kommende Sendungen für mehrere EPG-Kanäle.
  Future<Map<String, List<EpgProgramRow>>> nowNext(
    int profileId,
    Iterable<String> channelIds, {
    DateTime? at,
    int perChannel = 2,
  }) async {
    final ids = channelIds.toSet().toList();
    if (ids.isEmpty) return const {};
    final now = at ?? DateTime.now();
    final result = <String, List<EpgProgramRow>>{};
    // SQLite-Parameterlimit beachten.
    for (var i = 0; i < ids.length; i += 500) {
      final slice = ids.sublist(i, i + 500 > ids.length ? ids.length : i + 500);
      final rows = await (select(epgPrograms)
            ..where((e) =>
                e.profileId.equals(profileId) &
                e.channelId.isIn(slice) &
                e.stop.isBiggerThanValue(now) &
                e.start.isSmallerThanValue(now.add(const Duration(hours: 8))))
            ..orderBy([(e) => OrderingTerm.asc(e.start)]))
          .get();
      for (final r in rows) {
        final list = result.putIfAbsent(r.channelId, () => []);
        if (list.length < perChannel) list.add(r);
      }
    }
    return result;
  }

  Future<List<EpgProgramRow>> epgForChannel(
    int profileId,
    String channelId,
    DateTime from,
    DateTime to,
  ) =>
      (select(epgPrograms)
            ..where((e) =>
                e.profileId.equals(profileId) &
                e.channelId.equals(channelId) &
                e.stop.isBiggerThanValue(from) &
                e.start.isSmallerThanValue(to))
            ..orderBy([(e) => OrderingTerm.asc(e.start)]))
          .get();

  Future<Map<String, List<EpgProgramRow>>> epgForChannels(
    int profileId,
    Iterable<String> channelIds,
    DateTime from,
    DateTime to,
  ) async {
    final ids = channelIds.toSet().toList();
    final result = <String, List<EpgProgramRow>>{};
    for (var i = 0; i < ids.length; i += 500) {
      final slice = ids.sublist(i, i + 500 > ids.length ? ids.length : i + 500);
      final rows = await (select(epgPrograms)
            ..where((e) =>
                e.profileId.equals(profileId) &
                e.channelId.isIn(slice) &
                e.stop.isBiggerThanValue(from) &
                e.start.isSmallerThanValue(to))
            ..orderBy([(e) => OrderingTerm.asc(e.start)]))
          .get();
      for (final r in rows) {
        result.putIfAbsent(r.channelId, () => []).add(r);
      }
    }
    return result;
  }

  // -------------------------------------------------------------- Favoriten

  Stream<Set<String>> watchFavoriteIds(int profileId, int kind) =>
      (select(favorites)
            ..where((f) => f.profileId.equals(profileId) & f.kind.equals(kind)))
          .watch()
          .map((rows) => rows.map((r) => r.itemId).toSet());

  Future<void> toggleFavorite(int profileId, int kind, String itemId) =>
      transaction(() async {
        final existing = await (select(favorites)
              ..where((f) =>
                  f.profileId.equals(profileId) &
                  f.kind.equals(kind) &
                  f.itemId.equals(itemId)))
            .getSingleOrNull();
        if (existing != null) {
          await (delete(favorites)
                ..where((f) =>
                    f.profileId.equals(profileId) &
                    f.kind.equals(kind) &
                    f.itemId.equals(itemId)))
              .go();
        } else {
          await into(favorites).insert(FavoritesCompanion.insert(
            profileId: profileId,
            kind: kind,
            itemId: itemId,
          ));
        }
      });

  Future<List<MovieRow>> favoriteMovies(int profileId) {
    final q = select(movies).join([
      innerJoin(
        favorites,
        favorites.profileId.equalsExp(movies.profileId) &
            favorites.kind.equals(ContentKind.movie) &
            favorites.itemId.equalsExp(movies.streamId.cast<String>()),
      ),
    ])
      ..where(movies.profileId.equals(profileId))
      ..orderBy([OrderingTerm.desc(favorites.addedAt)]);
    return q.map((r) => r.readTable(movies)).get();
  }

  Future<List<SeriesRow>> favoriteSeries(int profileId) {
    final q = select(seriesItems).join([
      innerJoin(
        favorites,
        favorites.profileId.equalsExp(seriesItems.profileId) &
            favorites.kind.equals(ContentKind.series) &
            favorites.itemId.equalsExp(seriesItems.seriesId.cast<String>()),
      ),
    ])
      ..where(seriesItems.profileId.equals(profileId))
      ..orderBy([OrderingTerm.desc(favorites.addedAt)]);
    return q.map((r) => r.readTable(seriesItems)).get();
  }

  // ------------------------------------------------------------ Weitersehen

  Future<void> saveProgress(WatchProgressCompanion entry) =>
      into(watchProgress).insertOnConflictUpdate(entry);

  Future<WatchProgressRow?> progressFor(int profileId, int kind, String itemId) =>
      (select(watchProgress)
            ..where((w) =>
                w.profileId.equals(profileId) &
                w.kind.equals(kind) &
                w.itemId.equals(itemId)))
          .getSingleOrNull();

  Stream<Map<String, WatchProgressRow>> watchProgressForSeries(
          int profileId, int seriesId) =>
      (select(watchProgress)
            ..where((w) =>
                w.profileId.equals(profileId) & w.seriesId.equals(seriesId)))
          .watch()
          .map((rows) => {for (final r in rows) r.itemId: r});

  Future<void> deleteProgress(int profileId, int kind, String itemId) =>
      (delete(watchProgress)
            ..where((w) =>
                w.profileId.equals(profileId) &
                w.kind.equals(kind) &
                w.itemId.equals(itemId)))
          .go();

  /// Unfertige Titel (5 %–92 % gesehen), neueste zuerst.
  /// Pro Serie nur die zuletzt gesehene Episode.
  Stream<List<WatchProgressRow>> watchContinueWatching(int profileId,
      {int limit = 30}) {
    return (select(watchProgress)
          ..where((w) => w.profileId.equals(profileId))
          ..orderBy([(w) => OrderingTerm.desc(w.updatedAt)]))
        .watch()
        .map((rows) {
      final seenSeries = <int>{};
      final result = <WatchProgressRow>[];
      for (final r in rows) {
        if (r.durationMs <= 0) continue;
        final ratio = r.positionMs / r.durationMs;
        if (ratio < 0.05 || ratio > 0.92) continue;
        if (r.seriesId != null && !seenSeries.add(r.seriesId!)) continue;
        result.add(r);
        if (result.length >= limit) break;
      }
      return result;
    });
  }
}
