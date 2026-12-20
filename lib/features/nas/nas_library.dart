import 'dart:convert';

import 'package:xml/xml.dart';

import 'nas_server.dart';

/// Mediathek einer NAS-Freigabe – wie bei Kodi aus lokalen Infos aufgebaut:
/// `.nfo`-Dateien, Bilder neben den Videos (`poster.jpg`, `folder.jpg`,
/// `<name>-poster.jpg`, `fanart.jpg`, `<name>-thumb.jpg`) sowie Ordner- und
/// Dateinamen (`Serie/Staffel 1/Serie S01E02.mkv`, `Film (2020).mkv`).
class NasLibrary {
  const NasLibrary({required this.scannedAt, required this.movies, required this.shows});

  final DateTime scannedAt;
  final List<NasMovie> movies;
  final List<NasShow> shows;

  Map<String, dynamic> toJson() => {
        'scannedAt': scannedAt.toIso8601String(),
        'movies': movies.map((m) => m.toJson()).toList(),
        'shows': shows.map((s) => s.toJson()).toList(),
      };

  factory NasLibrary.fromJson(Map<String, dynamic> j) => NasLibrary(
        scannedAt: DateTime.tryParse(j['scannedAt'] as String? ?? '') ?? DateTime(2000),
        movies: [for (final m in (j['movies'] as List? ?? const [])) NasMovie.fromJson(_map(m))],
        shows: [for (final s in (j['shows'] as List? ?? const [])) NasShow.fromJson(_map(s))],
      );
}

Map<String, dynamic> _map(Object? o) => Map<String, dynamic>.from(o as Map);

class NasMovie {
  const NasMovie({
    required this.title,
    required this.path,
    this.year,
    this.plot,
    this.rating,
    this.genre,
    this.runtime,
    this.director,
    this.poster,
    this.fanart,
  });

  final String title;

  /// Pfad der Videodatei relativ zur Freigabe.
  final String path;
  final int? year;
  final String? plot;
  final double? rating;
  final String? genre;
  final int? runtime; // Minuten
  final String? director;
  final String? poster;
  final String? fanart;

  Map<String, dynamic> toJson() => {
        'title': title,
        'path': path,
        'year': year,
        'plot': plot,
        'rating': rating,
        'genre': genre,
        'runtime': runtime,
        'director': director,
        'poster': poster,
        'fanart': fanart,
      };

  factory NasMovie.fromJson(Map<String, dynamic> j) => NasMovie(
        title: j['title'] as String,
        path: j['path'] as String,
        year: j['year'] as int?,
        plot: j['plot'] as String?,
        rating: (j['rating'] as num?)?.toDouble(),
        genre: j['genre'] as String?,
        runtime: j['runtime'] as int?,
        director: j['director'] as String?,
        poster: j['poster'] as String?,
        fanart: j['fanart'] as String?,
      );
}

class NasShow {
  const NasShow({
    required this.title,
    required this.folder,
    required this.episodes,
    this.year,
    this.plot,
    this.rating,
    this.genre,
    this.poster,
    this.fanart,
    this.seasonPosters = const {},
  });

  final String title;
  final String folder;
  final List<NasEpisode> episodes;
  final int? year;
  final String? plot;
  final double? rating;
  final String? genre;
  final String? poster;
  final String? fanart;
  final Map<int, String> seasonPosters;

  List<int> get seasons => (episodes.map((e) => e.season).toSet().toList()..sort());

  Map<String, dynamic> toJson() => {
        'title': title,
        'folder': folder,
        'episodes': episodes.map((e) => e.toJson()).toList(),
        'year': year,
        'plot': plot,
        'rating': rating,
        'genre': genre,
        'poster': poster,
        'fanart': fanart,
        'seasonPosters': seasonPosters.map((k, v) => MapEntry('$k', v)),
      };

  factory NasShow.fromJson(Map<String, dynamic> j) => NasShow(
        title: j['title'] as String,
        folder: j['folder'] as String,
        episodes: [for (final e in (j['episodes'] as List? ?? const [])) NasEpisode.fromJson(_map(e))],
        year: j['year'] as int?,
        plot: j['plot'] as String?,
        rating: (j['rating'] as num?)?.toDouble(),
        genre: j['genre'] as String?,
        poster: j['poster'] as String?,
        fanart: j['fanart'] as String?,
        seasonPosters: {
          for (final e in _map(j['seasonPosters'] ?? const <String, dynamic>{}).entries)
            ?int.tryParse(e.key): e.value as String,
        },
      );
}

class NasEpisode {
  const NasEpisode({
    required this.season,
    required this.episode,
    required this.title,
    required this.path,
    this.plot,
    this.thumb,
    this.runtime,
  });

  final int season;
  final int episode;
  final String title;
  final String path;
  final String? plot;
  final String? thumb;
  final int? runtime;

