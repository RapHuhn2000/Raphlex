import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../data/db/database.dart';
import '../../data/xtream/xtream_client.dart';
import '../../state/providers.dart';
import '../../state/settings.dart';
import '../../ui/device.dart';
import '../../ui/nav.dart';
import '../../ui/theme/raphlex_theme.dart';
import '../../ui/widgets/category_panel.dart';
import '../../ui/widgets/common.dart';
import '../../ui/widgets/filter_field.dart';
import '../../ui/widgets/focusable.dart';
import '../../ui/widgets/pin_dialog.dart';
import '../epg/epg_guide_screen.dart';
import '../favorites/favorites_editor_screen.dart';
import '../favorites/favorites_screen.dart';
import '../player/play_item.dart';
import '../player/player_screen.dart';
import '../recordings/recordings_screen.dart';
import 'channel_logos.dart';
import 'live_items.dart';
import 'multiview_screen.dart';

/// Live-TV: Kategorien → Sender (mit aktueller Sendung) → Vorschau & EPG.
class LiveTvScreen extends ConsumerStatefulWidget {
  const LiveTvScreen({super.key});

  @override
  ConsumerState<LiveTvScreen> createState() => _LiveTvScreenState();
}

class _LiveTvScreenState extends ConsumerState<LiveTvScreen> {
  String _categoryId = VirtualCategory.all;
  String _categoryName = 'Alle';
  List<LiveChannelRow> _channels = const [];
  Map<String, List<EpgProgramRow>> _nowNext = const {};
  bool _loading = true;
  bool _narrowShowCategories = true;

  LiveChannelRow? _focused;
  List<EpgProgramRow> _focusedEpg = const [];
  Timer? _previewTimer;
  Player? _previewPlayer;
  VideoController? _previewController;
  int? _previewStreamId;
  Timer? _clockTimer;
  String _query = '';
  Timer? _searchDebounce;

  @override
  void initState() {
    super.initState();
    _load();
    _clockTimer = Timer.periodic(const Duration(minutes: 1), (_) => _refreshNowNext());
  }

  @override
  void dispose() {
    _previewTimer?.cancel();
    _clockTimer?.cancel();
    _searchDebounce?.cancel();
    _previewPlayer?.dispose();
    super.dispose();
  }

  int? get _profileId => ref.read(activeProfileIdProvider);

  Future<void> _load() async {
    final profileId = _profileId;
    if (profileId == null) return;
    setState(() => _loading = true);
    final db = ref.read(databaseProvider);
    final query = _query;
    final channels = query.isNotEmpty
        ? await db.searchLive(profileId, query, limit: 300)
        : switch (_categoryId) {
            VirtualCategory.favorites => await db.favoriteLiveChannels(profileId),
            VirtualCategory.all => await db.liveChannelsIn(profileId, null),
            final id when VirtualCategory.folderId(id) != null => await db.favoriteLiveChannels(
              profileId,
              folderId: VirtualCategory.folderId(id),
            ),
            _ => await db.liveChannelsIn(profileId, _categoryId),
          };
    if (!mounted || query != _query) return;
    setState(() {
      _channels = channels;
      _loading = false;
      _nowNext = const {};
    });
    await _refreshNowNext();
  }

  Future<void> _refreshNowNext() async {
    final profileId = _profileId;
    if (profileId == null || _channels.isEmpty) return;
    // Bei riesigen Listen nur die ersten 3000 Sender (Performance auf Fire TV).
    final ids = _channels.take(3000).map((c) => c.epgChannelId).whereType<String>();
    final map = await ref.read(databaseProvider).nowNext(profileId, ids);
    if (mounted) setState(() => _nowNext = map);
  }

