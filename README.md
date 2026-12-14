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

## Funktionen

- Mehrere Xtream-Profile mit Status, Ablaufdatum und Verbindungen
- Dashboard mit Live-TV, Filmen, Serien, TV-Guide, Downloads, Suche, Einstellungen und „Weitersehen“
- Downloads von Filmen und Folgen zum Offline-Ansehen (pausieren, fortsetzen, löschen)
- Futuristisches Neon-Design (Orbitron / Exo 2, beide SIL Open Font License)
- Live-TV in 3 Spalten (Kategorien → Sender mit aktueller Sendung → Vorschau + EPG)
- EPG-Timeline mit Catch-up/Timeshift
- Filme und Serien mit Cover-Gitter, Sortierung, Details, Staffeln/Episoden und Auto-Next
- Player: Tonspur, Untertitel (eingebettet und per URL), Bildformat, HW/SW-Decoder, Zapping, letzter Sender, Gesten
- Favoriten, globale Suche, Kategorien ausblenden/sperren, PIN-Schutz
- Bedienung per D-Pad (Android TV / Fire TV), Touch, Maus und Tastatur

## Bedienung (Fernbedienung)

| Taste | Liste | Player |
|---|---|---|
| OK | Öffnen / Abspielen | Menü einblenden |
| Menü / langes Drücken | Favorit umschalten | – |
| Hoch / Runter | Navigieren | Sender wechseln |
| Links / Rechts | Navigieren | ±10 s (VOD) |
| Zurück | Zurück | Menü schließen / Player verlassen |
| ⏪ ⏩ | TV-Guide ±1 h | ±30 s |

## Projektstruktur

```
lib/
  main.dart, app.dart        Einstieg, Theme, Routing (Login → Profile → Dashboard)
  core/                      Konstanten, tolerante JSON-Helfer
  data/xtream/               Xtream-API-Client (dio) + Modelle
  data/db/                   drift-Datenbank (Profile, Kategorien, Sender, VOD, Serien, EPG, Favoriten, Fortschritt)
  data/epg/                  Streaming-XMLTV-Parser
  data/repositories/         Synchronisierung (Katalog + EPG im Hintergrund-Isolate)
  state/                     Riverpod-Provider, Einstellungen
  ui/                        Theme, Fokus-System, gemeinsame Widgets
  features/                  Dashboard, Profile, Live-TV, EPG, Filme, Serien, Player, Suche, Einstellungen
assets/branding/             Icon & TV-Banner
installer/windows/           Inno-Setup-Skript (.exe-Installer)
linux/packaging/             AppImage-Build
.github/workflows/           CI (Test-Builds) & Release-Pipeline
```

Nach Änderungen an `lib/data/db/tables.dart` oder `database.dart`:

```bash
dart run build_runner build
```

## Entwickeln

```bash
flutter pub get
flutter run            # Gerät/Desktop wählen
flutter test
```

Linux-Build-Abhängigkeiten:
`clang cmake ninja-build pkg-config libgtk-3-dev libasound2-dev libmpv-dev`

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
