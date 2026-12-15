import 'dart:convert';

import '../../core/utils/json_parse.dart';

/// Zugangsdaten eines Xtream-Accounts inkl. normalisierter Basis-URL.
class XtreamCredentials {
  XtreamCredentials({
    required String serverUrl,
    required this.username,
    required this.password,
  }) : baseUrl = normalizeServerUrl(serverUrl);

  /// z. B. `http://host:8080` (ohne abschließenden Slash, ohne `/player_api.php`).
  final String baseUrl;
  final String username;
  final String password;

  String get _u => Uri.encodeComponent(username);
  String get _p => Uri.encodeComponent(password);

  String liveUrl(int streamId, {String extension = 'ts'}) =>
      '$baseUrl/live/$_u/$_p/$streamId.$extension';

  String movieUrl(int streamId, String extension) =>
      '$baseUrl/movie/$_u/$_p/$streamId.$extension';

  String episodeUrl(String episodeId, String extension) =>
      '$baseUrl/series/$_u/$_p/$episodeId.$extension';

  /// Catch-up-URL. [serverLocalStart] muss bereits in Server-Ortszeit vorliegen.
  String timeshiftUrl({
    required int streamId,
    required DateTime serverLocalStart,
    required int durationMinutes,
  }) {
    String two(int v) => v.toString().padLeft(2, '0');
    final s = serverLocalStart;
    final start =
        '${s.year}-${two(s.month)}-${two(s.day)}:${two(s.hour)}-${two(s.minute)}';
    return '$baseUrl/timeshift/$_u/$_p/$durationMinutes/$start/$streamId.ts';
  }

  String get xmltvUrl => '$baseUrl/xmltv.php?username=$_u&password=$_p';

  /// Entfernt Pfade wie `/player_api.php` und Slashes, ergänzt `http://`.
  static String normalizeServerUrl(String input) {
    var s = input.trim();
    if (!s.contains('://')) s = 'http://$s';
    final uri = Uri.tryParse(s);
    if (uri == null || uri.host.isEmpty) {
      throw const FormatException('Ungültige Server-URL');
    }
    final port = uri.hasPort ? ':${uri.port}' : '';
    var path = uri.path;
    for (final suffix in ['/player_api.php', '/get.php', '/xmltv.php']) {
      if (path.endsWith(suffix)) {
        path = path.substring(0, path.length - suffix.length);
      }
    }
    while (path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    return '${uri.scheme}://${uri.host}$port$path';
  }
}

class XtreamAccountInfo {
  const XtreamAccountInfo({
    required this.authenticated,
    required this.status,
    required this.expiresAt,
    required this.isTrial,
    required this.activeConnections,
    required this.maxConnections,
    required this.createdAt,
    required this.message,
    required this.serverTimezone,
    required this.serverUtcOffset,
  });

  final bool authenticated;
  final String status;
  final DateTime? expiresAt;
  final bool isTrial;
  final int activeConnections;
  final int maxConnections;
  final DateTime? createdAt;
  final String? message;
  final String? serverTimezone;

  /// Abweichung der Server-Ortszeit von UTC (für Catch-up-URLs).
  final Duration serverUtcOffset;

  bool get isActive => authenticated && status.toLowerCase() == 'active';

  factory XtreamAccountInfo.fromJson(Map<String, Object?> json) {
    final user = asMap(json['user_info']);
    final server = asMap(json['server_info']);
    return XtreamAccountInfo(
      authenticated: asBool(user['auth']),
      status: asString(user['status']) ?? 'Unknown',
      expiresAt: asUnixDate(user['exp_date']),
      isTrial: asBool(user['is_trial']),
      activeConnections: asInt(user['active_cons']) ?? 0,
      maxConnections: asInt(user['max_connections']) ?? 0,
      createdAt: asUnixDate(user['created_at']),
      message: asString(user['message']),
      serverTimezone: asString(server['timezone']),
      serverUtcOffset: computeServerOffset(server),
    );
  }

  /// `time_now` ist Server-Ortszeit ("2026-12-14 12:00:00"), `timestamp_now`
  /// Unix-UTC. Die Differenz (auf Viertelstunden gerundet) ist der Offset.
  static Duration computeServerOffset(Map<String, Object?> server) {
    final ts = asInt(server['timestamp_now']);
    final local = asString(server['time_now']);
    if (ts == null || local == null) return Duration.zero;
    final parsed = DateTime.tryParse('${local.replaceFirst(' ', 'T')}Z');
    if (parsed == null) return Duration.zero;
    final diffMinutes = parsed.millisecondsSinceEpoch ~/ 60000 - ts ~/ 60;
    final rounded = (diffMinutes / 15).round() * 15;
    return Duration(minutes: rounded);
  }
}

class XtreamCategory {
  const XtreamCategory({required this.id, required this.name});

  final String id;
  final String name;

