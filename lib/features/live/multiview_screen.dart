import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../data/db/database.dart';
import '../../data/xtream/xtream_client.dart';
import '../../state/providers.dart';
import '../../state/settings.dart';
import '../../ui/nav.dart';
import '../../ui/theme/raphlex_theme.dart';
import '../../ui/widgets/common.dart';
import '../../ui/widgets/filter_field.dart';
import '../../ui/widgets/focusable.dart';
import '../player/play_item.dart';
import '../player/player_screen.dart';
import 'channel_logos.dart';
import 'live_items.dart';

/// Mehrere Sender gleichzeitig (2 oder 4). Ton kommt vom gewählten Bild.
class MultiviewScreen extends ConsumerStatefulWidget {
  const MultiviewScreen({super.key, this.candidates = const [], this.first});

  /// Sender der aktuellen Kategorie – oben in der Auswahl.
  final List<LiveChannelRow> candidates;
  final LiveChannelRow? first;

  @override
  ConsumerState<MultiviewScreen> createState() => _MultiviewScreenState();
}

class _Slot {
  _Slot(this.player, this.controller);
  final Player player;
  final VideoController controller;
  LiveChannelRow? channel;
}

class _MultiviewScreenState extends ConsumerState<MultiviewScreen> {
  static const maxSlots = 4;
  final List<_Slot> _slots = [];
  int _count = 2;
  int _audio = 0;

  @override
  void initState() {
    super.initState();
    WakelockPlus.enable();
    final hw = ref.read(settingsProvider).hardwareDecoding;
    for (var i = 0; i < maxSlots; i++) {
      // Kleinerer Puffer: vier Streams gleichzeitig sollen auch auf dem Stick passen.
      final player = Player(configuration: const PlayerConfiguration(bufferSize: 12 * 1024 * 1024));
      _slots.add(_Slot(
        player,
        VideoController(player,
            configuration: VideoControllerConfiguration(
              enableHardwareAcceleration: hw,
              hwdec: hw ? null : 'no',
            )),
      ));
    }
    if (widget.first case final c?) _assign(0, c);
  }

  @override
  void dispose() {
    for (final s in _slots) {
      s.player.dispose();
    }
    WakelockPlus.disable();
    super.dispose();
  }

  Future<void> _assign(int i, LiveChannelRow channel) async {
    final creds = ref.read(activeCredentialsProvider);
    if (creds == null) return;
    final format = ref.read(settingsProvider).liveFormat;
    final slot = _slots[i];
    slot.channel = channel;
    if (mounted) setState(() {});
    await slot.player.setVolume(i == _audio ? 100 : 0);
    await slot.player.open(Media(
      creds.liveUrl(channel.streamId, extension: format.name),
      httpHeaders: const {'User-Agent': XtreamClient.userAgent},
    ));
  }

  Future<void> _clear(int i) async {
    final slot = _slots[i];
    slot.channel = null;
    if (mounted) setState(() {});
    await slot.player.stop();
  }

  void _setAudio(int i) {
    if (_audio == i) return;
    _audio = i;
    for (var k = 0; k < _slots.length; k++) {
      _slots[k].player.setVolume(k == i ? 100 : 0);
    }
    setState(() {});
  }

  void _setCount(int count) {
    if (count == _count) return;
    for (var i = count; i < maxSlots; i++) {
      if (_slots[i].channel != null) _clear(i);
    }
    if (_audio >= count) _setAudio(0);
    setState(() => _count = count);
  }

  Future<void> _pick(int i) async {
    final channel = await showDialog<LiveChannelRow>(
      context: context,
      builder: (_) => _ChannelPicker(candidates: widget.candidates),
    );
    if (channel != null) {
      await _assign(i, channel);
      _setAudio(i);
    }
  }

