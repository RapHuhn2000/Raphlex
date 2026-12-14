import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/providers.dart';
import '../../ui/theme/raphlex_theme.dart';
import '../../ui/widgets/focusable.dart';
import '../nas/nas_server.dart';
import '../remote/remote_control.dart' show localAddresses;
import 'favorites_share.dart';
import 'favorites_sync.dart';
import 'favorites_transfer.dart';
import '../../ui/widgets/tv_text_gate.dart';

/// Dialog „Für anderes Gerät freigeben“: läuft, solange er offen ist.
Future<void> showShareFavoritesDialog(BuildContext context, int profileId) {
  return showDialog<void>(
    context: context,
    builder: (_) => _ShareDialog(profileId: profileId),
  );
}

class _ShareDialog extends ConsumerStatefulWidget {
  const _ShareDialog({required this.profileId});
  final int profileId;

  @override
  ConsumerState<_ShareDialog> createState() => _ShareDialogState();
}

class _ShareDialogState extends ConsumerState<_ShareDialog> {
  FavoritesShareServer? _server;
  List<String> _addresses = const [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    final db = ref.read(databaseProvider);
    try {
      final profile = await db.profileById(widget.profileId);
      final host = Platform.localHostname;
      final server = await FavoritesShareServer.start(
        name: '${host.isEmpty ? 'Raphlex' : host} · ${profile?.name ?? 'Profil'}',
        load: () => buildFavoritesBackup(db, widget.profileId),
      );
      final addresses = await localAddresses();
      if (!mounted) {
        await server.stop();
        return;
      }
      setState(() {
        _server = server;
        _addresses = addresses;
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'Freigabe konnte nicht starten: $e');
    }
  }

  @override
  void dispose() {
    _server?.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = _server;
    return AlertDialog(
      title: const Text('Favoriten freigeben'),
      content: SizedBox(
        width: 460,
        child: _error != null
            ? Text(_error!)
            : s == null
            ? const SizedBox(height: 80, child: Center(child: CircularProgressIndicator()))
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Auf dem anderen Gerät: Favoriten, dann „Von anderem Gerät holen“ '
                    'und dieses Gerät auswählen. Dieses Fenster so lange offen lassen.',
                  ),
                  const SizedBox(height: 16),
                  Text(s.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Text('PIN  ', style: TextStyle(color: RaphlexColors.textSecondary)),
                      Text(
                        s.pin,
                        style: const TextStyle(
                          fontSize: 34,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 6,
                        ),
                      ),
                    ],
                  ),
                  if (_addresses.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Falls das Gerät nicht gefunden wird, von Hand eingeben: '
                      '${_addresses.first}:${s.port}',
                      style: const TextStyle(color: RaphlexColors.textSecondary),
                    ),
                  ],
                ],
              ),
      ),
      actions: [
        FilledButton(
          autofocus: true,
          onPressed: () => Navigator.pop(context),
          child: const Text('Fertig'),
        ),
      ],
    );
  }
}

/// „Von anderem Gerät holen“: Geräte suchen, PIN eingeben, übernehmen.
/// Liefert das Ergebnis oder null (abgebrochen).
Future<FavoritesImportResult?> fetchFavoritesFromDevice(
  BuildContext context,
  WidgetRef ref,
  int profileId,
) async {
  final device = await showDialog<ShareDevice>(
    context: context,
    builder: (_) => const _DevicePicker(),
  );
  if (device == null || !context.mounted) return null;
  final pin = await _askPin(context, device.name);
  if (pin == null || !context.mounted) return null;
  final backup = await fetchSharedFavorites(device.address, device.port, pin);
  return applyFavoritesBackup(ref.read(databaseProvider), profileId, backup);
}

Future<String?> _askPin(BuildContext context, String deviceName) {
  final c = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('PIN eingeben'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Die PIN steht auf „$deviceName“.'),
          const SizedBox(height: 12),
          TvTextGate(autofocus: true, child: TextField(
            controller: c,
            autofocus: true,
            keyboardType: TextInputType.number,
            maxLength: 4,
            style: const TextStyle(fontSize: 28, letterSpacing: 8),
            onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
          )),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Abbrechen')),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, c.text.trim()),
          child: const Text('Holen'),
        ),
      ],
    ),
  );
}

class _DevicePicker extends StatefulWidget {
  const _DevicePicker();

  @override
  State<_DevicePicker> createState() => _DevicePickerState();
}

class _DevicePickerState extends State<_DevicePicker> {
  List<ShareDevice>? _devices;

  @override
  void initState() {
    super.initState();
    _scan();
  }

