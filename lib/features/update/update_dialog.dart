import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../state/settings.dart';
import '../../ui/theme/raphlex_theme.dart';
import 'update_service.dart';

final updateServiceProvider = Provider<UpdateService>((ref) => UpdateService());

const _lastCheckKey = 'update.lastCheck';

/// Automatische Prüfung beim Start (höchstens alle 6 Stunden).
Future<void> autoCheckForUpdate(BuildContext context, WidgetRef ref) async {
  final prefs = ref.read(sharedPreferencesProvider);
  final last = prefs.getInt(_lastCheckKey) ?? 0;
  final now = DateTime.now().millisecondsSinceEpoch;
  if (now - last < const Duration(hours: 6).inMilliseconds) return;
  await prefs.setInt(_lastCheckKey, now);
  try {
    final update = await ref.read(updateServiceProvider).check();
    if (update != null && context.mounted) await showUpdateDialog(context, ref, update);
  } on Object {
    // Offline oder GitHub nicht erreichbar – beim nächsten Start erneut.
  }
}

/// Manuelle Prüfung (Einstellungen / Über) mit Rückmeldung.
Future<void> manualCheckForUpdate(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);
  messenger.showSnackBar(const SnackBar(content: Text('Suche nach Updates …')));
  try {
    final update = await ref.read(updateServiceProvider).check();
    await ref.read(sharedPreferencesProvider)
        .setInt(_lastCheckKey, DateTime.now().millisecondsSinceEpoch);
    messenger.hideCurrentSnackBar();
    if (!context.mounted) return;
    if (update == null) {
      messenger.showSnackBar(const SnackBar(content: Text('Raphlex ist aktuell.')));
    } else {
      await showUpdateDialog(context, ref, update);
    }
  } on Object catch (e) {
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text('Update-Prüfung fehlgeschlagen: $e')));
  }
}

Future<void> showUpdateDialog(BuildContext context, WidgetRef ref, UpdateCheck update) =>
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _UpdateDialog(update: update, service: ref.read(updateServiceProvider)),
    );

class _UpdateDialog extends StatefulWidget {
  const _UpdateDialog({required this.update, required this.service});

  final UpdateCheck update;
  final UpdateService service;

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  double? _progress;
  String? _error;
  final _cancel = CancelToken();

  bool get _busy => _progress != null && _error == null;

  Future<void> _install() async {
    final asset = widget.update.asset;
    if (asset == null) {
      await launchUrl(Uri.parse(widget.update.release.pageUrl),
          mode: LaunchMode.externalApplication);
      return;
    }
    setState(() {
      _progress = 0;
      _error = null;
    });
    try {
      final file = await widget.service.download(
        asset,
        cancelToken: _cancel,
        onProgress: (v) {
          if (mounted) setState(() => _progress = v);
        },
      );
      final error = await widget.service.install(file);
      if (!mounted) return;
      if (error != null) {
        setState(() => _error = error);
      } else {
        Navigator.pop(context);
      }
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) return;
      if (mounted) setState(() => _error = 'Download fehlgeschlagen: ${e.message}');
    } on Object catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  @override
  void dispose() {
    if (!_cancel.isCancelled) _cancel.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.update;
    final asset = u.asset;
    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.system_update_rounded, color: RaphlexColors.accentSoft),
          const SizedBox(width: 12),
          Expanded(child: Text('Update auf ${u.release.version}')),
        ],
      ),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Installiert: ${u.current}',
                style: const TextStyle(color: RaphlexColors.textSecondary)),
            if (asset != null)
              Text('Datei: ${asset.name} (${(asset.size / 1024 / 1024).toStringAsFixed(1)} MB)',
                  style: const TextStyle(color: RaphlexColors.textSecondary)),
            if (u.release.notes.trim().isNotEmpty) ...[
              const SizedBox(height: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 220),
                child: SingleChildScrollView(child: Text(u.release.notes.trim())),
              ),
            ],
            if (_progress != null && _error == null) ...[
              const SizedBox(height: 16),
              LinearProgressIndicator(
                value: _progress,
                color: RaphlexColors.accent,
                backgroundColor: Colors.white12,
              ),
              const SizedBox(height: 6),
              Text(_progress! >= 1
                  ? 'Installation wird gestartet …'
                  : 'Lade herunter … ${(_progress! * 100).round()} %'),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: const TextStyle(color: RaphlexColors.accentSoft)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(_busy ? 'Abbrechen' : 'Später'),
        ),
        if (!_busy)
          FilledButton.icon(
            autofocus: true,
            onPressed: _install,
            icon: Icon(asset != null ? Icons.download_rounded : Icons.open_in_new_rounded),
            label: Text(asset != null ? 'Jetzt aktualisieren' : 'Auf GitHub öffnen'),
          ),
      ],
    );
  }
}