  Map<String, dynamic> toJson() => {
        'season': season,
        'episode': episode,
        'title': title,
        'path': path,
        'plot': plot,
        'thumb': thumb,
        'runtime': runtime,
      };

  factory NasEpisode.fromJson(Map<String, dynamic> j) => NasEpisode(
        season: j['season'] as int,
        episode: j['episode'] as int,
        title: j['title'] as String,
        path: j['path'] as String,
        plot: j['plot'] as String?,
        thumb: j['thumb'] as String?,
        runtime: j['runtime'] as int?,
      );
}

/// Liegt neben einem Video eine Datei `<Videoname><Endung>`, ist es noch nicht fertig geladen.
const nasUnfinishedSuffix = '.unfertig';

/// Ein Verzeichniseintrag, wie ihn der Scanner braucht.
typedef NasFsEntry = ({String name, bool isDirectory});

/// Dateizugriff für den Scanner (SMB im Betrieb, Map im Test).
abstract interface class NasFs {
  Future<List<NasFsEntry>> list(String path);
  Future<String> readText(String path);
}

// ---------------------------------------------------------------------------
// Namen auswerten

final _episodeRe = RegExp(r'[Ss](\d{1,2})[ ._-]*[Ee](\d{1,3})|\b(\d{1,2})x(\d{2,3})\b');
final _seasonDirRe =
    RegExp(r'^(?:staffel|season|series|s)[ ._-]*(\d{1,2})$|^specials?$', caseSensitive: false);
final _yearRe = RegExp(r'(?:^|[\s(\[._-])((?:19|20)\d{2})(?=$|[\s)\]._-])');
final _junkRe = RegExp(
  r'\b(2160p|1080p|1080i|720p|576p|480p|4k|uhd|hdr10?|bluray|blu-ray|bdrip|brrip|web-?dl|webrip|'
  r'hdtv|dvdrip|remux|x264|x265|h\.?264|h\.?265|hevc|aac|ac3|dts|truehd|atmos|german|'
  r'dubbed|subbed|proper|repack|unrated|internal)\b',
  caseSensitive: false,
);

String _stripExt(String name) {
  final dot = name.lastIndexOf('.');
  return dot > 0 ? name.substring(0, dot) : name;
}