  void _onSearch(String q) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      setState(() => _query = q.trim());
      _load();
    });
  }

  Future<void> _selectCategory(CategoryRow? row) async {
    if (row == null) return;
    if (row.locked && !await verifyPin(context, ref)) return;
    setState(() {
      _categoryId = row.categoryId;
      _categoryName = row.name.trim();
      _narrowShowCategories = false;
    });
    await _load();
  }

  void _onChannelFocused(LiveChannelRow channel, bool wide) {
    _focused = channel;
    _previewTimer?.cancel();
    _previewTimer = Timer(const Duration(milliseconds: 650), () async {
      if (!mounted || _focused != channel) return;
      await _loadFocusedEpg(channel);
      if (wide) await _startPreview(channel);
    });
  }

  Future<void> _loadFocusedEpg(LiveChannelRow channel) async {
    final profileId = _profileId;
    final epgId = channel.epgChannelId;
    if (profileId == null || epgId == null) {
      setState(() => _focusedEpg = const []);
      return;
    }
    final now = DateTime.now();
    final days = channel.hasArchive ? (channel.archiveDays.clamp(1, 7)) : 0;
    final from = days > 0
        ? now.subtract(Duration(days: days))
        : now.subtract(const Duration(hours: 1));
    final rows = await ref
        .read(databaseProvider)
        .epgForChannel(profileId, epgId, from, now.add(const Duration(hours: 18)));
    if (mounted && _focused == channel) setState(() => _focusedEpg = rows);
  }

  Future<void> _startPreview(LiveChannelRow channel) async {
    final creds = ref.read(activeCredentialsProvider);
    if (creds == null || _previewStreamId == channel.streamId) return;
    final format = ref.read(settingsProvider).liveFormat;
    final hw = ref.read(settingsProvider).hardwareDecoding;
    // Sofort merken, damit ein schneller zweiter Klick schon Vollbild öffnet.
    _previewStreamId = channel.streamId;
    if (_previewPlayer == null) {
      final player = Player();
      _previewPlayer = player;
      _previewController = VideoController(
        player,
        configuration: VideoControllerConfiguration(
          enableHardwareAcceleration: hw,
          hwdec: hw ? null : 'no',
        ),
      );
      await player.setVolume(0);
    }
    if (_previewStreamId != channel.streamId) return;
    await _previewPlayer!.open(
      Media(
        creds.liveUrl(channel.streamId, extension: format.name),
        httpHeaders: const {'User-Agent': XtreamClient.userAgent},
      ),
    );
    if (mounted) setState(() {});
  }

  /// Breites Layout: erster Klick/OK zeigt den Sender rechts in der Vorschau,
  /// ein weiterer Klick (Doppelklick) auf denselben Sender öffnet Vollbild.
  /// Schmales Layout ohne Vorschau: sofort Vollbild.
  Future<void> _onChannelPressed(int index, bool wide) async {
    if (!wide) return _play(index);
    final channel = _channels[index];
    if (_previewStreamId == channel.streamId) return _play(index);
    _focused = channel;
    _previewTimer?.cancel();
    await Future.wait([_loadFocusedEpg(channel), _startPreview(channel)]);
  }

  Future<void> _stopPreview() async {
    _previewTimer?.cancel();
    await _previewPlayer?.stop();
    _previewStreamId = null;
  }

  Future<void> _play(int index) async {
    final creds = ref.read(activeCredentialsProvider);
    if (creds == null) return;
    final format = ref.read(settingsProvider).liveFormat;
    await _stopPreview();
    if (!mounted) return;
    await pushPage(
      context,
      PlayerScreen(
        queue: PlayQueue([for (final c in _channels) liveItem(c, creds, format)], index),
      ),
    );
    if (!mounted) return;
    final wide = MediaQuery.sizeOf(context).width >= 900;
    await _refreshNowNext();
    final f = _focused;
    if (f != null && wide && mounted) await _startPreview(f);
  }

  Future<void> _playProgram(LiveChannelRow channel, EpgProgramRow program) async {
    final creds = ref.read(activeCredentialsProvider);
    final profile = ref.read(activeProfileProvider).value;
    if (creds == null || profile == null) return;
    final now = DateTime.now();
    if (program.start.isBefore(now) && program.stop.isAfter(now)) {
      final idx = _channels.indexWhere((c) => c.streamId == channel.streamId);
      if (idx >= 0) await _play(idx);
      return;
    }
    if (program.start.isAfter(now)) {
      await scheduleRecording(context, ref, channel, program);
      return;
    }
    if (!isCatchupAvailable(channel, program)) return;
    await _stopPreview();
    if (!mounted) return;
    await pushPage(
      context,
      PlayerScreen(queue: PlayQueue([catchupItem(channel, program, creds, profile)], 0)),
    );
  }

  Future<void> _toggleFavorite(LiveChannelRow channel) async {
    final profileId = _profileId;
    if (profileId == null) return;
    final changed = await showChannelFavoriteMenu(
      context,
      ref,
      profileId,
      '${channel.streamId}',
      channel.name,
    );
    if (!changed || !mounted) return;
    if (_categoryId == VirtualCategory.favorites || VirtualCategory.folderId(_categoryId) != null) {
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final categories = ref.watch(categoriesProvider(ContentKind.live)).value ?? const [];
    final favorites = ref.watch(favoriteIdsProvider(ContentKind.live)).value ?? const {};
    final folders = [
      for (final f
          in ref.watch(favoriteFoldersProvider(ContentKind.live)).value ??
              const <FavoriteFolderRow>[])
        (f.id, f.name),
    ];
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 900;
    final narrow = width < 700;
    final tv = ref.watch(deviceTypeProvider) == DeviceType.tv;

    final channelList = _ChannelList(
      channels: _channels,
      nowNext: _nowNext,
      favorites: favorites,
      loading: _loading,
      autofocusFirst: !narrow || !_narrowShowCategories,
      onFocused: (c) => _onChannelFocused(c, wide),
      onPressed: (i) => _onChannelPressed(i, wide),
      onLongPress: _toggleFavorite,
      emptyText: _query.isNotEmpty
          ? 'Kein Sender gefunden.'
          : _categoryId == VirtualCategory.favorites
          ? 'Noch keine Favoriten.\nMenü-Taste / langes Drücken auf einem Sender fügt ihn hinzu.'
          : 'Keine Sender in dieser Kategorie.',
    );

    return PopScope(
      canPop: !(narrow && !_narrowShowCategories),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _narrowShowCategories = true);
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: _query.isNotEmpty
                    ? 'Live-TV · Suche'
                    : (narrow && !_narrowShowCategories ? _categoryName : 'Live-TV'),
                actions: [
                  if (!narrow)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: FilterField(hint: 'Sender suchen …', width: 260, onChanged: _onSearch),
                    ),
                  IconButton(
                    tooltip: 'Favoriten bearbeiten',
                    icon: const Icon(Icons.edit_note_rounded),
                    onPressed: () async {
                      await _stopPreview();
                      if (!context.mounted) return;
                      await pushPage(
                        context,
                        FavoritesEditorScreen(
                          initialFolderId: VirtualCategory.folderId(_categoryId),
                        ),
                      );
                      if (mounted) await _load();
                    },
                  ),
                  IconButton(
                    tooltip: 'Multiview',
                    icon: const Icon(Icons.grid_view_rounded),
                    onPressed: () async {
                      await _stopPreview();
                      if (context.mounted) {
                        await pushPage(
                          context,
                          MultiviewScreen(candidates: _channels, first: _focused),
                        );
                      }
                    },
                  ),
                  IconButton(
                    tooltip: 'TV-Guide',
                    icon: const Icon(Icons.view_timeline_outlined),
                    onPressed: () async {
                      await _stopPreview();
                      if (context.mounted) {
                        await pushPage(
                          context,
                          EpgGuideScreen(
                            initialCategoryId: _categoryId,
                            initialCategoryName: _categoryName,
                          ),
                        );
                      }
                    },
                  ),
                ],
              ),
              if (narrow)
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                  child: FilterField(
                    hint: 'Sender suchen …',
                    width: double.infinity,
                    onChanged: _onSearch,
                  ),
                ),
              Expanded(
                child: narrow
                    ? (_narrowShowCategories && _query.isEmpty
                          ? CategoryPanel(
                              width: width,
                              categories: categories,
                              folders: folders,
                              selected: _categoryId,
                              onSelected: _selectCategory,
                            )
                          : channelList)
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          CategoryPanel(
                            width: wide && width < 1300 ? 220 : (tv ? 300 : 260),
                            categories: categories,
                            folders: folders,
                            selected: _categoryId,
                            onSelected: _selectCategory,
                            autofocusSelected: false,
                          ),
                          Expanded(flex: 5, child: channelList),
                          if (wide)
                            SizedBox(
                              width: width * (width < 1300 ? 0.38 : 0.34),
                              child: _PreviewPanel(
                                channel: _focused,
                                controller: _previewStreamId != null ? _previewController : null,
                                epg: _focusedEpg,
                                onPlay: () {
                                  final f = _focused;
                                  if (f == null) return;
                                  final i = _channels.indexOf(f);
                                  if (i >= 0) _play(i);
                                },
                                onProgram: (p) {
                                  final f = _focused;
                                  if (f != null) _playProgram(f, p);
                                },
                              ),
                            ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChannelList extends StatefulWidget {
  const _ChannelList({
    required this.channels,
    required this.nowNext,
    required this.favorites,
    required this.loading,
    required this.autofocusFirst,
    required this.onFocused,
    required this.onPressed,
    required this.onLongPress,
    required this.emptyText,
  });

  final List<LiveChannelRow> channels;
  final Map<String, List<EpgProgramRow>> nowNext;
  final Set<String> favorites;
  final bool loading;
  final bool autofocusFirst;
  final ValueChanged<LiveChannelRow> onFocused;
  final ValueChanged<int> onPressed;
  final ValueChanged<LiveChannelRow> onLongPress;
  final String emptyText;

  @override
  State<_ChannelList> createState() => _ChannelListState();
}

class _ChannelListState extends State<_ChannelList> {
  final _scroll = ScrollController();
  final _firstNode = FocusNode();
  final _lastNode = FocusNode();

  @override
  void dispose() {
    _scroll.dispose();
    _firstNode.dispose();
    _lastNode.dispose();
    super.dispose();
  }

  /// Am Listenende springt „Runter“ zum ersten Sender, am Anfang „Hoch“ zum letzten
  /// (statt nach links zu den Ordnern zu wechseln).
  KeyEventResult _wrap(KeyEvent e, {required bool toTop}) {
    final wanted = toTop ? LogicalKeyboardKey.arrowDown : LogicalKeyboardKey.arrowUp;
    if (e is! KeyDownEvent || e.logicalKey != wanted) return KeyEventResult.ignored;
    if (_scroll.hasClients) {
      _scroll.jumpTo(toTop ? 0 : _scroll.position.maxScrollExtent);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) (toTop ? _firstNode : _lastNode).requestFocus();
    });
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.loading) return const LoadingView();
    if (widget.channels.isEmpty) {
      return MessageView(icon: Icons.live_tv_outlined, message: widget.emptyText);
    }
    final now = DateTime.now();
    final tv = isTvDevice(context);
    return FocusTraversalGroup(
      child: ListView.builder(
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(8, 4, 16, 24),
        itemCount: widget.channels.length,
        itemExtent: 78,
        itemBuilder: (context, i) {
          final c = widget.channels[i];
          final programs = c.epgChannelId == null ? null : widget.nowNext[c.epgChannelId];
          final current =
              programs != null && programs.isNotEmpty && programs.first.start.isBefore(now)
              ? programs.first
              : null;
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Focusable(
              focusNode: i == 0
                  ? _firstNode
                  : (i == widget.channels.length - 1 ? _lastNode : null),
              onKey: i == widget.channels.length - 1
                  ? (e) => _wrap(e, toTop: true)
                  : (i == 0 ? (e) => _wrap(e, toTop: false) : null),
              autofocus: tv && widget.autofocusFirst && i == 0,
              focusScale: 1.03,
              onFocusChange: (f) {
                if (f) widget.onFocused(c);
              },
              onPressed: () => widget.onPressed(i),
              onLongPress: () => widget.onLongPress(c),
              borderRadius: BorderRadius.circular(12),
              child: Container(
                // Weicher Verlauf von Blau-Violett nach Violett wie die übrigen Streaming-Ansichten.
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [Color(0xFF1B1A48), Color(0xFF14123A)],
                  ),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    SizedBox(
                      width: tv ? 28 : 44,
                      child: Text(
                        c.number > 0 ? '${c.number}' : '',
                        style: TextStyle(
                          fontSize: tv ? 11 : null,
                          color: RaphlexColors.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Container(
                      width: tv ? 48 : 64,
                      height: tv ? 36 : 48,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      clipBehavior: Clip.antiAlias,
                      padding: const EdgeInsets.all(4),
                      child: ChannelLogo(name: c.name, icon: c.icon),
                    ),
                    SizedBox(width: tv ? 8 : 14),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            c.name,
                            // Auf dem TV ganz lesbar: kleiner und notfalls zweizeilig.
                            maxLines: tv ? 2 : 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: tv ? 12.5 : 16,
                              height: tv ? 1.15 : null,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (current != null) ...[
                            const SizedBox(height: 3),
                            Text(
                              '${formatTime(current.start)}  ${current.title}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: RaphlexColors.textSecondary,
                                fontSize: tv ? 11 : 13,
                              ),
                            ),
                            const SizedBox(height: 4),
                            LinearProgressIndicator(
                              value: _progress(current, now),
                              minHeight: 4,
                              color: RaphlexColors.accentSoft,
                              backgroundColor: Colors.white12,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (c.hasArchive)
                      const Padding(
                        padding: EdgeInsets.only(left: 8),
                        child: Icon(
                          Icons.history_rounded,
                          size: 18,
                          color: RaphlexColors.textSecondary,
                        ),
                      ),
                    if (widget.favorites.contains('${c.streamId}'))
                      const Padding(
                        padding: EdgeInsets.only(left: 8),
                        child: Icon(Icons.star_rounded, size: 20, color: RaphlexColors.warning),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  static double _progress(EpgProgramRow p, DateTime now) {
    final total = p.stop.difference(p.start).inSeconds;
    if (total <= 0) return 0;
    return (now.difference(p.start).inSeconds / total).clamp(0.0, 1.0);
  }
}

class _PreviewPanel extends StatelessWidget {
  const _PreviewPanel({
    required this.channel,
    required this.controller,
    required this.epg,
    required this.onPlay,
    required this.onProgram,
  });

  final LiveChannelRow? channel;
  final VideoController? controller;
  final List<EpgProgramRow> epg;
  final VoidCallback onPlay;
  final ValueChanged<EpgProgramRow> onProgram;

  @override
  Widget build(BuildContext context) {
    final c = channel;
    if (c == null) {
      return const MessageView(icon: Icons.tv_rounded, message: 'Sender auswählen für Vorschau');
    }
    final now = DateTime.now();
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Container(
                color: Colors.black,
                child: controller == null
                    ? Center(
                        child: SizedBox(
                          width: 96,
                          height: 72,
                          child: ChannelLogo(name: c.name, icon: c.icon, cacheWidth: 128),
                        ),
                      )
                    : Video(
                        controller: controller!,
                        controls: null,
                        wakelock: false,
                        fill: Colors.black,
                      ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            c.name,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 4),
          Text(
            c.hasArchive
                ? 'Catch-up: ${c.archiveDays} Tag(e) · OK = Vollbild'
                : 'OK = Vollbild · Menü = Favorit',
            style: const TextStyle(color: RaphlexColors.textSecondary),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: epg.isEmpty
                ? const MessageView(
                    icon: Icons.event_busy_outlined,
                    message: 'Keine EPG-Daten für diesen Sender',
                  )
                : FocusTraversalGroup(
                    child: ListView.builder(
                      itemCount: epg.length,
                      itemBuilder: (context, i) {
                        final p = epg[i];
                        final live = p.start.isBefore(now) && p.stop.isAfter(now);
                        final past = p.stop.isBefore(now);
                        final catchup = isCatchupAvailable(c, p, now: now);
                        final playable = live || catchup;
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Focusable(
                            focusScale: 1.02,
                            borderRadius: BorderRadius.circular(8),
                            onPressed: playable || !past ? () => onProgram(p) : null,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              color: live
                                  ? RaphlexColors.accent.withValues(alpha: 0.2)
                                  : Colors.transparent,
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 92,
                                    child: Text(
                                      '${p.start.toLocal().day == now.day ? '' : '${formatDate(p.start).substring(0, 6)} '}${formatTime(p.start)}',
                                      style: TextStyle(
                                        color: past && !catchup
                                            ? Colors.white30
                                            : RaphlexColors.textSecondary,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: Text(
                                      p.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontWeight: live ? FontWeight.w700 : FontWeight.w500,
                                        color: past && !catchup
                                            ? Colors.white38
                                            : RaphlexColors.textPrimary,
                                      ),
                                    ),
                                  ),
                                  if (catchup)
                                    const Icon(
                                      Icons.replay_rounded,
                                      size: 16,
                                      color: RaphlexColors.accentSoft,
                                    ),
                                  if (live)
                                    const Text(
                                      'LIVE',
                                      style: TextStyle(
                                        color: RaphlexColors.accentSoft,
                                        fontWeight: FontWeight.w800,
                                        fontSize: 12,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: onPlay,
            icon: const Icon(Icons.fullscreen_rounded),
            label: const Text('Vollbild'),
          ),
        ],
      ),
    );
  }
}
