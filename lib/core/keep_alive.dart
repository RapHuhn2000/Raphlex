import 'dart:io';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/downloads/download_manager.dart';
import '../features/recordings/recordings.dart';

/// Leerer Handler: Der Dienst hält nur den App-Prozess am Leben, die Arbeit
/// (Downloads, Aufnahmen) läuft weiter im normalen Dart-Code der App.
@pragma('vm:entry-point')
void keepAliveCallback() {
  FlutterForegroundTask.setTaskHandler(_IdleHandler());
}

class _IdleHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {}

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {}
}

/// Hält Raphlex auf Android im Hintergrund am Laufen, solange ein Download oder
/// eine Aufnahme aktiv ist (Dauer-Benachrichtigung). Ohne aktive Arbeit endet
/// der Dienst wieder. Auf anderen Systemen passiert nichts.
final backgroundKeepAliveProvider = Provider<void>((ref) {
  if (!Platform.isAndroid) return;
  var initialized = false;
  var running = false;
  var busy = false;
  var again = false;

  Future<void> sync() async {
    if (busy) {
      again = true; // Zustand hat sich währenddessen geändert: danach nochmal prüfen.
      return;
    }
    busy = true;
    try {
      final downloads = ref
          .read(downloadsProvider)
          .where((t) => t.status == DownloadStatus.running || t.status == DownloadStatus.queued)
          .length;
      final recordings =
          ref.read(recordingsProvider).where((r) => r.status == RecordingStatus.recording).length;
      final parts = [
        if (downloads > 0) '$downloads Download${downloads == 1 ? '' : 's'}',
        if (recordings > 0) '$recordings Aufnahme${recordings == 1 ? '' : 'n'}',
      ];
      final text = parts.join(' und ');

      if (parts.isEmpty) {
        if (running) {
          running = false;
          await FlutterForegroundTask.stopService();
        }
        return;
      }

      if (!initialized) {
        initialized = true;
        FlutterForegroundTask.init(
          androidNotificationOptions: AndroidNotificationOptions(
            channelId: 'raphlex_background',
            channelName: 'Downloads und Aufnahmen',
            channelDescription: 'Zeigt an, dass Raphlex im Hintergrund lädt oder aufnimmt.',
            onlyAlertOnce: true,
          ),
          iosNotificationOptions: const IOSNotificationOptions(
            showNotification: false,
            playSound: false,
          ),
          foregroundTaskOptions: ForegroundTaskOptions(
            eventAction: ForegroundTaskEventAction.nothing(),
            allowWakeLock: true,
            allowWifiLock: true,
          ),
        );
        final permission = await FlutterForegroundTask.checkNotificationPermission();
        if (permission != NotificationPermission.granted) {
          await FlutterForegroundTask.requestNotificationPermission();
        }
      }

      if (running) {
        await FlutterForegroundTask.updateService(
          notificationTitle: 'Raphlex läuft im Hintergrund',
          notificationText: text,
        );
      } else {
        running = true;
        await FlutterForegroundTask.startService(
          serviceId: 4711,
          notificationTitle: 'Raphlex läuft im Hintergrund',
          notificationText: text,
          callback: keepAliveCallback,
        );
      }
    } catch (_) {
      // Der Hintergrunddienst ist eine Zugabe; Fehler dürfen Downloads nicht stören.
    } finally {
      busy = false;
      if (again) {
        again = false;
        sync();
      }
    }
  }

  ref.listen(downloadsProvider, (_, _) => sync());
  ref.listen(recordingsProvider, (_, _) => sync());
  sync();
});
