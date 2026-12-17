import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum DeviceType { tv, mobile, desktop }

/// Läuft die App auf einem TV? Ohne ProviderScope (einfache Widget-Tests): nein.
bool isTvDevice(BuildContext context) {
  try {
    return ProviderScope.containerOf(context, listen: false).read(deviceTypeProvider) ==
        DeviceType.tv;
  } on StateError {
    return false;
  }
}

/// Wird in `main()` mit dem erkannten Gerätetyp überschrieben.
final deviceTypeProvider = Provider<DeviceType>((ref) => DeviceType.mobile);

/// Erkennt Android TV / Fire TV über die Leanback-/Fire-TV-Systemfeatures.
Future<DeviceType> detectDeviceType() async {
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    return DeviceType.desktop;
  }
  if (Platform.isAndroid) {
    final info = await DeviceInfoPlugin().androidInfo;
    final features = info.systemFeatures;
    final isTv = features.contains('android.software.leanback') ||
        features.contains('android.software.leanback_only') ||
        features.contains('amazon.hardware.fire_tv') ||
        info.model.toUpperCase().startsWith('AFT');
    return isTv ? DeviceType.tv : DeviceType.mobile;
  }
  return DeviceType.mobile;
}

/// Sparmodus: reduziert Bewegung (Einblenden, Gleiten). Wird beim Start und beim
/// Umschalten der Einstellung gesetzt.
class Motion {
  static bool reduced = false;

  static Duration d(Duration normal) => reduced ? Duration.zero : normal;
}

/// Ob das Gerät schwach ist (wenig Arbeitsspeicher). Bestimmt, ob der Sparmodus
/// beim ersten Start schon an ist.
final lowEndDeviceProvider = Provider<bool>((ref) => false);

Future<bool> detectLowEndDevice() async {
  if (!Platform.isAndroid) return false;
  try {
    final info = await DeviceInfoPlugin().androidInfo;
    return info.isLowRamDevice || info.physicalRamSize <= 1800;
  } catch (_) {
    return false;
  }
}
