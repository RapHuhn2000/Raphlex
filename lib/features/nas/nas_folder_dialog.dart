import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../ui/theme/raphlex_theme.dart';
import '../../ui/widgets/hub_chip.dart';
import '../../ui/widgets/tv_text_gate.dart';
import 'nas_server.dart';
import 'nas_service.dart';

/// Zeigt den Ordnerbaum einer NAS-Freigabe: in Ordner hineingehen, zurück,
/// neue Ordner anlegen und den aktuellen Ordner wählen. Liefert den Pfad
/// relativ zur Freigabe (`Raphlex/Filme`, leer = Hauptordner) oder `null`.
Future<String?> pickNasFolder(BuildContext context, NasServer server, {String initial = ''}) =>
    showDialog<String>(
      context: context,
      builder: (_) => NasFolderDialog(server: server, initial: initial),
    );

class NasFolderDialog extends ConsumerStatefulWidget {
  const NasFolderDialog({super.key, required this.server, this.initial = ''});

  final NasServer server;
  final String initial;

  @override
  ConsumerState<NasFolderDialog> createState() => _NasFolderDialogState();
}

class _NasFolderDialogState extends ConsumerState<NasFolderDialog> {
  late String _path = _clean(widget.initial);
  final _newName = TextEditingController();
  List<String>? _folders;
  String? _error;
  bool _busy = false;

  static String _clean(String p) =>
      p.replaceAll('\\', '/').replaceAll(RegExp(r'^/+|/+$'), '');

  String _join(String name) => _path.isEmpty ? name : '$_path/$name';

  @override
  void initState() {
    super.initState();
    Future.microtask(() => _load(fallbackToRoot: true));
  }

  @override
  void dispose() {
    _newName.dispose();
    super.dispose();
  }

  /// Lädt die Unterordner von [_path]. Gibt es den Ordner noch nicht (neuer
  /// Name aus den Einstellungen), geht es zum Hauptordner statt in einen Fehler.
  Future<void> _load({bool fallbackToRoot = false}) async {
    setState(() {
      _folders = null;
      _error = null;
    });
    try {
      final entries = await ref.read(nasServiceProvider).list(widget.server, _path);
      if (!mounted) return;
      setState(() => _folders = [for (final e in entries) if (e.isDirectory) e.name]);
    } catch (e) {
      if (!mounted) return;
      if (fallbackToRoot && _path.isNotEmpty) {
        _path = '';
        return _load();
      }
      setState(() {
        _folders = const [];
        _error = nasErrorText(e);
      });
    }
  }

  void _enter(String path) {
    _path = path;
    _load();
  }

  void _up() {
    final i = _path.lastIndexOf('/');
    _enter(i < 0 ? '' : _path.substring(0, i));
  }

  Future<void> _create() async {
    final name = _clean(_newName.text).replaceAll(RegExp(r'[\\:*?"<>|]+'), ' ').trim();
    if (name.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final pool = await ref.read(nasServiceProvider).pool(widget.server);
      final path = _join(name);
      await pool.mkdir(path, recursive: true);
      if (!mounted) return;
      _newName.clear();
      _busy = false;
      _enter(path);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = nasErrorText(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final folders = _folders;
    return AlertDialog(
      title: const Text('Ordner auf dem NAS'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${widget.server.label}  ›  ${_path.isEmpty ? 'Hauptordner' : _path.replaceAll('/', '  ›  ')}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              if (folders == null)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Center(child: CircularProgressIndicator()),
                )
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (_path.isNotEmpty)
                      HubChip(
                        icon: Icons.arrow_upward_rounded,
                        label: 'Eine Ebene hoch',
                        selected: false,
                        onPressed: _up,
                      ),
                    for (final f in folders)
                      HubChip(
                        icon: Icons.folder_rounded,
                        label: f,
                        selected: false,
                        onPressed: () => _enter(_join(f)),
                      ),
                    if (folders.isEmpty && _error == null)
                      const Text('Keine Unterordner.',
                          style: TextStyle(color: RaphlexColors.textSecondary)),
                  ],
                ),
              const SizedBox(height: 16),
              TvTextGate(
                child: TextField(
                  controller: _newName,
                  decoration: InputDecoration(
                    labelText: 'Neuer Ordner hier',
                    hintText: 'z. B. Filme',
                    suffixIcon: IconButton(
                      tooltip: 'Anlegen',
                      icon: const Icon(Icons.create_new_folder_rounded),
                      onPressed: _busy ? null : _create,
                    ),
                  ),
                  onSubmitted: (_) => _create(),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: const TextStyle(color: RaphlexColors.accentSoft)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen')),
        FilledButton(
          autofocus: true,
          onPressed: () => Navigator.pop(context, _path),
          child: const Text('Diesen Ordner wählen'),
        ),
      ],
    );
  }
}
