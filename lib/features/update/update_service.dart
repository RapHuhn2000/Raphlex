import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:dio/dio.dart';
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/constants/app_info.dart';
import '../../core/utils/json_parse.dart';

/// Semantische Version (major.minor.patch[-pre]).
class AppVersion implements Comparable<AppVersion> {
  const AppVersion(this.major, this.minor, this.patch, [this.pre]);

  final int major;
  final int minor;
  final int patch;
  final String? pre;

  static AppVersion? tryParse(String input) {
    var s = input.trim();
    if (s.startsWith('v') || s.startsWith('V')) s = s.substring(1);
    final plus = s.indexOf('+');
    if (plus >= 0) s = s.substring(0, plus);
    final m = RegExp(r'^(\d+)\.(\d+)\.(\d+)(?:-([0-9A-Za-z.-]+))?$').firstMatch(s);
    if (m == null) return null;
    return AppVersion(int.parse(m.group(1)!), int.parse(m.group(2)!),
        int.parse(m.group(3)!), m.group(4));
  }

  @override
  int compareTo(AppVersion other) {
    for (final (a, b) in [(major, other.major), (minor, other.minor), (patch, other.patch)]) {
      if (a != b) return a.compareTo(b);
    }
    // Vorabversion < finale Version.
    if (pre == other.pre) return 0;
    if (pre == null) return 1;
    if (other.pre == null) return -1;
    return _comparePre(pre!, other.pre!);
  }

  static int _comparePre(String a, String b) {
    final pa = a.split('.');
    final pb = b.split('.');
    for (var i = 0; i < pa.length && i < pb.length; i++) {
      final na = int.tryParse(pa[i]);
      final nb = int.tryParse(pb[i]);
      final c = (na != null && nb != null) ? na.compareTo(nb) : pa[i].compareTo(pb[i]);
      if (c != 0) return c;
    }
    return pa.length.compareTo(pb.length);
  }

  bool operator >(AppVersion other) => compareTo(other) > 0;

  @override
  String toString() => '$major.$minor.$patch${pre == null ? '' : '-$pre'}';
}

class ReleaseAsset {
  const ReleaseAsset({required this.name, required this.url, required this.size});

  final String name;
  final String url;
  final int size;
}

class ReleaseInfo {
  const ReleaseInfo({
    required this.version,
    required this.tag,
    required this.notes,
    required this.pageUrl,
    required this.assets,
  });

  final AppVersion version;
  final String tag;
  final String notes;
  final String pageUrl;
  final List<ReleaseAsset> assets;

  static ReleaseInfo? fromJson(Map<String, Object?> json) {
    final tag = asString(json['tag_name']);
    final version = tag == null ? null : AppVersion.tryParse(tag);
    if (tag == null || version == null) return null;
    return ReleaseInfo(
      version: version,
      tag: tag,
      notes: asString(json['body']) ?? '',
      pageUrl: asString(json['html_url']) ?? '${AppInfo.repositoryUrl}/releases',
      assets: [
        for (final a in asList(json['assets']))
          if (asString(asMap(a)['browser_download_url']) case final url?)
            ReleaseAsset(
              name: asString(asMap(a)['name']) ?? p.basename(url),
              url: url,
              size: asInt(asMap(a)['size']) ?? 0,
            ),
      ],
    );
  }
}

/// Ergebnis einer Update-Prüfung.
class UpdateCheck {
  const UpdateCheck({required this.current, required this.release, required this.asset});

  final AppVersion current;
  final ReleaseInfo release;

  /// Passende Datei für dieses Gerät (`null` = nur Release-Seite öffnen).
  final ReleaseAsset? asset;

  bool get canInstallInApp => asset != null;
}

