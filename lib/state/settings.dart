import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ui/device.dart';

/// Wird in `main()` mit der geladenen Instanz überschrieben.
final sharedPreferencesProvider = Provider<SharedPreferences>(
  (ref) => throw StateError('SharedPreferences nicht initialisiert'),
);

enum LiveStreamFormat { ts, m3u8 }

class AppSettings {
  const AppSettings({
    required this.hardwareDecoding,
    required this.liveFormat,
    required this.pinHash,
    required this.epgPastDays,
    required this.autoNextEpisode,
    this.introSkipSeconds = 85,
    this.backdropBrightness = 2,
    this.fullscreenCover = true,
    this.powerSaving = false,
  });

  final bool hardwareDecoding;
  final LiveStreamFormat liveFormat;
  final String? pinHash;
  final int epgPastDays;
  final bool autoNextEpisode;

  /// Sprungweite von „Intro überspringen“.
  final int introSkipSeconds;

  /// Helligkeit des App-Hintergrunds, 0 (sehr dunkel) bis 4 (sehr hell).
  final int backdropBrightness;

  /// PC: Vollbild verdeckt die Taskleiste (sonst nur maximiertes Fenster).
  final bool fullscreenCover;

  /// Sparmodus für schwache Geräte: kleinerer Videopuffer, weniger Animationen.
  final bool powerSaving;

  bool get hasPin => pinHash != null;

  AppSettings copyWith({
    bool? hardwareDecoding,
    LiveStreamFormat? liveFormat,
    String? Function()? pinHash,
    int? epgPastDays,
    bool? autoNextEpisode,
    int? introSkipSeconds,
    int? backdropBrightness,
    bool? fullscreenCover,
    bool? powerSaving,
  }) =>
      AppSettings(
        hardwareDecoding: hardwareDecoding ?? this.hardwareDecoding,
        liveFormat: liveFormat ?? this.liveFormat,
        pinHash: pinHash != null ? pinHash() : this.pinHash,
        epgPastDays: epgPastDays ?? this.epgPastDays,
        autoNextEpisode: autoNextEpisode ?? this.autoNextEpisode,
        introSkipSeconds: introSkipSeconds ?? this.introSkipSeconds,
        backdropBrightness: backdropBrightness ?? this.backdropBrightness,
        fullscreenCover: fullscreenCover ?? this.fullscreenCover,
        powerSaving: powerSaving ?? this.powerSaving,
      );
}

class SettingsController extends Notifier<AppSettings> {
  static const _kHw = 'settings.hwdec';
  static const _kFormat = 'settings.liveFormat';
  static const _kPin = 'settings.pinHash';
  static const _kEpgPast = 'settings.epgPastDays';
  static const _kAutoNext = 'settings.autoNext';
  static const _kIntro = 'settings.introSkipSeconds';
  static const _kBackdrop = 'settings.backdropBrightness';
  static const _kFsCover = 'settings.fullscreenCover';
  static const _kPower = 'settings.powerSaving';

  SharedPreferences get _prefs => ref.read(sharedPreferencesProvider);

  @override
  AppSettings build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final bool powerSaving = (prefs.getBool(_kPower) ?? ref.read(lowEndDeviceProvider)) == true;
    Motion.reduced = powerSaving;
    return AppSettings(
      hardwareDecoding: prefs.getBool(_kHw) ?? true,
      liveFormat: LiveStreamFormat.values.firstWhere(
        (f) => f.name == prefs.getString(_kFormat),
        orElse: () => LiveStreamFormat.ts,
      ),
      pinHash: prefs.getString(_kPin),
      epgPastDays: prefs.getInt(_kEpgPast) ?? 2,
      autoNextEpisode: prefs.getBool(_kAutoNext) ?? true,
      introSkipSeconds: prefs.getInt(_kIntro) ?? 85,
      backdropBrightness: (prefs.getInt(_kBackdrop) ?? 2).clamp(0, 4),
      fullscreenCover: prefs.getBool(_kFsCover) ?? true,
      powerSaving: powerSaving,
    );
  }

  Future<void> setPowerSaving(bool value) async {
    await _prefs.setBool(_kPower, value);
    Motion.reduced = value;
    state = state.copyWith(powerSaving: value);
  }

  Future<void> setHardwareDecoding(bool value) async {
    await _prefs.setBool(_kHw, value);
    state = state.copyWith(hardwareDecoding: value);
  }

  Future<void> setLiveFormat(LiveStreamFormat value) async {
    await _prefs.setString(_kFormat, value.name);
    state = state.copyWith(liveFormat: value);
  }

  Future<void> setEpgPastDays(int value) async {
    await _prefs.setInt(_kEpgPast, value);
    state = state.copyWith(epgPastDays: value);
  }

  Future<void> setAutoNextEpisode(bool value) async {
    await _prefs.setBool(_kAutoNext, value);
    state = state.copyWith(autoNextEpisode: value);
  }

  Future<void> setIntroSkipSeconds(int value) async {
    await _prefs.setInt(_kIntro, value);
    state = state.copyWith(introSkipSeconds: value);
  }

  Future<void> setBackdropBrightness(int value) async {
    final v = value.clamp(0, 4);
    await _prefs.setInt(_kBackdrop, v);
    state = state.copyWith(backdropBrightness: v);
  }

  Future<void> setFullscreenCover(bool value) async {
    await _prefs.setBool(_kFsCover, value);
    state = state.copyWith(fullscreenCover: value);
  }

  Future<void> setPin(String? pin) async {
    if (pin == null) {
      await _prefs.remove(_kPin);
      state = state.copyWith(pinHash: () => null);
    } else {
      final hash = hashPin(pin);
      await _prefs.setString(_kPin, hash);
      state = state.copyWith(pinHash: () => hash);
    }
  }

  bool verifyPin(String pin) => state.pinHash == hashPin(pin);

  static String hashPin(String pin) =>
      sha256.convert(utf8.encode('raphlex-pin:$pin')).toString();
}

final settingsProvider =
    NotifierProvider<SettingsController, AppSettings>(SettingsController.new);