String _tidy(String s) => s
    .replaceAll(RegExp(r'[._]+'), ' ')
    .replaceAll(RegExp(r'[\[(]\s*[\])]'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .replaceAll(RegExp(r'^[\s\-–]+|[\s\-–(\[]+$'), '')
    .trim();

/// `Der.Film.2019.German.1080p.BluRay.x264.mkv` → (`Der Film`, 2019).
({String title, int? year}) cleanTitle(String fileOrFolder, {bool hasExtension = true}) {
  var s = hasExtension ? _stripExt(fileOrFolder) : fileOrFolder;
  int? year;
  // Letzte Jahreszahl zählt („Blade Runner 2049 (2017)“).
  final y = _yearRe.allMatches(s).where((m) => m.start > 0).lastOrNull;
  if (y != null) {
    year = int.parse(y.group(1)!);
    s = s.substring(0, y.start);
  }
  final junk = _junkRe.firstMatch(s);
  if (junk != null && junk.start > 0) s = s.substring(0, junk.start);
  s = _tidy(s);
  return (title: s.isEmpty ? _tidy(hasExtension ? _stripExt(fileOrFolder) : fileOrFolder) : s, year: year);
}

/// Staffel/Folge aus einem Dateinamen (`S01E02`, `1x02`), sonst `null`.
({int season, int episode, int start, int end})? parseEpisode(String name) {
  final m = _episodeRe.firstMatch(name);
  if (m == null) return null;
  final s = int.parse(m.group(1) ?? m.group(3)!);
  final e = int.parse(m.group(2) ?? m.group(4)!);
  return (season: s, episode: e, start: m.start, end: m.end);
}

bool _isSeasonDir(String name) => _seasonDirRe.hasMatch(name.trim());

// ---------------------------------------------------------------------------
// NFO

class _Nfo {
  _Nfo(this.root);
  final XmlElement root;

  String? text(String tag) {
    final v = root.getElement(tag)?.innerText.trim();
    return v == null || v.isEmpty ? null : v;
  }

  int? integer(String tag) => int.tryParse(text(tag) ?? '');

  double? get rating {
    final direct = double.tryParse(text('rating') ?? '');
    if (direct != null && direct > 0) return direct;
    final value = root.getElement('ratings')?.findAllElements('value').firstOrNull?.innerText;
    return double.tryParse(value ?? '');
  }

  String? get genres {
    final g = root.findElements('genre').map((e) => e.innerText.trim()).where((s) => s.isNotEmpty);
    return g.isEmpty ? null : g.join(', ');
  }

  int? get year =>
      integer('year') ?? int.tryParse((text('premiered') ?? text('aired') ?? '').split('-').first);

  static _Nfo? parse(String? xml, String rootTag) {
    if (xml == null) return null;
    final start = xml.indexOf('<$rootTag');
    final end = xml.lastIndexOf('</$rootTag>');
    if (start < 0 || end < 0) return null;
    try {
      return _Nfo(XmlDocument.parse(xml.substring(start, end + rootTag.length + 3)).rootElement);
    } catch (_) {
      return null;
    }
  }
}

// ---------------------------------------------------------------------------
// Scanner

class NasScanner {
  NasScanner(this.fs, {this.onProgress, this.maxDepth = 8, this.skipFolders = const {}});

  /// Ordner (Pfad ab der Freigabe, klein geschrieben), die nicht eingelesen werden,
  /// z. B. der Aufnahmen-Ordner: Aufnahmen gehören nicht zu den Filmen.
  final Set<String> skipFolders;

  final NasFs fs;
  final void Function(int videosFound, String currentFolder)? onProgress;
  final int maxDepth;

  int _found = 0;

  static bool _hidden(String n) {
    final l = n.toLowerCase();
    return n.startsWith('.') || n.startsWith('@') || n.startsWith('#') ||
        n == r'$RECYCLE.BIN' || n == 'System Volume Information' ||
        l == 'extrafanart' || l == 'extras' || l == 'trailers' || l == 'sample';
  }

  static String _join(String dir, String name) => dir.isEmpty ? name : '$dir/$name';

  static String _parent(String path) {
    final i = path.lastIndexOf('/');
    return i < 0 ? '' : path.substring(0, i);
  }

  static String _base(String path) => path.substring(path.lastIndexOf('/') + 1);

  Future<String?> _read(String path) async {
    try {
      return await fs.readText(path);
    } catch (_) {
      return null;
    }
  }

  Future<NasLibrary> scan([String root = '']) async {
    final dirs = <String, List<NasFsEntry>>{};
    await _walk(root, 0, dirs);

    final movies = <NasMovie>[];
    final showEpisodes = <String, List<(String, int, int)>>{};
    final showNames = <String, String>{}; // Schlüssel → Serienname aus Dateiname

    for (final MapEntry(key: dir, value: entries) in dirs.entries) {
      final videos = entries.where((e) => !e.isDirectory && isNasVideo(e.name)).toList();
      for (final v in videos) {
        final path = _join(dir, v.name);
        final ep = parseEpisode(v.name);
        if (ep != null) {
          final showFolder = _isSeasonDir(_base(dir)) ? _parent(dir) : dir;
          var key = showFolder;
          if (showFolder == root) {
            // Folgen direkt im Hauptordner: Serie über den Dateinamen erkennen.
            final name = cleanTitle(v.name.substring(0, ep.start)).title;
            key = '$root\u0000$name';
            showNames[key] = name;
          }
          showEpisodes.putIfAbsent(key, () => []).add((path, ep.season, ep.episode));
        } else {
          movies.add(await _movie(dir, entries, v.name, single: videos.length == 1));
        }
      }
    }

    final shows = <NasShow>[
      for (final MapEntry(key: key, value: eps) in showEpisodes.entries)
        await _show(key, eps, dirs, showNames[key]),
    ];

    int byTitle(String a, String b) => a.toLowerCase().compareTo(b.toLowerCase());
    movies.sort((a, b) => byTitle(a.title, b.title));
    shows.sort((a, b) => byTitle(a.title, b.title));
    return NasLibrary(scannedAt: DateTime.now(), movies: movies, shows: shows);
  }

  Future<void> _walk(String dir, int depth, Map<String, List<NasFsEntry>> out) async {
    final entries = (await fs.list(dir)).where((e) => !_hidden(e.name)).toList();
    out[dir] = entries;
    _found += entries.where((e) => !e.isDirectory && isNasVideo(e.name)).length;
    onProgress?.call(_found, dir);
    if (depth >= maxDepth) return;
    for (final e in entries.where((e) => e.isDirectory)) {
      if (skipFolders.contains(_join(dir, e.name).toLowerCase())) continue;
      try {
        await _walk(_join(dir, e.name), depth + 1, out);
      } catch (_) {
        // Ordner ohne Leserechte überspringen.
      }
    }
  }

  /// Erstes vorhandenes Bild aus [candidates] (Name ohne Endung, Groß/Klein egal).
  static String? _image(String dir, List<NasFsEntry> entries, List<String> candidates) {
    final byLower = {
      for (final e in entries.where((e) => !e.isDirectory)) e.name.toLowerCase(): e.name,
    };
    for (final c in candidates) {
      for (final ext in const ['jpg', 'jpeg', 'png', 'webp']) {
        final hit = byLower['${c.toLowerCase()}.$ext'];
        if (hit != null) return _join(dir, hit);
      }
    }
    return null;
  }

  static String? _file(String dir, List<NasFsEntry> entries, String name) {
    for (final e in entries) {
      if (!e.isDirectory && e.name.toLowerCase() == name.toLowerCase()) return _join(dir, e.name);
    }
    return null;
  }

  static String _marked(String title, String dir, List<NasFsEntry> entries, String file) =>
      _file(dir, entries, '$file$nasUnfinishedSuffix') == null ? title : '$title (unvollständig)';

  Future<NasMovie> _movie(String dir, List<NasFsEntry> entries, String file,
      {required bool single}) async {
    final base = _stripExt(file);
    final nfoPath =
        _file(dir, entries, '$base.nfo') ?? (single ? _file(dir, entries, 'movie.nfo') : null);
    final nfo = _Nfo.parse(nfoPath == null ? null : await _read(nfoPath), 'movie');
    // Ein Film pro Ordner: der Ordnername ist oft sauberer (`Film (2020)/xyz.mkv`).
    final fromName = cleanTitle(file);
    final fromDir = single && dir.isNotEmpty ? cleanTitle(_base(dir)) : null;
    final guess = fromDir != null && fromDir.year != null && fromName.year == null ? fromDir : fromName;
    return NasMovie(
      title: _marked(nfo?.text('title') ?? guess.title, dir, entries, file),
      path: _join(dir, file),
      year: nfo?.year ?? guess.year,
      plot: nfo?.text('plot') ?? nfo?.text('outline'),
      rating: nfo?.rating,
      genre: nfo?.genres,
      runtime: nfo?.integer('runtime'),
      director: nfo?.text('director'),
      poster: _image(dir, entries, ['$base-poster', base, if (single) ...['poster', 'folder', 'cover']]),
      fanart: _image(dir, entries, ['$base-fanart', if (single) ...['fanart', 'backdrop']]),
    );
  }

  Future<NasShow> _show(
    String key,
    List<(String, int, int)> eps,
    Map<String, List<NasFsEntry>> dirs,
    String? nameFromFile,
  ) async {
    final folder = key.split('\u0000').first;
    final rootLevel = nameFromFile != null;
    final entries = dirs[folder] ?? const <NasFsEntry>[];
    final nfoPath = rootLevel ? null : _file(folder, entries, 'tvshow.nfo');
    final nfo = _Nfo.parse(nfoPath == null ? null : await _read(nfoPath), 'tvshow');
    final guess = cleanTitle(nameFromFile ?? _base(folder));

    final episodes = <NasEpisode>[];
    final seasonPosters = <int, String>{};
    for (final (path, season, number) in eps) {
      final dir = _parent(path);
      final dirEntries = dirs[dir] ?? const <NasFsEntry>[];
      final file = _base(path);
      final base = _stripExt(file);
      final epNfoPath = _file(dir, dirEntries, '$base.nfo');
      final epNfo = _Nfo.parse(epNfoPath == null ? null : await _read(epNfoPath), 'episodedetails');
      final parsed = parseEpisode(base)!;
      final rest = cleanTitle(base.substring(parsed.end), hasExtension: false).title;
      episodes.add(NasEpisode(
        season: epNfo?.integer('season') ?? season,
        episode: epNfo?.integer('episode') ?? number,
        title: _marked(
            epNfo?.text('title') ?? (rest.isEmpty ? 'Folge $number' : rest), dir, dirEntries, file),
        path: path,
        plot: epNfo?.text('plot'),
        runtime: epNfo?.integer('runtime'),
        thumb: _image(dir, dirEntries, ['$base-thumb', base]),
      ));
      if (!rootLevel && !seasonPosters.containsKey(season)) {
        final two = season.toString().padLeft(2, '0');
        final p = _image(folder, entries, ['season$two-poster', 'season$season-poster']) ??
            (dir != folder ? _image(dir, dirEntries, ['poster', 'folder', 'cover']) : null);
        if (p != null) seasonPosters[season] = p;
      }
    }
    episodes.sort((a, b) => a.season != b.season ? a.season - b.season : a.episode - b.episode);

    return NasShow(
      title: nfo?.text('title') ?? guess.title,
      folder: folder,
      episodes: episodes,
      year: nfo?.year ?? guess.year,
      plot: nfo?.text('plot'),
      rating: nfo?.rating,
      genre: nfo?.genres,
      poster: rootLevel ? null : _image(folder, entries, ['poster', 'folder', 'cover', 'show']),
      fanart: rootLevel ? null : _image(folder, entries, ['fanart', 'backdrop', 'background']),
      seasonPosters: seasonPosters,
    );
  }
}

String encodeLibrary(NasLibrary l) => jsonEncode(l.toJson());
NasLibrary decodeLibrary(String s) => NasLibrary.fromJson(_map(jsonDecode(s)));
