import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/keep_alive.dart';
import 'core/secret_box.dart';
import 'features/downloads/download_manager.dart';
import 'package:material_ui/material_ui.dart';

import 'core/constants/app_info.dart';
import 'features/dashboard/dashboard_screen.dart';
import 'features/profiles/login_screen.dart';
import 'features/profiles/profiles_screen.dart';
import 'features/remote/remote_control.dart';
import 'state/providers.dart';
import 'state/settings.dart';
import 'ui/device.dart';
import 'ui/theme/raphlex_theme.dart';
import 'ui/widgets/common.dart';
import 'ui/widgets/window_title_bar.dart';

/// Wurzel-Widget von Raphlex.
class RaphlexApp extends StatelessWidget {
  const RaphlexApp({super.key, this.home});

  /// Optionaler Startbildschirm (für Tests); sonst [RootGate].
  final Widget? home;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: rootNavigatorKey,
      title: AppInfo.name,
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      theme: buildRaphlexTheme(),
      darkTheme: buildRaphlexTheme(),
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const [Locale('de'), Locale('en')],
      shortcuts: <ShortcutActivator, Intent>{
        ...WidgetsApp.defaultShortcuts,
        const SingleActivator(LogicalKeyboardKey.select): const ActivateIntent(),
        const SingleActivator(LogicalKeyboardKey.enter): const ActivateIntent(),
        const SingleActivator(LogicalKeyboardKey.numpadEnter): const ActivateIntent(),
        const SingleActivator(LogicalKeyboardKey.gameButtonA): const ActivateIntent(),
      },
      builder: (context, child) {
        final content = TvOverscanArea(child: child ?? const SizedBox.shrink());
        return _Backdrop(
          child: Platform.isWindows ? WindowTitleBar(child: content) : content,
        );
      },
      home: home ?? const RootGate(),
    );
  }
}

/// Entscheidet: Login (kein Profil) → Profilauswahl → Dashboard.
class RootGate extends ConsumerWidget {
  const RootGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(credentialMigrationProvider); // alte Klartext-Passwörter verschlüsseln
    ref.watch(downloadsPruneProvider); // gelöschte Dateien aus der Download-Liste nehmen
    ref.watch(backgroundKeepAliveProvider); // Hintergrunddienst für Downloads und Aufnahmen
    final profiles = ref.watch(profilesProvider);
    final active = ref.watch(activeProfileProvider);
    return profiles.when(
      loading: () => const Scaffold(body: LoadingView()),
      error: (e, _) => Scaffold(
        body: MessageView(icon: Icons.error_outline, message: 'Datenbankfehler: $e'),
      ),
      data: (list) {
        if (list.isEmpty) return const LoginScreen();
        final profile = active.value;
        if (active.isLoading && profile == null) {
          return const Scaffold(body: LoadingView());
        }
        if (profile == null) return const ProfilesScreen();
        final home = DashboardScreen(key: ValueKey(profile.id), profile: profile);
        // Fire TV / Android TV: „Zurück“ geht höchstens bis zur Startseite und schließt die App
        // nicht. Beenden geht nur über die Home-Taste.
        if (isTvDevice(context)) return PopScope(canPop: false, child: home);
        return home;
      },
    );
  }
}

/// Startbildschirm mit Logo, App-Name und Copyright (Splash).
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

/// Viele Fernseher schneiden den Bildrand ab (Overscan). Auf dem TV wird der
/// sichere Bereich deshalb als Innenabstand gemeldet, den alle `SafeArea`s
/// einhalten. Hintergründe und der Player bleiben randlos.
class TvOverscanArea extends StatelessWidget {
  const TvOverscanArea({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    DeviceType type;
    try {
      type = ProviderScope.containerOf(context, listen: false).read(deviceTypeProvider);
    } on StateError {
      type = DeviceType.mobile; // ohne ProviderScope (einfache Widget-Tests)
    }
    if (type != DeviceType.tv) return child;
    final mq = MediaQuery.of(context);
    final inset = EdgeInsets.symmetric(
      horizontal: mq.size.width * 0.035,
      vertical: mq.size.height * 0.03,
    );
    return MediaQuery(
      data: mq.copyWith(padding: mq.padding + inset, viewPadding: mq.viewPadding + inset),
      child: child,
    );
  }
}

/// App-Hintergrund mit der eingestellten Helligkeit.
class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    try {
      ProviderScope.containerOf(context, listen: false);
    } on StateError {
      return FuturisticBackdrop(child: child); // ohne ProviderScope (einfache Widget-Tests)
    }
    return Consumer(
      builder: (context, ref, _) => FuturisticBackdrop(
        brightness: ref.watch(settingsProvider.select((s) => s.backdropBrightness)),
        child: child,
      ),
    );
  }
}
