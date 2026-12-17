import 'dart:io';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

import 'app.dart';
import 'core/secret_box.dart';
import 'state/settings.dart';
import 'ui/device.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Initialisiert libmpv (media_kit) einmalig für alle Plattformen.
  MediaKit.ensureInitialized();
  if (Platform.isAndroid) FlutterForegroundTask.initCommunicationPort();

  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    await windowManager.ensureInitialized();
    await windowManager.waitUntilReadyToShow(
      WindowOptions(
        title: 'Raphlex',
        // Unter Windows zeichnet die App ihre eigene Titelleiste (WindowTitleBar).
        titleBarStyle: Platform.isWindows ? TitleBarStyle.hidden : TitleBarStyle.normal,
        minimumSize: const Size(960, 600),
        backgroundColor: const Color(0xFF0B0B12),
      ),
      () async {
        await windowManager.show();
        await windowManager.focus();
      },
    );
  }

  final prefs = await SharedPreferences.getInstance();
  await SecretBox.init(); // Schlüssel für gespeicherte Passwörter
  final deviceType = await detectDeviceType();
  final lowEnd = await detectLowEndDevice();
  final powerSaving = prefs.getBool('settings.powerSaving') ?? lowEnd;
  Motion.reduced = powerSaving;
  // Sparmodus: kleinerer Bildspeicher, damit schwache Geräte nicht ins Ruckeln kommen.
  if (powerSaving) PaintingBinding.instance.imageCache.maximumSizeBytes = 50 << 20;

  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        deviceTypeProvider.overrideWithValue(deviceType),
        lowEndDeviceProvider.overrideWithValue(lowEnd),
      ],
      child: const RaphlexApp(),
    ),
  );
}