  factory XtreamCategory.fromJson(Map<String, Object?> json) => XtreamCategory(
        id: asString(json['category_id']) ?? '0',
        name: asString(json['category_name']) ?? 'Unbenannt',
      );
}

class XtreamLiveStream {
  const XtreamLiveStream({
    required this.streamId,
    required this.number,
    required this.name,
    required this.icon,
    required this.categoryId,
    required this.epgChannelId,
    required this.hasArchive,
    required this.archiveDays,
    required this.added,
  });

  final int streamId;
  final int number;
  final String name;
  final String? icon;
  final String? categoryId;
  final String? epgChannelId;
  final bool hasArchive;
  final int archiveDays;
  final DateTime? added;

  static XtreamLiveStream? tryParse(Map<String, Object?> json) {
    final id = asInt(json['stream_id']);
    if (id == null) return null;
    return XtreamLiveStream(
      streamId: id,
      number: asInt(json['num']) ?? 0,
      name: asString(json['name']) ?? 'Sender $id',
      icon: asString(json['stream_icon']),
      categoryId: asString(json['category_id']),
      epgChannelId: asString(json['epg_channel_id']),
      hasArchive: asBool(json['tv_archive']),
      archiveDays: asInt(json['tv_archive_duration']) ?? 0,
      added: asUnixDate(json['added']),
    );
  }
}

class XtreamVodStream {
  const XtreamVodStream({
    required this.streamId,
    required this.name,
    required this.icon,
    required this.categoryId,
    required this.rating,
    required this.added,
    required this.extension,
  });

  final int streamId;
  final String name;
  final String? icon;
  final String? categoryId;
  final double? rating;
  final DateTime? added;
  final String extension;

  static XtreamVodStream? tryParse(Map<String, Object?> json) {
    final id = asInt(json['stream_id']);
    if (id == null) return null;
    return XtreamVodStream(
      streamId: id,
      name: asString(json['name']) ?? 'Film $id',
      icon: asString(json['stream_icon']),
      categoryId: asString(json['category_id']),
      rating: asDouble(json['rating']) ?? asDouble(json['rating_5based']),
      added: asUnixDate(json['added']),
      extension: asString(json['container_extension']) ?? 'mp4',
    );
  }
}

class XtreamSeries {
  const XtreamSeries({
    required this.seriesId,
    required this.name,
    required this.cover,
    required this.categoryId,
    required this.rating,
    required this.plot,
    required this.genre,
    required this.releaseDate,
    required this.lastModified,
  });

  final int seriesId;
  final String name;
  final String? cover;
  final String? categoryId;
  final double? rating;
  final String? plot;
  final String? genre;
  final String? releaseDate;
  final DateTime? lastModified;

  static XtreamSeries? tryParse(Map<String, Object?> json) {
    final id = asInt(json['series_id']);
    if (id == null) return null;
    return XtreamSeries(
      seriesId: id,
      name: asString(json['name']) ?? 'Serie $id',
      cover: asString(json['cover']),
      categoryId: asString(json['category_id']),
      rating: asDouble(json['rating']) ?? asDouble(json['rating_5based']),
      plot: asString(json['plot']),
      genre: asString(json['genre']),
      releaseDate:
          asString(json['releaseDate']) ?? asString(json['release_date']),
      lastModified: asUnixDate(json['last_modified']),
    );
  }
}

/// Details aus `get_vod_info`.
class XtreamVodInfo {
  const XtreamVodInfo({
    required this.plot,
    required this.cast,
    required this.director,
    required this.genre,
    required this.releaseDate,
    required this.duration,
    required this.rating,
    required this.backdrop,
    required this.trailerYoutubeId,
    required this.extension,
  });

  final String? plot;
  final String? cast;
  final String? director;
  final String? genre;
  final String? releaseDate;
  final Duration? duration;
  final double? rating;
  final String? backdrop;
  final String? trailerYoutubeId;
  final String? extension;

  factory XtreamVodInfo.fromJson(Map<String, Object?> json) {
    final info = asMap(json['info']);
    final movie = asMap(json['movie_data']);
    final secs = asInt(info['duration_secs']);
    final backdrops = asStringList(info['backdrop_path']);
    return XtreamVodInfo(
      plot: asString(info['plot']) ?? asString(info['description']),
      cast: asString(info['cast']) ?? asString(info['actors']),
      director: asString(info['director']),
      genre: asString(info['genre']),
      releaseDate:
          asString(info['releasedate']) ?? asString(info['release_date']),
      duration: secs != null && secs > 0 ? Duration(seconds: secs) : null,
      rating: asDouble(info['rating']),
      backdrop:
          backdrops.isNotEmpty ? backdrops.first : asString(info['cover_big']),
      trailerYoutubeId: asString(info['youtube_trailer']),
      extension: asString(movie['container_extension']),
    );
  }
}

class XtreamEpisode {
  const XtreamEpisode({
    required this.id,
    required this.season,
    required this.episodeNumber,
    required this.title,
    required this.extension,
    required this.plot,
    required this.duration,
    required this.image,
  });

