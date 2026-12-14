import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dart_smb2/dart_smb2.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/database.dart';
import '../../state/providers.dart';
import '../../state/settings.dart';
import '../nas/nas_server.dart';
import '../nas/nas_service.dart';
import 'favorites_transfer.dart';

/// Ablage für den Abgleich (NAS-Ordner oder Test-Speicher).
abstract class SyncStore {
  Future<String?> read(String name);
  Future<void> write(String name, String content);
}

class NasSyncStore implements SyncStore {
  NasSyncStore(this.pool, {this.folder = 'Raphlex/Favoriten'});
  final Smb2Pool pool;
  final String folder;

  @override
  Future<String?> read(String name) async {
    try {
      return utf8.decode(await pool.readFile('$folder/$name'), allowMalformed: true);
    } on Smb2Exception catch (e) {
      if (e.type == Smb2ErrorType.notFound) return null;
      rethrow;
    }
  }

  @override
  Future<void> write(String name, String content) async {
    await pool.mkdir(folder, recursive: true);
    await pool.writeFile('$folder/$name', Uint8List.fromList(utf8.encode(content)));
  }
}

/// Inhalt ohne Zeitstempel – um echte Änderungen zu erkennen.
String favoritesSignature(FavoritesBackup b) {
  final folders = [for (final f in b.folders) '${f.kind}:${f.name}']..sort();
  final items = [for (final i in b.items) '${i.kind}:${i.name}:${i.folder ?? ''}']..sort();
  return '${folders.join('\n')}\n--\n${items.join('\n')}';
}

/// Dateiname je Zugang (derselbe Benutzername auf allen Geräten).
String syncFileName(String username) {
  final safe = username.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9._-]'), '_');
  return 'favoriten-${safe.isEmpty ? 'profil' : safe}.json';
}

enum SyncOutcome { uploaded, downloaded, unchanged }

/// Kern des Abgleichs: neuere Seite gewinnt, hochgeladen wird nur nach eigenen Änderungen.
///
/// [state] hält je Profil: zuletzt abgeglichener Stand (Zeit + Inhalt) und ob
/// seitdem lokal geändert wurde.
Future<SyncOutcome> syncFavorites({
  required AppDatabase db,
  required int profileId,
  required SyncStore store,
  required String fileName,
  required FavoritesSyncState state,
}) async {
  final remoteText = await store.read(fileName);
  final remote = remoteText == null ? null : FavoritesBackup.decode(remoteText);
  final local = await buildFavoritesBackup(db, profileId);

  if (remote != null &&
      !state.dirty &&
      remote.exportedAt.isAfter(state.lastSync ?? DateTime(2000)) &&
      favoritesSignature(remote) != state.lastSignature) {
    // Anderes Gerät hat geändert → übernehmen (ersetzt die lokale Liste).
    await db.clearFavorites(profileId);
    await applyFavoritesBackup(db, profileId, remote);
    state
      ..lastSync = remote.exportedAt
      ..lastSignature = favoritesSignature(remote)
      ..dirty = false;
    return SyncOutcome.downloaded;
  }

  final localSig = favoritesSignature(local);
  final needsUpload =
      remote == null ||
      (state.dirty && localSig != favoritesSignature(remote)) ||
      (state.lastSync == null && localSig != favoritesSignature(remote) && local.items.isNotEmpty);
  if (needsUpload && (local.items.isNotEmpty || local.folders.isNotEmpty || remote != null)) {
    final now = DateTime.now();
    final out = FavoritesBackup(
      exportedAt: now,
      profileName: local.profileName,
      folders: local.folders,
      items: local.items,
    );
    await store.write(fileName, out.encode());
    state
      ..lastSync = now
      ..lastSignature = localSig
      ..dirty = false;
    return SyncOutcome.uploaded;
  }
  state.dirty = false;
  if (remote != null) {
    state
      ..lastSync = remote.exportedAt
      ..lastSignature = favoritesSignature(remote);
  }
  return SyncOutcome.unchanged;
}

class FavoritesSyncState {
  FavoritesSyncState({this.lastSync, this.lastSignature, this.dirty = false});
  DateTime? lastSync;
  String? lastSignature;
  bool dirty;
}

