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
