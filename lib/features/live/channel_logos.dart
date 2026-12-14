import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../state/settings.dart';
import '../../ui/widgets/net_image.dart';
import '../favorites/favorites_transfer.dart';

/// Ersatz-Senderlogos aus der freien Sammlung github.com/tv-logo/tv-logos,
/// wenn der Anbieter kein (oder ein kaputtes) Logo liefert.
///
/// Das Verzeichnis der Dateinamen wird einmal pro Woche geladen und lokal
/// gespeichert; die Bilder selbst lädt [NetImage] mit Cache.
class ChannelLogoIndex {
  ChannelLogoIndex(this._byKey);

  static const repoBase = 'https://raw.githubusercontent.com/tv-logo/tv-logos/main/countries';
  static const defaultCountries = [
    'germany',
    'austria',
    'switzerland',
    'international',
    'united-kingdom',
    'united-states',
  ];

  final Map<String, String> _byKey;

  int get length => _byKey.length;

  static final _countrySuffix = RegExp(r'-[a-z]{2,3}$');
  static final _extension = RegExp(r'\.(png|svg|jpg)$');

  /// „das-erste-de.png“ → „daserste“.
  static String keyForFile(String fileName) => fileName
      .toLowerCase()
      .replaceFirst(_extension, '')
      .replaceFirst(_countrySuffix, '')
      .replaceAll(RegExp(r'[^a-z0-9]'), '');

  /// Mögliche Schlüssel für einen Sendernamen, bester zuerst.
  static List<String> keysForChannel(String name) {
    final base = favoriteKey(name);
    if (base.isEmpty) return const [];
    final keys = <String>{base};
    for (final cut in const ['tv', 'channel', 'germany', 'deutschland', 'de']) {
      if (base.endsWith(cut) && base.length > cut.length + 1) {
        keys.add(base.substring(0, base.length - cut.length));
      }
    }
    keys.add('${base}tv');
    return keys.toList();
  }

  /// Logo-Adresse für [channelName] oder null.
  String? lookup(String channelName) {
    for (final k in keysForChannel(channelName)) {
      if (_byKey[k] case final url?) return url;
    }
    return null;
  }

  /// Aus Verzeichnislisten bauen: Land → Dateinamen. Frühere Länder gewinnen.
  factory ChannelLogoIndex.fromListing(Map<String, List<String>> files) {
    final map = <String, String>{};
    for (final e in files.entries) {
      for (final f in e.value) {
        final lower = f.toLowerCase();
        if (!_extension.hasMatch(lower) || lower.contains('mosaic')) continue;
        final k = keyForFile(f);
        if (k.isEmpty) continue;
        map.putIfAbsent(k, () => '$repoBase/${e.key}/${Uri.encodeComponent(f)}');
      }
    }
    return ChannelLogoIndex(map);
  }

  static const _kCache = 'logos.index';
  static const _kCacheAt = 'logos.indexAt';
  static const maxAge = Duration(days: 7);

  /// Gespeichertes Verzeichnis laden und bei Bedarf aktualisieren.
  static Future<ChannelLogoIndex> load(SharedPreferences prefs, {Dio? dio}) async {
    Map<String, List<String>>? cached;
    final raw = prefs.getString(_kCache);
    if (raw != null) {
      try {
        cached = (jsonDecode(raw) as Map<String, dynamic>)
            .map((k, v) => MapEntry(k, (v as List).cast<String>()));
      } catch (_) {}
    }
    final at = DateTime.tryParse(prefs.getString(_kCacheAt) ?? '');
    final fresh = at != null && DateTime.now().difference(at) < maxAge;
    if (cached != null && fresh) return ChannelLogoIndex.fromListing(cached);

    final client = dio ??
        Dio(BaseOptions(
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 20),
          headers: {'Accept': 'application/vnd.github+json', 'User-Agent': 'Raphlex'},
        ));
    final listing = <String, List<String>>{};
    for (final country in defaultCountries) {
      try {
        final res = await client.get<List<dynamic>>(
            'https://api.github.com/repos/tv-logo/tv-logos/contents/countries/$country');
        listing[country] = [
          for (final e in res.data ?? const [])
            if (e is Map && e['type'] == 'file' && e['name'] is String) e['name'] as String,
        ];
      } catch (_) {
        if (cached?[country] case final old?) listing[country] = old;
      }
    }
    if (listing.values.any((l) => l.isNotEmpty)) {
      await prefs.setString(_kCache, jsonEncode(listing));
      await prefs.setString(_kCacheAt, DateTime.now().toIso8601String());
      return ChannelLogoIndex.fromListing(listing);
    }
    return ChannelLogoIndex.fromListing(cached ?? const {});
  }
}

final channelLogoIndexProvider = FutureProvider<ChannelLogoIndex>((ref) async {
  final prefs = ref.watch(sharedPreferencesProvider);
  return ChannelLogoIndex.load(prefs);
});

/// Senderlogo: Anbieter-Logo, sonst (oder wenn es nicht lädt) Ersatzlogo.
class ChannelLogo extends ConsumerWidget {
  const ChannelLogo({
    super.key,
    required this.name,
    required this.icon,
    this.cacheWidth = 96,
    this.placeholderIcon = Icons.tv_rounded,
  });

  final String name;
  final String? icon;
  final int cacheWidth;
  final IconData placeholderIcon;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fallback = ref.watch(channelLogoIndexProvider).value?.lookup(name);
    return NetImage(
      icon,
      fit: BoxFit.contain,
      cacheWidth: cacheWidth,
      placeholderIcon: placeholderIcon,
      fallbackUrl: fallback,
    );
  }
}
