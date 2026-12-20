import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/constants/app_info.dart';
import '../../state/providers.dart';
import '../../state/settings.dart';
import '../../ui/nav.dart';
import '../../ui/theme/raphlex_theme.dart';
import '../../ui/widgets/common.dart';
import '../../ui/widgets/focusable.dart';
import '../../ui/widgets/pin_dialog.dart';
import '../downloads/download_folder_tile.dart';
import '../downloads/download_manager.dart';
import '../favorites/favorites_screen.dart';
import '../recordings/recordings_screen.dart';
import '../remote/remote_settings_tile.dart';
import '../profiles/profiles_screen.dart';
import '../update/update_dialog.dart';
import 'category_manager_screen.dart';

enum SettingsSection { account, playback, favorites, downloads, remote, parental, info }

class _SectionInfo {
  const _SectionInfo(this.icon, this.title, this.subtitle, this.color);
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
}

const _sections = <SettingsSection, _SectionInfo>{
  SettingsSection.account: _SectionInfo(
      Icons.manage_accounts_rounded, 'Konto', 'Profil und Senderliste', Color(0xFF38BDF8)),
  SettingsSection.playback: _SectionInfo(
      Icons.play_circle_rounded, 'Wiedergabe', 'Decoder, Stream und Bild', Color(0xFFC084FC)),
  SettingsSection.favorites:
      _SectionInfo(Icons.favorite_rounded, 'Favoriten', 'Ordner und Sicherung', Color(0xFFFB7185)),
  SettingsSection.downloads:
      _SectionInfo(Icons.download_rounded, 'Downloads', 'Aufnahmen und NAS', Color(0xFF34D399)),
  SettingsSection.remote: _SectionInfo(Icons.phone_android_rounded, 'Fernbedienung',
      'Handy steuert den Fernseher', Color(0xFF2DD4BF)),
  SettingsSection.parental:
      _SectionInfo(Icons.lock_rounded, 'Kindersicherung', 'PIN und Kategorien', Color(0xFFFBBF24)),
  SettingsSection.info:
      _SectionInfo(Icons.info_rounded, 'Info', 'Updates und Version', Color(0xFF818CF8)),
};