/// Prüft GitHub-Releases, lädt die passende Datei und startet die Installation.
class UpdateService {
  UpdateService({Dio? dio})
      : _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(minutes: 10),
              headers: {
                'Accept': 'application/vnd.github+json',
                'User-Agent': '${AppInfo.name}-Updater',
              },
            ));

  final Dio _dio;

  /// Liefert ein Update, wenn auf GitHub eine neuere Version existiert.
  Future<UpdateCheck?> check() async {
    final info = await PackageInfo.fromPlatform();
    final current = AppVersion.tryParse(info.version) ?? const AppVersion(0, 0, 0);
    final response = await _dio.get<Object?>(AppInfo.latestReleaseApiUrl);
    final release = ReleaseInfo.fromJson(asMap(response.data));
    if (release == null || !(release.version > current)) return null;
    // Direkt nach dem Veröffentlichen baut GitHub die Dateien noch (~15 min).
    // Bis dahin kein Update melden, statt nur auf GitHub zu verweisen.
    if (release.assets.isEmpty) return null;
    return UpdateCheck(
      current: current,
      release: release,
      asset: await pickAsset(release.assets),
    );
  }

  /// Wählt die passende Datei für Plattform/Architektur.
  static Future<ReleaseAsset?> pickAsset(List<ReleaseAsset> assets) async {
    // Versionierte Dateien bevorzugen; die Kopien ohne Versionsnummer
    // (Raphlex-android-universal.apk …) sind nur für feste Download-Links.
    final versioned = RegExp(r'^raphlex-\d');
    final ordered = [
      ...assets.where((a) => versioned.hasMatch(a.name.toLowerCase())),
      ...assets.where((a) => !versioned.hasMatch(a.name.toLowerCase())),
    ];
    ReleaseAsset? find(bool Function(String) test) {
      for (final a in ordered) {
        if (test(a.name.toLowerCase())) return a;
      }
      return null;
    }

    if (Platform.isAndroid) {
      final abis = (await DeviceInfoPlugin().androidInfo).supportedAbis;
      for (final abi in abis) {
        final match = find((n) => n.endsWith('-android-$abi.apk'));
        if (match != null) return match;
      }
      return find((n) => n.endsWith('-android-universal.apk'));
    }
    if (Platform.isWindows) {
      return find((n) => n.endsWith('-windows-x64-setup.exe'));
    }
    if (Platform.isLinux && Platform.environment['APPIMAGE'] != null) {
      return find((n) => n.endsWith('.appimage'));
    }
    return null;
  }

  /// Lädt [asset] herunter und liefert die lokale Datei.
  Future<File> download(
    ReleaseAsset asset, {
    void Function(double progress)? onProgress,
    CancelToken? cancelToken,
  }) async {
    final Directory dir;
    final appImage = Platform.environment['APPIMAGE'];
    if (Platform.isLinux && appImage != null) {
      dir = File(appImage).parent;
    } else {
      dir = await getTemporaryDirectory();
    }
    final target = File(p.join(dir.path, Platform.isLinux ? '.${asset.name}.part' : asset.name));
    if (target.existsSync()) await target.delete();
    await _dio.download(
      asset.url,
      target.path,
      cancelToken: cancelToken,
      options: Options(headers: {'Accept': 'application/octet-stream'}),
      onReceiveProgress: (received, total) {
        final t = total > 0 ? total : asset.size;
        if (t > 0) onProgress?.call((received / t).clamp(0.0, 1.0));
      },
    );
    return target;
  }

  /// Startet die Installation. Auf Desktop wird die App danach beendet.
  Future<String?> install(File file) async {
    if (Platform.isAndroid) {
      final result = await OpenFilex.open(file.path,
          type: 'application/vnd.android.package-archive');
      return result.type == ResultType.done ? null : result.message;
    }
    if (Platform.isWindows) {
      await Process.start(
        file.path,
        ['/SILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CLOSEAPPLICATIONS'],
        mode: ProcessStartMode.detached,
      );
      exit(0);
    }
    final appImage = Platform.environment['APPIMAGE'];
    if (Platform.isLinux && appImage != null) {
      await Process.run('chmod', ['+x', file.path]);
      await file.rename(appImage);
      await Process.start(appImage, const [], mode: ProcessStartMode.detached);
      exit(0);
    }
    return 'Automatische Installation wird auf diesem System nicht unterstützt.';
  }
}
