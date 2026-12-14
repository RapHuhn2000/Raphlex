import 'package:drift/drift.dart';

/// Inhaltsarten (für Kategorien, Favoriten, Fortschritt).
abstract final class ContentKind {
  static const int live = 0;
  static const int movie = 1;
  static const int series = 2;
  static const int episode = 3;

  /// Datei von einer NAS-Freigabe (kein Fortschritt, keine DB-Einträge).
  static const int nas = 9;
}

@DataClassName('ProfileRow')
class Profiles extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();
  TextColumn get serverUrl => text()();
  TextColumn get username => text()();
  TextColumn get password => text()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get lastSyncAt => dateTime().nullable()();
  DateTimeColumn get lastEpgSyncAt => dateTime().nullable()();
  IntColumn get serverOffsetMinutes =>
      integer().withDefault(const Constant(0))();
  TextColumn get status => text().nullable()();
  DateTimeColumn get expiresAt => dateTime().nullable()();
  IntColumn get maxConnections => integer().nullable()();
  IntColumn get activeConnections => integer().nullable()();
}

@DataClassName('CategoryRow')
class Categories extends Table {
  IntColumn get profileId =>
      integer().references(Profiles, #id, onDelete: KeyAction.cascade)();
  IntColumn get kind => integer()();
  TextColumn get categoryId => text()();
  TextColumn get name => text()();
  IntColumn get position => integer()();
  BoolColumn get hidden => boolean().withDefault(const Constant(false))();
  BoolColumn get locked => boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>> get primaryKey => {profileId, kind, categoryId};
}

@DataClassName('LiveChannelRow')
@TableIndex(name: 'idx_live_cat', columns: {#profileId, #categoryId})
class LiveChannels extends Table {
  IntColumn get profileId =>
      integer().references(Profiles, #id, onDelete: KeyAction.cascade)();
  IntColumn get streamId => integer()();
  IntColumn get number => integer()();
  TextColumn get name => text()();
  TextColumn get icon => text().nullable()();
  TextColumn get categoryId => text().nullable()();
  TextColumn get epgChannelId => text().nullable()();
  BoolColumn get hasArchive => boolean().withDefault(const Constant(false))();
  IntColumn get archiveDays => integer().withDefault(const Constant(0))();
  IntColumn get position => integer()();

  @override
  Set<Column<Object>> get primaryKey => {profileId, streamId};
}

@DataClassName('MovieRow')
@TableIndex(name: 'idx_movie_cat', columns: {#profileId, #categoryId})
class Movies extends Table {
  IntColumn get profileId =>
      integer().references(Profiles, #id, onDelete: KeyAction.cascade)();
  IntColumn get streamId => integer()();
  TextColumn get name => text()();
  TextColumn get icon => text().nullable()();
  TextColumn get categoryId => text().nullable()();
  RealColumn get rating => real().nullable()();
  DateTimeColumn get addedAt => dateTime().nullable()();
  TextColumn get extension => text()();
  IntColumn get position => integer()();

  @override
  Set<Column<Object>> get primaryKey => {profileId, streamId};
}

@DataClassName('SeriesRow')
@TableIndex(name: 'idx_series_cat', columns: {#profileId, #categoryId})
class SeriesItems extends Table {
  IntColumn get profileId =>
      integer().references(Profiles, #id, onDelete: KeyAction.cascade)();
  IntColumn get seriesId => integer()();
  TextColumn get name => text()();
  TextColumn get cover => text().nullable()();
  TextColumn get categoryId => text().nullable()();
  RealColumn get rating => real().nullable()();
  TextColumn get plot => text().nullable()();
  TextColumn get genre => text().nullable()();
  TextColumn get releaseDate => text().nullable()();
  DateTimeColumn get lastModified => dateTime().nullable()();
  IntColumn get position => integer()();

  @override
  Set<Column<Object>> get primaryKey => {profileId, seriesId};
}

@DataClassName('EpgProgramRow')
@TableIndex(name: 'idx_epg_channel', columns: {#profileId, #channelId, #start})
class EpgPrograms extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get profileId =>
      integer().references(Profiles, #id, onDelete: KeyAction.cascade)();
  TextColumn get channelId => text()();
  DateTimeColumn get start => dateTime()();
  DateTimeColumn get stop => dateTime()();
  TextColumn get title => text()();
  TextColumn get description => text().nullable()();
}

@DataClassName('FavoriteRow')
class Favorites extends Table {
  IntColumn get profileId =>
      integer().references(Profiles, #id, onDelete: KeyAction.cascade)();
  IntColumn get kind => integer()();
  TextColumn get itemId => text()();
  DateTimeColumn get addedAt => dateTime().withDefault(currentDateAndTime)();

  /// Eigener Favoriten-Ordner (`null` = ohne Ordner). Seit Schema 2.
  IntColumn get folderId => integer()
      .nullable()
      .references(FavoriteFolders, #id, onDelete: KeyAction.setNull)();

  @override
  Set<Column<Object>> get primaryKey => {profileId, kind, itemId};
}

/// Eigene Unterordner für Favoriten (z. B. „Sport“, „Kinder“). Seit Schema 2.
@DataClassName('FavoriteFolderRow')
class FavoriteFolders extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get profileId =>
      integer().references(Profiles, #id, onDelete: KeyAction.cascade)();
  IntColumn get kind => integer()();
  TextColumn get name => text()();
  IntColumn get position => integer().withDefault(const Constant(0))();
}

@DataClassName('WatchProgressRow')
class WatchProgress extends Table {
  IntColumn get profileId =>
      integer().references(Profiles, #id, onDelete: KeyAction.cascade)();

  /// [ContentKind.movie] oder [ContentKind.episode].
  IntColumn get kind => integer()();
  TextColumn get itemId => text()();
  IntColumn get seriesId => integer().nullable()();
  TextColumn get title => text()();
  TextColumn get subtitle => text().nullable()();
  TextColumn get poster => text().nullable()();
  TextColumn get extension => text()();
  IntColumn get positionMs => integer()();
  IntColumn get durationMs => integer()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {profileId, kind, itemId};
}
