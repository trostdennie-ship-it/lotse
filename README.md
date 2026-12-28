<h1 align="center">Lotse</h1>

<p align="center">Deutsch · <a href="README.en.md">English</a></p>

<p align="center">Eine Insel am Notch deines Macs. Sie zeigt, woran Claude Code arbeitet, wann der nächste Termin ist, welche Musik läuft und was andere Apps melden.</p>

<p align="center"><img src="docs/bilder/ueberblick.webp" width="840" alt="Die aufgeklappte Insel: Musik, Wetter und nächster Termin oben, darunter eine Claude-Session bei Schritt 3 von 5 mit Nutzungsständen, unten zwei Mitteilungen"></p>

Lotse sitzt oben in der Mitte des Bildschirms, am Notch des MacBooks oder als Pille auf einem externen Monitor. Ruht der Zeiger darauf, klappt die Insel auf.

## Was Lotse kann

- **Claude Code im Blick:** laufende Sessions mit Status, Fortschritt und Dauer, dazu die Nutzung der letzten fünf Stunden und der Woche. Ein Klick öffnet die Session.
- **Fragen aus der Insel beantworten:** Stellt Claude Code eine Frage mit einer Antwort, klickst du sie direkt an, auch wenn Claude gerade vorn ist. Im Chat erscheint sie erst mit „In Claude beantworten“ oder nach 45 Sekunden. „Später“ hält sie bis zu zehn Minuten in der kleinen Insel offen.
- **Der laufenden Session etwas nachschieben:** „Nachricht“ neben der arbeitenden Session öffnet ein Eingabefeld. Claude bekommt den Text nach dem laufenden Schritt, ohne Unterbrechung. „Angekommen“ steht erst da, wenn er übergeben ist. Endet der Auftrag vorher oder brichst du ihn ab, heißt es „Nicht angekommen“ und du kannst den Text kopieren. Nach einem Abbruch mit Esc erfährt Lotse das erst mit deinem nächsten Auftrag, spätestens nach zehn Minuten. Nur für Claude Code und nur bei Sessions, die nach dem Verbinden gestartet sind.
- **Was Claude geändert hat:** Die Fertig-Karte nennt die Dateien, die Claude Code in diesem Auftrag mit seinen Bearbeitungswerkzeugen geändert hat. Änderungen über Terminal-Befehle erfasst das nicht, ebenso wenig die der anderen Coding-KIs.
- **Freigaben aus der Insel:** erlauben oder ablehnen, ohne das Fenster zu wechseln. Bei riskanten Befehlen nennt Lotse den Grund und sperrt das Tastenkürzel zum Erlauben.
- **Dateien an Claude geben:** Datei auf die Insel ziehen und auf einer laufenden Session loslassen, oder aus der Ablage eine neue Session mit Auftrag und Ordner vorbereiten.
- **Andere Coding-KIs:** Codex, GitHub Copilot in VS Code, Grok Build (früher Cursor) und Antigravity erscheinen auf Wunsch genauso. Was dabei geht, steht [weiter unten](#andere-coding-kis).
- **Kalender:** nächster Termin, Wochenübersicht, Erinnerungen, „Beitreten“ für Zoom, Teams und Meet. Auf Wunsch sagt Lotse, wann du losgehen musst. Kalender lassen sich als Arbeit oder privat kennzeichnen.
- **Mitteilungen:** spiegelt, was andere Apps melden (Mail, Slack, Chrome und andere). Ein Filter legt fest, was die Insel aufklappen darf.
- **Während du weg warst:** War der Bildschirm mindestens zwei Stunden aus oder gesperrt, fasst eine Karte zusammen, was in der Zeit passiert ist.
- **Besprechungsmodus:** Im Call zeigt Lotse Hinweise ohne Inhalt, beim Teilen des Bildschirms klappt nichts von selbst auf. Private Termine erscheinen ohne Titel.
- **Musik:** steuert Spotify von einer schmalen Lippe am rechten Bildschirmrand, auf Wunsch auch auf anderen Geräten im Haus, samt Lautstärke.
- **Lautstärke:** Gesamtlautstärke, Ausgabegerät und die Apps, die gerade Ton ausgeben. Spotify und Apple Musik haben einen eigenen Regler.
- **Neben dem Dock:** Nutzungsstände, nächster Termin und die Ablage.
- **Ablage:** Dateien auf der Insel parken und später in jede App ziehen. Bilder wandelt Lotse auf Wunsch um (JPG, PNG, HEIC, PDF und andere), das Original bleibt.
- **Rechnungen per GiroCode zahlen:** Die Insel zeigt den Code zum Scannen mit der Banking-App, daneben Betrag, Empfänger, IBAN und Zweck. Wie die Rechnung dorthin kommt, steht [weiter unten](#zahlen-per-girocode).
- **Arbeitsplatz:** Fokus-Timer, Verlauf der Zwischenablage, Mitschnitt von Calls (nur Ton) mit Transkript auf dem Gerät.
- **Kleinigkeiten:** Wetter mit Vorhersage, Fenster am Bildschirmrand einrasten, Schnellzugriff auf Ordner, Meldungen zu Akku und Kopfhörern, fünf Farbschemata.

<p align="center"><img src="docs/bilder/freigabe.webp" width="840" alt="Claude bittet um eine Freigabe: Der Ring leuchtet golden, darunter stehen der Befehl npm test und die Knöpfe Ablehnen und Erlauben"></p>

## Voraussetzungen

- macOS 26 (Tahoe) oder neuer
- die Claude-App für den Mac mit dem Reiter „Code“ oder Claude Code im Terminal
- Apples Command Line Tools; fehlen sie, öffnet das Installationsskript den Dialog dafür

## Installieren

Am einfachsten über Claude. Im Reiter „Code“ der Claude-App einen Ordner wählen und schreiben:

> Installiere Lotse aus dem Repo `trostdennie-ship-it/lotse` und führe mich durch die Einrichtung. Halte dich an die CLAUDE.md im Repo.

Von Hand:

```bash
git clone https://github.com/trostdennie-ship-it/lotse.git ~/Lotse
~/Lotse/install.sh
```

Das Skript prüft die Voraussetzungen, legt einmalig ein eigenes Signatur-Zertifikat an, baut die App nach `/Programme` und startet sie. Danach öffnet sich der Einrichtungsassistent.

## Einrichten

Alles ist freiwillig und lässt sich später nachholen: Rechtsklick auf die Insel → Einstellungen … → Hilfe → „Einrichtung erneut öffnen“.

| Schritt | Wozu | Was du tust |
|---|---|---|
| Claude verbinden | Sessions, Status und Freigaben in der Insel | ein Klick, danach Claude-Sessions neu starten |
| Weitere KIs | Codex, Copilot, Grok Build, Antigravity in der Insel | „Verbinden“ klicken, bei Codex danach die Hooks bestätigen |
| Kalender | Termine und Erinnerungen | „Vollzugriff erlauben“ im Dialog von macOS |
| Mitteilungen | Mitteilungen anderer Apps | Festplattenvollzugriff für Lotse einschalten, Lotse neu starten |
| Extras | Fenster einrasten, Wetter-Ort, Farben | nach Geschmack |

Weitere Freigaben (Standort, Mikrofon, Systemaudio, Steuerung von Spotify) fragt macOS erst ab, wenn du die Funktion benutzt.

## Andere Coding-KIs

Lotse hört überall auf die Hooks, die das Werkzeug selbst anbietet. Deshalb geht nicht bei jedem gleich viel:

| | arbeitet / fertig | braucht dich | Freigabe aus der Insel | Nutzungsstände |
|---|---|---|---|---|
| Claude Code | ja | ja | ja | ja |
| Codex (ChatGPT-App, Terminal, VS Code) | ja | bei Freigaben | ja | nein |
| GitHub Copilot (VS Code, Terminal) | ja | bei Fragen; bei Freigaben sicher nur im Terminal | nein | nein |
| Grok Build, früher Cursor | ja | nur bei Fehlern | nein | nein |
| Antigravity | ja | bei Fragen und Fehlern | nein | nein |

Codex fragt nach dem Verbinden einmal, ob es Lotses Hooks vertrauen soll: in der ChatGPT-App unter Einstellungen → Hooks, im Terminal mit `/hooks`. Wartet dort eine Freigabe, erscheint sie zuerst in der Insel; nach 45 Sekunden ohne Antwort oder mit „In Codex ansehen“ fragt Codex selbst. Aufgaben in der Cloud laufen nicht auf deinem Mac und erscheinen deshalb nicht.

Die vier Anbindungen sind neu. Codex ist mit der ChatGPT-App getestet, die anderen drei folgen bisher nur der Dokumentation der Hersteller (Stand Dezember 2026).

## Zahlen per GiroCode

Lotse zeigt den GiroCode, gezahlt wird in deiner Banking-App. Lotse löst keine Überweisung aus, schickt nichts weg und weiß nicht, ob du gezahlt hast.

1. **Rechnung übergeben.** Gib Claude Code die Rechnung und schreib dazu:

   > Leg diese Rechnung als Zahlung für Lotse ab. Das Format steht in der README von `trostdennie-ship-it/lotse` unter „Zahlen per GiroCode“. Zeig mir vorher Empfänger, IBAN, Betrag und Zweck.

2. **Scannen.** Die Karte klappt in der Insel auf. Code mit der Banking-App scannen, Angaben mit der Rechnung vergleichen, in der App freigeben.
3. **Aufräumen.** „Erledigt“ legt die Datei in den Papierkorb und zeigt die nächste Zahlung. „Später“ schließt die Karte, die Zahlung bleibt im Menü von Lotse in der Menüleiste.

Du kannst die Datei auch selbst anlegen: eine JSON-Datei je Zahlung im Ordner `~/Claude/Lotse/Zahlungen/`. Den Ordner legt Lotse nicht an.

```json
{
  "girocode": "BCD\n002\n1\nSCT\n\nMuster GmbH\nDE89370400440532013000\nEUR1234.56\n\n\nRechnung 2027-17",
  "faellig": "2027-01-15",
  "sphaere": "Privat"
}
```

Die Zeilen im Code sind der Reihe nach: Kennung, Version, Zeichensatz, Überweisungsart, BIC (darf leer sein), Empfänger, IBAN, Betrag, Zweckschlüssel (leer), RF-Referenz oder leer, Verwendungszweck. Es steht immer nur eins von beiden da, Referenz oder Verwendungszweck. `faellig` und `sphaere` (von welchem Konto oder Topf) kannst du weglassen.

Lotse prüft Aufbau, Betrag und die Prüfziffer der IBAN. Dateien mit Fehlern zeigt es nicht an und vermerkt das im Protokoll. Ob IBAN und Betrag zur Rechnung passen, kann Lotse nicht wissen: Vergleiche sie vor der Freigabe. Im Besprechungsmodus bleibt die Karte verborgen.

## Tastenkürzel

| Kürzel | Wirkung |
|---|---|
| ⌃⌥I | Insel öffnen und offen halten, Esc schließt sie |
| ⌃⌥J | zur Session springen, die dich braucht |
| ⌃⌥Y | sichtbare Freigabe erlauben, bei riskanten Befehlen gesperrt |
| ⌃⌥N | sichtbare Freigabe ablehnen |

## Datenschutz

Lotse hat keinen eigenen Server, kein Konto und keine Nutzungsstatistik. Diese Funktionen sprechen mit der Außenwelt:

| Funktion | Wohin | Was |
|---|---|---|
| Wetter | Open-Meteo | der Ort, den du einträgst, und seine gerundeten Koordinaten |
| Losgehen | Apple Karten | Adresse des Termins und dein Standort |
| Route öffnen | Google Maps im Browser | Adresse des Termins, erst nach deinem Klick |
| Spotify-Geräte | Spotify | Anmeldung mit deiner eigenen Client-ID, Steuerbefehle |
| Cover | Bild-Server von Spotify | Abruf des Bildes zum laufenden Titel |
| Sonos | dein WLAN | Suche nach Lautsprechern, Steuerbefehle |
| Transkript | Apple | lädt einmalig das Sprachmodell, die Aufnahme bleibt auf dem Mac |
| Claude-Nutzung | Anthropic, über das installierte Claude Code | Abfrage deiner Nutzungsstände, läuft von selbst, sobald Claude Code da ist |
| Datei oder Auftrag an Claude | Claude-App | was du selbst übergibst |

Das liegt auf deinem Mac:

- `~/.claude/settings.json`: Beim Verbinden mit Claude kommen Hook-Einträge dazu. Vorher entsteht einmalig die Sicherung `settings.json.vor-lotse`, fremde Einträge bleiben stehen.
- Ebenso, nur wenn du sie verbindest: `~/.codex/hooks.json`, `~/.copilot/hooks/lotse.json`, `~/.cursor/hooks.json` und `~/.gemini/config/hooks.json`.
- `~/Library/Application Support/Lotse/`: Hook-Skripte, kurzlebige Ereignisse, Filterregeln und die Spotify-Anmeldung (nur für dein Benutzerkonto lesbar). Prompts, Dateiinhalte und Ausgaben von Werkzeugen lassen die Hooks weg. Bei einer Freigabe steht dort kurz, was du erlauben sollst, also der Befehl oder die Angaben des Werkzeugs, bei einer Frage von Claude ihr Wortlaut und die Antworten zur Auswahl. Lotse löscht diese Dateien, sobald es sie gelesen hat. Eine Nachricht an die laufende Session liegt im Unterordner `messages`, bis Claude sie abholt, höchstens zehn Minuten. Danach löscht Lotse sie, auch beim nächsten Start. Ins Protokoll kommt ihr Text nie.
- `~/Claude/Lotse/Zahlungen/`: offene Zahlungen als JSON-Dateien, nur wenn du sie dort ablegst oder ablegen lässt. „Erledigt“ verschiebt sie in den Papierkorb.
- `~/Library/Logs/Lotse.log`: Protokoll ohne Termin-, Projekt- und Dateinamen, höchstens zweimal 1 MB.
- `~/Documents/Lotse Mitschnitte/`: Aufnahmen und Transkripte, nur wenn du selbst aufnimmst.
- Anmelde-Schlüsselbund: das selbst erzeugte Zertifikat „Lotse Dev“.

**Mitschnitte:** Nimm nur auf, wenn alle Beteiligten vorher zugestimmt haben. In Deutschland ist das heimliche Aufnehmen nicht öffentlicher Gespräche strafbar (§ 201 StGB).

## Gut zu wissen

Lotse nutzt an drei Stellen Schnittstellen, die niemand zusichert: die Datenbank der Mitteilungszentrale, die Sitzungslinks der Claude-App und die Nutzungsabfrage von Claude Code. Ein Update von macOS oder Claude kann diese Funktionen vorübergehend lahmlegen. Die Risiko-Erkennung bei Freigaben ist eine Hilfe und ersetzt nicht den Blick auf den Befehl.

## Aktualisieren und entfernen

```bash
cd ~/Lotse && git pull && ./install.sh
```

```bash
~/Lotse/uninstall.sh
```

Das zweite Skript nimmt die Hooks aus Claude Code und den anderen Coding-KIs, löscht die App und nennt dir, was liegen bleibt.

## Mitmachen

Lotse ist ein Swift Package mit AppKit und SwiftUI und wird ohne Xcode-Projekt gebaut. Wie du baust und testest, steht in [CONTRIBUTING.md](CONTRIBUTING.md), die Architektur und alle bekannten Fallstricke in [CLAUDE.md](CLAUDE.md). Sicherheitslücken bitte vertraulich melden, siehe [SECURITY.md](SECURITY.md).

## Lizenz

Lotse steht unter der [MIT-Lizenz](LICENSE). Die Schrift Geist steht unter der [SIL Open Font License](Resources/Geist-OFL.txt).

Lotse ist ein unabhängiges Projekt und steht in keiner Verbindung zu Anthropic, Apple, Spotify, Sonos, Google, OpenAI, Microsoft, GitHub oder xAI. Alle Marken gehören ihren Inhabern.
