import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../ui/theme/raphlex_theme.dart';
import '../settings/settings_screen.dart';
import 'remote_control.dart';

/// Einstellungen: Fernbedienung per Handy ein/aus, Adresse und PIN.
class RemoteSettingsTile extends ConsumerWidget {
  const RemoteSettingsTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(remoteProvider);
    final ctrl = ref.read(remoteProvider.notifier);
    final subtitle = !s.enabled
        ? 'Aus · Handy im selben WLAN steuert die App über den Browser'
        : s.error ??
            (s.running
                ? (s.urls.isEmpty ? 'Läuft (keine Netzwerkadresse gefunden)' : 'Im Handy-Browser öffnen:')
                : 'Startet …');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsTile(
          icon: Icons.phone_android_rounded,
          title: 'Handy als Fernbedienung',
          subtitle: subtitle,
          trailing: Switch(value: s.enabled, onChanged: ctrl.setEnabled),
          onPressed: () => ctrl.setEnabled(!s.enabled),
        ),
        if (s.enabled && s.running && s.urls.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: RaphlexColors.surface,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final u in s.urls.take(2))
                        SelectableText(u,
                            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 6),
                      const Text('Handy und Fernseher müssen im selben WLAN sein.',
                          style: TextStyle(color: RaphlexColors.textSecondary)),
                    ],
                  ),
                ),
                Column(
                  children: [
                    const Text('PIN', style: TextStyle(color: RaphlexColors.textSecondary)),
                    Text(s.pin,
                        style: const TextStyle(
                            fontSize: 30, fontWeight: FontWeight.w900, letterSpacing: 4)),
                    TextButton(onPressed: ctrl.newPin, child: const Text('Neue PIN')),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}
