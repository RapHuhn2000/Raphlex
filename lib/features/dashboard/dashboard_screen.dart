import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../favorites/favorites_screen.dart';
import '../favorites/favorites_sync.dart';
import '../downloads/downloads_screen.dart';
import '../../core/constants/app_info.dart';
import '../../data/db/database.dart';
import '../../state/providers.dart';
import '../../ui/device.dart';
import '../../ui/nav.dart';
import '../../ui/theme/raphlex_theme.dart';
import '../../ui/widgets/common.dart';
import '../../ui/widgets/focusable.dart';
import '../../ui/widgets/net_image.dart';
import '../epg/epg_guide_screen.dart';
import '../update/update_dialog.dart';
import '../live/live_tv_screen.dart';
import '../player/play_item.dart';
import '../player/player_screen.dart';
import '../profiles/profiles_screen.dart';
import '../recordings/recordings.dart';
import '../remote/remote_control.dart';
import '../search/search_screen.dart';
import '../series/series_detail_screen.dart';
import '../series/series_screen.dart';
import '../settings/settings_screen.dart';
import '../vod/movies_screen.dart';

/// Startbildschirm: Kacheln für alle Bereiche + "Weitersehen"-Leiste.
class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key, required this.profile});

  final ProfileRow profile;

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  Timer? _clock;
  Timer? _autoSync;

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
    // Automatische Hintergrund-Aktualisierung (Katalog > 12 h, TV-Guide > 3 h),
    // danach regelmäßige Prüfung, solange die App läuft.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final sync = ref.read(syncControllerProvider.notifier);
      sync.syncIfStale(widget.profile);
      _autoSync = sync.startAutoRefresh(widget.profile.id);
      autoBackupFavorites(ref.read(databaseProvider), widget.profile.id);
      ref.read(recordingsProvider.notifier).start();
      ref.read(remoteProvider.notifier).startIfEnabled();
      ref.read(favoritesSyncProvider.notifier).start(widget.profile.id);
      autoCheckForUpdate(context, ref);
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    _autoSync?.cancel();
    super.dispose();
  }

  Future<void> _resume(WatchProgressRow p) async {
    final creds = ref.read(activeCredentialsProvider);
    if (creds == null) return;
    if (p.kind == ContentKind.movie) {
      final id = int.tryParse(p.itemId);
      if (id == null) return;
      await pushPage(
        context,
        PlayerScreen(
          queue: PlayQueue([
            PlayItem(
              url: creds.movieUrl(id, p.extension),
              title: p.title,
              kind: ContentKind.movie,
              itemId: p.itemId,
              poster: p.poster,
              extension: p.extension,
            ),
          ], 0),
        ),
      );
      return;
    }
    final seriesId = p.seriesId;
    if (seriesId == null) return;
    final series = await ref.read(databaseProvider).seriesById(widget.profile.id, seriesId);
    if (series == null || !mounted) return;
    try {
      final info = await ref.read(seriesInfoProvider(seriesId).future);
      if (info == null || !mounted) return;
      final episode = info.allEpisodes.where((e) => e.id == p.itemId).firstOrNull;
      if (episode == null) {
        await pushPage(context, SeriesDetailScreen(series: series));
      } else {
        await playEpisode(context, ref, series, info, episode);
      }
    } on Object catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(activeProfileProvider).value ?? widget.profile;
    final sync = ref.watch(syncControllerProvider);
    final continueItems = ref.watch(continueWatchingProvider).value ?? const [];
    final width = MediaQuery.sizeOf(context).width;
    final narrow = width < 700;
    final firstSync = profile.lastSyncAt == null;

    void go(Widget page) => pushPage(context, page);
    final hero = <_TileData>[
      _TileData('Live-TV', 'Live-Sender & Catch-up', Icons.live_tv_rounded,
          const [Color(0xFF22D3EE), Color(0xFF6366F1)], () => go(const LiveTvScreen())),
      _TileData('Filme', 'Filme auf Abruf', Icons.movie_rounded,
          const [Color(0xFFF472B6), Color(0xFFA855F7)], () => go(const MoviesScreen())),
      _TileData('Serien', 'Staffeln & Folgen', Icons.video_library_rounded,
          const [Color(0xFF2DD4BF), Color(0xFF22C55E)], () => go(const SeriesScreen())),
    ];
    final small = <_TileData>[
      _TileData('TV-Guide', null, Icons.view_timeline_rounded,
          const [Color(0xFFFBBF24), Color(0xFFF97316)], () => go(const EpgGuideScreen())),
      _TileData('Downloads', null, Icons.download_for_offline_rounded,
          const [Color(0xFF818CF8), Color(0xFF6366F1)], () => go(const DownloadsScreen())),
      _TileData('Suche', null, Icons.search_rounded,
          const [Color(0xFF38BDF8), Color(0xFF818CF8)], () => go(const SearchScreen())),
    ];

    return Scaffold(
      body: Stack(
        children: [
          SafeArea(
            child: ListView(
              padding: EdgeInsets.fromLTRB(narrow ? 16 : 40, 20, narrow ? 16 : 40, 32),
              children: [
                _Header(
                  profile: profile,
                  narrow: narrow,
                  onSync: () => ref.read(syncControllerProvider.notifier).syncAll(profile),
                  onProfiles: () => go(const ProfilesScreen()),
                  onSettings: () => go(const SettingsScreen()),
                ),
                if (sync.running || sync.epgRunning || sync.error != null)
                  _SyncBanner(
                    state: sync,
                    onRetry: () => ref.read(syncControllerProvider.notifier).syncAll(profile),
                    onDismiss: () => ref.read(syncControllerProvider.notifier).clearError(),
                  ),
                SizedBox(height: narrow ? 16 : 24),
                if (firstSync && sync.running)
                  const SizedBox(
                    height: 260,
                    child: LoadingView(
                        message: 'Erste Einrichtung: Sender, Filme und Serien werden geladen …'),
                  )
                else ...[
                  FocusTraversalGroup(
                    child: narrow
                        ? Column(
                            children: [
                              for (var i = 0; i < hero.length; i++)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 12),
                                  child: SizedBox(
                                    height: 108,
                                    child: _HeroTile(data: hero[i], autofocus: i == 0, compact: true),
                                  ),
                                ),
                            ],
                          )
                        : SizedBox(
                            height: (width * 0.19).clamp(200.0, 300.0),
                            child: Row(
                              children: [
                                for (var i = 0; i < hero.length; i++) ...[
                                  if (i > 0) const SizedBox(width: 20),
                                  Expanded(child: _HeroTile(data: hero[i], autofocus: i == 0)),
                                ],
                              ],
                            ),
                          ),
                  ),
                  SizedBox(height: narrow ? 4 : 20),
                  FocusTraversalGroup(
                    child: narrow
                        ? Column(
                            children: [
                              Row(
                                children: [
                                  for (var i = 0; i < small.length; i++) ...[
                                    if (i > 0) const SizedBox(width: 10),
                                    Expanded(
                                        child: SizedBox(
                                            height: 86, child: _SmallTile(data: small[i], vertical: true))),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 12),
                              _AccountCard(profile: profile, onPressed: () => go(const ProfilesScreen())),
                            ],
                          )
                        : SizedBox(
                            height: 76,
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(
                                  flex: 5,
                                  child: _AccountCard(
                                      profile: profile, onPressed: () => go(const ProfilesScreen())),
                                ),
                                for (final t in small) ...[
                                  const SizedBox(width: 20),
                                  Expanded(flex: 3, child: _SmallTile(data: t)),
                                ],
                              ],
                            ),
                          ),
                  ),
                  if (continueItems.isNotEmpty) ...[
                    const SizedBox(height: 32),
                    const Text('WEITERSEHEN',
                        style: TextStyle(
                            fontFamily: RaphlexFonts.display,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 2.5,
                            color: RaphlexColors.textSecondary)),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 190,
                      child: FocusTraversalGroup(
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          itemCount: continueItems.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 16),
                          itemBuilder: (context, i) => _ContinueCard(
                            item: continueItems[i],
                            onPressed: () => _resume(continueItems[i]),
                            onRemove: () => ref.read(databaseProvider).deleteProgress(
                                continueItems[i].profileId,
                                continueItems[i].kind,
                                continueItems[i].itemId),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TileData {
  const _TileData(this.label, this.subtitle, this.icon, this.colors, this.onPressed);

  final String label;
  final String? subtitle;
  final IconData icon;
  final List<Color> colors;
  final VoidCallback onPressed;
}

/// Dunkle Glas-Karte mit feinem Leuchtrand und optionalem Lichtschein in der Mitte.
class _GlassCard extends StatelessWidget {
  const _GlassCard({required this.colors, required this.child, this.radius = 22, this.glow = true});

  final List<Color> colors;
  final Widget child;
  final double radius;
  final bool glow;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(1.2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          colors: [
            colors.first.withValues(alpha: 0.70),
            colors.last.withValues(alpha: 0.25),
            colors.first.withValues(alpha: 0.45),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius - 1.2),
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xF2151427), Color(0xF50D0C1A)],
          ),
        ),
        child: glow
            ? DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(radius - 1.2),
                  gradient: RadialGradient(
                    center: const Alignment(0, -0.2),
                    radius: 0.65,
                    colors: [
                      colors.first.withValues(alpha: 0.26),
                      colors.last.withValues(alpha: 0.08),
                      colors.last.withValues(alpha: 0),
                    ],
                    stops: const [0, 0.55, 1],
                  ),
                ),
                child: child,
              )
            : child,
      ),
    );
  }
}

