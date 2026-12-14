import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'core/constants/app_info.dart';

/// Wurzel-Widget von Raphlex.
///
/// Stellt das dunkle Basis-Theme, Lokalisierung (de/en) und die
/// D-Pad-Aktivierung (Select/Enter -> Activate) für TV-Geräte bereit.
class RaphlexApp extends StatelessWidget {
  const RaphlexApp({super.key});

  static const Color _accent = Color(0xFFE50914);
  static const Color _background = Color(0xFF0E0E16);

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: _accent,
      brightness: Brightness.dark,
      surface: _background,
    );

    return MaterialApp(
      title: AppInfo.name,
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      darkTheme: ThemeData(
        colorScheme: colorScheme,
        scaffoldBackgroundColor: _background,
        useMaterial3: true,
      ),
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const [Locale('de'), Locale('en')],
      shortcuts: <ShortcutActivator, Intent>{
        ...WidgetsApp.defaultShortcuts,
        const SingleActivator(LogicalKeyboardKey.select): const ActivateIntent(),
        const SingleActivator(LogicalKeyboardKey.enter): const ActivateIntent(),
        const SingleActivator(LogicalKeyboardKey.numpadEnter):
            const ActivateIntent(),
      },
      home: const StartScreen(),
    );
  }
}

/// Startbildschirm mit Logo, App-Name und Copyright.
class StartScreen extends StatelessWidget {
  const StartScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Image.asset(AppInfo.iconAsset, width: 128, height: 128),
            const SizedBox(height: 24),
            Text(
              AppInfo.name,
              style: textTheme.displaySmall?.copyWith(
                fontWeight: FontWeight.w800,
                letterSpacing: 1.2,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '${AppInfo.copyright} · ${AppInfo.license} License',
              style: textTheme.bodyMedium?.copyWith(color: Colors.white60),
            ),
          ],
        ),
      ),
    );
  }
}
