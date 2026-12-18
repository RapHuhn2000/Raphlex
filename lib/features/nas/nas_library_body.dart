import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../downloads/download_manager.dart';
import '../../ui/nav.dart';
import '../../ui/theme/raphlex_theme.dart';
import '../../ui/widgets/common.dart';
import '../../ui/widgets/filter_field.dart';
import '../../ui/widgets/poster_grid.dart';
import 'nas_library_screen.dart';
import 'nas_library.dart';
import 'nas_library_store.dart';
import 'nas_server.dart';
import 'nas_service.dart';

/// Filme oder Serien einer NAS-Freigabe als Cover-Gitter, zum Einbetten in
/// die Downloads-Seite (die Reiter Filme/Serien wählt dort die Seite selbst).
class NasLibraryBody extends ConsumerStatefulWidget {
  const NasLibraryBody({super.key, required this.server, required this.shows});

  final NasServer server;

  /// `true` zeigt die Serien, sonst die Filme.
  final bool shows;

  @override
  ConsumerState<NasLibraryBody> createState() => _NasLibraryBodyState();
}

class _NasLibraryBodyState extends ConsumerState<NasLibraryBody> {
  String _query = '';
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    // Beim Öffnen und danach alle 3 Minuten prüfen, ob die Mediathek neu eingelesen werden muss.
    Future.microtask(_autoRefresh);
    _timer = Timer.periodic(const Duration(seconds: 45), (_) => _autoRefresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _autoRefresh() async {
    if (!mounted) return;
    final ctl = ref.read(nasScanProvider.notifier);
    if (ctl.isScanning(widget.server.id)) return;
    final lib = await ref.read(nasLibraryProvider(widget.server.id).future);
    if (!mounted) return;
    final stale = lib == null || DateTime.now().difference(lib.scannedAt) > const Duration(minutes: 10);
    if (stale) {
      await ctl.scan(widget.server);
      _signature = await _folderSignature();
      return;
    }
    // Sonst nur nachsehen, ob in den Film-/Serienordnern etwas dazugekommen oder weg ist
    // (z. B. am PC ins NAS kopiert). Nur dann wird neu eingelesen.
    final now = await _folderSignature();
    if (!mounted || now == null) return;
    if (_signature != null && now != _signature) await ctl.scan(widget.server);
    _signature = now;
  }

  String? _signature;

  /// Namen im Film- und Serienordner (bei Serien eine Ebene tiefer, also Staffelordner).
  /// `null`, wenn das NAS gerade nicht erreichbar ist.
  Future<String?> _folderSignature() async {
    try {
      final dl = ref.read(downloadsProvider.notifier);
      final fs = SmbNasFs(await ref.read(nasServiceProvider).pool(widget.server));
      String clean(String s) => s.replaceAll('\\', '/').replaceAll(RegExp(r'^/+|/+$'), '');
      final buf = StringBuffer();
      Future<List<NasFsEntry>> ls(String dir) async {
        try {
          final l = await fs.list(dir);
          l.sort((a, b) => a.name.compareTo(b.name));
          buf.write('$dir:${l.map((e) => '${e.name}${e.isDirectory ? '/' : ''}').join('|')};');
          return l;
        } catch (_) {
          return const [];
        }
      }

      final movies = clean(dl.nasMovieFolder);
      final series = clean(dl.nasSeriesFolder);
      await ls(movies);
      for (final s in await ls(series)) {
        if (!s.isDirectory) continue;
        final dir = series.isEmpty ? s.name : '$series/${s.name}';
        for (final c in await ls(dir)) {
          if (c.isDirectory) await ls('$dir/${c.name}');
        }
      }
      return buf.toString();
    } catch (_) {
      return null;
    }
  }

  Future<void> _scan() async {
    final lib = await ref.read(nasScanProvider.notifier).scan(widget.server);
    if (!mounted || lib == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Eingelesen: ${lib.movies.length} Filme, ${lib.shows.length} Serien')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.server;
    final libAsync = ref.watch(nasLibraryProvider(s.id));
    final progress = ref.watch(nasScanProvider)[s.id];
    final scanning = progress != null && progress.error == null;
    final url = ref.watch(nasUrlProvider).value;
    final lib = libAsync.value;

    if (libAsync.isLoading || url == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (lib == null) {
      if (scanning) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 16),
              Text('Lese ein … ${progress.found} Videos',
                  style: const TextStyle(color: RaphlexColors.textSecondary)),
            ],
          ),
        );
      }
      return MessageView(
        icon: Icons.video_library_outlined,
        message: progress?.error ??
            'Die Mediathek wurde noch nicht eingelesen.\n'
                'Raphlex durchsucht dabei alle Ordner der Freigabe nach Filmen und Serien.',
        action: FilledButton.icon(
          autofocus: true,
          onPressed: _scan,
          icon: const Icon(Icons.travel_explore_rounded),
          label: const Text('Jetzt einlesen'),
        ),
      );
    }

    bool hit(String title, int? year, String? genre) =>
        matchesFilter('$title ${year ?? ''} ${genre ?? ''}', _query);
    final shows = lib.shows.where((x) => hit(x.title, x.year, x.genre)).toList();
    final movies = lib.movies.where((x) => hit(x.title, x.year, x.genre)).toList();
    final items = widget.shows
        ? [
            for (final show in shows)
              PosterData(
                title: show.title,
                image: show.poster == null ? null : url(s.id, show.poster!),
                rating: show.rating,
              ),
          ]
        : [
            for (final m in movies)
              PosterData(
                title: m.title,
                image: m.poster == null ? null : url(s.id, m.poster!),
                rating: m.rating,
              ),
          ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Row(
            children: [
              Expanded(
                child: FilterField(
                  hint: widget.shows ? 'Serien durchsuchen …' : 'Filme durchsuchen …',
                  width: double.infinity,
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'Neu einlesen',
                icon: scanning
                    ? const SizedBox(
                        width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.sync_rounded),
                onPressed: scanning ? null : _scan,
              ),
            ],
          ),
        ),
        Expanded(
          child: items.isEmpty
              ? MessageView(
                  icon: widget.shows ? Icons.tv_off_rounded : Icons.movie_filter_outlined,
                  message: _query.trim().isNotEmpty
                      ? 'Keine Treffer.'
                      : widget.shows
                          ? 'Keine Serien gefunden.\nFolgen werden an Namen wie „S01E02“ erkannt.'
                          : 'Keine Filme gefunden.',
                )
              : PosterGrid(
                  items: items,
                  autofocusFirst: false,
                  onPressed: (i) => pushPage(
                    context,
                    widget.shows
                        ? NasShowScreen(server: s, show: shows[i])
                        : NasMovieScreen(server: s, movie: movies[i]),
                  ),
                ),
        ),
      ],
    );
  }
}
