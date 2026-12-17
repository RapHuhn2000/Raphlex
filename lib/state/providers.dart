import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/secret_box.dart';
import '../data/db/database.dart';
import '../data/repositories/sync_service.dart';
import '../data/xtream/xtream_client.dart';
import '../data/xtream/xtream_models.dart';
import 'settings.dart';

final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

final syncServiceProvider =
    Provider<SyncService>((ref) => SyncService(ref.watch(databaseProvider)));

final profilesProvider = StreamProvider<List<ProfileRow>>(
    (ref) => ref.watch(databaseProvider).watchProfiles());

/// ID des aktiven Profils (persistiert).
class ActiveProfileController extends Notifier<int?> {
  static const _key = 'activeProfileId';

  @override
  int? build() => ref.watch(sharedPreferencesProvider).getInt(_key);

  Future<void> select(int? id) async {
    final prefs = ref.read(sharedPreferencesProvider);
    if (id == null) {
      await prefs.remove(_key);
    } else {
      await prefs.setInt(_key, id);
    }
    state = id;
  }
}

final activeProfileIdProvider =
    NotifierProvider<ActiveProfileController, int?>(ActiveProfileController.new);

final activeProfileProvider = StreamProvider<ProfileRow?>((ref) {
  final id = ref.watch(activeProfileIdProvider);
  if (id == null) return Stream.value(null);
  return ref.watch(databaseProvider).watchProfile(id);
});

/// Zugangsdaten des aktiven Profils (für Stream-URLs).
final activeCredentialsProvider = Provider<XtreamCredentials?>((ref) {
  final profile = ref.watch(activeProfileProvider).value;
  if (profile == null) return null;
  return XtreamCredentials(
    serverUrl: profile.serverUrl,
    username: profile.username,
    password: profile.plainPassword,
  );
});

final activeClientProvider = Provider<XtreamClient?>((ref) {
  final creds = ref.watch(activeCredentialsProvider);
  return creds == null ? null : XtreamClient(creds);
});

// --------------------------------------------------------------------- Sync

class SyncState {
  const SyncState({
    this.running = false,
    this.progress,
    this.error,
    this.epgRunning = false,
  });

  final bool running;
  final SyncProgress? progress;
  final String? error;
  final bool epgRunning;
}

class SyncController extends Notifier<SyncState> {
  @override
  SyncState build() => const SyncState();

  /// Synchronisiert Katalog und anschließend (im Hintergrund) den TV-Guide.
  Future<bool> syncAll(ProfileRow profile, {bool includeEpg = true}) async {
    if (state.running) return false;
    final service = ref.read(syncServiceProvider);
    state = const SyncState(
        running: true, progress: SyncProgress('Synchronisierung startet …'));
    try {
      await service.syncCatalog(profile, onProgress: (p) {
        state = SyncState(running: true, progress: p);
      });
      state = const SyncState();
    } on Object catch (e) {
      state = SyncState(error: e.toString());
      return false;
    }
    if (includeEpg) await syncEpg(profile);
    return true;
  }

  Future<void> syncEpg(ProfileRow profile) async {
    if (state.epgRunning) return;
    final service = ref.read(syncServiceProvider);
    final pastDays = ref.read(settingsProvider).epgPastDays;
    state = SyncState(
        epgRunning: true, progress: const SyncProgress('TV-Guide wird geladen …'));
    try {
      await service.syncEpg(profile, pastDays: pastDays, onProgress: (p) {
        state = SyncState(epgRunning: true, progress: p);
      });
      state = const SyncState();
    } on Object catch (e) {
      state = SyncState(error: 'TV-Guide: $e');
    }
  }

  /// Wie alt der TV-Guide höchstens sein darf, bevor er neu geladen wird.
  static const epgMaxAge = Duration(hours: 3);

