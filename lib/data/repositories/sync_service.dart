import 'dart:io';
import 'dart:isolate';

import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/secret_box.dart';
import '../db/database.dart';
import '../epg/xmltv_parser.dart';
import '../xtream/xtream_client.dart';
import '../xtream/xtream_models.dart';

/// Fortschrittsmeldung während der Synchronisierung.
class SyncProgress {
  const SyncProgress(this.message, {this.step = 0, this.totalSteps = 0});

  final String message;
  final int step;
  final int totalSteps;

  double? get fraction => totalSteps == 0 ? null : step / totalSteps;
}

typedef ProgressCallback = void Function(SyncProgress progress);

/// Gleicht Kategorien, Sender, Filme, Serien und EPG mit dem Server ab.
class SyncService {
  const SyncService(this.db);

  final AppDatabase db;

  XtreamClient clientFor(ProfileRow profile) => XtreamClient(
        XtreamCredentials(
          serverUrl: profile.serverUrl,
          username: profile.username,
          password: profile.plainPassword,
        ),
      );

  /// Aktualisiert Status/Ablaufdatum/Verbindungen des Accounts.
  Future<XtreamAccountInfo> refreshAccount(ProfileRow profile) async {
    final info = await clientFor(profile).authenticate();
    await db.updateProfile(
      profile.id,
      ProfilesCompanion(
        status: Value(info.status),
        expiresAt: Value(info.expiresAt),
        maxConnections: Value(info.maxConnections),
        activeConnections: Value(info.activeConnections),
        serverOffsetMinutes: Value(info.serverUtcOffset.inMinutes),
      ),
    );
    return info;
  }

  /// Vollständiger Katalog-Sync (ohne EPG).
  Future<void> syncCatalog(ProfileRow profile, {ProgressCallback? onProgress}) async {
    const total = 5;
    void report(String m, int step) =>
        onProgress?.call(SyncProgress(m, step: step, totalSteps: total));

    final client = clientFor(profile);
    report('Account wird geprüft …', 0);
    await refreshAccount(profile);

    report('Live-TV wird geladen …', 1);
    final liveCats = await client.getLiveCategories();
    final live = await client.getLiveStreams();
    await db.replaceCategories(
        profile.id, ContentKind.live, _cats(profile.id, ContentKind.live, liveCats));
    await db.replaceLiveChannels(profile.id, [
      for (var i = 0; i < live.length; i++)
        LiveChannelsCompanion.insert(
          profileId: profile.id,
          streamId: live[i].streamId,
          number: live[i].number,
          name: live[i].name,
          icon: Value(live[i].icon),
          categoryId: Value(live[i].categoryId),
          epgChannelId: Value(live[i].epgChannelId),
          hasArchive: Value(live[i].hasArchive),
          archiveDays: Value(live[i].archiveDays),
          position: i,
        ),
    ]);

    report('Filme werden geladen …', 2);
    final vodCats = await client.getVodCategories();
    final vod = await client.getVodStreams();
    await db.replaceCategories(
        profile.id, ContentKind.movie, _cats(profile.id, ContentKind.movie, vodCats));
    await db.replaceMovies(profile.id, [
      for (var i = 0; i < vod.length; i++)
        MoviesCompanion.insert(
          profileId: profile.id,
          streamId: vod[i].streamId,
          name: vod[i].name,
          icon: Value(vod[i].icon),
          categoryId: Value(vod[i].categoryId),
          rating: Value(vod[i].rating),
          addedAt: Value(vod[i].added),
          extension: vod[i].extension,
          position: i,
        ),
    ]);

    report('Serien werden geladen …', 3);
    final seriesCats = await client.getSeriesCategories();
    final series = await client.getSeries();
    await db.replaceCategories(profile.id, ContentKind.series,
        _cats(profile.id, ContentKind.series, seriesCats));
    await db.replaceSeries(profile.id, [
      for (var i = 0; i < series.length; i++)
        SeriesItemsCompanion.insert(
          profileId: profile.id,
          seriesId: series[i].seriesId,
          name: series[i].name,
          cover: Value(series[i].cover),
          categoryId: Value(series[i].categoryId),
          rating: Value(series[i].rating),
          plot: Value(series[i].plot),
          genre: Value(series[i].genre),
          releaseDate: Value(series[i].releaseDate),
          lastModified: Value(series[i].lastModified),
          position: i,
        ),
    ]);

    await db.updateProfile(
        profile.id, ProfilesCompanion(lastSyncAt: Value(DateTime.now())));
    report('Fertig', total);
  }