/// Automatischer Favoriten-Abgleich über ein NAS: beim Start und nach Änderungen.
class FavoritesSyncController extends Notifier<FavoritesSyncStatus> {
  static const kServer = 'favsync.server';
  static String _kLast(int id) => 'favsync.last.$id';
  static String _kSig(int id) => 'favsync.sig.$id';
  static String _kDirty(int id) => 'favsync.dirty.$id';

  StreamSubscription<void>? _changes;
  Timer? _debounce;
  bool _applying = false;
  int? _profileId;

  @override
  FavoritesSyncStatus build() {
    ref.onDispose(() {
      _changes?.cancel();
      _debounce?.cancel();
    });
    return FavoritesSyncStatus(serverId: ref.read(sharedPreferencesProvider).getString(kServer));
  }

  Future<void> setServer(String? serverId) async {
    final prefs = ref.read(sharedPreferencesProvider);
    if (serverId == null) {
      await prefs.remove(kServer);
    } else {
      await prefs.setString(kServer, serverId);
    }
    state = FavoritesSyncStatus(serverId: serverId);
    final id = _profileId;
    if (serverId != null && id != null) {
      await prefs.setBool(_kDirty(id), true);
      await syncNow();
    }
  }

  /// Beim Start des Dashboards aufrufen.
  Future<void> start(int profileId) async {
    _profileId = profileId;
    await _changes?.cancel();
    var first = true;
    _changes = ref.read(databaseProvider).watchFavoritesChanged(profileId).listen((_) {
      if (first) {
        first = false;
        return;
      }
      if (_applying || state.serverId == null) return;
      ref.read(sharedPreferencesProvider).setBool(_kDirty(profileId), true);
      _debounce?.cancel();
      _debounce = Timer(const Duration(seconds: 8), syncNow);
    });
    await syncNow();
  }

  Future<void> syncNow() async {
    final profileId = _profileId;
    final serverId = state.serverId;
    if (profileId == null || serverId == null || state.running) return;
    final server = ref.read(nasServersProvider).where((s) => s.id == serverId).firstOrNull;
    if (server == null) {
      state = state.copy(error: 'NAS nicht mehr eingerichtet');
      return;
    }
    state = state.copy(running: true, error: null);
    final prefs = ref.read(sharedPreferencesProvider);
    final db = ref.read(databaseProvider);
    try {
      final profile = await db.profileById(profileId);
      if (profile == null) return;
      final pool = await ref.read(nasServiceProvider).pool(server);
      final st = FavoritesSyncState(
        lastSync: DateTime.tryParse(prefs.getString(_kLast(profileId)) ?? ''),
        lastSignature: prefs.getString(_kSig(profileId)),
        dirty: prefs.getBool(_kDirty(profileId)) ?? false,
      );
      _applying = true;
      final outcome = await syncFavorites(
        db: db,
        profileId: profileId,
        store: NasSyncStore(pool),
        fileName: syncFileName(profile.username),
        state: st,
      );
      if (st.lastSync case final last?) {
        await prefs.setString(_kLast(profileId), last.toIso8601String());
      }
      if (st.lastSignature != null) await prefs.setString(_kSig(profileId), st.lastSignature!);
      await prefs.setBool(_kDirty(profileId), st.dirty);
      state = state.copy(
        running: false,
        lastRun: DateTime.now(),
        lastOutcome: outcome,
        error: null,
      );
    } catch (e) {
      state = state.copy(running: false, error: e is Smb2Exception ? nasErrorText(e) : '$e');
    } finally {
      // Änderungen aus dem Einspielen nicht als eigene Änderung zählen.
      Future<void>.delayed(const Duration(seconds: 2), () => _applying = false);
    }
  }
}

class FavoritesSyncStatus {
  const FavoritesSyncStatus({
    this.serverId,
    this.running = false,
    this.lastRun,
    this.lastOutcome,
    this.error,
  });

  final String? serverId;
  final bool running;
  final DateTime? lastRun;
  final SyncOutcome? lastOutcome;
  final String? error;

  FavoritesSyncStatus copy({
    bool? running,
    DateTime? lastRun,
    SyncOutcome? lastOutcome,
    required String? error,
  }) => FavoritesSyncStatus(
    serverId: serverId,
    running: running ?? this.running,
    lastRun: lastRun ?? this.lastRun,
    lastOutcome: lastOutcome ?? this.lastOutcome,
    error: error,
  );
}

final favoritesSyncProvider = NotifierProvider<FavoritesSyncController, FavoritesSyncStatus>(
  FavoritesSyncController.new,
);
