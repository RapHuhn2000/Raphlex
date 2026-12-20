# Changelog

Alle wichtigen Änderungen an Raphlex. Downloads gibt es unter
[Releases](https://github.com/RapHuhn2000/Raphlex/releases).

## [1.9.16] – 2026-12-20

### Geändert
- **Wiedergabe vom NAS:** Die App liest jetzt mehrere Stücke gleichzeitig voraus, statt auf jedes einzeln zu warten. Das betrifft die NAS-Bibliothek und Downloads, die auf dem NAS liegen.

### Behoben
- **Fortsetzen nach Abbruch:** Die App hält sich jetzt auch dabei an die eingestellte Zahl der Verbindungen.
- **Unfertige Filme und Folgen** auf dem NAS stehen in der Mediathek als „(unvollständig)“ da, statt wie fertige auszusehen.

## [1.9.15] – 2026-12-20

### Geändert
- **Keine Größen-Abfragen mehr:** Die App fragt beim Durchblättern nicht mehr beim Anbieter nach Dateigrößen. Downloads funktionieren wie bisher; die Größe steht da, sobald ein Download läuft oder fertig ist.

## [1.9.14] – 2026-12-20

### Geändert
- **Schonender für den Anbieter:** Dateigrößen fragt die App jetzt einzeln und mit Abstand ab, merkt sie sich und wiederholt nichts. Lehnt der Anbieter ab (401, 403, 429), ist 10 Minuten Ruhe, und Downloads versuchen es nicht von selbst erneut.
- **NAS-Downloads:** Standard ist wieder **eine Verbindung**. Wer in den Einstellungen selbst eine andere Zahl gewählt hat, behält sie; bei Problemen dort auf 1 stellen.

## [1.9.13] – 2026-12-20

### Behoben
- **Fire TV / Android TV:** Die Zurück-Taste sprang oft zur Startseite statt eine Seite zurück. Die App wertete den Tastendruck zusätzlich zum System aus. Jetzt zählt auf Android nur noch das System.

## [1.9.12] – 2026-12-18

### Neu
- **NAS erkennt kopierte Ordner von selbst:** Kopierst du Filme oder Serienordner am PC in den Film- oder Serienordner auf dem NAS, bemerkt die App das binnen etwa 45 Sekunden, solange die NAS-Downloads offen sind, und liest die Mediathek neu ein. Vorher dauerte es bis zu 10 Minuten. Die App schaut dafür nur in die Film- und Serienordner und liest nur bei Änderungen alles neu.
- **Eigene Dateien aufs NAS hochladen:** In den Downloads gibt es im NAS-Bereich bei Filme und Serien den Knopf „Filme hochladen“ bzw. „Serien hochladen“. Du wählst Videodateien aus, die App legt sie im Film- oder Serienordner des NAS ab und liest die Mediathek danach neu ein, sodass sie gleich erscheinen. Bestehende Dateien werden nie überschrieben. Bei Serien sollte der Dateiname Staffel und Folge enthalten (z. B. S01E02), damit die Folgen richtig einsortiert werden.

## [1.9.11] – 2026-12-17

### Neu
- **Passwörter verschlüsselt:** Die Passwörter deiner Profile und NAS-Server werden jetzt verschlüsselt gespeichert (AES). Der Schlüssel liegt im sicheren Speicher des Geräts (Android Keystore, Windows-Anmeldeinformationen), nicht neben den Daten. Vorhandene Passwörter werden beim ersten Start umgestellt. Ist der sichere Speicher nicht nutzbar, bleibt alles wie bisher, niemand wird ausgesperrt. Wird eine Sicherung auf ein anderes Gerät zurückgespielt, lässt sich das Passwort dort nicht entschlüsseln und muss im Profil neu eingegeben werden. Die Adresse zum Abrufen eines laufenden Downloads enthält die Zugangsdaten noch im Klartext, bis der Download fertig ist.

### Behoben
- **Fire TV / Android TV:** Die Zurück-Taste geht immer genau eine Seite zurück. Bisher konnte ein etwas längerer Tastendruck mehrere Zurück-Schritte auslösen, und die App sprang ganz zur Startseite.
- **Gelöschte Downloads:** Hast du einen Film oder eine Folge außerhalb der App gelöscht (Dateimanager, NAS), blieb sie in der Liste als „heruntergeladen“ stehen und ließ sich nicht neu laden. Jetzt gleicht die App die Liste beim Start und beim Öffnen der Downloads mit den vorhandenen Dateien ab. Tippst du bei einem „heruntergeladen“ auf den Knopf, prüft sie die Datei und lädt neu, wenn sie fehlt. Die Dateien selbst fasst sie dabei nicht an, und ist ein NAS oder Laufwerk gerade nicht erreichbar, bleibt der Eintrag stehen.
- **Download-Größen:** Während Downloads liefen, blieb die Größe an Filmen und Folgen leer und kam auch danach nicht mehr. Jetzt wird sie nachgeholt, sobald die Downloads durch sind. Schlägt die Abfrage fehl, versucht die App es einmal erneut und wartet länger auf langsame Netze am Fernseher.

## [1.9.10] – 2026-12-17

### Behoben
- **Folgenbilder auf dem NAS:** Folgen in der NAS-Serienansicht zeigen jetzt ein Bild. Neue Downloads legen ein Bild je Folge neben die Datei, und wo keines vorhanden ist, nimmt die Ansicht das Serien-Cover.
- **Folgennamen auf dem NAS:** Aus „Serie - S01E01 - Titel [625277]“ wird in der Folgenliste nur noch „Titel“.

## [1.9.9] – 2026-12-17

### Neu
- **Weiterschauen:** Öffnest du einen Film oder eine Folge, bei der du schon über eine Minute gesehen hast, fragt die App, ob sie dort weiterlaufen oder von vorn starten soll.
- **Ton verschieben:** Im Player gibt es „Ton ±“, um den Ton in 0,1-Sekunden-Schritten gegenüber dem Bild zu verschieben, wenn beides nicht zusammenpasst.
- **Speicherplatz:** Vor einem NAS-Download prüft die App, ob genug Platz frei ist, und meldet es sonst mit den genauen Zahlen, statt halb zu laden.

## [1.9.8] – 2026-12-17

### Neu
- **Schnellere NAS-Downloads:** Die App lädt eine Datei jetzt in Abschnitten über mehrere Verbindungen gleichzeitig. Sie startet mit einer, nimmt alle paar Sekunden eine weitere dazu, solange das Tempo spürbar steigt, und bleibt bei der Zahl, ab der es nichts mehr bringt (höchstens 4). Lehnt der Anbieter eine zusätzliche Verbindung ab oder kennt er keine Teilabrufe, bleibt sie bei einer. Pause und Fortsetzen arbeiten Abschnitt für Abschnitt weiter. Unter Einstellungen, Downloads lässt sich die Höchstzahl einstellen (1 = wie bisher).

## [1.9.7] – 2026-12-17

### Neu
- **Ordner:** Jeder Film, jede Serie und jede Aufnahme bekommt beim Herunterladen einen eigenen Ordner. Bei Serien liegt darin je ein Unterordner pro Staffel („Serie/Staffel 1“). Auf dem Handy und am PC heißen die Oberordner „Filme“, „Serien“ und „Aufnahmen“. Das Titelbild wird weiterhin sofort mitgeladen, bei Serien im Serienordner. Bereits geladene Dateien bleiben, wo sie sind.

### Geändert
- **Einstellungen:** Die Einstellungen sind jetzt Kacheln (Konto, Wiedergabe, Favoriten, Downloads, Fernbedienung, Kindersicherung, Info). Jede Kachel öffnet ihre Unterpunkte, die wie bisher funktionieren.
- **Fire TV / Android TV:** Die Zurück-Taste geht höchstens bis zur Startseite und schließt die App nicht mehr. Beenden geht nur noch über die Home-Taste.

## [1.9.6] – 2026-12-17

### Neu
- **Sparmodus:** Neue Einstellung unter Wiedergabe für schwache Geräte wie ältere Fire TV Sticks: kleinerer Videopuffer, kleinerer Bildspeicher und keine Einblend-Animationen. Er schaltet sich beim ersten Start von selbst ein, wenn das Gerät wenig Arbeitsspeicher hat.
- **Downloads:** Auf „Laufende Downloads“ und „Downloads auf dem NAS“ gibt es jetzt Sammelaktionen: alle pausieren, alle fortsetzen und alle abbrechen bzw. löschen (mit Rückfrage).

### Behoben
- **Flüssiger:** Bei laufenden Downloads zeichnen sich Folgen- und Filmlisten nicht mehr bei jedem Fortschritt komplett neu, sondern nur die Zeile des ladenden Downloads.
- **Downloads:** Downloads laufen schneller, besonders auf dem Handy. Die App meldet den Fortschritt nur noch etwa zweimal pro Sekunde statt bei jedem Datenpaket, und auf das NAS schreibt sie in größeren Blöcken (4 statt 1 MB), während schon die nächsten Daten ankommen, statt jedes Mal auf das NAS zu warten.
- **Downloads:** Bricht ein Download wegen eines Netzwerkfehlers ab, setzt die App ihn nach einer Minute selbst fort, höchstens 5-mal. Ein Download, den du selbst fortsetzt, startet wieder bei null Versuchen.
- **Live-TV:** Kurze Aussetzer werden besser überbrückt. Die App wartet etwas länger auf das Netz, verbindet bei abgerissener Verbindung automatisch neu und startet den Sender von selbst neu, wenn er länger als 12 Sekunden hängt. Dabei versucht sie jetzt bis zu 6-mal statt 3-mal.

## [1.9.5] – 2026-12-17

### Behoben
- **Downloads:** Der Kopfbereich (Fortschritt, Lokal/NAS, Filme/Serien, NAS-Leiste) scrollt jetzt mit der Liste weg. Vorher blieb er fest stehen und ließ der Liste auf dem Fernseher kaum Platz.
- **NAS-Downloads:** Das Titelbild wird schon beim Start eines Downloads auf das NAS gelegt und nicht erst, wenn die Folge fertig ist. Laufende Serien zeigen dadurch gleich ihr Cover.
- **Android:** Downloads und Aufnahmen laufen jetzt im Hintergrund weiter, auch wenn du die App schließt oder ins Hintergrundmenü wegwischst. Solange etwas läuft, zeigt Android eine Benachrichtigung mit dem Titel und Fortschritt in Prozent (bei Aufnahmen die Dauer). Beim ersten Mal fragt Android nach der Erlaubnis für Benachrichtigungen.

## [1.9.4] – 2026-12-15

### Neu
- **Neuer Look „Chill“:** Warme, ruhige Farben mit tiefem Pflaumenlila, Bernstein, Rosé und Lavendel, cremefarbener Schrift und sanften Lichtern im Hintergrund. Die Startseiten-Kacheln passen sich an. Das Layout bleibt gleich.
- **Favoriten-Listen bearbeiten:** Im Favoriten-Editor gibt es „Liste bearbeiten“ (Sender am Griff ziehen oder mit den Pfeilen verschieben, mit dem Papierkorb entfernen) und „Sender hinzufügen“. Aus Live-TV in einer Favoritenliste oder einem Ordner öffnet der Editor direkt die Listenansicht.

## [1.9.3] – 2026-12-15

### Neu
- **Aufnahmen:** Jede Aufnahme zeigt ein Titelbild (das Senderlogo) in der Liste und im Player.
- **Aufnahmen:** Laufende Aufnahmen zeigen einen Zeitbalken. Fertige zeigen, wie weit du sie gesehen hast („Weiter bei 12:30“), und spielen ab dieser Stelle weiter.
- **Aufnahmen:** Bricht der Anbieter die Verbindung ab, steht an der Aufnahme, wie oft und warum („3× neu verbunden, zuletzt: Keine Daten für 20 s“). Die App verbindet jetzt nach 2 statt 5 Sekunden neu.
- **Speicherplatz:** Das Speicherort-Fenster und die NAS-Ansicht zeigen, wie viel auf dem NAS frei ist. Vor einer Aufnahme warnt die App, wenn der Platz knapp wird.
- **Weiterschauen:** Angefangene Filme und Serien zeigen in den Listen einen Fortschrittsbalken auf dem Cover. Bei Serien gilt der Stand der zuletzt gesehenen Folge.
- **Nächste Folge:** Am Ende einer Folge erscheint eine Karte mit Titelbild und Countdown („Nächste Folge in 5 s“) mit „Jetzt“ und „Abbrechen“. Die Einstellung „Automatisch nächste Folge“ gilt weiterhin.
- **Favoriten:** Die Reihenfolge der Sender in Favoriten und eigenen Ordnern lässt sich jetzt selbst festlegen: im Favoriten-Editor links „Favoriten“ wählen, Sender ziehen oder die Pfeile nutzen.
- **Animationen:** Titelbilder blenden sanft ein, Cover in Filme und Serien bauen sich nacheinander auf, neue Seiten gleiten weich herein.
- **Player:** Obere und untere Leiste gleiten beim Ein- und Ausblenden weich herein. Pause und Abspielen wechseln mit kleiner Animation.

### Behoben
- **Aufnahmen:** Eine Sendung ergibt jetzt nur noch eine Datei. Bisher entstand bei jedem Verbindungsabbruch des Senders eine neue Datei, jetzt wird an dieselbe Datei angehängt.
- **NAS-Mediathek:** Der Aufnahmen-Ordner wird nicht mehr als Filme eingelesen. Aufnahmen erscheinen nur noch unter „Aufnahmen“.
- **Serien:** Folgen zeigen ihr Titelbild. Die App sucht es in mehreren Feldern des Anbieters, und wenn keines da ist, erscheint das Serienbild statt eines leeren Kastens.
- **Startseite, Live-TV, Filme und Serien:** Am PC und Handy ist beim Öffnen nicht mehr der erste Eintrag dauerhaft hervorgehoben. Auf dem Fire TV und Android TV bleibt der Fokus wie gewohnt.
- **Startseite:** Im Vollbild auf dem PC bleibt der Inhalt mittig und wird nicht mehr in die Breite gezogen.
- **Live-TV:** Am Ende der Senderliste springt „Runter“ wieder zum ersten Sender und am Anfang „Hoch“ zum letzten, statt nach links zu den Ordnern zu wechseln.

## [1.9.2] – 2026-12-15

### Behoben
- **NAS-Downloads:** Nach einer Pause oder einem Abbruch geht ein Download auf dem NAS dort weiter, wo er aufgehört hat, statt von vorn zu beginnen. Das klappt, wenn der Server das Fortsetzen erlaubt, sonst beginnt er neu.

### Neu
- **Aufnahmen:** Neuer Knopf „Neue Aufnahme“ auf der Aufnahmen-Seite: sofort einen Sender aufnehmen (Sender suchen, bis Sendungsende oder 30 Min bis 3 Std) oder eine Sendung im TV-Guide aussuchen. Dazu Filter Alle, Geplant, Läuft, Fertig.
- **Live-Player:** Neuer Knopf „Aufnehmen“ startet die Aufnahme des laufenden Senders.
- **Aufnahmen:** Fertige Aufnahmen lassen sich abspielen (vom Gerät oder vom NAS). Ein Tipp startet die Wiedergabe, das Mülleimer-Symbol entfernt den Eintrag. Bestand die Aufnahme aus mehreren Teilen, laufen sie nacheinander.
- **Downloads:** Die aktuelle Download-Geschwindigkeit steht bei jedem laufenden Download und oben im Fortschrittsbalken (Summe aller Downloads).
- **NAS-Downloads:** Zu jedem Download auf dem NAS legt die App das Titelbild daneben, bei Serien als `poster.jpg` im Serienordner. So hat die NAS-Mediathek gleich ein Cover.
- **NAS-Mediathek:** Sie liest sich selbst neu ein, kurz nach einem fertigen Download, beim Öffnen (wenn der letzte Scan älter als 10 Minuten ist) und danach alle 3 Minuten. Der Knopf „Neu einlesen“ ist nicht mehr nötig.

## [1.9.0] – 2026-12-15

### Neu
- **Serien:** Bei einzelnen Folgen steht neben dem Download-Knopf die Dateigröße.
- **Herunterladen:** Ist ein NAS eingerichtet, fragt die App vor einem neuen Download, ob er auf dem Gerät oder auf dem NAS landen soll. Der NAS-Ordner kommt aus den Speicherort-Einstellungen. Mit „Auswahl merken“ fragt sie nicht mehr nach.
- **Einstellungen:** Bei „Download-Ordner“ gibt es „Auf dem NAS speichern …“ (am PC, Handy und Fire TV).
- **Downloads:** Oben steht eine Fortschrittsanzeige mit der Zahl der laufenden Downloads und dem Gesamtfortschritt. Tippen zeigt die Liste.

## [1.8.3] – 2026-12-15

### Neu
- **Aufnahmen:** Eine Suchleiste ganz oben filtert nach Titel und Sender.

### Geändert
- **Downloads und Aufnahmen:** Die Speicherort-Auswahl (Gerät oder NAS, Ordner für Filme, Serien und Aufnahmen) liegt jetzt hinter einem Ordner-Symbol oben rechts. Die Seiten sind dadurch aufgeräumter.

## [1.8.2] – 2026-12-15

### Neu
- **NAS-Ordner wählen:** Ein Ordner-Browser zeigt die Ordner des NAS. Man kann hineingehen, eine Ebene hoch, neue Ordner anlegen und den aktuellen Ordner wählen. Filme und Serien haben je einen eigenen Zielordner, auch die Aufnahmen nutzen den Browser.

### Behoben
- Der Fokus-Schein bleibt nach Tippen oder Klicken nicht mehr an Knöpfen hängen (nur noch bei Tastatur und Fernbedienung).

## [1.8.1] – 2026-12-15

### Neu
- **NAS-Downloads:** Der Zielordner lässt sich wählen oder neu benennen (bei den Downloads, wie bei den Aufnahmen). Filme liegen direkt darin, Folgen in einem Ordner je Serie.

## [1.8.0] – 2026-12-15

### Neu
- **Downloads-Seite:** Oben wählst du „Lokal“ oder „NAS“, darunter „Aufnahmen“, „Filme“ oder „Serien“. Auf dem NAS siehst du die eingelesene Mediathek.
- **NAS als Ziel:** Downloads lassen sich jetzt auch direkt auf das NAS speichern (Fortsetzen beginnt dort von vorn). Aufnahmen konnten das schon.
- **NAS einrichten:** „Im Netzwerk suchen“ findet das NAS und trägt die Adresse ein. Statt `\\nas\Filme` geht auch `192.168.1.10/Filme`.
- **PC:** Einstellung „Vollbild über der Taskleiste“: echtes Vollbild oder nur maximiertes Fenster.

### Behoben
- **PC:** Das Vollbild im Player ließ die Taskleiste sichtbar, wenn das Fenster vorher maximiert war.
- **Fire TV:** Auswahlknöpfe für NAS, Speicherziel und Freigaben haben einen gut sichtbaren Fokus.

### Geändert
- **Handy:** Der Lautstärkeregler erscheint erst nach Tipp auf den Lautstärke-Knopf und klappt nach einigen Sekunden wieder zu.

## [1.7.0] – 2026-12-15

### Neu
- **Android-Handy:** Knopf „Bildschirm teilen“ im Player: auf den Fernseher übertragen, zwei Sender gleichzeitig oder als kleines Fenster weiterschauen.
- **PC und Handy:** Lautstärkeregler mit Stummschalter im Player.

## [1.6.0] – 2026-12-14

### Neu
- **Serien:** Eine ganze Staffel mit einem Knopf herunterladen, pausieren und fortsetzen.
- Am Download-Knopf steht die Größe (bei Staffeln geschätzt), sofern der Anbieter sie nennt.

## [1.5.9] – 2026-12-14

### Behoben
- Beim Seitenwechsel bleibt der Hintergrund sichtbar, statt kurz von einer lila Fläche verdeckt zu werden.
- **Fire TV:** Die Profilkarte auf der Startseite ist kompakter und lesbar.

## [1.5.8] – 2026-12-14

### Entfernt
- Der Sleep-Timer im Player.

## [1.5.7] – 2026-12-14

### Verbessert
- **Fire TV:** kleinere Schrift in der Senderliste; lange Sendernamen gehen über zwei Zeilen und haben mehr Platz.

## [1.5.6] – 2026-12-14

### Verbessert
- **Fire TV:** kleinere Schrift für Genre- und Sendernamen; lange Genre-Namen gehen über zwei Zeilen.
- Der Hintergrund wird nur noch einmal berechnet, der Fokus scrollt auf dem TV kürzer, Logos werden sauberer verkleinert.

### Geändert
- Die Leuchteffekte sehen wieder wie in 1.5.4 aus.

## [1.5.5] – 2026-12-14

### Verbessert
- **Fire TV:** Der Fokus folgt der Fernbedienung direkter; Leuchteffekte sind auf dem TV sparsamer.

## [1.5.4] – 2026-12-14

### Behoben
- **Fire TV:** Links/Rechts führt im Player der Reihe nach durch alle Knöpfe, auch zu Bildformat, HW und Favorit.

## [1.5.3] – 2026-12-14

### Verbessert
- **Helligkeit im Player** lässt sich jetzt bis 5 % herunterstellen; Abdunkeln belastet das Gerät weniger.

### Behoben
- Beim Streamstart reagieren Fernbedienungstasten sofort im Player-Menü.
- Das offene Player-Menü blockiert Tippen und Wischen nicht mehr und bleibt beim Bedienen offen.

## [1.5.2] – 2026-12-14

### Neu
- **Neuer Look:** dunkler Hintergrund mit leuchtendem Punkt-Netz; Startkacheln aus dunklem Glas mit Leuchtrand und Lichtschein.
- **Helligkeit im Player:** neuer Knopf unten („Helligkeit“) hellt das Bild auf oder dunkelt es ab – auch auf Fire TV und PC. Die Einstellung bleibt erhalten.
- **Helligkeit des Hintergrunds** in den Einstellungen (sehr dunkel bis sehr hell).
- **Favoritenliste hoch- und herunterladen** direkt in den Einstellungen – als Datei oder per Internet-Link (z. B. Dropbox, OneDrive).
- **Windows:** eigene Titelleiste im App-Design statt der grauen Systemleiste.

### Geändert
- Raphlex konzentriert sich auf **Fire TV / Android TV, Android und Windows**. Die Linux-Version (AppImage) wird nicht mehr gebaut.

## [1.5.1] – 2026-12-14

### Verbessert
- **Besser lesbar auf dem Fernseher:** Sicherheitsabstand zum Bildrand (Overscan), größere und hellere Schrift in den Kategorien.
- Kategorienamen aufgeräumt: gemeinsames Länderkürzel wie „DE - “ entfällt, hochgestellte Zeichen (²¹⁶⁰ᵖ) werden normal geschrieben.
- Markierte Kategorie ist hell hinterlegt, die geöffnete hat einen farbigen Balken links.

## [1.5.0] – 2026-12-14

### Neu
- **Suchfeld in Live-TV, Filmen und Serien:** sucht über alle Kategorien.
- **Favoriten bearbeiten:** In Live-TV über das Stift-Symbol (oder unter Favoriten → „Bearbeiten“)
  Ziel-Ordner wählen, Kategorie aufklappen und Sender einfach antippen – nochmal antippen entfernt.
  Ordner direkt dort anlegen, umbenennen oder löschen.
- **Favoriten zwischen Geräten teilen (PC, Fire TV, Handy):**
  - *Ohne NAS:* Auf einem Gerät „Für anderes Gerät freigeben“, auf dem anderen „Von anderem Gerät
    holen“ – Geräte im WLAN werden automatisch gefunden, Schutz per PIN.
  - *Mit NAS:* „Automatisch über NAS abgleichen“ – alle Geräte teilen sich eine Liste, Änderungen
    werden beim Start und kurz nach dem Bearbeiten übernommen.

### Verbessert
- **Fire TV / Android TV:** Textfelder werden beim Navigieren nur markiert – geschrieben wird erst nach OK.
  Hoch/Runter verlässt das Feld, Zurück beendet das Schreiben.
- Aufnahmen: robuster, wenn das Gerät das Wachhalten des Bildschirms nicht unterstützt.
- Windows: Nach dem Update zeigt die Taskleiste sofort das neue App-Symbol (Symbol-Cache wird aufgefrischt).

## [1.4.0] – 2026-12-14

### Neu
- **NAS-Mediathek:** Filme und Serien vom NAS mit Cover, Beschreibung und Staffeln – ganz ohne
  Internetdienst, nur aus lokalen Infos (`.nfo`, `poster.jpg`/`folder.jpg`, Datei- und Ordnernamen).
- **Aufnahmen:** Sendungen im TV-Guide vormerken (lange drücken → „Aufnehmen“) und automatisch
  aufs NAS oder das Gerät aufnehmen. Die App muss zur Sendezeit laufen.
- **Multiview:** 2 oder 4 Sender gleichzeitig, Ton vom ausgewählten Bild (Live-TV → Raster-Symbol).
- **Handy als Fernbedienung:** In den Einstellungen einschalten, Adresse im Handy-Browser öffnen,
  PIN eingeben – Steuerkreuz, OK, Zurück, Play/Pause, Kanal ± und Texteingabe für die Suche.
- **Favoriten-Ordner:** eigene Unterordner, Sicherung als Datei, Einspielen und Übertragen auf
  andere Profile (auch nach einem Anbieterwechsel, Zuordnung über den Sendernamen).
- **Player:** Sleep-Timer (15–90 min), Wiedergabe-Tempo (0,75×–2×) und „Intro überspringen“
  (Sprungweite in den Einstellungen).
- **Ersatz-Senderlogos:** Fehlt dem Anbieter ein Logo, wird eines aus einer freien Logo-Sammlung
  verwendet.
- **Suchfeld** in Downloads und in der NAS-Mediathek.
- **Neues App-Icon** im Aurora-Stil.

### Verbessert
- **Fire TV / Android TV:** Textfelder werden beim Navigieren nur markiert – geschrieben wird erst nach OK.
  Hoch/Runter verlässt das Feld, Zurück beendet das Schreiben.
- Live-TV: ein Klick zeigt den Sender rechts in der Vorschau, Doppelklick öffnet Vollbild.
- TV-Guide wird regelmäßig im Hintergrund aktualisiert, im Player jede Minute.

## [1.3.0] – 2026-12-14

### Neu
- **NAS als Quelle:** Unter *Downloads → NAS* lassen sich SMB-Freigaben (NAS, Windows-PC, Samba)
  einrichten, durchsuchen und Videos direkt abspielen – inklusive Spulen.
- **Update-Prüfung bei jedem Start:** Neue Versionen werden sofort beim Öffnen der App angeboten.

### Verbessert
- **Fire TV / Android TV:** Textfelder werden beim Navigieren nur markiert – geschrieben wird erst nach OK.
  Hoch/Runter verlässt das Feld, Zurück beendet das Schreiben.
- Der Updater meldet ein neues Release erst, wenn die Installationsdateien fertig gebaut sind.

## [1.2.0] – 2026-12-14

### Neu
- **Aurora-Design:** neue Farben (Cyan, Pink-Lila, Türkis auf dunklem Violett), weichere Schrift.
- **Neues Dashboard:** große Glas-Kacheln für Live-TV, Filme und Serien, Konto-Karte, Uhr mit Datum.
- **Download-Ordner wählbar** in den Einstellungen unter „Downloads“.

### Behoben
- Kleinere Fehler bei Downloads.

## [1.1.1] – 2026-12-14

### Verbessert
- **Fire TV / Android TV:** Textfelder werden beim Navigieren nur markiert – geschrieben wird erst nach OK.
  Hoch/Runter verlässt das Feld, Zurück beendet das Schreiben.
- Feste Download-Links: Jede Version gibt es zusätzlich ohne Versionsnummer im Dateinamen
  (z. B. `Raphlex-android-universal.apk`).

## [1.1.0] – 2026-12-14

### Neu
- **Neon-Design** mit leuchtendem Fokus, neuen Schriften und neuem App-Icon.
- **Downloads:** Filme und Serien-Folgen herunterladen und offline ansehen.

### Verbessert
- **Fire TV / Android TV:** Textfelder werden beim Navigieren nur markiert – geschrieben wird erst nach OK.
  Hoch/Runter verlässt das Feld, Zurück beendet das Schreiben.
- Zurück-Button im Player immer sichtbar; am PC verlässt Esc den Player.

## [1.0.0] – 2026-12-14

Erste Version: Xtream-Codes-IPTV-Player für Android TV / Fire TV, Smartphone, Windows und Linux –
Live-TV mit EPG und Catch-up, Filme, Serien, Weiterschauen, Favoriten, Suche, Kategorie-Manager
mit PIN und automatische Updates.

[1.3.0]: https://github.com/RapHuhn2000/Raphlex/compare/v1.2.0...v1.3.0
[1.2.0]: https://github.com/RapHuhn2000/Raphlex/compare/v1.1.1...v1.2.0
[1.1.1]: https://github.com/RapHuhn2000/Raphlex/compare/v1.1.0...v1.1.1
[1.1.0]: https://github.com/RapHuhn2000/Raphlex/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/RapHuhn2000/Raphlex/releases/tag/v1.0.0