class _GradientIcon extends StatelessWidget {
  const _GradientIcon(this.icon, {required this.colors, required this.size});

  final IconData icon;
  final List<Color> colors;
  final double size;

  @override
  Widget build(BuildContext context) => ShaderMask(
        blendMode: BlendMode.srcIn,
        shaderCallback: (r) => LinearGradient(
          colors: colors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ).createShader(r),
        child: Icon(icon, size: size, shadows: [
          Shadow(color: colors.first.withValues(alpha: 0.6), blurRadius: size * 0.4),
        ]),
      );
}

/// Große Hauptkachel (Live-TV, Filme, Serien).
class _HeroTile extends StatelessWidget {
  const _HeroTile({required this.data, this.autofocus = false, this.compact = false});

  final _TileData data;
  final bool autofocus;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final title = Text(data.label.toUpperCase(),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
            fontSize: compact ? 20 : 26, fontWeight: FontWeight.w800, letterSpacing: compact ? 2.5 : 5));
    final sub = data.subtitle == null
        ? null
        : Text(data.subtitle!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                color: RaphlexColors.textSecondary, fontSize: 14, letterSpacing: 0.8));
    return Focusable(
      autofocus: autofocus,
      onPressed: data.onPressed,
      borderRadius: BorderRadius.circular(22),
      focusScale: 1.04,
      focusColor: data.colors.first,
      child: _GlassCard(
        colors: data.colors,
        child: Stack(
          children: [
            if (compact)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 22),
                child: Row(
                  children: [
                    _GradientIcon(data.icon, colors: data.colors, size: 52),
                    const SizedBox(width: 20),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [title, ?sub],
                      ),
                    ),
                  ],
                ),
              )
            else
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _GradientIcon(data.icon, colors: data.colors, size: 92),
                        const SizedBox(height: 14),
                        title,
                        if (sub != null) ...[const SizedBox(height: 4), sub],
                      ],
                    ),
                  ),
                ),
              ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Center(
                child: FractionallySizedBox(
                  widthFactor: 0.6,
                  child: Container(
                    height: 3,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(3),
                      gradient: LinearGradient(colors: [
                        data.colors.first.withValues(alpha: 0),
                        data.colors.first,
                        data.colors.last,
                        data.colors.last.withValues(alpha: 0),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Kleine Kachel (TV-Guide, Downloads, Suche).
class _SmallTile extends StatelessWidget {
  const _SmallTile({required this.data, this.vertical = false});

  final _TileData data;
  final bool vertical;

  @override
  Widget build(BuildContext context) {
    final label = Text(data.label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700));
    return Focusable(
      onPressed: data.onPressed,
      borderRadius: BorderRadius.circular(18),
      focusScale: 1.05,
      focusColor: data.colors.first,
      child: _GlassCard(
        colors: data.colors,
        radius: 18,
        glow: false,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: vertical ? 8 : 18),
          child: vertical
              ? Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _GradientIcon(data.icon, colors: data.colors, size: 30),
                    const SizedBox(height: 6),
                    FittedBox(fit: BoxFit.scaleDown, child: label),
                  ],
                )
              : Row(
                  children: [
                    _GradientIcon(data.icon, colors: data.colors, size: 30),
                    const SizedBox(width: 14),
                    Expanded(child: label),
                  ],
                ),
        ),
      ),
    );
  }
}

