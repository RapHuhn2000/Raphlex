import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/db/database.dart';
import '../../state/providers.dart';
import '../../ui/nav.dart';
import '../../ui/theme/raphlex_theme.dart';
import '../../ui/widgets/common.dart';
import '../../ui/widgets/focusable.dart';
import '../../ui/widgets/hub_chip.dart';
import '../../ui/widgets/tv_text_gate.dart';
import '../epg/epg_guide_screen.dart';
import '../nas/nas_service.dart';
import 'recordings.dart';
import 'recordings_screen.dart';

/// Warnt vor einer Aufnahme, wenn auf dem NAS-Ziel wohl zu wenig Platz frei ist.
/// Schätzung: etwa 45 MB pro Minute (HD-Stream mit ca. 6 MBit/s). Lokal wird nicht geprüft.
/// Gibt false zurück, wenn der Nutzer abbricht.
Future<bool> confirmEnoughSpace(BuildContext context, WidgetRef ref, Duration length) async {
  final target = ref.read(recordingsProvider.notifier).target;
  if (target == 'local') return true;
  final free = (await ref.read(nasFreeSpaceProvider(target).future))?.free;
  if (free == null || !context.mounted) return true;
  final need = (length.inSeconds / 60 * 45 * 1024 * 1024).round();
  if (free > need * 1.3) return true;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Wenig Speicher auf dem NAS'),
      content: Text(
        'Frei sind nur noch ${formatBytes(free)}. Die Aufnahme braucht etwa ${formatBytes(need)}.',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Abbrechen')),
        FilledButton(
          autofocus: true,
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Trotzdem aufnehmen'),
        ),
      ],
    ),
  );
  return ok == true;
}

/// Startet sofort eine Aufnahme von [channel]: bis zum Ende der laufenden Sendung
/// ([current], falls bekannt) oder für eine gewählte Dauer.
Future<void> recordNowDialog(
  BuildContext context,
  WidgetRef ref, {
  required LiveChannelRow channel,
  EpgProgramRow? current,
}) async {
  final profileId = ref.read(activeProfileIdProvider);
  if (profileId == null) return;
  final now = DateTime.now();
  final running = current != null && current.start.isBefore(now) && current.stop.isAfter(now);
  final stop = await showDialog<DateTime>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Aufnehmen: ${channel.name}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              if (running)
                HubChip(
                  icon: Icons.fiber_manual_record_rounded,
                  label: '${current.title} (bis ${formatTime(current.stop)})',
                  selected: true,
                  big: true,
                  autofocus: true,
                  onPressed: () => Navigator.pop(ctx, current.stop),
                ),
              for (final (label, d) in const [
                ('30 Minuten', Duration(minutes: 30)),
                ('1 Stunde', Duration(hours: 1)),
                ('2 Stunden', Duration(hours: 2)),
                ('3 Stunden', Duration(hours: 3)),
              ])
                HubChip(
                  icon: Icons.timer_outlined,
                  label: label,
                  selected: false,
                  big: true,
                  autofocus: !running && d.inMinutes == 30,
                  onPressed: () => Navigator.pop(ctx, now.add(d)),
                ),
            ],
          ),
          const SizedBox(height: 14),
          const Text(
            'Die Aufnahme startet sofort. Gerät und App müssen dabei laufen.',
            style: TextStyle(color: RaphlexColors.textSecondary, fontSize: 13),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Abbrechen')),
      ],
    ),
  );
  if (stop == null || !context.mounted) return;
  if (!await confirmEnoughSpace(context, ref, stop.difference(now)) || !context.mounted) return;
  final ctrl = ref.read(recordingsProvider.notifier);
  final title = running ? current.title : '${channel.name} (Live)';
  final added = ctrl.schedule(
    profileId: profileId,
    streamId: channel.streamId,
    channelName: channel.name,
    title: title,
    start: now,
    stop: stop,
    poster: channel.icon,
  );
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(added
        ? 'Aufnahme läuft: $title (bis ${formatTime(stop)}), Ziel: ${recordingTargetLabel(ref, ctrl.target)}'
        : 'Diese Aufnahme gibt es schon.'),
  ));
}

/// Menü „Neue Aufnahme“: sofort einen Sender aufnehmen oder eine Sendung im TV-Guide aussuchen.
Future<void> newRecordingMenu(BuildContext context, WidgetRef ref) async {
  final choice = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Neue Aufnahme'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HubChip(
            icon: Icons.fiber_manual_record_rounded,
            label: 'Jetzt aufnehmen (Sender wählen)',
            selected: true,
            big: true,
            autofocus: true,
            onPressed: () => Navigator.pop(ctx, 'now'),
          ),
          const SizedBox(height: 10),
          HubChip(
            icon: Icons.calendar_month_rounded,
            label: 'Sendung im TV-Guide aussuchen',
            selected: false,
            big: true,
            onPressed: () => Navigator.pop(ctx, 'guide'),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Abbrechen')),
      ],
    ),
  );
  if (choice == null || !context.mounted) return;
  if (choice == 'guide') {
    await pushPage(context, const EpgGuideScreen());
    return;
  }
  final channel = await showDialog<LiveChannelRow>(
    context: context,
    builder: (_) => const _ChannelPicker(),
  );
  if (channel == null || !context.mounted) return;
  final profileId = ref.read(activeProfileIdProvider);
  EpgProgramRow? current;
  final epgId = channel.epgChannelId;
  if (profileId != null && epgId != null) {
    final map = await ref.read(databaseProvider).nowNext(profileId, [epgId]);
    current = map[epgId]?.firstOrNull;
  }
  if (!context.mounted) return;
  await recordNowDialog(context, ref, channel: channel, current: current);
}

class _ChannelPicker extends ConsumerStatefulWidget {
  const _ChannelPicker();

  @override
  ConsumerState<_ChannelPicker> createState() => _ChannelPickerState();
}

class _ChannelPickerState extends ConsumerState<_ChannelPicker> {
  List<LiveChannelRow> _channels = const [];
  bool _loading = true;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    Future.microtask(() => _search(''));
  }

  Future<void> _search(String query) async {
    final profileId = ref.read(activeProfileIdProvider);
    if (profileId == null) return;
    final seq = ++_seq;
    final result = await ref.read(databaseProvider).searchLive(profileId, query.trim(), limit: 40);
    if (!mounted || seq != _seq) return;
    setState(() {
      _channels = result;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Sender wählen'),
      content: SizedBox(
        width: 460,
        height: 420,
        child: Column(
          children: [
            TvTextGate(
              autofocus: true,
              child: TextField(
                autofocus: true,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search_rounded),
                  hintText: 'Sender suchen …',
                ),
                onChanged: _search,
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _channels.isEmpty
                      ? const Center(
                          child: Text('Keine Sender gefunden.',
                              style: TextStyle(color: RaphlexColors.textSecondary)),
                        )
                      : ListView.builder(
                          itemCount: _channels.length,
                          itemBuilder: (context, i) {
                            final c = _channels[i];
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 3),
                              child: Focusable(
                                borderRadius: BorderRadius.circular(12),
                                focusScale: 1.01,
                                onPressed: () => Navigator.pop(context, c),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                  color: RaphlexColors.surface,
                                  child: Row(
                                    children: [
                                      const Icon(Icons.tv_rounded, size: 20),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Text(c.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(fontWeight: FontWeight.w600)),
                                      ),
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
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen')),
      ],
    );
  }
}
