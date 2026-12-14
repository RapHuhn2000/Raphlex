import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/player/play_item.dart';

/// Merkt sich den zuletzt gesehenen Sender für den "Letzter Sender"-Wechsel.
class LastChannelController extends Notifier<PlayItem?> {
  @override
  PlayItem? build() => null;

  void set(PlayItem? item) => state = item;
}

final lastChannelProvider =
    NotifierProvider<LastChannelController, PlayItem?>(LastChannelController.new);