  final String id;
  final int season;
  final int episodeNumber;
  final String title;
  final String extension;
  final String? plot;
  final Duration? duration;
  final String? image;

  static XtreamEpisode? tryParse(Map<String, Object?> json, int fallbackSeason) {
    final id = asString(json['id']);
    if (id == null) return null;
    final info = asMap(json['info']);
    final secs = asInt(info['duration_secs']);
    final number = asInt(json['episode_num']) ?? 0;
    return XtreamEpisode(
      id: id,
      season: asInt(json['season']) ?? fallbackSeason,
      episodeNumber: number,
      title: asString(json['title']) ?? 'Episode $number',
      extension: asString(json['container_extension']) ?? 'mp4',
      plot: asString(info['plot']),
      duration: secs != null && secs > 0 ? Duration(seconds: secs) : null,
      image: _episodeImage(info) ?? _episodeImage(json),
    );
  }

  /// Folgenbild: je nach Anbieter in verschiedenen Feldern; TMDB-Pfade werden ergänzt.
  static String? _episodeImage(Map<String, Object?> m) {
    for (final key in const ['movie_image', 'cover_big', 'thumbnail', 'still_path', 'cover', 'image']) {
      final v = asString(m[key])?.trim();
      if (v == null || v.isEmpty) continue;
      if (v.startsWith('http')) return v;
      if (v.startsWith('/')) return 'https://image.tmdb.org/t/p/w300$v';
    }
    return null;
  }
}

/// Details aus `get_series_info`.
class XtreamSeriesInfo {
  const XtreamSeriesInfo({
    required this.plot,
    required this.cast,
    required this.genre,
    required this.releaseDate,
    required this.rating,
    required this.backdrop,
    required this.seasons,
  });

  final String? plot;
  final String? cast;
  final String? genre;
  final String? releaseDate;
  final double? rating;
  final String? backdrop;

  /// Staffelnummer -> nach Episodennummer sortierte Episoden.
  final Map<int, List<XtreamEpisode>> seasons;

  /// Alle Episoden in Abspielreihenfolge.
  List<XtreamEpisode> get allEpisodes {
    final keys = seasons.keys.toList()..sort();
    return [for (final k in keys) ...seasons[k]!];
  }

  factory XtreamSeriesInfo.fromJson(Map<String, Object?> json) {
    final info = asMap(json['info']);
    final rawEpisodes = json['episodes'];
    final seasons = <int, List<XtreamEpisode>>{};
    void add(Object? raw, int fallbackSeason) {
      final ep = XtreamEpisode.tryParse(asMap(raw), fallbackSeason);
      if (ep != null) seasons.putIfAbsent(ep.season, () => []).add(ep);
    }

    if (rawEpisodes is Map) {
      rawEpisodes.forEach((key, value) {
        final seasonNo = asInt(key) ?? 0;
        for (final e in asList(value)) {
          add(e, seasonNo);
        }
      });
    } else if (rawEpisodes is List) {
      for (var i = 0; i < rawEpisodes.length; i++) {
        for (final e in asList(rawEpisodes[i])) {
          add(e, i + 1);
        }
      }
    }
    for (final list in seasons.values) {
      list.sort((a, b) => a.episodeNumber.compareTo(b.episodeNumber));
    }
    final backdrops = asStringList(info['backdrop_path']);
    return XtreamSeriesInfo(
      plot: asString(info['plot']),
      cast: asString(info['cast']),
      genre: asString(info['genre']),
      releaseDate:
          asString(info['releaseDate']) ?? asString(info['release_date']),
      rating: asDouble(info['rating']),
      backdrop: backdrops.isNotEmpty ? backdrops.first : asString(info['cover']),
      seasons: seasons,
    );
  }
}

/// Eintrag aus `get_short_epg` (Titel/Beschreibung Base64-kodiert).
class XtreamEpgEntry {
  const XtreamEpgEntry({
    required this.title,
    required this.description,
    required this.start,
    required this.end,
  });

  final String title;
  final String? description;
  final DateTime start;
  final DateTime end;

  static XtreamEpgEntry? tryParse(Map<String, Object?> json) {
    final start = asUnixDate(json['start_timestamp']);
    final end =
        asUnixDate(json['stop_timestamp']) ?? asUnixDate(json['end_timestamp']);
    if (start == null || end == null) return null;
    return XtreamEpgEntry(
      title: decodeBase64Text(asString(json['title'])) ?? '',
      description: decodeBase64Text(asString(json['description'])),
      start: start,
      end: end,
    );
  }

  static String? decodeBase64Text(String? value) {
    if (value == null) return null;
    try {
      return utf8.decode(base64.decode(base64.normalize(value)),
          allowMalformed: true);
    } on FormatException {
      return value;
    }
  }
}
