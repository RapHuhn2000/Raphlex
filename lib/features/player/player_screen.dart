import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:screen_brightness/screen_brightness.dart';
import 'package:volume_controller/volume_controller.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:window_manager/window_manager.dart';

import '../../data/db/database.dart';
import '../../data/xtream/xtream_client.dart';
import '../../state/live_state.dart';
import '../../state/providers.dart';
import '../../state/settings.dart';
import '../../ui/device.dart';
import '../../ui/nav.dart';
import '../../ui/theme/raphlex_theme.dart';
import '../../ui/widgets/common.dart';
import '../../ui/widgets/focusable.dart';
import '../../ui/widgets/net_image.dart';
import '../downloads/download_manager.dart';
import '../live/channel_logos.dart';
import '../live/multiview_screen.dart';
import '../recordings/record_now_dialog.dart';
import 'play_item.dart';
import '../../ui/widgets/tv_text_gate.dart';

/// Bildformat-Modi.
enum AspectMode {
  contain('Einpassen', BoxFit.contain, null),
  fill('Strecken', BoxFit.fill, null),
  zoom('Zoom', BoxFit.cover, null),
  wide('16:9', BoxFit.contain, 16 / 9),
  classic('4:3', BoxFit.contain, 4 / 3);

  const AspectMode(this.label, this.boxFit, this.ratio);

  final String label;
  final BoxFit boxFit;
  final double? ratio;
}

bool get _isDesktop => Platform.isWindows || Platform.isLinux || Platform.isMacOS;
bool get _isMobile => Platform.isAndroid || Platform.isIOS;

/// Vollbild-Player (media_kit / libmpv).
///
/// Fernbedienung: Hoch/Runter = Zappen, Links/Rechts = ±10 s, OK = Menü,
/// L = letzter Sender, Zurück = Menü schließen / Player verlassen.
/// Desktop: Leertaste = Pause, F/F11 = Vollbild, Esc = Vollbild verlassen.
/// Touch: Tippen = Menü, links/rechts wischen (vertikal) = Helligkeit/Lautstärke,
/// Doppeltippen links/rechts = ±10 s.
class PlayerScreen extends ConsumerStatefulWidget {
  const PlayerScreen({super.key, required this.queue});

  final PlayQueue queue;

  @override
  ConsumerState<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends ConsumerState<PlayerScreen> {
  late final Player _player;
  late final VideoController _video;
  late bool _hw;
  late int _index;
  int? _previousIndex;

  /// Sekunden bis zur nächsten Folge (null = kein Countdown).
  int? _nextIn;
  Timer? _nextTimer;

  final _rootFocus = FocusNode(debugLabel: 'player-root');
  final _playButtonFocus = FocusNode(debugLabel: 'player-play');
  final _barFocus = FocusNode(debugLabel: 'player-bar');
  final List<StreamSubscription<Object?>> _subs = [];

  bool _overlay = true;
  Timer? _hideTimer;
  Timer? _progressTimer;
  Timer? _epgTimer;
  AspectMode _aspect = AspectMode.contain;
  String? _error;
  int _retries = 0;
  int _stallRetries = 0;
  Timer? _stallTimer;
  bool _fullscreen = false;

  /// Beim Betreten gemerkt, damit das Verlassen dieselbe Art wieder rückgängig macht.
  bool _fsCover = true;
  bool _wasMaximized = false;
  List<EpgProgramRow> _epg = const [];

  // Gesten
  _DragTarget? _dragTarget;
  double _dragValue = 0;
  String? _gestureLabel;
  Timer? _gestureTimer;
  double _rate = 1.0;

  /// Bildhelligkeit (Faktor), bleibt zwischen Videos erhalten.
  late double _picture = ref.read(sharedPreferencesProvider).getDouble(_kPicture) ?? 1.0;
  static const _kPicture = 'player.pictureBrightness';
  // Nach der hellsten Stufe geht es bei 5 % weiter und wieder hoch bis 100 %.
  static const _pictureSteps = [1.0, 1.15, 1.3, 1.5, 0.05, 0.1, 0.2, 0.35, 0.5, 0.7, 0.85];

  /// Lautstärke 0–1: am PC die des Players (gemerkt), am Handy die Medienlautstärke.
  late double _volume =
      _isDesktop ? ref.read(sharedPreferencesProvider).getDouble(_kVolume) ?? 1.0 : 1.0;
  double _volumeBeforeMute = 1.0;

  /// Handy: der Regler erscheint erst nach Tipp auf den Lautstärke-Knopf.
  bool _volumeOpen = false;
  Timer? _volumeTimer;
  static const _kVolume = 'player.volume';

  /// Android: Aufrufe für Übertragen und Bild-in-Bild (MainActivity).
  static const _screen = MethodChannel('raphlex/screen');
  bool _inPip = false;

  /// Der Player ist für die Mehrfachansicht angehalten: nicht neu verbinden.
  bool _away = false;

  PlayItem get _item => widget.queue.items[_index];

  @override
  void initState() {
    super.initState();
    _index = widget.queue.index;
    _hw = ref.read(settingsProvider).hardwareDecoding;
    final saving = ref.read(settingsProvider).powerSaving;
    _player = Player(
      configuration: PlayerConfiguration(
        title: 'Raphlex',
        // Sparmodus: kleinerer Puffer für schwache Geräte.
        bufferSize: (saving ? 20 : 48) * 1024 * 1024,
      ),
    );
    unawaited(applyPlayerTuning(_player, lowMemory: saving));
    _video = VideoController(
      _player,
      configuration: VideoControllerConfiguration(
        enableHardwareAcceleration: _hw,
        hwdec: _hw ? null : 'no',
      ),
    );
    _subs
      ..add(_player.stream.completed.listen(_onCompleted))
      ..add(_player.stream.error.listen(_onError))
      ..add(_player.stream.buffering.listen(_onBuffering))
      ..add(_player.stream.playing.listen((playing) {
        if (playing && _error != null) setState(() => _error = null);
        if (playing) _retries = 0;
      }));
    _progressTimer =
        Timer.periodic(const Duration(seconds: 10), (_) => _saveProgress());
    WakelockPlus.enable();
    if (_isMobile) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      VolumeController.instance.showSystemUI = false;
    }
    if (_isDesktop) _player.setVolume(_volume * 100);
    if (_isMobile && ref.read(deviceTypeProvider) != DeviceType.tv) {
      // Folgt auch den Lautstärketasten und der Wischgeste.
      _subs.add(VolumeController.instance.addListener((v) {
        if (mounted) setState(() => _volume = v);
      }));
    }
    _open(_index, start: widget.queue.startPosition);
  }

