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
  var lastShown = '';

  Future<void> sync() async {
    if (busy) {
      again = true; // Zustand hat sich währenddessen geändert: danach nochmal prüfen.
      return;
    }
    busy = true;
    try {
      final active = ref
          .read(downloadsProvider)
          .where((t) => t.status == DownloadStatus.running || t.status == DownloadStatus.queued)
          .toList();
      final recording =
          ref.read(recordingsProvider).where((r) => r.status == RecordingStatus.recording).toList();
      final parts = [
        if (active.isNotEmpty) '${active.length} Download${active.length == 1 ? '' : 's'}',
        if (recording.isNotEmpty) '${recording.length} Aufnahme${recording.length == 1 ? '' : 'n'}',
      ];
      // Text: laufender Download mit Prozent, dazu die Aufnahme(n).
      final lines = <String>[];
      if (active.isNotEmpty) {
        final t = active.firstWhere((x) => x.status == DownloadStatus.running, orElse: () => active.first);
        final pct = t.progress == null ? '' : ' – ${(t.progress! * 100).floor()} %';
        final name = t.subtitle == null || t.subtitle!.isEmpty ? t.title : '${t.title} · ${t.subtitle}';
        final more = active.length > 1 ? ' (+${active.length - 1} weitere)' : '';
        lines.add('$name$pct$more');
      }
      for (final r in recording.take(2)) {
        final mins = DateTime.now().difference(r.start).inMinutes.clamp(0, 99999);
        lines.add('Aufnahme: ${r.title} – $mins Min.');
      }
      final text = lines.join('\n');
      final title = parts.isEmpty ? '' : 'Raphlex: ${parts.join(' und ')}';

      if (parts.isEmpty) {
        if (running) {
          running = false;
          lastShown = '';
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
        if ('$title|$text' == lastShown) return; // nur bei Änderung aktualisieren
        lastShown = '$title|$text';
        await FlutterForegroundTask.updateService(
          notificationTitle: title,
          notificationText: text,
        );
      } else {
        running = true;
        lastShown = '$title|$text';
        await FlutterForegroundTask.startService(
          serviceId: 4711,
          notificationTitle: title,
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
