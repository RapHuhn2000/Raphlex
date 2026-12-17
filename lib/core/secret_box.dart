import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:encrypt/encrypt.dart' as enc;
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../data/db/database.dart';
import '../features/nas/nas_server.dart';
import '../state/providers.dart';

/// Verschlüsselt gespeicherte Passwörter (Profile, NAS) mit AES-GCM.
///
/// Der Schlüssel liegt im sicheren Speicher des Geräts (Android Keystore, Windows-Anmeldeinformationen),
/// nicht neben den Daten. Ist dieser Speicher nicht nutzbar, bleibt alles wie früher unverschlüsselt,
/// damit niemand ausgesperrt wird. Lässt sich ein Passwort später nicht mehr entschlüsseln
/// (z. B. nach dem Zurückspielen einer Sicherung auf ein anderes Gerät), gilt es als leer
/// und wird im Profil neu eingegeben.
class SecretBox {
  SecretBox._(this._key);

  static const _prefix = 'enc1:';
  static const _storageKey = 'raphlex.secretKey';
  static SecretBox _instance = SecretBox._(null);

  final enc.Key? _key;

  static SecretBox get instance => _instance;

  /// Lädt oder erzeugt den Schlüssel. Bei jedem Problem bleibt die Verschlüsselung aus.
  static Future<void> init() async {
    try {
      const storage = FlutterSecureStorage();
      var b64 = await storage.read(key: _storageKey);
      if (b64 == null) {
        final r = Random.secure();
        final bytes = Uint8List.fromList(List<int>.generate(32, (_) => r.nextInt(256)));
        b64 = base64Encode(bytes);
        await storage.write(key: _storageKey, value: b64);
        // Nur verwenden, wenn der Schlüssel wirklich wieder lesbar abgelegt wurde.
        if (await storage.read(key: _storageKey) != b64) throw StateError('Schlüssel nicht gespeichert');
      }
      final raw = base64Decode(b64);
      if (raw.length != 32) throw StateError('Schlüssel unbrauchbar');
      _instance = SecretBox._(enc.Key(Uint8List.fromList(raw)));
    } catch (_) {
      _instance = SecretBox._(null);
    }
  }

  /// Für Tests: eigenen Schlüssel setzen (null = ausgeschaltet).
  @visibleForTesting
  static void useKey(Uint8List? key) => _instance = SecretBox._(key == null ? null : enc.Key(key));

  bool get available => _key != null;

  bool isSealed(String s) => s.startsWith(_prefix);

  /// Verschlüsselt [plain]. Ohne Schlüssel, bei leerem oder schon verschlüsseltem Text unverändert.
  String seal(String plain) {
    final k = _key;
    if (k == null || plain.isEmpty || isSealed(plain)) return plain;
    try {
      final iv = enc.IV.fromSecureRandom(12);
      final e = enc.Encrypter(enc.AES(k, mode: enc.AESMode.gcm));
      final out = e.encryptBytes(utf8.encode(plain), iv: iv);
      final result = '$_prefix${base64Encode([...iv.bytes, ...out.bytes])}';
      // Sicherung: nur ablegen, wenn es sich fehlerfrei zurückholen lässt.
      return open(result) == plain ? result : plain;
    } catch (_) {
      return plain;
    }
  }

  /// Gibt das Klartext-Passwort zurück. Unverschlüsselte Werte (alte Daten) bleiben unverändert;
  /// was sich nicht entschlüsseln lässt, wird zu einem leeren Text.
  String open(String stored) {
    if (!isSealed(stored)) return stored;
    final k = _key;
    if (k == null) return '';
    try {
      final data = base64Decode(stored.substring(_prefix.length));
      if (data.length <= 12) return '';
      final iv = enc.IV(Uint8List.fromList(data.sublist(0, 12)));
      final e = enc.Encrypter(enc.AES(k, mode: enc.AESMode.gcm));
      final plain = e.decryptBytes(enc.Encrypted(Uint8List.fromList(data.sublist(12))), iv: iv);
      return utf8.decode(plain);
    } catch (_) {
      return '';
    }
  }
}

/// Klartext-Passwort eines Profils (aus der verschlüsselten oder alten Form).
extension ProfilePassword on ProfileRow {
  String get plainPassword => SecretBox.instance.open(password);
}

/// Verschlüsselt beim Start einmalig alle noch unverschlüsselten Passwörter.
final credentialMigrationProvider = FutureProvider<void>((ref) async {
  final box = SecretBox.instance;
  if (!box.available) return;
  try {
    final db = ref.read(databaseProvider);
    for (final p in await db.allProfiles()) {
      if (p.password.isEmpty || box.isSealed(p.password)) continue;
      final sealed = box.seal(p.password);
      if (sealed != p.password) {
        await db.updateProfile(p.id, ProfilesCompanion(password: Value(sealed)));
      }
    }
    await ref.read(nasServersProvider.notifier).resave();
  } catch (_) {
    // Bleibt unverschlüsselt und läuft wie bisher; beim nächsten Start gibt es einen neuen Versuch.
  }
});