  @override
  void dispose() {
    _saveProgress();
    _stallTimer?.cancel();
    _hideTimer?.cancel();
    _progressTimer?.cancel();
    _epgTimer?.cancel();
    _nextTimer?.cancel();
    _gestureTimer?.cancel();
    _volumeTimer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    if (Platform.isAndroid) _screen.setMethodCallHandler(null);
    _player.dispose();
    _rootFocus.dispose();
    _playButtonFocus.dispose();
    _barFocus.dispose();
    WakelockPlus.disable();
    if (_isMobile) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      ScreenBrightness.instance.resetApplicationScreenBrightness();
      VolumeController.instance.showSystemUI = true;
    }
    if (_isDesktop && _fullscreen) _applyFullscreen(false);
    super.dispose();
  }

  // ---------------------------------------------------------------- Laden

  Future<void> _open(int index, {Duration? start}) async {
    if (index != _index) {
      await _saveProgress();
      if (_item.isLive) _previousIndex = _index;
    }
    _nextTimer?.cancel();
    setState(() {
      _nextIn = null;
      _index = index;
      _error = null;
      _epg = const [];
    });
    final item = _item;
    var startPos = start;
    final profileId = ref.read(activeProfileIdProvider);
    final db = ref.read(databaseProvider);
    if (startPos == null && item.tracksProgress && profileId != null) {
      final p = await db.progressFor(profileId, item.kind, item.itemId);
      if (p != null && p.durationMs > 0 && p.positionMs / p.durationMs < 0.92) {
        final saved = Duration(milliseconds: p.positionMs);
        // Erst ab einer Minute fragen, ob dort weitergeschaut werden soll.
        if (saved.inSeconds < 60 || await _askResume(saved)) startPos = saved;
      }
    }
    String? local;
    if (item.tracksProgress && profileId != null) {
      local = await ref
          .read(downloadsProvider.notifier)
          .localFile(profileId, item.kind, item.itemId);
    }
    await _player.open(
      Media(
        local ?? item.url,
        httpHeaders: local != null ? null : const {'User-Agent': XtreamClient.userAgent},
        start: startPos,
      ),
    );
    if (item.isLive) {
      ref.read(lastChannelProvider.notifier).set(item);
      _loadEpg();
      // Jetzt/Danach aktuell halten (Sendungswechsel, neu geladener TV-Guide).
      _epgTimer?.cancel();
      _epgTimer = Timer.periodic(const Duration(minutes: 1), (_) => _loadEpg());
    } else {
      _epgTimer?.cancel();
    }
    _showOverlay();
  }

  String _clock(Duration d) {
    String two(int v) => v.toString().padLeft(2, '0');
    final h = d.inHours;
    return h > 0 ? '$h:${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}' : '${two(d.inMinutes)}:${two(d.inSeconds % 60)}';
  }

  /// Fragt, ob ein angefangener Film dort weiterlaufen soll. Zurück/Schließen = weiterschauen.
  Future<bool> _askResume(Duration saved) async {
    if (!mounted) return true;
    final resume = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Weiterschauen?'),
        content: Text('Du warst bei ${_clock(saved)}.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Von vorn')),
          FilledButton(
            autofocus: true,
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Ab ${_clock(saved)}'),
          ),
        ],
      ),
    );
    return resume ?? true;
  }

  double _audioDelay = 0;

  Future<void> _setAudioDelay(double seconds) async {
    _audioDelay = seconds.clamp(-5.0, 5.0);
    final native = _player.platform;
    if (native is NativePlayer) {
      try {
        await native.setProperty('audio-delay', _audioDelay.toStringAsFixed(2));
      } catch (_) {}
    }
  }

  /// Ton gegenüber dem Bild verschieben (in 0,1-s-Schritten), falls beides nicht zusammenpasst.
  Future<void> _chooseAudioDelay() async {
    _hideTimer?.cancel();
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          String label() =>
              '${_audioDelay > 0 ? '+' : ''}${_audioDelay.toStringAsFixed(1)} s';
          Future<void> step(double d) async {
            await _setAudioDelay(((_audioDelay + d * 0.1) * 10).round() / 10);
            setLocal(() {});
          }

          return AlertDialog(
            title: const Text('Ton verschieben'),
            content: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                    autofocus: true,
                    onPressed: () => step(-1),
                    icon: const Icon(Icons.remove_circle_outline_rounded)),
                SizedBox(
                  width: 96,
                  child: Text(label(),
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                ),
                IconButton(
                    onPressed: () => step(1), icon: const Icon(Icons.add_circle_outline_rounded)),
              ],
            ),
            actions: [
              TextButton(
                  onPressed: () async {
                    await _setAudioDelay(0);
                    setLocal(() {});
                  },
                  child: const Text('Zurücksetzen')),
              FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fertig')),
            ],
          );
        },
      ),
    );
    _bumpOverlay();
  }

  Future<void> _loadEpg() async {
    final epgId = _item.channel?.epgChannelId;
    final profileId = ref.read(activeProfileIdProvider);
    if (epgId == null || profileId == null) return;
    final map = await ref.read(databaseProvider).nowNext(profileId, [epgId]);
    if (!mounted) return;
    setState(() => _epg = map[epgId] ?? const []);
  }

  Future<void> _saveProgress() async {
    final item = _item;
    if (!item.tracksProgress) return;
    final profileId = ref.read(activeProfileIdProvider);
    if (profileId == null) return;
    final pos = _player.state.position;
    final dur = _player.state.duration;
    if (dur.inSeconds < 60 || pos.inSeconds < 15) return;
    await ref.read(databaseProvider).saveProgress(WatchProgressCompanion.insert(
          profileId: profileId,
          kind: item.kind,
          itemId: item.itemId,
          seriesId: Value(item.seriesId),
          title: item.title,
          subtitle: Value(item.subtitle),
          poster: Value(item.poster),
          extension: item.extension,
          positionMs: pos.inMilliseconds,
          durationMs: dur.inMilliseconds,
          updatedAt: DateTime.now(),
        ));
  }

  /// Player sofort verlassen (Zurück-Button, Esc ohne Vollbild).
  Future<void> _exit() async {
    if (_isDesktop && _fullscreen) {
      await _applyFullscreen(false);
      _fullscreen = false;
    }
    if (mounted) Navigator.of(context).pop();
  }

  void _onCompleted(bool done) {
    if (!done || !mounted || _away) return;
    final item = _item;
    if (item.isLive) {
      _retry();
      return;
    }
    _saveProgress();
    final autoNext = ref.read(settingsProvider).autoNextEpisode;
    if (item.kind == ContentKind.episode &&
        autoNext &&
        _index + 1 < widget.queue.items.length) {
      _startNextCountdown();
    } else {
      Navigator.maybePop(context);
    }
  }

  void _startNextCountdown() {
    _nextTimer?.cancel();
    setState(() => _nextIn = 5);
    _nextTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      final left = (_nextIn ?? 0) - 1;
      if (!mounted || _nextIn == null) {
        t.cancel();
      } else if (left <= 0) {
        _playNextNow();
      } else {
        setState(() => _nextIn = left);
      }
    });
  }

  void _cancelNextCountdown() {
    _nextTimer?.cancel();
    if (mounted) setState(() => _nextIn = null);
  }

  void _playNextNow() {
    _nextTimer?.cancel();
    if (!mounted) return;
    setState(() => _nextIn = null);
    if (_index + 1 < widget.queue.items.length) _open(_index + 1, start: Duration.zero);
  }

  /// Hängt ein Live-Stream länger als 12 s im Laden, verbindet die App von selbst neu.
  void _onBuffering(bool buffering) {
    _stallTimer?.cancel();
    if (!buffering) {
      _stallRetries = 0;
      return;
    }
    if (!mounted || _away || !_item.isLive) return;
    _stallTimer = Timer(const Duration(seconds: 12), () {
      if (!mounted || _away || _stallRetries >= 6) return;
      _stallRetries++;
      _open(_index);
    });
  }

  void _onError(String message) {
    if (!mounted || _away) return;
    if (_item.isLive && _retries < 6) {
      _retry();
      return;
    }
    setState(() => _error = message);
  }

  void _retry() {
    _retries++;
    // Kurze Pausen zuerst, dann etwas längere, damit ein Netz-Aussetzer überbrückt wird.
    Future<void>.delayed(Duration(seconds: 1 + _retries.clamp(0, 4)), () {
      if (mounted && !_away) _open(_index);
    });
  }

  // --------------------------------------------------------------- Overlay

  void _showOverlay({bool focusPlay = true}) {
    _hideTimer?.cancel();
    // Auch bei schon sichtbarem Menü (Streamstart) braucht ein Knopf den Fokus.
    final needsFocus = focusPlay && (!_overlay || _rootFocus.hasPrimaryFocus);
    if (!_overlay) setState(() => _overlay = true);
    if (needsFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _playButtonFocus.requestFocus();
      });
    }
    _hideTimer = Timer(const Duration(seconds: 5), _hideOverlay);
  }

  void _hideOverlay() {
    _hideTimer?.cancel();
    if (!mounted || !_overlay) return;
    setState(() => _overlay = false);
    _rootFocus.requestFocus();
  }

  void _bumpOverlay() {
    if (_overlay) {
      _hideTimer?.cancel();
      _hideTimer = Timer(const Duration(seconds: 5), _hideOverlay);
    }
  }

  // ---------------------------------------------------------------- Aktionen

  void _zap(int delta) {
    if (!_item.isLive || widget.queue.items.length < 2) return;
    final n = widget.queue.items.length;
    _retries = 0;
    _open((_index + delta) % n);
  }

  void _lastChannel() {
    final prev = _previousIndex;
    if (prev != null && prev < widget.queue.items.length) {
      _open(prev);
    }
  }

  void _seek(Duration delta) {
    if (_item.isLive) return;
    final target = _player.state.position + delta;
    final max = _player.state.duration;
    _player.seek(target < Duration.zero
        ? Duration.zero
        : (target > max ? max : target));
    _flashGesture(delta.isNegative ? '−${delta.inSeconds.abs()} s' : '+${delta.inSeconds} s');
  }

  static const _rates = [1.0, 1.25, 1.5, 2.0, 0.75];

  static String _rateLabel(double r) =>
      '${r.toStringAsFixed(r == r.roundToDouble() ? 0 : 2).replaceAll('.', ',')}×';

  void _cycleRate() {
    final i = _rates.indexOf(_rate);
    final next = _rates[(i + 1) % _rates.length];
    _player.setRate(next);
    setState(() => _rate = next);
    _flashGesture('Tempo ${_rateLabel(next)}');
  }

  void _cyclePicture() {
    final i = _pictureSteps.indexOf(_picture);
    final next = _pictureSteps[(i + 1) % _pictureSteps.length];
    ref.read(sharedPreferencesProvider).setDouble(_kPicture, next);
    setState(() => _picture = next);
    _flashGesture('Helligkeit ${(next * 100).round()} %');
  }

  /// Hellt das Bild auf – funktioniert auf TV, Handy und PC. Abgedunkelt wird
  /// über eine schwarze Fläche im Stack, das kostet weniger als ein Filter.
  Widget _withPicture(Widget video) {
    if (_picture <= 1.0) return video;
    final m = _picture;
    final lift = (m - 1) * 24;
    return ColorFiltered(
      colorFilter: ColorFilter.matrix([
        m, 0, 0, 0, lift, //
        0, m, 0, 0, lift,
        0, 0, m, 0, lift,
        0, 0, 0, 1, 0,
      ]),
      child: video,
    );
  }

  void _skipIntro() {
    final secs = ref.read(settingsProvider).introSkipSeconds;
    _seek(Duration(seconds: secs));
  }

  void _setVolume(double v) {
    setState(() => _volume = v);
    if (_isDesktop) {
      _player.setVolume(v * 100);
      ref.read(sharedPreferencesProvider).setDouble(_kVolume, v);
    } else {
      VolumeController.instance.setVolume(v);
    }
    _bumpOverlay();
    _autoCloseVolume();
  }

  void _toggleVolumeSlider() {
    setState(() => _volumeOpen = !_volumeOpen);
    _bumpOverlay();
    _autoCloseVolume();
  }

  /// Schließt den Regler nach einer Weile ohne Bedienung wieder.
  void _autoCloseVolume() {
    _volumeTimer?.cancel();
    if (!_volumeOpen) return;
    _volumeTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _volumeOpen = false);
    });
  }

  void _toggleMute() {
    if (_volume > 0) {
      _volumeBeforeMute = _volume;
      _setVolume(0);
    } else {
      _setVolume(_volumeBeforeMute);
    }
  }

  // ------------------------------------------------------- Bildschirm teilen

  Future<void> _shareScreen() async {
    _hideTimer?.cancel();
    final multi = _item.isLive && _item.channel != null;
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Bildschirm teilen'),
        children: [
          for (final (id, icon, label) in [
            ('cast', Icons.cast_rounded, 'Auf den Fernseher übertragen'),
            if (multi) ('multi', Icons.grid_view_rounded, 'Zwei Sender gleichzeitig'),
            ('pip', Icons.picture_in_picture_alt_rounded, 'Kleines Fenster'),
          ])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, id),
              child: Row(children: [Icon(icon), const SizedBox(width: 12), Text(label)]),
            ),
        ],
      ),
    );
    if (!mounted) return;
    switch (choice) {
      case 'cast':
        if (await _screen.invokeMethod<bool>('cast') != true && mounted) {
          _flashGesture('Übertragen wird von diesem Gerät nicht angeboten');
        }
      case 'multi':
        await _openMultiview();
      case 'pip':
        await _enterPip();
      default:
        _bumpOverlay();
    }
  }

  Future<void> _openMultiview() async {
    final channel = _item.channel;
    if (channel == null) return;
    // Erst anhalten: viele Anbieter erlauben nur wenige Verbindungen.
    _away = true;
    await _player.stop();
    if (!mounted) return;
    await pushPage(
      context,
      MultiviewScreen(
        candidates: [for (final i in widget.queue.items) if (i.channel != null) i.channel!],
        first: channel,
      ),
    );
    if (!mounted) return;
    _away = false;
    WakelockPlus.enable();
    await _open(_index);
  }

  Future<void> _enterPip() async {
    _screen.setMethodCallHandler((call) async {
      if (!mounted) return;
      if (call.method == 'pipChanged') {
        setState(() => _inPip = call.arguments == true);
      } else if (call.method == 'pipClosed') {
        await _player.pause();
      }
    });
    _hideOverlay();
    if (await _screen.invokeMethod<bool>('pip') != true && mounted) {
      _flashGesture('Kleines Fenster wird von diesem Gerät nicht unterstützt');
    }
  }

  Future<void> _toggleFullscreen() async {
    if (!_isDesktop) return;
    _fullscreen = !_fullscreen;
    if (_fullscreen) _fsCover = ref.read(settingsProvider).fullscreenCover;
    await _applyFullscreen(_fullscreen);
  }

  /// Echtes Vollbild über der Taskleiste oder nur ein maximiertes Fenster
  /// (Einstellung „Vollbild über der Taskleiste“).
  Future<void> _applyFullscreen(bool on) async {
    if (_fsCover) {
      if (on) {
        // Ein maximiertes Fenster bleibt unter Windows auf den Arbeitsbereich begrenzt,
        // die Taskleiste bliebe sichtbar. Darum erst auf Normalgröße, dann Vollbild.
        _wasMaximized = await windowManager.isMaximized();
        if (_wasMaximized) await windowManager.unmaximize();
      }
      await windowManager.setFullScreen(on);
      // Zuoberst halten, damit nichts darüberliegt.
      await windowManager.setAlwaysOnTop(on);
      if (!on && _wasMaximized) await windowManager.maximize();
    } else if (on) {
      _wasMaximized = await windowManager.isMaximized();
      await windowManager.maximize();
    } else if (!_wasMaximized) {
      await windowManager.unmaximize();
    }
  }

  Future<void> _setHw(bool hw) async {
    _hw = hw;
    final platform = _player.platform;
    if (platform is NativePlayer) {
      await platform.setProperty(
          'hwdec', hw ? (Platform.isAndroid ? 'mediacodec-copy' : 'auto-safe') : 'no');
    }
    await ref.read(settingsProvider.notifier).setHardwareDecoding(hw);
    setState(() {});
    _flashGesture(hw ? 'Hardware-Decoder' : 'Software-Decoder');
  }

  void _cycleAspect() {
    final next = AspectMode.values[(_aspect.index + 1) % AspectMode.values.length];
    setState(() => _aspect = next);
    _flashGesture('Bildformat: ${next.label}');
  }

  void _flashGesture(String label) {
    _gestureTimer?.cancel();
    setState(() => _gestureLabel = label);
    _gestureTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _gestureLabel = null);
    });
  }

  Future<void> _toggleFavorite() async {
    final channel = _item.channel;
    final profileId = ref.read(activeProfileIdProvider);
    if (channel == null || profileId == null) return;
    await ref
        .read(databaseProvider)
        .toggleFavorite(profileId, ContentKind.live, '${channel.streamId}');
    _flashGesture('Favoriten aktualisiert');
  }

  Future<void> _chooseAudio() async {
    _hideTimer?.cancel();
    final tracks = _player.state.tracks.audio;
    final current = _player.state.track.audio;
    final chosen = await _pickTrack<AudioTrack>(
      title: 'Tonspur',
      tracks: tracks,
      current: current,
      label: (t) => _trackLabel(t.id, t.title, t.language, codec: t.codec,
          channels: t.audiochannels),
    );
    if (chosen != null) await _player.setAudioTrack(chosen);
    _bumpOverlay();
  }

  Future<void> _chooseSubtitle() async {
    _hideTimer?.cancel();
    final tracks = _player.state.tracks.subtitle;
    final current = _player.state.track.subtitle;
    final chosen = await _pickTrack<SubtitleTrack>(
      title: 'Untertitel',
      tracks: tracks,
      current: current,
      label: (t) => _trackLabel(t.id, t.title, t.language, codec: t.codec),
      extra: 'Externe Untertitel (URL) …',
    );
    if (chosen != null) {
      await _player.setSubtitleTrack(chosen);
    }
    _bumpOverlay();
  }

  Future<T?> _pickTrack<T>({
    required String title,
    required List<T> tracks,
    required T current,
    required String Function(T) label,
    String? extra,
  }) async {
    final result = await showDialog<Object>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(title),
        children: [
          for (final t in tracks)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, t),
              child: Row(
                children: [
                  Icon(
                    t == current ? Icons.radio_button_checked : Icons.radio_button_off,
                    color: t == current ? RaphlexColors.accent : Colors.white54,
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Text(label(t))),
                ],
              ),
            ),
          if (extra != null)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, 'extra'),
              child: Row(
                children: [
                  const Icon(Icons.link_rounded, color: Colors.white54),
                  const SizedBox(width: 12),
                  Text(extra),
                ],
              ),
            ),
        ],
      ),
    );
    if (result == 'extra' && mounted) {
      final url = await _askUrl();
      if (url != null && url.isNotEmpty) {
        return SubtitleTrack.uri(url, title: 'Extern') as T;
      }
      return null;
    }
    return result is T ? result : null;
  }

  Future<String?> _askUrl() {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Untertitel-URL (.srt / .vtt / .ass)'),
        content: TvTextGate(autofocus: true, child: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(hintText: 'https://…'),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        )),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Abbrechen')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, controller.text.trim()),
              child: const Text('Laden')),
        ],
      ),
    ).whenComplete(controller.dispose);
  }

  static String _trackLabel(String id, String? title, String? language,
      {String? codec, int? channels}) {
    if (id == 'auto') return 'Automatisch';
    if (id == 'no') return 'Aus';
    final parts = <String>[
      if (title != null && title.isNotEmpty) title,
      if (language != null && language.isNotEmpty) language.toUpperCase(),
      if (codec != null && codec.isNotEmpty) codec.toUpperCase(),
      if (channels != null && channels > 0) '${channels}ch',
    ];
    return parts.isEmpty ? 'Spur $id' : parts.join(' · ');
  }

  // ------------------------------------------------------------ Tastatur

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;

    // Immer aktiv: Medientasten
    if (key == LogicalKeyboardKey.mediaPlayPause ||
        (key == LogicalKeyboardKey.space && !_overlay)) {
      _player.playOrPause();
      _showOverlay(focusPlay: false);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaPlay) {
      _player.play();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaPause || key == LogicalKeyboardKey.mediaStop) {
      _player.pause();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaFastForward) {
      _seek(const Duration(seconds: 30));
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaRewind) {
      _seek(const Duration(seconds: -30));
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.channelUp || key == LogicalKeyboardKey.pageUp) {
      _zap(-1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.channelDown || key == LogicalKeyboardKey.pageDown) {
      _zap(1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyL || key == LogicalKeyboardKey.mediaLast) {
      _lastChannel();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyF || key == LogicalKeyboardKey.f11) {
      _toggleFullscreen();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape && _isDesktop) {
      _fullscreen ? _toggleFullscreen() : _exit();
      return KeyEventResult.handled;
    }

    if (_overlay) {
      // Navigation im Menü übernimmt das Fokus-System.
      _bumpOverlay();
      // Ohne fokussierten Knopf (z. B. Menü per Tippen geöffnet) liefen
      // Pfeile und OK ins Leere.
      if (_rootFocus.hasPrimaryFocus &&
          (key == LogicalKeyboardKey.arrowUp ||
              key == LogicalKeyboardKey.arrowDown ||
              key == LogicalKeyboardKey.arrowLeft ||
              key == LogicalKeyboardKey.arrowRight ||
              key == LogicalKeyboardKey.select ||
              key == LogicalKeyboardKey.enter ||
              key == LogicalKeyboardKey.numpadEnter)) {
        _playButtonFocus.requestFocus();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    if (key == LogicalKeyboardKey.arrowUp) {
      _zap(-1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      _zap(1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      if (_item.isLive) {
        _showOverlay();
      } else {
        _seek(const Duration(seconds: -10));
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      if (_item.isLive) {
        _showOverlay();
      } else {
        _seek(const Duration(seconds: 10));
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.contextMenu) {
      _showOverlay();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  // ------------------------------------------------------------ Gesten

  void _onDragStart(DragStartDetails d, double width) async {
    if (!_isMobile) return;
    final left = d.localPosition.dx < width / 2;
    _dragTarget = left ? _DragTarget.brightness : _DragTarget.volume;
    try {
      _dragValue = left
          ? await ScreenBrightness.instance.application
          : await VolumeController.instance.getVolume();
    } on Object {
      _dragValue = 0.5;
    }
  }

  void _onDragUpdate(DragUpdateDetails d, double height) {
    final target = _dragTarget;
    if (target == null) return;
    _dragValue = (_dragValue - d.delta.dy / (height * 0.8)).clamp(0.0, 1.0);
    if (target == _DragTarget.brightness) {
      ScreenBrightness.instance.setApplicationScreenBrightness(_dragValue);
      _flashGesture('Helligkeit ${(_dragValue * 100).round()} %');
    } else {
      VolumeController.instance.setVolume(_dragValue);
      _flashGesture('Lautstärke ${(_dragValue * 100).round()} %');
    }
  }

  // ------------------------------------------------------------------ UI

  @override
  Widget build(BuildContext context) {
    final item = _item;
    return PopScope(
      canPop: !_overlay || _isMobile,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _hideOverlay();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Focus(
          focusNode: _rootFocus,
          autofocus: true,
          onKeyEvent: _onKey,
          child: LayoutBuilder(
            builder: (context, constraints) => Stack(
              fit: StackFit.expand,
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _overlay ? _hideOverlay() : _showOverlay(focusPlay: false),
                  onDoubleTapDown: (d) {
                    if (item.isLive) return;
                    final third = constraints.maxWidth / 3;
                    if (d.localPosition.dx < third) {
                      _seek(const Duration(seconds: -10));
                    } else if (d.localPosition.dx > third * 2) {
                      _seek(const Duration(seconds: 10));
                    } else {
                      _toggleFullscreen();
                    }
                  },
                  onDoubleTap: () {},
                  onVerticalDragStart: (d) => _onDragStart(d, constraints.maxWidth),
                  onVerticalDragUpdate: (d) => _onDragUpdate(d, constraints.maxHeight),
                  onVerticalDragEnd: (_) => _dragTarget = null,
                  child: _withPicture(Video(
                    controller: _video,
                    controls: null,
                    fit: _aspect.boxFit,
                    aspectRatio: _aspect.ratio,
                    wakelock: false,
                    fill: Colors.black,
                    pauseUponEnteringBackgroundMode: !item.isLive,
                  )),
                ),
                if (_picture < 1.0)
                  IgnorePointer(
                    child: ColoredBox(color: Colors.black.withValues(alpha: 1 - _picture)),
                  ),
                StreamBuilder<bool>(
                  stream: _player.stream.buffering,
                  initialData: true,
                  builder: (context, snap) => snap.data == true && _error == null
                      ? const Center(
                          child: CircularProgressIndicator(color: RaphlexColors.accent))
                      : const SizedBox.shrink(),
                ),
                if (_error != null) _ErrorPanel(message: _error!, onRetry: () {
                  _retries = 0;
                  _open(_index);
                }),
                if (_nextIn != null && _index + 1 < widget.queue.items.length)
                  Align(
                    alignment: Alignment.bottomRight,
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: _NextEpisodeCard(
                        item: widget.queue.items[_index + 1],
                        seconds: _nextIn!,
                        onPlay: _playNextNow,
                        onCancel: _cancelNextCountdown,
                      ),
                    ),
                  ),
                if (_gestureLabel != null)
                  Align(
                    alignment: const Alignment(0, -0.6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.7),
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: Text(_gestureLabel!,
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                    ),
                  ),
                // Im kleinen Fenster nur das Bild, keine Bedienelemente.
                if (!_inPip) IgnorePointer(
                  ignoring: !_overlay,
                  child: AnimatedOpacity(
                    opacity: _overlay ? 1 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: Listener(
                      onPointerDown: (_) => _bumpOverlay(),
                      child: _buildOverlay(context),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOverlay(BuildContext context) {
    final item = _item;
    final now = _epg.isNotEmpty ? _epg.first : null;
    final next = _epg.length > 1 ? _epg[1] : null;
    return FocusTraversalGroup(
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Der Verlauf lässt Tippen und Wischen zum Video durch.
          const IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xCC000000), Colors.transparent, Colors.transparent, Color(0xE6000000)],
                  stops: [0, 0.25, 0.6, 1],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(32, 24, 32, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedSlide(
                  offset: _overlay ? Offset.zero : const Offset(0, -0.3),
                  duration: Motion.d(const Duration(milliseconds: 300)),
                  curve: Curves.easeOutCubic,
                  child: Row(
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 16),
                      child: _CtrlButton(
                        icon: Icons.arrow_back_rounded,
                        label: 'Zurück',
                        onPressed: _exit,
                      ),
                    ),
                    if (item.channel != null || item.poster != null)
                      Container(
                        width: 64,
                        height: 64,
                        margin: const EdgeInsets.only(right: 16),
                        decoration: BoxDecoration(
                          color: Colors.white10,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: item.channel != null
                            ? ChannelLogo(name: item.channel!.name, icon: item.channel!.icon)
                            : NetImage(item.poster, fit: BoxFit.contain, cacheWidth: 96),
                      ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.channel != null && item.isLive
                                ? '${item.channel!.number > 0 ? '${item.channel!.number}  ' : ''}${item.title}'
                                : item.title,
                            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (item.subtitle != null)
                            Text(item.subtitle!,
                                style: const TextStyle(color: RaphlexColors.textSecondary, fontSize: 16),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis),
                        ],
                      ),
                    ),
                    const _Clock(),
                  ],
                ),
                ),
                const Spacer(),
                AnimatedSlide(
                  offset: _overlay ? Offset.zero : const Offset(0, 0.25),
                  duration: Motion.d(const Duration(milliseconds: 300)),
                  curve: Curves.easeOutCubic,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                if (item.isLive && now != null) _LiveEpgInfo(now: now, next: next),
                if (!item.isLive) _SeekBar(player: _player, onInteract: _bumpOverlay),
                const SizedBox(height: 12),
                _buttonBar(Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (item.isLive)
                      _CtrlButton(icon: Icons.keyboard_arrow_up_rounded, label: 'Vorheriger', onPressed: () => _zap(-1)),
                    if (!item.isLive && widget.queue.items.length > 1)
                      _CtrlButton(
                        icon: Icons.skip_previous_rounded,
                        label: 'Zurück',
                        onPressed: _index > 0 ? () => _open(_index - 1, start: Duration.zero) : null,
                      ),
                    if (!item.isLive)
                      _CtrlButton(icon: Icons.replay_10_rounded, label: '−10 s',
                          onPressed: () => _seek(const Duration(seconds: -10))),
                    StreamBuilder<bool>(
                      stream: _player.stream.playing,
                      initialData: _player.state.playing,
                      builder: (context, snap) => _CtrlButton(
                        focusNode: _playButtonFocus,
                        autofocus: true,
                        icon: snap.data == true ? Icons.pause_rounded : Icons.play_arrow_rounded,
                        label: snap.data == true ? 'Pause' : 'Abspielen',
                        primary: true,
                        onPressed: _player.playOrPause,
                      ),
                    ),
                    if (!item.isLive)
                      _CtrlButton(icon: Icons.forward_10_rounded, label: '+10 s',
                          onPressed: () => _seek(const Duration(seconds: 10))),
                    if (!item.isLive && widget.queue.items.length > 1)
                      _CtrlButton(
                        icon: Icons.skip_next_rounded,
                        label: 'Weiter',
                        onPressed: _index + 1 < widget.queue.items.length
                            ? () => _open(_index + 1, start: Duration.zero)
                            : null,
                      ),
                    if (item.isLive)
                      _CtrlButton(icon: Icons.keyboard_arrow_down_rounded, label: 'Nächster', onPressed: () => _zap(1)),
                    if (item.isLive && _previousIndex != null)
                      _CtrlButton(icon: Icons.swap_horiz_rounded, label: 'Letzter Sender', onPressed: _lastChannel),
                    if (!item.isLive && _player.state.position < const Duration(minutes: 10))
                      _CtrlButton(icon: Icons.fast_forward_rounded, label: 'Intro überspringen', onPressed: _skipIntro),
                    const SizedBox(width: 12),
                    if (!item.isLive)
                      _CtrlButton(icon: Icons.speed_rounded, label: _rateLabel(_rate), onPressed: _cycleRate),
                    _CtrlButton(
                      icon: Icons.brightness_6_rounded,
                      label: 'Helligkeit ${(_picture * 100).round()} %',
                      onPressed: _cyclePicture,
                    ),
                    if (!isTvDevice(context) && (_isDesktop || _volumeOpen))
                      _VolumeBar(value: _volume, onChanged: _setVolume, onMute: _toggleMute)
                    else if (!isTvDevice(context))
                      _CtrlButton(
                        icon: _volume == 0 ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                        label: 'Lautstärke ${(_volume * 100).round()} %',
                        onPressed: _toggleVolumeSlider,
                      ),
                    _CtrlButton(icon: Icons.audiotrack_rounded, label: 'Tonspur', onPressed: _chooseAudio),
                    _CtrlButton(icon: Icons.subtitles_rounded, label: 'Untertitel', onPressed: _chooseSubtitle),
                    _CtrlButton(icon: Icons.av_timer_rounded, label: 'Ton ±', onPressed: _chooseAudioDelay),
                    _CtrlButton(icon: Icons.aspect_ratio_rounded, label: _aspect.label, onPressed: _cycleAspect),
                    _CtrlButton(
                      icon: _hw ? Icons.memory_rounded : Icons.developer_board_off_rounded,
                      label: _hw ? 'HW' : 'SW',
                      onPressed: () => _setHw(!_hw),
                    ),
                    if (item.channel != null && item.isLive)
                      _CtrlButton(
                        icon: Icons.fiber_manual_record_rounded,
                        label: 'Aufnehmen',
                        onPressed: () => recordNowDialog(context, ref,
                            channel: item.channel!, current: _epg.isNotEmpty ? _epg.first : null),
                      ),
                    if (item.channel != null && item.isLive)
                      _CtrlButton(icon: Icons.star_outline_rounded, label: 'Favorit', onPressed: _toggleFavorite),
                    if (Platform.isAndroid && !isTvDevice(context))
                      _CtrlButton(
                        icon: Icons.screen_share_rounded,
                        label: 'Bildschirm teilen',
                        onPressed: _shareScreen,
                      ),
                    if (_isDesktop)
                      _CtrlButton(
                        icon: _fullscreen ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded,
                        label: 'Vollbild',
                        onPressed: _toggleFullscreen,
                      ),
                  ],
                )),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Links/Rechts geht in der Knopfleiste der Reihe nach durch alle Knöpfe (auch
  /// über einen Zeilenumbruch) und springt an den Enden auf die andere Seite.
  Widget _buttonBar(Widget buttons) => Focus(
        focusNode: _barFocus,
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _onBarKey,
        child: buttons,
      );

  KeyEventResult _onBarKey(FocusNode bar, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final step = event.logicalKey == LogicalKeyboardKey.arrowRight
        ? 1
        : (event.logicalKey == LogicalKeyboardKey.arrowLeft ? -1 : 0);
    if (step == 0) return KeyEventResult.ignored;
    final nodes = bar.traversalDescendants.toList()
      ..sort((a, b) => (a.rect.center.dy - b.rect.center.dy).abs() > 20
          ? a.rect.center.dy.compareTo(b.rect.center.dy)
          : a.rect.center.dx.compareTo(b.rect.center.dx));
    final i = nodes.indexWhere((n) => n.hasPrimaryFocus);
    if (i < 0) return KeyEventResult.ignored;
    _bumpOverlay();
    nodes[(i + step) % nodes.length].requestFocus();
    return KeyEventResult.handled;
  }
}

enum _DragTarget { brightness, volume }

class _CtrlButton extends StatelessWidget {
  const _CtrlButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.primary = false,
    this.autofocus = false,
    this.focusNode,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool primary;
  final bool autofocus;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return Tooltip(
      message: label,
      child: Focusable(
        focusNode: focusNode,
        autofocus: autofocus,
        onPressed: onPressed,
        borderRadius: BorderRadius.circular(40),
        focusScale: 1.12,
        child: Container(
          padding: EdgeInsets.all(primary ? 16 : 12),
          decoration: BoxDecoration(
            gradient: primary ? RaphlexColors.accentGradient : null,
            color: primary ? null : Colors.white.withValues(alpha: 0.12),
          ),
          // Pause/Abspielen wechseln mit kurzem Überblenden und Skalieren.
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            switchInCurve: Curves.easeOutBack,
            transitionBuilder: (child, anim) => ScaleTransition(
              scale: anim,
              child: FadeTransition(opacity: anim, child: child),
            ),
            child: Icon(icon,
                key: ValueKey(icon),
                size: primary ? 34 : 26,
                color: enabled ? Colors.white : Colors.white30),
          ),
        ),
      ),
    );
  }
}

/// Lautstärkeregler mit Stummschalter (PC und Handy).
class _VolumeBar extends StatelessWidget {
  const _VolumeBar({required this.value, required this.onChanged, required this.onMute});

  final double value;
  final ValueChanged<double> onChanged;
  final VoidCallback onMute;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 260,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(40),
      ),
      padding: const EdgeInsets.only(right: 14),
      child: Row(
        children: [
          IconButton(
            tooltip: value > 0 ? 'Stumm' : 'Ton an',
            color: Colors.white,
            icon: Icon(value == 0
                ? Icons.volume_off_rounded
                : value < 0.5
                    ? Icons.volume_down_rounded
                    : Icons.volume_up_rounded),
            onPressed: onMute,
          ),
          Expanded(
            child: Slider(
              value: value.clamp(0.0, 1.0),
              label: 'Lautstärke',
              onChanged: onChanged,
            ),
          ),
          Text('${(value * 100).round()} %'),
        ],
      ),
    );
  }
}

class _SeekBar extends StatelessWidget {
  const _SeekBar({required this.player, required this.onInteract});

  final Player player;
  final VoidCallback onInteract;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Duration>(
      stream: player.stream.position,
      initialData: player.state.position,
      builder: (context, snap) {
        final pos = snap.data ?? Duration.zero;
        final dur = player.state.duration;
        final max = dur.inMilliseconds <= 0 ? 1.0 : dur.inMilliseconds.toDouble();
        return Row(
          children: [
            Text(formatDuration(pos), style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
            Expanded(
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  activeTrackColor: RaphlexColors.accent,
                  thumbColor: Colors.white,
                  inactiveTrackColor: Colors.white24,
                ),
                child: Slider(
                  value: pos.inMilliseconds.clamp(0, max).toDouble(),
                  max: max,
                  onChanged: (v) {
                    onInteract();
                    player.seek(Duration(milliseconds: v.round()));
                  },
                ),
              ),
            ),
            Text(formatDuration(dur), style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
          ],
        );
      },
    );
  }
}

class _LiveEpgInfo extends StatelessWidget {
  const _LiveEpgInfo({required this.now, this.next});

  final EpgProgramRow now;
  final EpgProgramRow? next;

  @override
  Widget build(BuildContext context) {
    final total = now.stop.difference(now.start).inSeconds;
    final done = DateTime.now().difference(now.start).inSeconds;
    final progress = total <= 0 ? 0.0 : (done / total).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${formatTime(now.start)} – ${formatTime(now.stop)}  ${now.title}',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              maxLines: 1,
              overflow: TextOverflow.ellipsis),
          const SizedBox(height: 6),
          SizedBox(
            width: 420,
            child: LinearProgressIndicator(
              value: progress,
              color: RaphlexColors.accent,
              backgroundColor: Colors.white24,
              minHeight: 4,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          if (next != null) ...[
            const SizedBox(height: 6),
            Text('Danach: ${formatTime(next!.start)}  ${next!.title}',
                style: const TextStyle(color: RaphlexColors.textSecondary),
                maxLines: 1,
                overflow: TextOverflow.ellipsis),
          ],
        ],
      ),
    );
  }
}

class _ErrorPanel extends StatelessWidget {
  const _ErrorPanel({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 480),
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.8),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline_rounded, size: 48, color: RaphlexColors.accentSoft),
            const SizedBox(height: 12),
            const Text('Wiedergabe fehlgeschlagen',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Text(message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: RaphlexColors.textSecondary)),
            const SizedBox(height: 16),
            FilledButton.icon(
              autofocus: true,
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Erneut versuchen'),
            ),
          ],
        ),
      ),
    );
  }
}

