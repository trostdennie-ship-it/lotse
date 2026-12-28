# Lotse – Testmatrix

Stand 20.12.2026. Hier steht jede Ansicht, jeder Knopf, jede Geste und jedes Fenster, das der Code anbietet, und wie es geprüft wird.

**Spalte „Prüfung“**
- **S**: im Selbsttest `--selftest` (`IslandFlow` in `Drive.swift`). Läuft ohne App und ohne Bildschirm bei jedem Bau.
- **E**: in der laufenden App über den Testtreiber `LotseDrive` (`scripts/e2e.sh`). Die Nummer ist das Szenario in `scripts/e2e-szenarien.json`.
- **G**: nur bis zur Grenze geprüft. Der Knopf ist an seine Funktion angeschlossen (E21 `wired`), ausgelöst wird er nicht, weil er nach außen wirkt (Musik, Claude, Mitschnitt, Apps oder Webseiten öffnen).
- **P**: Probebild (`--snapshot`) ohne Ablauf.
- **–**: nicht automatisch prüfbar. Der Grund steht in der Zeile.

Wenn ein Knopf eine Funktion des Modells aufruft, ruft der Treiber genau diese Funktion auf: `selectTab`, `toggleWeek`, `closeWeek`, `setWeekRole`, `toggleForecast`, `pressEscape`, `togglePinned`, `openWeekFromDock`, `prepareForClaude`, `cancelForClaude`, `dismissPeek`, `clearNotices`, `restoreNotices`, `focus…`, `acceptDrop`, `post`. Die Maus wird nicht bewegt. Der Treiber setzt stattdessen eine virtuelle Maus im Insel-Controller und durchläuft damit dieselbe `checkMouse`-Prüfung wie die echte Maus.

## Insel – Gesten und Zustände

| Was | Erwartung | Prüfung |
|---|---|---|
| Maus auf die Pille | klappt nach `hoverDelay` auf, Reiter Überblick, Zähler 0 | S1, E01, E13 |
| Maus weg | klappt nach 0,35 s zu | S2, E01 |
| Neues Aufklappen | beginnt beim Überblick, egal welcher Reiter zuletzt offen war | S14, E11 |
| Kurz-Hinweis unter ruhendem Zeiger | öffnet erst bei echter Bewegung über der Kopfzeile | E13 (virtuell: Kopfzeile, bewegt) |
| Maus über der Hinweiskarte | Hinweis bleibt stehen (`holdPeek`) | – nur mit echter Maus auf der Karte |
| Dateien ziehen | Ablage-Ziel (`drop`), danach wieder klein | S11, E16 |
| Datei loslassen | landet in der Ablage, Reiter Ablage offen | E17 |
| Datei auf eine Session loslassen | Session nach vorn, ⌘V | G (`openSessionRoute`); das Zuklappen danach: E10 |
| Fenster an den Rand ziehen | Insel bleibt zu (`WindowSnap.dragging`) | – braucht echtes Fensterziehen |
| Vollbild-Space | Insel unsichtbar, keine Freigabe per Kürzel | – braucht Space-Wechsel |
| ⌃⌥I | öffnet und hält offen | S6, E08 |
| ⌃⌥I zweimal | wieder zu, auch ohne Maus | E09 |
| Esc (nur solange festgehalten) | schließt | S6, E08 |
| Esc ohne Festhalten | ändert nichts, die Taste bleibt frei | S6, E08 |
| Festgehalten und von außen zugeklappt | Festhalten endet, Esc wieder frei | S7, E10 **(Fehler gefunden und behoben)** |
| Festgehalten, Vollbild-Space | bleibt festgehalten, geht beim Zurückkommen wieder auf | S7b |
| ⌃⌥Y / ⌃⌥N | Freigabe erlauben / ablehnen, nur wenn sie sichtbar ist | – echte Claude-Freigabe nötig; Regeln: `Risk.selfTest` |
| ⌃⌥J | zur Session springen | G (`openSession`) |

## Insel – Kopfzeile

| Knopf | Funktion | Prüfung |
|---|---|---|
| Reiter Überblick / Fokus / Mixer / Ablage | `selectTab` | S14, E11 |
| WLAN-Symbol | öffnet Systemeinstellungen | – öffnet eine App |
| Ordner-Symbol | Menü Schnellzugriff | G (`showFolders`); Menü braucht Klick |

## Überblick