  Future<void> _scan() async {
    setState(() => _devices = null);
    List<ShareDevice> found;
    try {
      found = await discoverShareDevices();
    } catch (_) {
      found = const [];
    }
    if (mounted) setState(() => _devices = found);
  }

  Future<void> _manual() async {
    final c = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Adresse eingeben'),
        content: TvTextGate(autofocus: true, child: TextField(
          controller: c,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'z. B. 192.168.178.20:40123'),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        )),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('OK')),
        ],
      ),
    );
    if (text == null || !mounted) return;
    final i = text.lastIndexOf(':');
    final port = i > 0 ? int.tryParse(text.substring(i + 1)) : null;
    if (port == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Bitte Adresse mit Port angeben, z. B. 192.168.178.20:40123')),
      );
      return;
    }
    final host = text.substring(0, i);
    Navigator.pop(context, ShareDevice(host, host, port));
  }

  @override
  Widget build(BuildContext context) {
    final devices = _devices;
    return AlertDialog(
      title: const Text('Von anderem Gerät holen'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Auf dem anderen Gerät unter Favoriten „Für anderes Gerät freigeben“ öffnen. '
              'Beide Geräte müssen im selben WLAN sein.',
              style: TextStyle(color: RaphlexColors.textSecondary),
            ),
            const SizedBox(height: 12),
            if (devices == null)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Row(
                  children: [
                    SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    SizedBox(width: 12),
                    Text('Suche Geräte …'),
                  ],
                ),
              )
            else if (devices.isEmpty)
              const Padding(padding: EdgeInsets.all(16), child: Text('Kein Gerät gefunden.'))
            else
              for (final (i, d) in devices.indexed)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Focusable(
                    autofocus: i == 0,
                    focusScale: 1.02,
                    borderRadius: BorderRadius.circular(12),
                    onPressed: () => Navigator.pop(context, d),
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      color: RaphlexColors.surface,
                      child: Row(
                        children: [
                          const Icon(Icons.devices_rounded),
                          const SizedBox(width: 12),
                          Expanded(child: Text(d.name)),
                          Text(
                            d.address,
                            style: const TextStyle(color: RaphlexColors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _manual, child: const Text('Adresse eingeben')),
        TextButton(onPressed: _scan, child: const Text('Erneut suchen')),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen')),
      ],
    );
  }
}

/// NAS für den automatischen Abgleich wählen (oder ausschalten).
Future<void> chooseFavoritesSyncServer(BuildContext context, WidgetRef ref) async {
  final servers = ref.read(nasServersProvider);
  final current = ref.read(favoritesSyncProvider).serverId;
  if (servers.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Noch kein NAS eingerichtet. Unter Downloads, dann NAS hinzufügen.'),
      ),
    );
    return;
  }
  final choice = await showDialog<String>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: const Text('Favoriten über NAS abgleichen'),
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Text(
            'Alle Geräte mit demselben NAS und demselben Zugang teilen sich die Favoriten. '
            'Die Datei liegt im Ordner Raphlex/Favoriten.',
            style: TextStyle(color: RaphlexColors.textSecondary),
          ),
        ),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(ctx, ''),
          child: Row(
            children: [
              Icon(current == null ? Icons.radio_button_checked : Icons.radio_button_off),
              const SizedBox(width: 12),
              const Text('Aus'),
            ],
          ),
        ),
        for (final s in servers)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, s.id),
            child: Row(
              children: [
                Icon(current == s.id ? Icons.radio_button_checked : Icons.radio_button_off),
                const SizedBox(width: 12),
                Text(s.name),
              ],
            ),
          ),
      ],
    ),
  );
  if (choice == null) return;
  await ref.read(favoritesSyncProvider.notifier).setServer(choice.isEmpty ? null : choice);
}

String favoritesSyncSubtitle(WidgetRef ref) {
  final s = ref.watch(favoritesSyncProvider);
  if (s.serverId == null) return 'Aus · PC, Fire TV und Handy teilen sich automatisch eine Liste';
  final server = ref.watch(nasServersProvider).where((x) => x.id == s.serverId).firstOrNull;
  final name = server?.name ?? 'NAS';
  if (s.running) return 'An · $name · gleicht ab …';
  if (s.error != null) return 'An · $name · Fehler: ${s.error}';
  final what = switch (s.lastOutcome) {
    SyncOutcome.uploaded => 'eigene Änderungen gespeichert',
    SyncOutcome.downloaded => 'Änderungen übernommen',
    SyncOutcome.unchanged => 'aktuell',
    null => 'bereit',
  };
  return 'An · $name · $what';
}