/// Konto-Karte: Profil, Gültigkeit, Verbindungen, Status.
class _AccountCard extends StatelessWidget {
  const _AccountCard({required this.profile, required this.onPressed});

  final ProfileRow profile;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final status = profile.status ?? '–';
    final ok = status.toLowerCase() == 'active';
    final exp = profile.expiresAt;
    final daysLeft = exp?.difference(DateTime.now()).inDays;
    // Die Karte ist auf dem TV schmal: kleinere Schrift und Chips, damit Name
    // und Datum nicht abgeschnitten werden.
    final tv = isTvDevice(context);
    Widget chip(IconData icon, String text, Color color) => Container(
          padding: EdgeInsets.symmetric(horizontal: tv ? 6 : 10, vertical: tv ? 4 : 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            color: Colors.white.withValues(alpha: 0.05),
            border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: tv ? 12 : 15, color: color),
            // Ohne Text reicht auf dem TV das Status-Symbol.
            if (text.isNotEmpty) ...[
              SizedBox(width: tv ? 4 : 6),
              Text(text, style: TextStyle(fontSize: tv ? 10 : 13, color: color)),
            ],
          ]),
        );
    return Focusable(
      onPressed: onPressed,
      borderRadius: BorderRadius.circular(18),
      focusScale: 1.03,
      child: _GlassCard(
        colors: const [Color(0xFF818CF8), Color(0xFF2DD4BF)],
        radius: 18,
        glow: false,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: tv ? 10 : 16, vertical: 10),
          child: Row(
            children: [
              Container(
                width: tv ? 30 : 40,
                height: tv ? 30 : 40,
                alignment: Alignment.center,
                decoration: const BoxDecoration(shape: BoxShape.circle, gradient: RaphlexColors.accentGradient),
                child: Text(profile.name.isEmpty ? '?' : profile.name[0].toUpperCase(),
                    style: TextStyle(fontSize: tv ? 13 : 17, fontWeight: FontWeight.w800, color: Colors.white)),
              ),
              SizedBox(width: tv ? 8 : 14),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(profile.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: tv ? 13 : 16, fontWeight: FontWeight.w700)),
                    Text(
                      exp == null
                          ? 'Unbegrenzt gültig'
                          : 'Gültig bis ${formatDate(exp)}${daysLeft != null && daysLeft <= 14 ? ' ($daysLeft Tage)' : ''}',
                      maxLines: tv ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: tv ? 10 : 13,
                          height: tv ? 1.15 : null,
                          color: daysLeft != null && daysLeft <= 7
                              ? RaphlexColors.warning
                              : RaphlexColors.textSecondary),
                    ),
                  ],
                ),
              ),
              if (profile.maxConnections != null) ...[
                chip(Icons.devices_rounded, '${profile.activeConnections ?? 0}/${profile.maxConnections}',
                    RaphlexColors.textSecondary),
                SizedBox(width: tv ? 6 : 8),
              ],
              chip(ok ? Icons.check_circle_rounded : Icons.warning_amber_rounded,
                  ok ? (tv ? '' : 'Aktiv') : status,
                  ok ? RaphlexColors.success : RaphlexColors.warning),
            ],
          ),
        ),
      ),
    );
  }
}

