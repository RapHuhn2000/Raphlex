import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/db/database.dart';
import '../../state/providers.dart';
import '../../state/settings.dart';
import '../../ui/nav.dart';
import '../../ui/theme/raphlex_theme.dart';
import '../../ui/widgets/category_panel.dart';
import '../../ui/widgets/common.dart';
import '../../ui/widgets/focusable.dart';
import '../../ui/widgets/pin_dialog.dart';
import '../live/live_items.dart';
import '../live/channel_logos.dart';
import '../player/play_item.dart';
import '../recordings/recordings_screen.dart';
import '../player/player_screen.dart';

/// EPG-Raster (Timeline): Sender untereinander, Sendungen als Blöcke im
/// sichtbaren Zeitfenster. Links/Rechts am Rand verschiebt das Fenster,
/// vergangene Sendungen mit Archiv starten Catch-up.
class EpgGuideScreen extends ConsumerStatefulWidget {
  const EpgGuideScreen(
      {super.key, this.initialCategoryId, this.initialCategoryName});

  final String? initialCategoryId;
  final String? initialCategoryName;

  @override
  ConsumerState<EpgGuideScreen> createState() => _EpgGuideScreenState();
}

class _EpgGuideScreenState extends ConsumerState<EpgGuideScreen> {
  static const _rowHeight = 64.0;
  static const _channelWidth = 210.0;

  late String _categoryId = widget.initialCategoryId ?? VirtualCategory.all;
  late String _categoryName = widget.initialCategoryName ?? 'Alle';
  List<LiveChannelRow> _channels = const [];
  final Map<String, List<EpgProgramRow>> _epg = {};
  final Set<String> _loadedIds = {};
  bool _loading = true;
  bool _fetching = false;
  late DateTime _windowStart = _roundDown(DateTime.now()).subtract(const Duration(minutes: 30));
  Timer? _ticker;

  Duration get _windowLength =>
      MediaQuery.sizeOf(context).width < 900 ? const Duration(hours: 2) : const Duration(hours: 3);
  DateTime get _windowEnd => _windowStart.add(_windowLength);

  static DateTime _roundDown(DateTime t) =>
      DateTime(t.year, t.month, t.day, t.hour, t.minute < 30 ? 0 : 30);

  @override
  void initState() {
    super.initState();
    _load();
    _ticker = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final profileId = ref.read(activeProfileIdProvider);
    if (profileId == null) return;
    setState(() => _loading = true);
    final db = ref.read(databaseProvider);
    final channels = switch (_categoryId) {
      VirtualCategory.favorites => await db.favoriteLiveChannels(profileId),
      VirtualCategory.all => await db.liveChannelsIn(profileId, null),
      _ => await db.liveChannelsIn(profileId, _categoryId),
    };
    if (!mounted) return;
    setState(() {
      _channels = channels.where((c) => c.epgChannelId != null).toList();
      _epg.clear();
      _loadedIds.clear();
      _loading = false;
    });
    await _ensureLoaded(0);
  }

  /// Lädt EPG-Daten blockweise für die sichtbaren Zeilen nach.
  Future<void> _ensureLoaded(int index) async {
    if (_fetching) return;
    final profileId = ref.read(activeProfileIdProvider);
    if (profileId == null) return;
    final start = (index - 10).clamp(0, _channels.length);
    final end = (index + 40).clamp(0, _channels.length);
    final ids = _channels
        .sublist(start, end)
        .map((c) => c.epgChannelId!)
        .where((id) => !_loadedIds.contains(id))
        .toList();
    if (ids.isEmpty) return;
    _fetching = true;
    try {
      final dayStart = _windowStart.subtract(const Duration(hours: 12));
      final dayEnd = _windowEnd.add(const Duration(hours: 12));
      final map = await ref
          .read(databaseProvider)
          .epgForChannels(profileId, ids, dayStart, dayEnd);
      if (!mounted) return;
      setState(() {
        _loadedIds.addAll(ids);
        for (final id in ids) {
          _epg[id] = map[id] ?? const [];
        }
      });
    } finally {
      _fetching = false;
    }
  }

