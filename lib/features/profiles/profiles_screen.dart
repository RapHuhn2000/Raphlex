import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/db/database.dart';
import '../../state/providers.dart';
import '../../ui/nav.dart';
import '../../ui/theme/raphlex_theme.dart';
import '../../ui/widgets/common.dart';
import '../../ui/widgets/focusable.dart';
import 'login_screen.dart';

/// Profil-/Account-Verwaltung: auswählen, hinzufügen, bearbeiten, löschen.
class ProfilesScreen extends ConsumerWidget {
  const ProfilesScreen({super.key});

  Future<void> _showActions(
      BuildContext context, WidgetRef ref, ProfileRow profile) async {
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(profile.name),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 'edit'),
            child: const ListTile(
                leading: Icon(Icons.edit_outlined), title: Text('Bearbeiten')),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 'delete'),
            child: const ListTile(
                leading: Icon(Icons.delete_outline), title: Text('Löschen')),
          ),
        ],
      ),
    );
    if (!context.mounted) return;
    if (action == 'edit') {
      await pushPage(context, LoginScreen(existing: profile));
    } else if (action == 'delete') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Profil löschen?'),
          content: Text(
              '„${profile.name}“ und alle lokal gespeicherten Daten werden entfernt.'),
          actions: [
            TextButton(
                autofocus: true,
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Abbrechen')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Löschen')),
          ],
        ),
      );
      if (ok == true) {
        await ref.read(databaseProvider).deleteProfile(profile.id);
        if (ref.read(activeProfileIdProvider) == profile.id) {
          await ref.read(activeProfileIdProvider.notifier).select(null);
        }
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profiles = ref.watch(profilesProvider);
    final activeId = ref.watch(activeProfileIdProvider);
    return Scaffold(
      body: BackKeyScope(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PageHeader(title: 'Profile'),
              Expanded(
                child: profiles.when(
                  loading: () => const LoadingView(),
                  error: (e, _) => MessageView(
                      icon: Icons.error_outline, message: e.toString()),
                  data: (list) => GridView.builder(
                    padding: const EdgeInsets.all(24),
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 360,
                      mainAxisExtent: 170,
                      crossAxisSpacing: 20,
                      mainAxisSpacing: 20,
                    ),
                    itemCount: list.length + 1,
                    itemBuilder: (context, i) {
                      if (i == list.length) {
                        return Focusable(
                          autofocus: list.isEmpty,
                          onPressed: () => pushPage(context, const LoginScreen()),
                          child: Container(
                            color: RaphlexColors.surface,
                            alignment: Alignment.center,
                            child: const Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.add_circle_outline, size: 40),
                                SizedBox(height: 8),
                                Text('Profil hinzufügen'),
                              ],
                            ),
                          ),
                        );
                      }
                      final p = list[i];
                      return Focusable(
                        autofocus: p.id == activeId || (activeId == null && i == 0),
                        onPressed: () async {
                          await ref
                              .read(activeProfileIdProvider.notifier)
                              .select(p.id);
                          if (context.mounted) {
                            Navigator.of(context).popUntil((r) => r.isFirst);
                          }
                        },
                        onLongPress: () => _showActions(context, ref, p),
                        child: ProfileCard(profile: p, active: p.id == activeId),
                      );
                    },
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(24, 0, 24, 20),
                child: Text(
                  'Tipp: Menü-Taste / langes Drücken / Rechtsklick zum Bearbeiten oder Löschen.',
                  style: TextStyle(color: RaphlexColors.textSecondary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ProfileCard extends StatelessWidget {
  const ProfileCard({super.key, required this.profile, this.active = false});

  final ProfileRow profile;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final status = profile.status ?? 'Unbekannt';
    final ok = status.toLowerCase() == 'active';
    final expires = profile.expiresAt;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: RaphlexColors.surface,
        gradient: active
            ? LinearGradient(colors: [
                RaphlexColors.accent.withValues(alpha: 0.35),
                RaphlexColors.surface,
              ])
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                backgroundColor: RaphlexColors.accent,
                child: Text(
                  profile.name.isEmpty ? '?' : profile.name[0].toUpperCase(),
                  style: const TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w800),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(profile.name,
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.w700),
                    overflow: TextOverflow.ellipsis),
              ),
              if (active)
                const Icon(Icons.check_circle, color: RaphlexColors.success),
            ],
          ),
          const Spacer(),
          Text(Uri.tryParse(profile.serverUrl)?.host ?? profile.serverUrl,
              style: const TextStyle(color: RaphlexColors.textSecondary),
              overflow: TextOverflow.ellipsis),
          const SizedBox(height: 6),
          Wrap(
            spacing: 12,
            children: [
              _Info(
                  icon: ok ? Icons.verified_outlined : Icons.warning_amber,
                  text: status,
                  color: ok ? RaphlexColors.success : RaphlexColors.warning),
              _Info(
                  icon: Icons.event_outlined,
                  text: expires == null ? 'Unbegrenzt' : formatDate(expires)),
              if (profile.maxConnections != null)
                _Info(
                    icon: Icons.devices_outlined,
                    text:
                        '${profile.activeConnections ?? 0}/${profile.maxConnections}'),
            ],
          ),
        ],
      ),
    );
  }
}

class _Info extends StatelessWidget {
  const _Info({required this.icon, required this.text, this.color});

  final IconData icon;
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? RaphlexColors.textSecondary;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: c),
        const SizedBox(width: 4),
        Text(text, style: TextStyle(color: c, fontSize: 13)),
      ],
    );
  }
}