  Future<void> _slotPressed(int i) async {
    final channel = _slots[i].channel;
    if (channel == null) return _pick(i);
    _setAudio(i);
    final action = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(channel.name),
        children: [
          for (final (id, icon, label) in const [
            ('full', Icons.fullscreen_rounded, 'Vollbild'),
            ('change', Icons.swap_horiz_rounded, 'Sender wechseln'),
            ('remove', Icons.close_rounded, 'Entfernen'),
          ])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, id),
              child: Row(children: [Icon(icon), const SizedBox(width: 12), Text(label)]),
            ),
        ],
      ),
    );
    switch (action) {
      case 'full':
        await _fullscreen(i);
      case 'change':
        await _pick(i);
      case 'remove':
        await _clear(i);
    }
  }

  Future<void> _fullscreen(int i) async {
    final creds = ref.read(activeCredentialsProvider);
    final channel = _slots[i].channel;
    if (creds == null || channel == null) return;
    final format = ref.read(settingsProvider).liveFormat;
    for (final s in _slots) {
      await s.player.stop();
    }
    if (!mounted) return;
    await pushPage(context, PlayerScreen(queue: PlayQueue([liveItem(channel, creds, format)], 0)));
    if (!mounted) return;
    for (var k = 0; k < _count; k++) {
      if (_slots[k].channel case final c?) await _assign(k, c);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Hochformat (Handy): zwei Sender untereinander statt nebeneinander.
    final portrait = MediaQuery.orientationOf(context) == Orientation.portrait;
    final cols = portrait && _count <= 2 ? 1 : 2;
    final rows = (_count / cols).ceil();
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PageHeader(
              title: 'Multiview',
              actions: [
                for (final n in const [2, 4])
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: ChoiceChip(
                      label: Text('$n Sender'),
                      selected: _count == n,
                      onSelected: (_) => _setCount(n),
                    ),
                  ),
              ],
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Column(
                  children: [
                    for (var r = 0; r < rows; r++)
                      Expanded(
                        child: Row(
                          children: [
                            for (var c = 0; c < cols; c++)
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.all(6),
                                  child: _tile(r * cols + c),
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tile(int i) {
    final slot = _slots[i];
    final channel = slot.channel;
    final audio = i == _audio && channel != null;
    return Focusable(
      autofocus: i == 0,
      focusScale: 1.02,
      onPressed: () => _slotPressed(i),
      onLongPress: channel != null ? () => _clear(i) : null,
      onFocusChange: (f) {
        if (f && channel != null) _setAudio(i);
      },
      child: Container(
        decoration: BoxDecoration(
          color: RaphlexColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
              color: audio ? RaphlexColors.accent : Colors.white12, width: audio ? 3 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: channel == null
            ? const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.add_circle_outline_rounded, size: 48, color: Colors.white38),
                    SizedBox(height: 8),
                    Text('Sender wählen', style: TextStyle(color: RaphlexColors.textSecondary)),
                  ],
                ),
              )
            : Stack(
                fit: StackFit.expand,
                children: [
                  Video(controller: slot.controller, controls: null, fill: Colors.black),
                  Positioned(
                    left: 10,
                    top: 10,
                    right: 10,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                                width: 28,
                                height: 20,
                                child: ChannelLogo(name: channel.name, icon: channel.icon, cacheWidth: 48)),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(channel.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontWeight: FontWeight.w700)),
                            ),
                            if (audio) ...[
                              const SizedBox(width: 8),
                              const Icon(Icons.volume_up_rounded, size: 18),
                            ],
                          ],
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

class _ChannelPicker extends ConsumerStatefulWidget {
  const _ChannelPicker({required this.candidates});

  final List<LiveChannelRow> candidates;

  @override
  ConsumerState<_ChannelPicker> createState() => _ChannelPickerState();
}

class _ChannelPickerState extends ConsumerState<_ChannelPicker> {
  String _query = '';
  List<LiveChannelRow> _results = const [];
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _results = widget.candidates;
    if (_results.isEmpty) _search('');
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _onChanged(String q) {
    _query = q;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () => _search(q));
  }

  Future<void> _search(String q) async {
    final profileId = ref.read(activeProfileIdProvider);
    if (profileId == null) return;
    final local = q.isEmpty
        ? widget.candidates
        : widget.candidates.where((c) => matchesFilter(c.name, q)).toList();
    final found = q.isEmpty && local.isNotEmpty
        ? const <LiveChannelRow>[]
        : await ref.read(databaseProvider).searchLive(profileId, q, limit: 100);
    if (!mounted || q != _query) return;
    final seen = <int>{};
    setState(() => _results = [
          for (final c in [...local, ...found])
            if (seen.add(c.streamId)) c,
        ]);
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 640),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Sender wählen', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              FilterField(hint: 'Sender suchen', width: double.infinity, onChanged: _onChanged),
              const SizedBox(height: 12),
              Expanded(
                child: _results.isEmpty
                    ? const Center(child: Text('Keine Sender gefunden.'))
                    : ListView.builder(
                        itemCount: _results.length,
                        itemBuilder: (context, i) {
                          final c = _results[i];
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 3),
                            child: Focusable(
                              autofocus: i == 0,
                              focusScale: 1.02,
                              onPressed: () => Navigator.pop(context, c),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                child: Row(
                                  children: [
                                    SizedBox(
                                        width: 44,
                                        height: 32,
                                        child: ChannelLogo(name: c.name, icon: c.icon, cacheWidth: 72)),
                                    const SizedBox(width: 12),
                                    Expanded(
                                        child: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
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