| Knopf / Kachel | Funktion | Prüfung |
|---|---|---|
| Wetter-Kachel | `toggleForecast`, schließt die Woche | S3, E04 |
| Wetter „Ort festlegen“ | Einstellungen | G (`askWeatherCity`) |
| Vorhersage ↗ | Wetter-App | – öffnet eine App |
| Datums-Kachel | `toggleWeek`, schließt die Vorhersage | S2, S3, E02, E04 |
| Datums-Kachel „Beitreten“ | Meeting-Link | – öffnet eine Webseite |
| Woche: Alle / Arbeit / Privat | `setWeekRole` | E05 |
| Woche ↗ | Kalender-App | – öffnet eine App |
| Woche ✕ | `closeWeek` | S3, E03 |
| Woche, Maus weg | Woche beim nächsten Aufklappen zu | S2, E02 |
| Fokus-Kachel ▶ / ❙❙ | `focusToggle` | S13, E20 |
| Musik-Kachel ⏮ ⏯ ⏭ | `musicAction` | G |
| Claude-Kachel, Session antippen | `openSession` | G |
| Mitteilungen „Leeren“ / „Rückgängig“ | `clearNotices` / `restoreNotices` | S12, E19 |
| Mitteilung ↗ / ✓ / „weitere zeigen“ | `open` / entfernen / aufklappen | – ↗ öffnet eine App; ✓ und „weitere“ sind reine Ansicht |
| „Nachricht“ an die arbeitende Session: Feld auf, Esc, Zuklappen, Freigabe dazwischen | E35, E36; `MessageCheck` (Fokus im Fenster, Höhe, Zustände); P `message-…` |
| Nachricht abschicken, „Angekommen“, „Nicht angekommen“, „Kopieren“, ✕ | – der Treiber schickt nie etwas an Claude; `MessageCheck`, `scripts/hooktest.sh`; im echten Chat von Hand |
| Geänderte Dateien in der Fertig-Karte | `MessageCheck` (Zählung, Text); P `done` mit `LOTSE_CHANGED=1`, `3`, `7` |
| Freigabe „Erlauben“ / „Ablehnen“ / „In Claude ansehen“ | `answer` | G – keine echte Freigabe beantworten |
| Frage, Klick auf eine Option | `pickOption` | S (Frage), E23b |
| Frage „Später“ | `askLater` | S (Frage), E23c |
| Frage „In Claude beantworten“, ⌃⌥J | `askInApp` | S (Frage), öffnet in echt eine App |
| Frage, Claude vorn, Zeiger auf der Karte beim Ablauf | `releaseFront`, `holdQuestions` | S (Frage), `scripts/hooktest.sh` |

## Kurz-Hinweise (Peek)

| Was | Prüfung |
|---|---|
| Mitteilung bei zugeklappter Insel: Hinweis, Zähler +1 | S9, E12 |
| „Später“ | S9, E12, E14 |
| „Öffnen“ / „Beitreten“ / Klick auf den Hinweis | G (`open` öffnet App oder Link) |
| Kleine Meldung (Laden, Kopfhörer) verschwindet nach 2,2 s | E15 |
| Große Karte bei offener Insel wartet bis zum Zuklappen | S10, E14 |
| Karte „Während du weg warst“: „Später“ / „Alles gesehen“ | G (`awayLater`, jetzt schon beim Start angeschlossen); P `away` |
| Karte „Losgehen“: Verkehrsmittel / „Später“ / „Route“ / „Erlauben“ / „Nicht jetzt“ | G (`leavePick`, `leaveLater`, `leaveAllow`, `leaveNotNow`); Rechnung: `Leave.selfTest`; P `leave`, `leave-ask` |
| Karte nach dem Update: „Freigeben“ / „Verbinden“ / „Später“ | E34; G (`fixGap` öffnet Dialog oder Systemeinstellungen); Regeln: `SetupGap.selfTest`; P `setup`, `setup-one` |
| Sprechblase bei fehlender Freigabe: „Später“ / „Nicht mehr zeigen“ / Datums-Kachel | E32, E33; P `hint-calendar`, `hint-accessibility`, `hint-done`, `hint-relearn` |
| Termin-Erinnerung mit Ton | – Ton wird im Test bewusst nicht ausgelöst; P `peek-cal` |
| Besprechungsmodus (Titel verborgen, beim Teilen stumm) | – braucht echten Call oder Bildschirmfreigabe |

## Fokus-Reiter

| Knopf | Prüfung |
|---|---|
| Fokus Start / Pause / Weiter / ↺ / − / + (5…120 Min) | S13, E20 |
| Zwischenablage: Eintrag antippen, Suche, „Leeren“ | G (`copyClip`); – die Suche ist ein Textfeld |
| Mitschnitt Start / Stopp / Neu / Nochmal | G (`toggleRecording`) – kein Mitschnitt im Test |
| Mitschnitt „Mitschreiben“ / „Text“ / „An Claude“ / „Zeigen“ | G (`transcribe`, `askClaude`) |
| Notiz (Textfeld) | – Tastatureingabe in der Insel nicht simulierbar |