/// Kopfzeile: Logo, Uhr mit Datum, runde Aktions-Buttons.
class _Header extends StatelessWidget {
  const _Header({
    required this.profile,
    required this.narrow,
    required this.onSync,
    required this.onProfiles,
    required this.onSettings,
  });

  final ProfileRow profile;
  final bool narrow;
  final VoidCallback onSync;
  final VoidCallback onProfiles;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    Widget round(IconData icon, String tip, VoidCallback onTap) => Padding(
          padding: const EdgeInsets.only(left: 10),
          child: Tooltip(
            message: tip,
            child: Focusable(
              onPressed: onTap,
              borderRadius: BorderRadius.circular(30),
              focusScale: 1.1,
              child: Container(
                width: narrow ? 40 : 46,
                height: narrow ? 40 : 46,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.06),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                ),
                child: Icon(icon, size: narrow ? 20 : 22),
              ),
            ),
          ),
        );
    return Row(
      children: [
        Image.asset(AppInfo.iconAsset, width: narrow ? 38 : 48, height: narrow ? 38 : 48),
        const SizedBox(width: 14),
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: GradientText(AppInfo.name.toUpperCase(),
                style: TextStyle(
                    fontSize: narrow ? 22 : 28, fontWeight: FontWeight.w800, letterSpacing: narrow ? 3 : 5)),
          ),
        ),
        if (!narrow)
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(formatTime(now),
                  style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w700, height: 1.1)),
              Text(formatLongDate(now),
                  style: const TextStyle(color: RaphlexColors.textSecondary, fontSize: 13)),
            ],
          ),
        const SizedBox(width: 8),
        round(Icons.sync_rounded, 'Aktualisieren', onSync),
        round(Icons.switch_account_rounded, 'Profile', onProfiles),
        round(Icons.settings_rounded, 'Einstellungen', onSettings),
      ],
    );
  }
}