  void _shift(Duration delta) {
    final before = _windowStart;
    setState(() => _windowStart = _windowStart.add(delta));
    // Geladener Bereich ±12 h – bei größeren Sprüngen neu laden.
    if ((before.difference(_windowStart)).inHours.abs() >= 6 ||
        _windowStart.day != before.day) {
      _epg.clear();
      _loadedIds.clear();
      _ensureLoaded(0);
    }
  }

  void _jumpNow() {
    setState(() =>
        _windowStart = _roundDown(DateTime.now()).subtract(const Duration(minutes: 30)));
    _epg.clear();
    _loadedIds.clear();
    _ensureLoaded(0);
  }

  Future<void> _chooseCategory() async {
    final categories = ref.read(categoriesProvider(ContentKind.live)).value ?? const [];
    final row = await showDialog<CategoryRow>(
      context: context,
      builder: (ctx) => Dialog(
        child: SizedBox(
          width: 420,
          height: MediaQuery.sizeOf(ctx).height * 0.75,
          child: CategoryPanel(
            width: 420,
            categories: categories,
            selected: _categoryId,
            onSelected: (r) => Navigator.pop(ctx, r),
          ),
        ),
      ),
    );
    if (row == null || !mounted) return;
    if (row.locked && !await verifyPin(context, ref)) return;
    setState(() {
      _categoryId = row.categoryId;
      _categoryName = row.name;
    });
    await _load();
  }

  Future<void> _onProgram(int channelIndex, EpgProgramRow p) async {
    final channel = _channels[channelIndex];
    final creds = ref.read(activeCredentialsProvider);
    final profile = ref.read(activeProfileProvider).value;
    if (creds == null || profile == null) return;
    final now = DateTime.now();
    if (p.start.isBefore(now) && p.stop.isAfter(now)) {
      final format = ref.read(settingsProvider).liveFormat;
      await pushPage(
        context,
        PlayerScreen(
          queue: PlayQueue(
              [for (final c in _channels) liveItem(c, creds, format)], channelIndex),
        ),
      );
    } else if (isCatchupAvailable(channel, p, now: now)) {
      await pushPage(
        context,
        PlayerScreen(queue: PlayQueue([catchupItem(channel, p, creds, profile)], 0)),
      );
    } else {
      await _showDetails(channel, p);
    }
  }

