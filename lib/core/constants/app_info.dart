/// Zentrale, unveränderliche Metadaten von Raphlex.
///
/// Wird u. a. vom In-App-Updater (GitHub-Releases) und vom
/// "Über Raphlex"-Screen (Lizenzanzeige) verwendet.
abstract final class AppInfo {
  static const String name = 'Raphlex';
  static const String developer = 'RapHuhn2000';
  static const int copyrightYear = 2026;
  static const String license = 'MIT';

  static const String githubOwner = 'RapHuhn2000';
  static const String githubRepo = 'Raphlex';
  static const String repositoryUrl =
      'https://github.com/$githubOwner/$githubRepo';
  static const String latestReleaseApiUrl =
      'https://api.github.com/repos/$githubOwner/$githubRepo/releases/latest';

  /// Asset-Pfad der mitgelieferten LICENSE-Datei (siehe pubspec.yaml).
  static const String licenseAsset = 'LICENSE';
  static const String iconAsset = 'assets/branding/raphlex_icon.png';

  static String get copyright => '© $copyrightYear $developer';
}
