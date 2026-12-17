import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/secret_box.dart';
import '../../state/settings.dart';

/// Zugangsdaten einer SMB-Freigabe (NAS, Windows-PC, Samba).
class NasServer {
  const NasServer({
    required this.id,
    required this.name,
    required this.host,
    required this.share,
    this.user = '',
    this.password = '',
    this.domain = '',
  });

  final String id;
  final String name;

  /// IP oder Hostname, optional mit Port (`192.168.1.10`, `nas.local:445`).
  final String host;

  /// Name der Freigabe, z. B. `Filme`.
  final String share;
  final String user;
  final String password;
  final String domain;

  String get label => name.isNotEmpty ? name : '$host/$share';

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'host': host,
        'share': share,
        'user': user,
        'password': SecretBox.instance.seal(password),
        'domain': domain,
      };

  factory NasServer.fromJson(Map<String, dynamic> j) => NasServer(
        id: j['id'] as String,
        name: j['name'] as String? ?? '',
        host: j['host'] as String? ?? '',
        share: j['share'] as String? ?? '',
        user: j['user'] as String? ?? '',
        password: SecretBox.instance.open(j['password'] as String? ?? ''),
        domain: j['domain'] as String? ?? '',
      );

  /// Zerlegt Eingaben wie `\\nas\Filme`, `smb://nas/Filme` oder `nas/Filme`
  /// in Host und Freigabe. Gibt `null` zurück, wenn kein Host erkennbar ist.
  static ({String host, String share})? parseAddress(String input) {
    var s = input.trim().replaceAll('\\', '/');
    s = s.replaceFirst(RegExp(r'^smb://', caseSensitive: false), '');
    final parts = s.split('/').where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return null;
    return (host: parts.first, share: parts.length > 1 ? parts[1] : '');
  }
}

/// Gespeicherte NAS-Server (lokal in den App-Einstellungen).
class NasServersController extends Notifier<List<NasServer>> {
  static const kPrefsKey = 'nas.servers';

  @override
  List<NasServer> build() {
    final raw = ref.read(sharedPreferencesProvider).getString(kPrefsKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      return (jsonDecode(raw) as List)
          .map((e) => NasServer.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> _save(List<NasServer> list) async {
    state = list;
    await ref
        .read(sharedPreferencesProvider)
        .setString(kPrefsKey, jsonEncode(list.map((s) => s.toJson()).toList()));
  }

  Future<void> upsert(NasServer server) {
    final list = [...state];
    final i = list.indexWhere((s) => s.id == server.id);
    if (i >= 0) {
      list[i] = server;
    } else {
      list.add(server);
    }
    return _save(list);
  }

  /// Speichert alle Server neu, damit alte Klartext-Passwörter verschlüsselt abgelegt werden.
  Future<void> resave() => _save([...state]);

  Future<void> remove(String id) => _save(state.where((s) => s.id != id).toList());
}

final nasServersProvider =
    NotifierProvider<NasServersController, List<NasServer>>(NasServersController.new);

/// Dateiendungen, die als Video angezeigt und abgespielt werden.
const kNasVideoExtensions = {
  'mkv', 'mp4', 'm4v', 'avi', 'mov', 'wmv', 'ts', 'm2ts', 'mts', 'mpg', 'mpeg',
  'webm', 'flv', 'vob', 'divx', '3gp', 'ogv',
};

bool isNasVideo(String name) {
  final dot = name.lastIndexOf('.');
  if (dot < 0) return false;
  return kNasVideoExtensions.contains(name.substring(dot + 1).toLowerCase());
}