  Future<void> _showDetails(LiveChannelRow channel, EpgProgramRow p) => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(p.title),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${channel.name} · ${formatDate(p.start)} ${formatTime(p.start)} – ${formatTime(p.stop)}',
                    style: const TextStyle(color: RaphlexColors.textSecondary),
                  ),
                  if (p.description != null) ...[
                    const SizedBox(height: 12),
                    Text(p.description!),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            if (p.stop.isAfter(DateTime.now()))
              TextButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  scheduleRecording(context, ref, channel, p);
                },
                icon: const Icon(Icons.fiber_manual_record_rounded, color: Colors.redAccent),
                label: const Text('Aufnehmen'),
              ),
            TextButton(
              autofocus: true,
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Schließen'),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.mediaRewind): () =>
            _shift(const Duration(hours: -1)),
        const SingleActivator(LogicalKeyboardKey.mediaFastForward): () =>
            _shift(const Duration(hours: 1)),
        const SingleActivator(LogicalKeyboardKey.pageUp): () =>
            _shift(const Duration(hours: -1)),
        const SingleActivator(LogicalKeyboardKey.pageDown): () =>
            _shift(const Duration(hours: 1)),
      },
      child: Scaffold(
        body: BackKeyScope(
          child: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PageHeader(
                  title: 'TV-Guide',
                  actions: [
                    TextButton.icon(
                      onPressed: _chooseCategory,
                      icon: const Icon(Icons.filter_list_rounded),
                      label: Text(_categoryId == VirtualCategory.all
                          ? 'Alle'
                          : (_categoryId == VirtualCategory.favorites
                              ? 'Favoriten'
                              : _categoryName)),
                    ),
                    IconButton(
                        tooltip: '1 Tag zurück',
                        onPressed: () => _shift(const Duration(days: -1)),
                        icon: const Icon(Icons.keyboard_double_arrow_left_rounded)),
                    IconButton(
                        tooltip: 'Früher',
                        onPressed: () => _shift(const Duration(hours: -1)),
                        icon: const Icon(Icons.chevron_left_rounded)),
                    TextButton(onPressed: _jumpNow, child: const Text('Jetzt')),
                    IconButton(
                        tooltip: 'Später',
                        onPressed: () => _shift(const Duration(hours: 1)),
                        icon: const Icon(Icons.chevron_right_rounded)),
                    IconButton(
                        tooltip: '1 Tag vor',
                        onPressed: () => _shift(const Duration(days: 1)),
                        icon: const Icon(Icons.keyboard_double_arrow_right_rounded)),
                  ],
                ),
                Expanded(
                  child: _loading
                      ? const LoadingView()
                      : _channels.isEmpty
                          ? const MessageView(
                              icon: Icons.event_busy_outlined,
                              message:
                                  'Keine Sender mit EPG in dieser Auswahl.\nTV-Guide wird nach dem Sync automatisch geladen.')
                          : LayoutBuilder(builder: (context, constraints) {
                              final gridWidth =
                                  constraints.maxWidth - _channelWidth - 32;
                              final pxPerMinute =
                                  gridWidth / _windowLength.inMinutes;
                              return Column(
                                children: [
                                  _TimeHeader(
                                    start: _windowStart,
                                    length: _windowLength,
                                    pxPerMinute: pxPerMinute,
                                    leftInset: _channelWidth + 16,
                                  ),
                                  Expanded(
                                    child: Stack(
                                      children: [
                                        FocusTraversalGroup(
                                          policy: ReadingOrderTraversalPolicy(),
                                          child: ListView.builder(
                                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                                            itemCount: _channels.length,
                                            itemExtent: _rowHeight,
                                            itemBuilder: (context, i) {
                                              final c = _channels[i];
                                              if (!_loadedIds.contains(c.epgChannelId)) {
                                                WidgetsBinding.instance.addPostFrameCallback(
                                                    (_) => _ensureLoaded(i));
                                              }
                                              return _GuideRow(
                                                channel: c,
                                                programs: _epg[c.epgChannelId] ?? const [],
                                                windowStart: _windowStart,
                                                windowEnd: _windowEnd,
                                                pxPerMinute: pxPerMinute,
                                                channelWidth: _channelWidth,
                                                autofocusNow: i == 0,
                                                now: now,
                                                onProgram: (p) => _onProgram(i, p),
                                                onDetails: (p) => _showDetails(c, p),
                                                onEdgeLeft: () => _shift(const Duration(minutes: -60)),
                                                onEdgeRight: () => _shift(const Duration(minutes: 60)),
                                              );
                                            },
                                          ),
                                        ),
                                        if (now.isAfter(_windowStart) && now.isBefore(_windowEnd))
                                          Positioned(
                                            left: 16 + _channelWidth +
                                                now.difference(_windowStart).inMinutes * pxPerMinute,
                                            top: 0,
                                            bottom: 0,
                                            child: IgnorePointer(
                                              child: Container(
                                                  width: 2, color: RaphlexColors.accent),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              );
                            }),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TimeHeader extends StatelessWidget {
  const _TimeHeader({
    required this.start,
    required this.length,
    required this.pxPerMinute,
    required this.leftInset,
  });

  final DateTime start;
  final Duration length;
  final double pxPerMinute;
  final double leftInset;

  @override
  Widget build(BuildContext context) {
    final slots = length.inMinutes ~/ 30;
    return SizedBox(
      height: 32,
      child: Stack(
        children: [
          Positioned(
            left: 16,
            top: 6,
            child: Text(
              formatDate(start),
              style: const TextStyle(
                  color: RaphlexColors.textSecondary, fontWeight: FontWeight.w600),
            ),
          ),
          for (var i = 0; i < slots; i++)
            Positioned(
              left: leftInset + i * 30 * pxPerMinute,
              top: 6,
              child: Text(
                formatTime(start.add(Duration(minutes: i * 30))),
                style: const TextStyle(
                    color: RaphlexColors.textSecondary, fontWeight: FontWeight.w600),
              ),
            ),
        ],
      ),
    );
  }
}

class _GuideRow extends StatelessWidget {
  const _GuideRow({
    required this.channel,
    required this.programs,
    required this.windowStart,
    required this.windowEnd,
    required this.pxPerMinute,
    required this.channelWidth,
    required this.autofocusNow,
    required this.now,
    required this.onProgram,
    required this.onDetails,
    required this.onEdgeLeft,
    required this.onEdgeRight,
  });

  final LiveChannelRow channel;
  final List<EpgProgramRow> programs;
  final DateTime windowStart;
  final DateTime windowEnd;
  final double pxPerMinute;
  final double channelWidth;
  final bool autofocusNow;
  final DateTime now;
  final ValueChanged<EpgProgramRow> onProgram;
  final ValueChanged<EpgProgramRow> onDetails;
  final VoidCallback onEdgeLeft;
  final VoidCallback onEdgeRight;

  @override
  Widget build(BuildContext context) {
    final visible = programs
        .where((p) => p.stop.isAfter(windowStart) && p.start.isBefore(windowEnd))
        .toList();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Container(
            width: channelWidth,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: RaphlexColors.surface,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 44,
                  height: 36,
                  child: ChannelLogo(
                      name: channel.name, icon: channel.icon, cacheWidth: 72, placeholderIcon: Icons.tv),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(channel.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                ),
                if (channel.hasArchive)
                  const Icon(Icons.history_rounded, size: 14, color: RaphlexColors.textSecondary),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: visible.isEmpty
                ? Container(
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.only(left: 12),
                    decoration: BoxDecoration(
                      color: RaphlexColors.surface.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Text('Keine Daten',
                        style: TextStyle(color: Colors.white30)),
                  )
                : Stack(
                    children: [
                      for (var j = 0; j < visible.length; j++)
                        _block(visible[j], j == 0, j == visible.length - 1),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _block(EpgProgramRow p, bool first, bool last) {
    final start = p.start.isBefore(windowStart) ? windowStart : p.start;
    final stop = p.stop.isAfter(windowEnd) ? windowEnd : p.stop;
    final left = start.difference(windowStart).inMinutes * pxPerMinute;
    final width = (stop.difference(start).inMinutes * pxPerMinute - 3).clamp(6.0, double.infinity);
    final live = p.start.isBefore(now) && p.stop.isAfter(now);
    final catchup = isCatchupAvailable(channel, p, now: now);
    final past = p.stop.isBefore(now);
    return Positioned(
      left: left,
      top: 0,
      bottom: 0,
      width: width,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: (node, event) {
          if (event is! KeyDownEvent) return KeyEventResult.ignored;
          if (first && event.logicalKey == LogicalKeyboardKey.arrowLeft) {
            onEdgeLeft();
            return KeyEventResult.handled;
          }
          if (last && event.logicalKey == LogicalKeyboardKey.arrowRight) {
            onEdgeRight();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Focusable(
          autofocus: autofocusNow && live,
          focusScale: 1.0,
          borderRadius: BorderRadius.circular(8),
          onPressed: () => onProgram(p),
          onLongPress: () => onDetails(p),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            alignment: Alignment.centerLeft,
            color: live
                ? RaphlexColors.accent.withValues(alpha: 0.35)
                : (past ? RaphlexColors.surface.withValues(alpha: 0.6) : RaphlexColors.surfaceHigh),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (catchup)
                      const Padding(
                        padding: EdgeInsets.only(right: 4),
                        child: Icon(Icons.replay_rounded, size: 13, color: RaphlexColors.accentSoft),
                      ),
                    Expanded(
                      child: Text(p.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: past && !catchup ? Colors.white38 : RaphlexColors.textPrimary,
                          )),
                    ),
                  ],
                ),
                if (width > 90)
                  Text('${formatTime(p.start)} – ${formatTime(p.stop)}',
                      maxLines: 1,
                      style: const TextStyle(fontSize: 11, color: RaphlexColors.textSecondary)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