class _Clock extends StatefulWidget {
  const _Clock();

  @override
  State<_Clock> createState() => _ClockState();
}

class _ClockState extends State<_Clock> {
  late Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 20), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text(
        formatTime(DateTime.now()),
        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
      );
}

/// Karte „Nächste Folge in 5 s“ mit Titelbild, Jetzt-abspielen und Abbrechen.
class _NextEpisodeCard extends StatelessWidget {
  const _NextEpisodeCard({
    required this.item,
    required this.seconds,
    required this.onPlay,
    required this.onCancel,
  });

  final PlayItem item;
  final int seconds;
  final VoidCallback onPlay;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 360,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.82),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(
                  width: 96,
                  height: 60,
                  child: NetImage(item.poster, cacheWidth: 200, placeholderIcon: Icons.play_circle_outline),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Nächste Folge in $seconds s',
                        style: const TextStyle(color: RaphlexColors.textSecondary, fontSize: 12)),
                    const SizedBox(height: 2),
                    Text(item.subtitle ?? item.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 1, end: 0),
            duration: const Duration(seconds: 5),
            builder: (_, v, _) => LinearProgressIndicator(
              value: v,
              minHeight: 3,
              color: RaphlexColors.accent,
              backgroundColor: Colors.white12,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: FilledButton(autofocus: true, onPressed: onPlay, child: const Text('Jetzt')),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(onPressed: onCancel, child: const Text('Abbrechen')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Netzwerk-Feinschliff für libmpv: etwas mehr Geduld bei kurzen Aussetzern,
/// automatisches Neuverbinden bei abgerissenen Verbindungen und sparsamer Cache.
Future<void> applyPlayerTuning(Player player, {required bool lowMemory}) async {
  final native = player.platform;
  if (native is! NativePlayer) return;
  Future<void> set(String key, String value) async {
    try {
      await native.setProperty(key, value);
    } catch (_) {
      // Einzelne Optionen gibt es nicht überall; die Wiedergabe läuft trotzdem.
    }
  }

  await set('network-timeout', '20');
  await set('stream-lavf-o',
      'reconnect=1,reconnect_streamed=1,reconnect_on_network_error=1,reconnect_delay_max=5');
  await set('cache-on-disk', 'no');
  await set('demuxer-max-back-bytes', '${(lowMemory ? 6 : 24) << 20}');
}