  /// Lädt das XMLTV und speichert das Zeitfenster
  /// [pastDays] Tage zurück (Catch-up) bis [futureDays] Tage voraus.
  Future<int> syncEpg(
    ProfileRow profile, {
    int pastDays = 2,
    int futureDays = 3,
    ProgressCallback? onProgress,
  }) async {
    onProgress?.call(const SyncProgress('TV-Guide wird geladen …'));
    final tmpDir = await getTemporaryDirectory();
    final file = File(p.join(tmpDir.path, 'raphlex_epg_${profile.id}.xml'));
    try {
      await clientFor(profile).downloadXmltv(file);
      onProgress?.call(const SyncProgress('TV-Guide wird verarbeitet …'));

      final now = DateTime.now().toUtc();
      final from = now.subtract(Duration(days: pastDays));
      final to = now.add(Duration(days: futureDays));
      final path = file.path;

      // Parsen im eigenen Isolate -> UI bleibt flüssig.
      final columns = await Isolate.run(() => _parseColumns(path, from, to));

      var inserted = 0;
      await db.replaceEpg(profile.id, (insert) async {
        const chunk = 5000;
        for (var i = 0; i < columns.length; i += chunk) {
          final end = i + chunk > columns.length ? columns.length : i + chunk;
          await insert([
            for (var j = i; j < end; j++)
              EpgProgramsCompanion.insert(
                profileId: profile.id,
                channelId: columns.channels[j],
                start: DateTime.fromMillisecondsSinceEpoch(columns.starts[j],
                    isUtc: true),
                stop: DateTime.fromMillisecondsSinceEpoch(columns.stops[j],
                    isUtc: true),
                title: columns.titles[j],
                description: Value(columns.descriptions[j]),
              ),
          ]);
          inserted = end;
        }
      });
      await db.updateProfile(
          profile.id, ProfilesCompanion(lastEpgSyncAt: Value(DateTime.now())));
      return inserted;
    } finally {
      if (file.existsSync()) await file.delete();
    }
  }

  static List<CategoriesCompanion> _cats(
          int profileId, int kind, List<XtreamCategory> cats) =>
      [
        for (var i = 0; i < cats.length; i++)
          CategoriesCompanion.insert(
            profileId: profileId,
            kind: kind,
            categoryId: cats[i].id,
            name: cats[i].name,
            position: i,
          ),
      ];
}

/// Spaltenweise Darstellung (günstig zwischen Isolates zu kopieren).
class _EpgColumns {
  final channels = <String>[];
  final starts = <int>[];
  final stops = <int>[];
  final titles = <String>[];
  final descriptions = <String?>[];

  int get length => channels.length;
}

Future<_EpgColumns> _parseColumns(String path, DateTime from, DateTime to) async {
  final columns = _EpgColumns();
  final parser = XmltvParser(from: from, to: to);
  await for (final chunk in parser.parseFile(File(path))) {
    for (final e in chunk) {
      columns.channels.add(e.channelId);
      columns.starts.add(e.start.millisecondsSinceEpoch);
      columns.stops.add(e.stop.millisecondsSinceEpoch);
      columns.titles.add(e.title);
      columns.descriptions.add(e.description);
    }
  }
  return columns;
}