  /// Automatischer Abgleich: Katalog nach [maxAge], TV-Guide nach [epgMaxAge].
  Future<void> syncIfStale(ProfileRow profile,
      {Duration maxAge = const Duration(hours: 12)}) async {
    final now = DateTime.now();
    final last = profile.lastSyncAt;
    if (last == null || now.difference(last) > maxAge) {
      await syncAll(profile);
      return;
    }
    final lastEpg = profile.lastEpgSyncAt;
    if (lastEpg == null || now.difference(lastEpg) > epgMaxAge) {
      await syncEpg(profile);
    }
  }

  /// Prüft regelmäßig (alle 15 min), ob der TV-Guide neu geladen werden muss,
  /// damit „Jetzt/Danach“ überall aktuell bleibt. Gibt den Timer zurück.
  Timer startAutoRefresh(int profileId) => Timer.periodic(const Duration(minutes: 15), (_) async {
        if (!ref.mounted || state.running || state.epgRunning) return;
        final profile = await ref.read(databaseProvider).watchProfile(profileId).first;
        if (profile != null && ref.mounted) await syncIfStale(profile);
      });

  void clearError() => state = const SyncState();
}

final syncControllerProvider =
    NotifierProvider<SyncController, SyncState>(SyncController.new);

// ------------------------------------------------------------ Favoriten etc.

/// Angefangene Filme (`stream-ID → Anteil`) und Serien (`Serien-ID → Anteil der zuletzt
/// gesehenen Folge`) für die Fortschrittsbalken auf den Covern.
typedef PosterProgress = ({Map<String, double> movies, Map<String, double> series});

final posterProgressProvider = StreamProvider<PosterProgress>((ref) {
  final id = ref.watch(activeProfileIdProvider);
  if (id == null) return Stream.value((movies: const {}, series: const {}));
  return ref.watch(databaseProvider).watchAllProgress(id).map((rows) {
    final movies = <String, double>{};
    final series = <String, double>{};
    for (final r in rows) {
      if (r.durationMs <= 0) continue;
      final ratio = (r.positionMs / r.durationMs).clamp(0.0, 1.0);
      if (ratio < 0.03 || ratio > 0.92) continue; // nicht angefangen oder fertig
      if (r.kind == ContentKind.movie) {
        movies[r.itemId] = ratio;
      } else if (r.seriesId != null) {
        series.putIfAbsent('${r.seriesId}', () => ratio); // neueste Folge zuerst
      }
    }
    return (movies: movies, series: series);
  });
});

/// Favoriten-IDs des aktiven Profils für eine Inhaltsart.
final favoriteIdsProvider = StreamProvider.family<Set<String>, int>((ref, kind) {
  final id = ref.watch(activeProfileIdProvider);
  if (id == null) return Stream.value(const {});
  return ref.watch(databaseProvider).watchFavoriteIds(id, kind);
});

/// Kategorien (ohne ausgeblendete) des aktiven Profils.
/// Eigene Favoriten-Ordner des aktiven Profils.
final favoriteFoldersProvider =
    StreamProvider.family<List<FavoriteFolderRow>, int>((ref, kind) {
  final id = ref.watch(activeProfileIdProvider);
  if (id == null) return Stream.value(const []);
  return ref.watch(databaseProvider).watchFavoriteFolders(id, kind);
});

final categoriesProvider =
    StreamProvider.family<List<CategoryRow>, int>((ref, kind) {
  final id = ref.watch(activeProfileIdProvider);
  if (id == null) return Stream.value(const []);
  return ref.watch(databaseProvider).watchCategories(id, kind);
});

/// Alle Kategorien inkl. ausgeblendeter (für den Kategorien-Manager).
final allCategoriesProvider =
    StreamProvider.family<List<CategoryRow>, int>((ref, kind) {
  final id = ref.watch(activeProfileIdProvider);
  if (id == null) return Stream.value(const []);
  return ref
      .watch(databaseProvider)
      .watchCategories(id, kind, includeHidden: true);
});

final continueWatchingProvider = StreamProvider<List<WatchProgressRow>>((ref) {
  final id = ref.watch(activeProfileIdProvider);
  if (id == null) return Stream.value(const []);
  return ref.watch(databaseProvider).watchContinueWatching(id);
});
