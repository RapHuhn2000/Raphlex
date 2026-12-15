import 'package:dart_smb2/dart_smb2.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/db/tables.dart';
import '../../ui/nav.dart';
import '../../ui/theme/raphlex_theme.dart';
import '../../ui/widgets/common.dart';
import '../../ui/widgets/focusable.dart';
import '../../ui/widgets/hub_chip.dart';
import '../player/play_item.dart';
import '../player/player_screen.dart';
import 'nas_library_screen.dart';
import 'nas_server.dart';
import 'nas_service.dart';
import '../../ui/widgets/tv_text_gate.dart';

/// Liste der eingerichteten NAS-Freigaben.
class NasScreen extends ConsumerWidget {
  const NasScreen({super.key});

  Future<void> _confirmRemove(BuildContext context, WidgetRef ref, NasServer s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('NAS entfernen?'),
        content: Text('„${s.label}“ wird aus der App entfernt. Dateien auf dem NAS bleiben unberührt.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Abbrechen')),
          FilledButton(
              autofocus: true, onPressed: () => Navigator.pop(ctx, true), child: const Text('Entfernen')),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(nasServiceProvider).forget(s.id);
    await ref.read(nasServersProvider.notifier).remove(s.id);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final servers = ref.watch(nasServersProvider);
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PageHeader(title: 'NAS', actions: [
              FilledButton.icon(
                autofocus: servers.isEmpty,
                onPressed: () => showNasEditor(context, ref),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Hinzufügen'),
              ),
            ]),
            Expanded(
              child: servers.isEmpty
                  ? const MessageView(
                      icon: Icons.dns_outlined,
                      message: 'Noch kein NAS eingerichtet.\n'
                          'Über „Hinzufügen“ eine SMB-Freigabe (z. B. \\\\192.168.1.10\\Filme) eintragen '
                          'und Videos direkt vom NAS abspielen.',
                    )
                  : FocusTraversalGroup(
                      child: ListView.separated(
                        padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                        itemCount: servers.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 12),
                        itemBuilder: (context, i) {
                          final s = servers[i];
                          return NasRow(
                            icon: Icons.dns_rounded,
                            title: s.label,
                            subtitle: '\\\\${s.host}\\${s.share}${s.user.isNotEmpty ? ' · ${s.user}' : ''}',
                            autofocus: i == 0,
                            onPressed: () => pushPage(context, NasLibraryScreen(server: s)),
                            actions: [
                              NasRoundAction(
                                  icon: Icons.folder_open_rounded,
                                  label: 'Ordner durchsuchen',
                                  onPressed: () => pushPage(context, NasFolderScreen(server: s, path: ''))),
                              NasRoundAction(
                                  icon: Icons.edit_outlined,
                                  label: 'Bearbeiten',
                                  onPressed: () => showNasEditor(context, ref, existing: s)),
                              NasRoundAction(
                                  icon: Icons.delete_outline_rounded,
                                  label: 'Entfernen',
                                  onPressed: () => _confirmRemove(context, ref, s)),
                            ],
                          );
                        },
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Inhalt eines Ordners auf der Freigabe.
class NasFolderScreen extends ConsumerStatefulWidget {
  const NasFolderScreen({super.key, required this.server, required this.path});

  final NasServer server;
  final String path;

  @override
  ConsumerState<NasFolderScreen> createState() => _NasFolderScreenState();
}

class _NasFolderScreenState extends ConsumerState<NasFolderScreen> {
  late Future<List<Smb2DirEntry>> _entries = _load();

  Future<List<Smb2DirEntry>> _load() =>
      ref.read(nasServiceProvider).list(widget.server, widget.path);

  String _join(String name) => widget.path.isEmpty ? name : '${widget.path}/$name';

  Future<void> _play(List<Smb2DirEntry> videos, int index) async {
    final service = ref.read(nasServiceProvider);
    try {
      final items = <PlayItem>[];
      for (final v in videos) {
        final path = _join(v.name);
        final dot = v.name.lastIndexOf('.');
        items.add(PlayItem(
          url: await service.streamUrl(widget.server, path),
          title: dot > 0 ? v.name.substring(0, dot) : v.name,
          subtitle: widget.server.label,
          kind: ContentKind.nas,
          itemId: 'nas:${widget.server.id}/$path',
          extension: dot > 0 ? v.name.substring(dot + 1) : 'mkv',
        ));
      }
      if (!mounted) return;
      await pushPage(context, PlayerScreen(queue: PlayQueue(items, index)));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(nasErrorText(e))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.path.isEmpty ? widget.server.label : widget.path.split('/').last;
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PageHeader(title: title, actions: [
              IconButton(
                tooltip: 'Aktualisieren',
                icon: const Icon(Icons.refresh_rounded),
                onPressed: () => setState(() => _entries = _load()),
              ),
            ]),
            Expanded(
              child: FutureBuilder<List<Smb2DirEntry>>(
                future: _entries,
                builder: (context, snap) {
                  if (snap.hasError) {
                    return MessageView(
                      icon: Icons.cloud_off_rounded,
                      message: nasErrorText(snap.error!),
                      action: FilledButton(
                        autofocus: true,
                        onPressed: () => setState(() => _entries = _load()),
                        child: const Text('Erneut versuchen'),
                      ),
                    );
                  }
                  if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                  final entries = snap.data!;
                  if (entries.isEmpty) {
                    return const MessageView(
                      icon: Icons.folder_off_outlined,
                      message: 'Keine Ordner oder Videos gefunden.',
                    );
                  }
                  final videos = entries.where((e) => !e.isDirectory).toList();
                  return FocusTraversalGroup(
                    child: ListView.separated(
                      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                      itemCount: entries.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, i) {
                        final e = entries[i];
                        return NasRow(
                          icon: e.isDirectory ? Icons.folder_rounded : Icons.movie_rounded,
                          iconColor: e.isDirectory ? RaphlexColors.violet : RaphlexColors.accent,
                          title: e.name,
                          subtitle: e.isDirectory
                              ? 'Ordner'
                              : '${formatBytes(e.size)} · ${formatDate(e.stat.modified)}',
                          autofocus: i == 0,
                          onPressed: e.isDirectory
                              ? () => pushPage(
                                  context, NasFolderScreen(server: widget.server, path: _join(e.name)))
                              : () => _play(videos, videos.indexOf(e)),
                          actions: [
                            if (!e.isDirectory)
                              NasRoundAction(
                                icon: Icons.play_arrow_rounded,
                                label: 'Abspielen',
                                onPressed: () => _play(videos, videos.indexOf(e)),
                              ),
                          ],
                        );
                      },
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Dialog zum Anlegen/Bearbeiten einer Freigabe. Prüft die Verbindung vor dem
/// Speichern; ist keine Freigabe angegeben, werden die vorhandenen angeboten.
Future<void> showNasEditor(BuildContext context, WidgetRef ref, {NasServer? existing}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _NasEditor(existing: existing),
  );
}

class _NasEditor extends ConsumerStatefulWidget {
  const _NasEditor({this.existing});

  final NasServer? existing;

  @override
  ConsumerState<_NasEditor> createState() => _NasEditorState();
}

class _NasEditorState extends ConsumerState<_NasEditor> {
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late final _address = TextEditingController(
      text: widget.existing == null ? '' : '\\\\${widget.existing!.host}\\${widget.existing!.share}');
  late final _user = TextEditingController(text: widget.existing?.user ?? '');
  late final _password = TextEditingController(text: widget.existing?.password ?? '');
  bool _busy = false;
  String? _error;
  List<String>? _shares;
  String? _host;
  bool _searching = false;
  List<String>? _found;

  Future<void> _search() async {
    setState(() {
      _searching = true;
      _error = null;
    });
    final hosts = await findSmbHosts();
    if (!mounted) return;
    setState(() {
      _searching = false;
      _found = hosts;
      if (hosts.isEmpty) {
        _error = 'Kein NAS gefunden. Bitte die Adresse selbst eintragen '
            'und prüfen, dass Handy und NAS im selben WLAN sind.';
      }
    });
  }

  @override
  void dispose() {
    for (final c in [_name, _address, _user, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save([String? pickedShare]) async {
    final parsed = NasServer.parseAddress(_address.text);
    if (parsed == null) {
      setState(() => _error = 'Bitte die Adresse des NAS eingeben, z. B. \\\\192.168.1.10\\Filme');
      return;
    }
    final share = pickedShare ?? parsed.share;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (share.isEmpty) {
        // Keine Freigabe angegeben: vorhandene Freigaben zur Auswahl anbieten.
        final shares = await Smb2Pool.listSharesOn(
          host: parsed.host,
          user: _user.text.trim().isEmpty ? null : _user.text.trim(),
          password: _password.text.isEmpty ? null : _password.text,
        );
        if (!mounted) return;
        final names = shares
            .where((s) => !s.name.endsWith(r'$'))
            .map((s) => s.name)
            .toList();
        setState(() {
          _busy = false;
          _host = parsed.host;
          _shares = names;
          if (names.isEmpty) _error = 'Keine Freigaben gefunden.';
        });
        return;
      }
      final server = NasServer(
        id: widget.existing?.id ?? DateTime.now().microsecondsSinceEpoch.toRadixString(36),
        name: _name.text.trim(),
        host: parsed.host,
        share: share,
        user: _user.text.trim(),
        password: _password.text,
        domain: widget.existing?.domain ?? '',
      );
      final service = ref.read(nasServiceProvider);
      await service.forget(server.id);
      await service.list(server, ''); // Verbindung testen
      await ref.read(nasServersProvider.notifier).upsert(server);
      if (mounted) Navigator.pop(context);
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
    final shares = _shares;
    return AlertDialog(
      title: Text(widget.existing == null ? 'NAS hinzufügen' : 'NAS bearbeiten'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TvTextGate(autofocus: true, child: TextField(
                controller: _address,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Adresse',
                  hintText: '192.168.1.10/Filme',
                  helperText: 'IP oder Name des NAS, optional mit Freigabe',
                ),
              )),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: _busy || _searching ? null : _search,
                  icon: _searching
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.travel_explore_rounded),
                  label: Text(_searching ? 'Suche läuft …' : 'Im Netzwerk suchen'),
                ),
              ),
              if (_found != null && _found!.isNotEmpty) ...[
                const SizedBox(height: 8),
                const Text('Gefunden – antippen zum Übernehmen:',
                    style: TextStyle(color: RaphlexColors.textSecondary)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final h in _found!)
                      HubChip(
                        icon: Icons.dns_rounded,
                        label: h,
                        selected: false,
                        onPressed: () => setState(() {
                          _address.text = h;
                          _error = null;
                        }),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              TvTextGate(child: TextField(
                controller: _user,
                decoration: const InputDecoration(labelText: 'Benutzername (optional)'),
              )),
              const SizedBox(height: 12),
              TvTextGate(child: TextField(
                controller: _password,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Passwort (optional)'),
              )),
              const SizedBox(height: 12),
              TvTextGate(child: TextField(
                controller: _name,
                decoration: const InputDecoration(
                  labelText: 'Anzeigename (optional)',
                  hintText: 'z. B. Wohnzimmer-NAS',
                ),
                onSubmitted: (_) => _busy ? null : _save(),
              )),
              if (shares != null && shares.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text('Freigabe auf $_host wählen:',
                    style: const TextStyle(color: RaphlexColors.textSecondary)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final s in shares)
                      HubChip(
                        icon: Icons.folder_shared_rounded,
                        label: s,
                        selected: false,
                        onPressed: _busy
                            ? null
                            : () {
                                _address.text = '\\\\$_host\\$s';
                                _save(s);
                              },
                      ),
                  ],
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 16),
                Text(_error!, style: const TextStyle(color: RaphlexColors.accentSoft)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Abbrechen')),
        FilledButton(
          onPressed: _busy ? null : () => _save(),
          child: _busy
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Verbinden & speichern'),
        ),
      ],
    );
  }
}

/// Zeile in den NAS-Listen (D-Pad-fokussierbar).
class NasRow extends StatelessWidget {
  const NasRow({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onPressed,
    this.actions = const [],
    this.iconColor,
    this.autofocus = false,
  });

  final IconData icon;
  final Color? iconColor;
  final String title;
  final String subtitle;
  final VoidCallback onPressed;
  final List<Widget> actions;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    return Focusable(
      autofocus: autofocus,
      focusScale: 1.02,
      borderRadius: BorderRadius.circular(16),
      onPressed: onPressed,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: RaphlexColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
        ),
        child: Row(
          children: [
            Icon(icon, size: 30, color: iconColor ?? RaphlexColors.accent),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: RaphlexColors.textSecondary, fontSize: 13)),
                ],
              ),
            ),
            for (final a in actions) ...[const SizedBox(width: 8), a],
          ],
        ),
      ),
    );
  }
}

class NasRoundAction extends StatelessWidget {
  const NasRoundAction({super.key, required this.icon, required this.label, required this.onPressed});

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: label,
        child: Focusable(
          borderRadius: BorderRadius.circular(24),
          focusScale: 1.12,
          onPressed: onPressed,
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.08),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 22),
          ),
        ),
      );
}
