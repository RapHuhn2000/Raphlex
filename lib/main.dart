import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';

import 'app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Initialisiert libmpv (media_kit) einmalig für alle Plattformen.
  MediaKit.ensureInitialized();
  runApp(const ProviderScope(child: RaphlexApp()));
}
