# Raphlex

Schlanker, schneller Xtream-Codes-IPTV-Player für **Android TV / Fire TV**, **Android & iOS** sowie **Windows, macOS und Linux**, gebaut aus einer einzigen Flutter-Codebasis.

> © 2026 RapHuhn2000 · [MIT-Lizenz](LICENSE)

## Tech-Stack

| Bereich | Paket |
|---|---|
| UI | Flutter 3.50 (Impeller), `material_ui` |
| State | `flutter_riverpod` |
| Netzwerk | `dio` (Xtream `player_api.php`) |
| Cache | `drift` (SQLite) |
| Player | `media_kit` (libmpv, HW-Decoding) |
| EPG | `xml` (XMLTV) |

## Projektstruktur

```
lib/
  main.dart                 Einstieg (MediaKit-Init, ProviderScope)
  app.dart                  MaterialApp, Theme, D-Pad-Shortcuts
  core/constants/           App-Metadaten (Name, Repo, Lizenz)
assets/branding/            Icon & TV-Banner
installer/windows/          Inno-Setup-Skript (.exe-Installer)
linux/packaging/            AppImage-Build (AppRun, .desktop, Icon)
.github/workflows/          Release-Pipeline
```

Weitere Module (`data/`, `features/` …) kommen in den nächsten Schritten dazu.

## Entwickeln

```bash
flutter pub get
flutter run            # Gerät/Desktop wählen
flutter test
```

Linux-Build-Abhängigkeiten:
`clang cmake ninja-build pkg-config libgtk-3-dev libx11-dev libxi-dev libsecret-1-dev libmpv-dev`

## Release

Tag pushen, den Rest erledigt GitHub Actions:

```bash
git tag v1.0.0
git push origin v1.0.0
```

Gebaut werden Android-APKs (universal + pro ABI), der Windows-Installer (`.exe`) samt portabler `.zip`, ein Linux-`.AppImage` und `SHA256SUMS.txt`.

### Android-Signatur (einmalig, wichtig für Updates)

```bash
keytool -genkey -v -keystore raphlex.jks -keyalg RSA -keysize 4096 \
  -validity 10000 -alias raphlex
base64 -w0 raphlex.jks   # Ausgabe als Secret ANDROID_KEYSTORE_BASE64
```

Unter *Settings → Secrets and variables → Actions* anlegen:
`ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`.

Ohne diese Secrets wird mit einem Debug-Key signiert. Dann lässt sich ein Update nicht über eine bestehende Installation installieren.