## Mixer-Reiter

| Knopf | Prüfung |
|---|---|
| Lautstärke-Rad, Stumm, Ausgabegerät, App-Regler, Musiktasten | G (`setVolume`, `setMuted`, `setOutput`, `setAppLevel`, `musicAction`); P `mix` |

## Ablage-Reiter

| Knopf | Prüfung |
|---|---|
| „An Claude“ / „Alle an Claude“ / ✦ an einer Datei | `prepareForClaude`: S8, E18 |
| Bei Dateien für Claude bleibt die Insel offen, „Abbrechen“ gibt sie frei | S8, E18 |
| „Starten“ (neue Session) | G – öffnet Claude; das Zuklappen danach: E10 |
| „Bilder umwandeln“, Formate, „Im Finder zeigen“, „Fertig“ | – Umwandeln schreibt Dateien; P `stow` |
| „Leeren“, ✕ an einer Datei, Doppelklick, Datei herausziehen | – ändert die echte Ablage bzw. braucht echtes Ziehen; Einfügen und Entfernen: E17 (wird danach zurückgesetzt) |

## Fenster neben dem Dock

| Fenster | Prüfung |
|---|---|
| Termin am Dock: Knopf → Woche, Maus kommt nicht → zu nach 6 s | S4, E06 |
| Termin am Dock: Knopf → Woche, Maus kommt hinauf → bleibt offen | S5, E07 |
| Termin am Dock: „Los …“ / „Beitreten“ | – öffnet Google Maps bzw. den Meeting-Link |
| Termin am Dock: wann es steht | `DockEvent.selfTest`; Lage und Sichtbarkeit in jedem Schritt-JSON unter `fenster` (EventPanel) |
| Musik am Dock: ⏮ ⏯ ⏭, Raumwahl, Spotify öffnen | G – nichts auf Sonos oder Spotify auslösen |
| Musik am Dock: Lage | `DockSpot.selfTest`; Fensterrahmen im Schritt-JSON (DockPanel) |
| Claude-Nutzung rechts neben dem Dock: Ringe, übrig, „frei …“, Anmelde-Hinweis | `UsageText.selfTest`, `DockCheck` (Lücken, Rand, Übergang); P `dock-usage`, `dock-usage-narrow`, `dock-usage-login`; Fensterrahmen im Schritt-JSON (UsagePanel) |
| Musik am rechten Rand: Maus an den Rand → fährt heraus, Maus weg → nach 0,6 s zu | `DockSpot.selfTest` (Rand, öffnen, halten, schließen) – echte Mausbewegung nicht simulierbar |
| Schmale Fassung (180 Punkt), wenn 300 nicht neben das Dock passen | `DockSpot.selfTest` (schmal rechts/links); P `dock-usage-narrow`, `dock-event-narrow` |
| Musik-Lippe rechts mittig (9 × 80), öffnet nur auf der Lippe, hält offen über dem Menü, Bildschirm mit Dock sonst Hauptbildschirm, Fortschritt; Menü 180 hoch, ohne Musik 140 | `LipSpot.selfTest`; P `dock-music-lippe-zu`, `-leer`, `-auf`, `-auf-leer` |
| Lautstärke des Raums in der Lippe: Ziel (Sonos, Gruppe, Spotify-Gerät, Mac), Griff folgt sofort, Zwischenwerte zusammengefasst, Quelle bestätigt oder nimmt zurück, Griff an beiden Enden bündig | `RoomVolume.selfTest`, `KnobTrack.selfTest`; P `dock-music-lippe-auf` mit `LOTSE_VOLUME=0`, `100`, `x`; Treiber `tap volume-plus`/`volume-minus` (stellt die echte Lautstärke, in keinem Szenario). Von Hand: ziehen, Maus dabei aus dem Menü, Gruppe |
| Ablage am Dock: Datei ablegen, ✕, ✦ | – braucht echtes Ziehen; Lage: `DockShelfLayout.selfTest` |

## Andere Fenster

| Fenster | Prüfung |
|---|---|
| Einstellungen (6 Leisten) | – eigenes Fenster mit Schaltern, die echte Einstellungen ändern; das Zuklappen der Insel beim Öffnen deckt E10 ab |
| Einrichtungs-Assistent (7 Schritte) | P `--snapshot-setup 0…6`; Freigaben klickt nur die Person |
| Menüleiste: Einstellungen, Besprechungsmodus, Beenden | – Menü braucht echten Klick |
