import '../../data/db/database.dart';
import '../../data/xtream/xtream_models.dart';
import '../../state/settings.dart';
import '../player/play_item.dart';

PlayItem liveItem(
  LiveChannelRow channel,
  XtreamCredentials creds,
  LiveStreamFormat format,
) =>
    PlayItem(
      url: creds.liveUrl(channel.streamId, extension: format.name),
      title: channel.name,
      kind: ContentKind.live,
      itemId: '${channel.streamId}',
      poster: channel.icon,
      channel: channel,
      extension: format.name,
    );

/// Ob eine vergangene Sendung per Catch-up abrufbar ist.
bool isCatchupAvailable(LiveChannelRow channel, EpgProgramRow program,
    {DateTime? now}) {
  final n = now ?? DateTime.now();
  if (!channel.hasArchive || !program.stop.isBefore(n)) return false;
  final days = channel.archiveDays <= 0 ? 1 : channel.archiveDays;
  return program.start.isAfter(n.subtract(Duration(days: days)));
}

PlayItem catchupItem(
  LiveChannelRow channel,
  EpgProgramRow program,
  XtreamCredentials creds,
  ProfileRow profile,
) {
  final serverStart = program.start
      .toUtc()
      .add(Duration(minutes: profile.serverOffsetMinutes));
  final minutes = program.stop.difference(program.start).inMinutes;
  return PlayItem(
    url: creds.timeshiftUrl(
      streamId: channel.streamId,
      serverLocalStart: DateTime(serverStart.year, serverStart.month,
          serverStart.day, serverStart.hour, serverStart.minute),
      durationMinutes: minutes <= 0 ? 60 : minutes,
    ),
    title: program.title,
    subtitle: '${channel.name} · Catch-up',
    kind: ContentKind.live,
    itemId: '${channel.streamId}',
    poster: channel.icon,
    channel: channel,
    isCatchup: true,
  );
}