class _SyncBanner extends StatelessWidget {
  const _SyncBanner({required this.state, required this.onRetry, required this.onDismiss});

  final SyncState state;
  final VoidCallback onRetry;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final error = state.error;
    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: error != null
            ? RaphlexColors.accent.withValues(alpha: 0.18)
            : Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          if (error == null)
            const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2, color: RaphlexColors.accent))
          else
            const Icon(Icons.error_outline_rounded, color: RaphlexColors.accentSoft),
          const SizedBox(width: 12),
          Expanded(
            child: Text(error ?? state.progress?.message ?? 'Aktualisiere …',
                maxLines: 2, overflow: TextOverflow.ellipsis),
          ),
          if (state.progress?.fraction != null && error == null)
            SizedBox(
              width: 120,
              child: LinearProgressIndicator(
                value: state.progress!.fraction,
                color: RaphlexColors.accent,
                backgroundColor: Colors.white12,
              ),
            ),
          if (error != null) ...[
            TextButton(onPressed: onRetry, child: const Text('Erneut')),
            IconButton(onPressed: onDismiss, icon: const Icon(Icons.close_rounded)),
          ],
        ],
      ),
    );
  }
}

class _ContinueCard extends StatelessWidget {
  const _ContinueCard({required this.item, required this.onPressed, required this.onRemove});

  final WatchProgressRow item;
  final VoidCallback onPressed;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final ratio = item.durationMs <= 0 ? 0.0 : (item.positionMs / item.durationMs).clamp(0.0, 1.0);
    final left = Duration(milliseconds: item.durationMs - item.positionMs);
    return SizedBox(
      width: 280,
      child: Focusable(
        onPressed: onPressed,
        onLongPress: onRemove,
        borderRadius: BorderRadius.circular(14),
        child: Stack(
          fit: StackFit.expand,
          children: [
            NetImage(item.poster, cacheWidth: 320, placeholderLabel: item.title),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Color(0xEE000000)],
                  stops: [0.35, 1],
                ),
              ),
            ),
            Positioned(
              left: 12,
              right: 12,
              bottom: 14,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                  if (item.subtitle != null)
                    Text(item.subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: RaphlexColors.textSecondary, fontSize: 12)),
                  Text('Noch ${left.inMinutes} Min.',
                      style: const TextStyle(color: RaphlexColors.textSecondary, fontSize: 12)),
                ],
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: LinearProgressIndicator(
                value: ratio,
                minHeight: 4,
                color: RaphlexColors.accent,
                backgroundColor: Colors.black54,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
