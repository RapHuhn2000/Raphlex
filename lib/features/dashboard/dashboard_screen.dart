import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../downloads/downloads_screen.dart';
import '../../core/constants/app_info.dart';
import '../../data/db/database.dart';
import '../../state/providers.dart';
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

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
    // Automatische Hintergrund-Aktualisierung (Katalog > 12 h, EPG > 12 h).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(syncControllerProvider.notifier).syncIfStale(widget.profile);
      autoCheckForUpdate(context, ref);
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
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

    final tiles = <_TileData>[
      _TileData('Live-TV', Icons.live_tv_rounded, const [Color(0xFFE50914), Color(0xFFFF5C38)],
          () => pushPage(context, const LiveTvScreen())),
      _TileData('Filme', Icons.movie_rounded, const [Color(0xFF6A11CB), Color(0xFF2575FC)],
          () => pushPage(context, const MoviesScreen())),
      _TileData('Serien', Icons.video_library_rounded, const [Color(0xFF11998E), Color(0xFF38EF7D)],
          () => pushPage(context, const SeriesScreen())),
      _TileData('TV-Guide', Icons.view_timeline_rounded, const [Color(0xFFF7971E), Color(0xFFFFD200)],
          () => pushPage(context, const EpgGuideScreen())),
      _TileData('Downloads', Icons.download_for_offline_rounded, const [Color(0xFF0F2027), Color(0xFF2C5364)],
          () => pushPage(context, const DownloadsScreen())),
      _TileData('Suche', Icons.search_rounded, const [Color(0xFF434343), Color(0xFF6B6B83)],
          () => pushPage(context, const SearchScreen())),
      _TileData('Einstellungen', Icons.settings_rounded, const [Color(0xFF2C3E50), Color(0xFF4CA1AF)],
          () => pushPage(context, const SettingsScreen())),
    ];

    return Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: Alignment(-0.8, -1),
                  radius: 1.4,
                  colors: [Color(0xFF2A0A14), RaphlexColors.background],
                ),
              ),
            ),
          ),
          SafeArea(
            child: ListView(
              padding: EdgeInsets.fromLTRB(narrow ? 16 : 40, 20, narrow ? 16 : 40, 32),
              children: [
                // Kopfzeile
                Row(
                  children: [
                    Image.asset(AppInfo.iconAsset, width: 44, height: 44),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(AppInfo.name,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: narrow ? 22 : 28,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.5)),
                    ),
                    if (!narrow) ...[
                      Text(formatTime(DateTime.now()),
                          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
                      const SizedBox(width: 20),
                    ],
                    Focusable(
                      borderRadius: BorderRadius.circular(30),
                      onPressed: () => pushPage(context, const ProfilesScreen()),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        color: Colors.white.withValues(alpha: 0.08),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircleAvatar(
                              radius: 14,
                              backgroundColor: RaphlexColors.accent,
                              child: Text(profile.name.isEmpty ? '?' : profile.name[0].toUpperCase(),
                                  style: const TextStyle(fontSize: 13, color: Colors.white)),
                            ),
                            const SizedBox(width: 8),
                            ConstrainedBox(
                              constraints: BoxConstraints(maxWidth: narrow ? 90 : 160),
                              child: Text(profile.name, overflow: TextOverflow.ellipsis),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _AccountBar(profile: profile),
                if (sync.running || sync.epgRunning || sync.error != null)
                  _SyncBanner(
                    state: sync,
                    onRetry: () => ref.read(syncControllerProvider.notifier).syncAll(profile),
                    onDismiss: () => ref.read(syncControllerProvider.notifier).clearError(),
                  ),
                const SizedBox(height: 24),
                if (firstSync && sync.running)
                  const SizedBox(
                    height: 260,
                    child: LoadingView(
                        message: 'Erste Einrichtung: Sender, Filme und Serien werden geladen …'),
                  )
                else ...[
                  FocusTraversalGroup(
                    child: GridView.count(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      crossAxisCount: narrow ? 2 : (width < 1200 ? 4 : 7),
                      crossAxisSpacing: 18,
                      mainAxisSpacing: 18,
                      childAspectRatio: narrow ? 1.05 : (width < 1200 ? 1.3 : 0.95),
                      children: [
                        for (var i = 0; i < tiles.length; i++)
                          _DashboardTile(data: tiles[i], autofocus: i == 0),
                      ],
                    ),
                  ),
                  if (continueItems.isNotEmpty) ...[
                    const SizedBox(height: 32),
                    const Text('Weitersehen',
                        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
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
  const _TileData(this.label, this.icon, this.colors, this.onPressed);

  final String label;
  final IconData icon;
  final List<Color> colors;
  final VoidCallback onPressed;
}

class _DashboardTile extends StatelessWidget {
  const _DashboardTile({required this.data, this.autofocus = false});

  final _TileData data;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    return Focusable(
      autofocus: autofocus,
      onPressed: data.onPressed,
      borderRadius: BorderRadius.circular(18),
      focusScale: 1.07,
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              data.colors.first.withValues(alpha: 0.85),
              data.colors.last.withValues(alpha: 0.55),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        padding: const EdgeInsets.all(14),
        child: Stack(
          children: [
            Positioned(
              right: -10,
              bottom: -14,
              child: Icon(data.icon, size: 96, color: Colors.white.withValues(alpha: 0.15)),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(data.icon, size: 30, color: Colors.white),
                const Spacer(),
                Text(data.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 20, fontWeight: FontWeight.w800, color: Colors.white)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AccountBar extends StatelessWidget {
  const _AccountBar({required this.profile});

  final ProfileRow profile;

  @override
  Widget build(BuildContext context) {
    final status = profile.status ?? '–';
    final ok = status.toLowerCase() == 'active';
    final exp = profile.expiresAt;
    final daysLeft = exp?.difference(DateTime.now()).inDays;
    return Wrap(
      spacing: 18,
      runSpacing: 6,
      children: [
        _chip(ok ? Icons.verified_rounded : Icons.warning_amber_rounded, 'Status: $status',
            ok ? RaphlexColors.success : RaphlexColors.warning),
        _chip(
          Icons.event_rounded,
          exp == null ? 'Unbegrenzt' : 'Gültig bis ${formatDate(exp)}${daysLeft != null && daysLeft <= 14 ? ' ($daysLeft Tage)' : ''}',
          daysLeft != null && daysLeft <= 7 ? RaphlexColors.warning : RaphlexColors.textSecondary,
        ),
        if (profile.maxConnections != null)
          _chip(Icons.devices_rounded,
              'Verbindungen: ${profile.activeConnections ?? 0}/${profile.maxConnections}',
              RaphlexColors.textSecondary),
      ],
    );
  }

  static Widget _chip(IconData icon, String text, Color color) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 6),
          Text(text, style: TextStyle(color: color, fontWeight: FontWeight.w600)),
        ],
      );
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