/// Einstellungen als Kacheln: Jede Kachel öffnet ihre Unterpunkte.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: BackKeyScope(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PageHeader(title: 'Einstellungen'),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, c) {
                    const gap = 16.0;
                    final w = c.maxWidth - 48;
                    final cols = w >= 1000 ? 4 : (w >= 700 ? 3 : 2);
                    final tileW = ((w - gap * (cols - 1)) / cols).clamp(140.0, 280.0);
                    return FocusTraversalGroup(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(24, 8, 24, 40),
                        child: Center(
                          child: Wrap(
                            alignment: WrapAlignment.center,
                            spacing: gap,
                            runSpacing: gap,
                            children: [
                              for (final e in _sections.entries)
                                _SectionCard(
                                  info: e.value,
                                  width: tileW,
                                  autofocus: e.key == SettingsSection.account,
                                  onPressed: () => pushPage(context, SettingsSectionScreen(e.key)),
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.info,
    required this.width,
    required this.onPressed,
    this.autofocus = false,
  });

  final _SectionInfo info;
  final double width;
  final VoidCallback onPressed;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final c = info.color;
    return SizedBox(
      width: width,
      height: 156,
      child: Focusable(
        autofocus: autofocus,
        focusScale: 1.05,
        focusColor: c,
        borderRadius: BorderRadius.circular(20),
        onPressed: onPressed,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [c.withValues(alpha: 0.20), RaphlexColors.surface],
            ),
            border: Border.all(color: c.withValues(alpha: 0.40)),
          ),
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 10),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: c.withValues(alpha: 0.18),
                  boxShadow: [BoxShadow(color: c.withValues(alpha: 0.35), blurRadius: 18)],
                ),
                child: Icon(info.icon, color: c, size: 26),
              ),
              const SizedBox(height: 10),
              Text(info.title.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontWeight: FontWeight.w900, letterSpacing: 1.6, fontSize: 15)),
              const SizedBox(height: 4),
              Text(info.subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: RaphlexColors.textSecondary, fontSize: 12)),
              const SizedBox(height: 8),
              Container(
                width: width * 0.4,
                height: 3,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(2),
                  gradient:
                      LinearGradient(colors: [c.withValues(alpha: 0), c, c.withValues(alpha: 0)]),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Unterpunkte eines Bereichs der Einstellungen.
class SettingsSectionScreen extends ConsumerWidget {
  const SettingsSectionScreen(this.section, {super.key});

  final SettingsSection section;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final profile = ref.watch(activeProfileProvider).value;
    final sync = ref.watch(syncControllerProvider);
    final busy = sync.running || sync.epgRunning;
    final info = _sections[section]!;

    List<Widget> tiles() {
      switch (section) {
        case SettingsSection.account:
          return [
                          SettingsTile(
                            autofocus: true,
                            icon: Icons.manage_accounts_outlined,
                            title: 'Profile verwalten',
                            subtitle: profile == null
                                ? null
                                : '${profile.name} · ${profile.status ?? '–'} · '
                                    '${profile.expiresAt == null ? 'unbegrenzt' : 'bis ${formatDate(profile.expiresAt!)}'}',
                            onPressed: () => pushPage(context, const ProfilesScreen()),
                          ),
                          SettingsTile(
                            icon: Icons.sync_rounded,
                            title: 'Senderliste & Mediathek aktualisieren',
                            subtitle: busy
                                ? (sync.progress?.message ?? 'Läuft …')
                                : (profile?.lastSyncAt == null
                                    ? 'Noch nie'
                                    : 'Zuletzt: ${formatDate(profile!.lastSyncAt!)} ${formatTime(profile.lastSyncAt!)}'),
                            onPressed: busy || profile == null
                                ? null
                                : () => ref.read(syncControllerProvider.notifier).syncAll(profile),
                          ),
                          SettingsTile(
                            icon: Icons.view_timeline_outlined,
                            title: 'TV-Guide aktualisieren',
                            subtitle: profile?.lastEpgSyncAt == null
                                ? 'Noch nie'
                                : 'Zuletzt: ${formatDate(profile!.lastEpgSyncAt!)} ${formatTime(profile.lastEpgSyncAt!)}',
                            onPressed: busy || profile == null
                                ? null
                                : () => ref.read(syncControllerProvider.notifier).syncEpg(profile),
                          ),
          ];
        case SettingsSection.playback:
          return [
                          SettingsTile(
                            autofocus: true,
                            icon: Icons.memory_rounded,
                            title: 'Hardware-Decoder',
                            subtitle: 'Bei Bildfehlern oder schwarzem Bild deaktivieren',
                            trailing: Switch(
                                value: settings.hardwareDecoding,
                                onChanged: notifier.setHardwareDecoding),
                            onPressed: () =>
                                notifier.setHardwareDecoding(!settings.hardwareDecoding),
                          ),
                          SettingsTile(
                            icon: Icons.battery_saver_rounded,
                            title: 'Sparmodus',
                            subtitle: 'Für schwache Geräte: kleinerer Videopuffer, weniger Animationen. '
                                'Gilt für neue Wiedergaben.',
                            trailing: Switch(
                                value: settings.powerSaving, onChanged: notifier.setPowerSaving),
                            onPressed: () => notifier.setPowerSaving(!settings.powerSaving),
                          ),
                          if (Platform.isWindows || Platform.isLinux || Platform.isMacOS)
                            SettingsTile(
                              icon: Icons.fullscreen_rounded,
                              title: 'Vollbild über der Taskleiste',
                              subtitle: settings.fullscreenCover
                                  ? 'Echtes Vollbild, die Taskleiste wird verdeckt'
                                  : 'Nur maximiertes Fenster, die Taskleiste bleibt sichtbar',
                              trailing: Switch(
                                  value: settings.fullscreenCover,
                                  onChanged: notifier.setFullscreenCover),
                              onPressed: () =>
                                  notifier.setFullscreenCover(!settings.fullscreenCover),
                            ),
                          SettingsTile(
                            icon: Icons.stream_rounded,
                            title: 'Live-Stream-Format',
                            subtitle: settings.liveFormat == LiveStreamFormat.ts
                                ? 'MPEG-TS (.ts) – empfohlen'
                                : 'HLS (.m3u8)',
                            onPressed: () => notifier.setLiveFormat(
                                settings.liveFormat == LiveStreamFormat.ts
                                    ? LiveStreamFormat.m3u8
                                    : LiveStreamFormat.ts),
                          ),
                          SettingsTile(
                            icon: Icons.skip_next_rounded,
                            title: 'Nächste Episode automatisch abspielen',
                            trailing: Switch(
                                value: settings.autoNextEpisode,
                                onChanged: notifier.setAutoNextEpisode),
                            onPressed: () =>
                                notifier.setAutoNextEpisode(!settings.autoNextEpisode),
                          ),
                          SettingsTile(
                            icon: Icons.brightness_6_rounded,
                            title: 'Helligkeit des Hintergrunds',
                            subtitle: '${const ['Sehr dunkel', 'Dunkel', 'Normal', 'Hell', 'Sehr hell'][settings.backdropBrightness]}  '
                                '${'●' * (settings.backdropBrightness + 1)}${'○' * (4 - settings.backdropBrightness)}',
                            onPressed: () => notifier
                                .setBackdropBrightness((settings.backdropBrightness + 1) % 5),
                          ),
                          SettingsTile(
                            icon: Icons.fast_forward_rounded,
                            title: '„Intro überspringen“ springt',
                            subtitle: '${settings.introSkipSeconds} Sekunden vor',
                            onPressed: () {
                              const steps = [30, 45, 60, 75, 85, 90, 120];
                              final i = steps.indexOf(settings.introSkipSeconds);
                              notifier.setIntroSkipSeconds(steps[(i + 1) % steps.length]);
                            },
                          ),
                          SettingsTile(
                            icon: Icons.history_rounded,
                            title: 'Catch-up-Zeitraum im TV-Guide',
                            subtitle: '${settings.epgPastDays} Tag(e) zurück (wirkt beim nächsten EPG-Update)',
                            onPressed: () => notifier
                                .setEpgPastDays(settings.epgPastDays >= 7 ? 1 : settings.epgPastDays + 1),
                          ),
          ];
        case SettingsSection.favorites:
          return [
                          SettingsTile(
                            autofocus: true,
                            icon: Icons.star_rounded,
                            title: 'Favoriten & Ordner',
                            subtitle: 'Eigene Ordner, sichern, einspielen, auf andere Profile übertragen',
                            onPressed: () => pushPage(context, const FavoritesScreen()),
                          ),
                          if (profile != null) ...[
                            SettingsTile(
                              icon: Icons.download_rounded,
                              title: 'Favoritenliste herunterladen',
                              subtitle: 'Als Datei speichern, z. B. auf NAS, USB-Stick oder PC',
                              onPressed: () =>
                                  const FavoritesScreen().exportFile(context, ref, profile.id),
                            ),
                            SettingsTile(
                              icon: Icons.upload_rounded,
                              title: 'Favoritenliste hochladen',
                              subtitle: 'Aus Datei, Internet-Link oder automatischer Sicherung laden',
                              onPressed: () =>
                                  const FavoritesScreen().importFile(context, ref, profile.id),
                            ),
                          ],
          ];
        case SettingsSection.downloads:
          return [
                          const DownloadFolderTile(),
                          SettingsTile(
                            autofocus: true,
                            icon: Icons.fiber_manual_record_rounded,
                            title: 'Aufnahmen',
                            subtitle: 'Geplante Aufnahmen, Speicherort (Gerät oder NAS)',
                            onPressed: () => pushPage(context, const RecordingsScreen()),
                          ),
                          Builder(builder: (context) {
                            ref.watch(downloadsProvider);
                            final dl = ref.read(downloadsProvider.notifier);
                            final n = dl.connections;
                            return SettingsTile(
                              icon: Icons.speed_rounded,
                              title: 'Verbindungen pro NAS-Download',
                              subtitle: n == 1
                                  ? 'Eine Verbindung (empfohlen, sicher für den Anbieter)'
                                  : 'Bis zu $n gleichzeitig. Die App probiert aus, wie viele der '
                                      'Anbieter zulässt. Manche Anbieter sperren dafür deine Internetadresse.',
                              onPressed: () => dl.setConnections(n >= 4 ? 1 : n + 1),
                            );
                          }),
          ];
        case SettingsSection.remote:
          return [
                          const RemoteSettingsTile(),
          ];
        case SettingsSection.parental:
          return [
                          SettingsTile(
                            autofocus: true,
                            icon: Icons.pin_outlined,
                            title: settings.hasPin ? 'PIN ändern / entfernen' : 'PIN festlegen',
                            subtitle: 'Schützt gesperrte Kategorien',
                            onPressed: () => _editPin(context, ref),
                          ),
                          SettingsTile(
                            icon: Icons.category_outlined,
                            title: 'Kategorien ausblenden & sperren',
                            subtitle: 'Live-TV, Filme und Serien',
                            onPressed: () async {
                              if (await verifyPin(context, ref) && context.mounted) {
                                await pushPage(context, const CategoryManagerScreen());
                              }
                            },
                          ),
          ];
        case SettingsSection.info:
          return [
                          SettingsTile(
                            autofocus: true,
                            icon: Icons.system_update_rounded,
                            title: 'Nach Updates suchen',
                            subtitle: 'Neue Versionen von GitHub laden und installieren',
                            onPressed: () => manualCheckForUpdate(context, ref),
                          ),
                          SettingsTile(
                            icon: Icons.info_outline_rounded,
                            title: 'Über ${AppInfo.name}',
                            subtitle: '${AppInfo.copyright} · ${AppInfo.license}-Lizenz',
                            onPressed: () => pushPage(context, const AboutScreen()),
                          ),
          ];
      }
    }

    return Scaffold(
      body: BackKeyScope(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(title: info.title),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 820),
                    child: FocusTraversalGroup(
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(24, 0, 24, 40),
                        children: tiles(),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> _editPin(BuildContext context, WidgetRef ref) async {
  final settings = ref.read(settingsProvider);
  final notifier = ref.read(settingsProvider.notifier);
  if (settings.hasPin) {
    if (!await verifyPin(context, ref) || !context.mounted) return;
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('PIN'),
        children: [
          SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, 'change'),
              child: const Text('PIN ändern')),
          SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, 'remove'),
              child: const Text('PIN entfernen')),
        ],
      ),
    );
    if (action == 'remove') {
      await notifier.setPin(null);
      return;
    }
    if (action != 'change' || !context.mounted) return;
  }
  final first = await askPin(context, title: 'Neue PIN (4 Ziffern)');
  if (first == null || first.length != 4 || !context.mounted) return;
  final second = await askPin(context, title: 'PIN wiederholen');
  if (!context.mounted) return;
  if (first != second) {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('PINs stimmen nicht überein')));
    return;
  }
  await notifier.setPin(first);
  if (context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('PIN gespeichert')));
  }
}

class SettingsTile extends StatelessWidget {
  const SettingsTile({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onPressed,
    this.autofocus = false,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onPressed;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Focusable(
        autofocus: autofocus,
        focusScale: 1.02,
        onPressed: onPressed,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          color: RaphlexColors.surface,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Icon(icon, color: onPressed == null ? Colors.white24 : RaphlexColors.textSecondary),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: onPressed == null ? Colors.white38 : null)),
                    if (subtitle != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(subtitle!,
                            style: const TextStyle(color: RaphlexColors.textSecondary)),
                      ),
                  ],
                ),
              ),
              if (trailing != null) ExcludeFocus(child: trailing!),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Über Raphlex" mit Version, Copyright und vollständiger MIT-Lizenz.
class AboutScreen extends ConsumerWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      body: BackKeyScope(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PageHeader(title: 'Über Raphlex'),
              Expanded(
                child: FutureBuilder<(PackageInfo, String)>(
                  future: Future.wait([
                    PackageInfo.fromPlatform(),
                    rootBundle.loadString(AppInfo.licenseAsset),
                  ]).then((r) => (r[0] as PackageInfo, r[1] as String)),
                  builder: (context, snap) {
                    if (!snap.hasData) return const LoadingView();
                    final (info, license) = snap.data!;
                    return Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 760),
                        child: ListView(
                          padding: const EdgeInsets.fromLTRB(24, 0, 24, 40),
                          children: [
                            Row(
                              children: [
                                Image.asset(AppInfo.iconAsset, width: 72, height: 72),
                                const SizedBox(width: 18),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text(AppInfo.name,
                                          style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
                                      Text('Version ${info.version} (${info.buildNumber})',
                                          style: const TextStyle(color: RaphlexColors.textSecondary)),
                                      Text(AppInfo.copyright,
                                          style: const TextStyle(color: RaphlexColors.textSecondary)),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 20),
                            FocusTraversalGroup(
                              child: Wrap(
                                spacing: 12,
                                runSpacing: 12,
                                children: [
                                  FilledButton.icon(
                                    autofocus: true,
                                    onPressed: () => launchUrl(Uri.parse(AppInfo.repositoryUrl),
                                        mode: LaunchMode.externalApplication),
                                    icon: const Icon(Icons.code_rounded),
                                    label: const Text('GitHub'),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: () => manualCheckForUpdate(context, ref),
                                    icon: const Icon(Icons.system_update_rounded),
                                    label: const Text('Nach Updates suchen'),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: () => showLicensePage(
                                      context: context,
                                      applicationName: AppInfo.name,
                                      applicationVersion: info.version,
                                      applicationLegalese: AppInfo.copyright,
                                    ),
                                    icon: const Icon(Icons.library_books_outlined),
                                    label: const Text('Open-Source-Lizenzen'),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 24),
                            Container(
                              padding: const EdgeInsets.all(18),
                              decoration: BoxDecoration(
                                color: RaphlexColors.surface,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: SelectableText(
                                license,
                                style: const TextStyle(
                                    fontFamily: 'monospace', fontSize: 13, height: 1.4),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
