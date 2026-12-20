# Lotse – Hinweise für Claude

Lotse ist eine Notch-/Insel-App für macOS (Swift Package, AppKit + SwiftUI, kein Xcode-Projekt). Diese Datei sagt dir, wie du sie für jemanden installierst und einrichtest und worauf du beim Weiterbauen achten musst. Die Fallstricke unten sind alle echt vorgekommen.

## Installieren (wenn dich jemand darum bittet)

Sprich Deutsch und in einfachen Worten; die Person ist nicht unbedingt Entwicklerin.

1. **Repo holen**, falls noch nicht da – nach `~/Lotse`, nicht in einen temporären Ordner (dort liegt später auch der Weg zum Aktualisieren):
   `git clone https://github.com/trostdennie-ship-it/lotse.git ~/Lotse`
   Das Repo ist öffentlich, eine Anmeldung bei GitHub ist nicht nötig. Fehlt `git`, bietet macOS die Command Line Tools an – siehe nächster Schritt.
2. **`~/Lotse/install.sh` ausführen.** Lies die Ausgabe:
   - „Command Line Tools fehlen“ → es hat sich ein Fenster von Apple geöffnet. Bitte die Person, dort auf „Installieren“ zu klicken, warte, bis sie fertig meldet, und starte das Skript erneut.
   - Fragt macOS nach dem Schlüsselbund (beim Signieren), soll die Person „Immer erlauben“ wählen und ihr Mac-Passwort selbst eingeben.
   - Der Bau dauert ein bis zwei Minuten. Lass den Befehl bis zu zehn Minuten laufen.
3. **Prüfen, dass Lotse läuft:** `pgrep -x Lotse` und `tail -20 ~/Library/Logs/Lotse.log` (dort steht „Lotse gestartet“).
4. **Durch den Assistenten führen.** Er öffnet sich beim ersten Start von selbst (Fenster „Lotse einrichten“). Du siehst ihn nicht – erkläre der Person die Schritte und lies den Stand nach jedem Schritt aus
   `~/Library/Application Support/Lotse/einrichtung.txt` (wird alle fünf Sekunden aktualisiert).
   - **Claude:** Knopf „Mit Claude verbinden“. Ersatzweise `/Applications/Lotse.app/Contents/MacOS/Lotse --connect-claude`. Danach gelten die Hooks erst für neue Sessions – auch für diese hier erst nach einem Neustart.
   - **Kalender:** „Kalenderzugriff erlauben“, im macOS-Dialog „Vollzugriff erlauben“.
   - **Mitteilungen:** Festplattenvollzugriff für Lotse einschalten; macOS startet Lotse dabei neu.
   - **Extras:** nach Geschmack.
5. **Abschluss:** `einrichtung.txt` noch einmal lesen, offene Punkte nennen, und sagen, dass in dieser Session erst nach einem Neustart etwas in der Insel erscheint.

### Was du dabei nicht tun darfst

- **Keine Freigaben selbst erteilen.** Kalender, Festplattenvollzugriff, Bedienungshilfen, Bildschirmaufnahme, Mikrofon: Das klickt die Person in den Systemeinstellungen. Kein `tccutil`, kein Schreiben in TCC-Datenbanken, keine Steuerung der Systemeinstellungen per Skript.
- **Keine Klicks in die Insel simulieren.** Synthetische Klicks landen in der App darunter. Lass die Person klicken und lies im Protokoll nach („Klick in Insel …“).
- **`~/.claude/settings.json` nicht von Hand umschreiben.** Dafür gibt es `--connect-claude` und `--disconnect-claude`; sie lassen fremde Einträge stehen und legen `settings.json.vor-lotse` als Sicherung an. Ist die Datei kein gültiges JSON, bricht Lotse ab – dann zeig der Person das Problem, statt die Datei zu überschreiben.

## Wenn etwas nicht geht

| Beobachtung | Ursache und Abhilfe |
|---|---|
| Insel zeigt keine Claude-Session | Hooks fehlen (`einrichtung.txt`) oder die Session lief schon vor dem Verbinden – neu starten. Hooks melden nur, solange Lotse läuft (`pgrep -x Lotse`). |
| Keine Mitteilungen anderer Apps | Festplattenvollzugriff fehlt, oder die App darf selbst nicht melden. In Systemeinstellungen → Mitteilungen muss für die App „Mitteilungen erlauben“ und „Mitteilungszentrale“ an sein. Wer keine Banner will, nimmt nur den Haken bei „Schreibtisch“ heraus. |
| Gmail kommt nicht an | Kommt als Web-Push aus Chrome: in Gmail „Desktop-Benachrichtigungen“ einschalten und in `chrome://settings/content/notifications` mail.google.com erlauben. |
| Termine doppelt | Google Kalender meldet zusätzlich über Chrome. `calendar.google.com` in `chrome://settings/content/notifications` blockieren – Lotse erinnert selbst. |
| Termin-Meldung aus einem Kalender, der gar nicht angezeigt wird | Die macOS-Kalender-App meldet unabhängig von Lotse. Lotse verwirft solche Mitteilungen anhand des Titels, wenn der Kalender in Einstellungen → Kalender ausgeschaltet ist. |
| Kalender leer | Konto fehlt in Systemeinstellungen → Internetaccounts (dort „Kalender“ einschalten), oder der Kalender ist in Lotse ausgeschaltet. |
| Nutzungsstände (5 Stunden / Woche) leer | Claude Code ist im Terminal nicht angemeldet: `claude` starten, `/login`. |
| Freigaben nach jedem Neubau weg | Das Zertifikat „Lotse Dev“ fehlt, die App ist nur ad hoc signiert. `./install.sh` legt es an. |
| Fenster rasten nicht ein | Bedienungshilfen für Lotse fehlen. |
| Mitschnitt startet nicht | Beim ersten Mal fragt macOS nach Bildschirm-/Systemaudioaufnahme und Mikrofon; falls es danach nicht läuft, Lotse neu starten. |

Protokoll: `~/Library/Logs/Lotse.log`. Einstellungen: `defaults read local.lotse.app`.

## Weiterbauen

- **Bauen und installieren:** `./build.sh` (signiert mit „Lotse Dev“, installiert nach `/Applications/Lotse.app`, startet neu). `./build.sh --no-install` baut nur.
- **Aufbau:** `main.swift` (Fenster, Maus, Start, Probebilder), `Model.swift`, `Views.swift` (die Insel), `Sources.swift` (Kalender, Claude, Mitteilungen, Musik), `Settings.swift`, `Onboarding.swift` (Assistent), `ClaudeHooks.swift` (Einträge in settings.json), dazu je eine Datei pro Baustein (Recorder, Transcriber, Clipboard, Snap, Weather, Risk, NoticeFilter …). `Entwurf/` ist nicht im Build.
- **Prüfen ohne Bildschirm:** `screencapture` und Bildschirm-Werkzeuge sehen die Insel nicht. Stattdessen
  `.build/release/Lotse --snapshot <png> <modus> [--notch] [--amber]` (Modi u. a. `compact`, `peek`, `ask`, `question`, `expanded`, `work`, `mix`, `stow`, `week`) und
  `.build/release/Lotse --snapshot-setup <png> <0…5>` für den Assistenten. In Probebildern fehlen Inhalte von `ScrollView` und Textfeldern; im Assistenten-Bild stimmen Fensterfarben und Knopfbeschriftungen nicht – das ist nur das Rendering.
- **Selbsttest:** `.build/release/Lotse --selftest` (Insel-Abläufe, Risiko-Regeln, Einrast-Zonen, Hook-Einträge).
- **Durchtesten in der laufenden App:** `scripts/e2e.sh [filter]` spielt `scripts/e2e-szenarien.json` über den Testtreiber `LotseDrive` (`Drive.swift`) ab: virtuelle Maus im Controller, Knöpfe über dieselben Modell-Funktionen, Zustand + Bild je Schritt nach `~/Library/Application Support/Lotse/e2e/`. Die Bilder zeigen echte Termine – nie ins Repo. Testmatrix: `docs/e2e-matrix.md`. Neue Knöpfe bekommen eine benannte Modell-Funktion (keine Inline-Closure), damit der Treiber sie erreicht.
- **Beim Zuklappen** setzt `IslandModel.resetTransient()` alles Vorübergehende zurück (Woche, Vorhersage, Festhalten per ⌃⌥I, Ablage-Ziel). Neue Zustände dieser Art gehören dort hinein, nicht in Einzelfixes.
- **Beispiele in der echten Insel:** eine JSON-Datei mit `"hook_event_name":"LotseDemo"` (Felder `title`, `body`, `brief`, `symbol`, `card`, `app`) oder `"LotseTour"` nach `~/Library/Application Support/Lotse/events/` legen.

### Was man wissen muss, bevor man etwas ändert

- **Modale Dialoge vermeiden** (`runModal`). SwiftUI misst die Pille währenddessen nicht neu, die Insel klappt dann an der falschen Stelle auf. `panel.begin` nehmen und die Insel vorher einklappen.
- **Kein `TabView` für Fenster mit vielen Reitern.** macOS 26 versteckt Reiter hinter einem Pfeil, sobald der Platz knapp wird. Einstellungen und Assistent haben deshalb eigene Leisten.
- **Beim ersten Start keine Dialoge aus dem Nichts.** Kalender und Bedienungshilfen fragt erst der Assistent an (`OnboardingWindow.done`).
- **Die Mitteilungen kommen aus der Datenbank der Mitteilungszentrale** (`~/Library/Group Containers/group.com.apple.usernoted/db2/db`), nur lesend. Das ist kein öffentliches Format und kann sich mit macOS ändern.
- **Sprung zur Session und Sitzungstitel** nutzen Interna der Claude-App (`claude://code/continue?session=…`, `~/Library/Application Support/Claude/claude-code-sessions/`); die Nutzungsstände fragt `Usage.swift` beim mitgelieferten Claude Code ab. Beides kann mit einem Update der Claude-App brechen.
- **Chat und Cowork lassen sich nicht als laufende Arbeit anzeigen.** Sie hinterlassen nichts auf der Platte und kennen keine Hooks; über die Bedienungshilfen ist nur die gerade offene Ansicht lesbar. Ein Versuch damit wurde wieder ausgebaut – es bleiben die Fertig-Mitteilungen der Claude-App.
- **„Losgehen" (`Leave.swift`)** fragt den Standort nur über die Insel-Karte („Erlauben"), nie von selbst und nie vor dem Assistenten. Fahrzeiten kommen von Apple Karten (MapKit) – ohne Verkehrslage; der Knopf öffnet die Route in Google Maps. Ins Protokoll kommen nur Minuten, keine Adressen oder Terminnamen. Vorführen: `{"hook_event_name":"LotseLeave","minutes":5}` nach `events/` (negativ = spät dran).
- **Claude-Nutzung am Dock (`DockUsage.swift`)** steht rechts neben dem Dock (dort, wo früher die Musik stand): Ringe für 5 Stunden und Woche, „noch … %“ und wann es wieder frei wird. Die Werte kommen aus `Usage.swift`; solange das Widget steht, fragt Lotse alle zehn Minuten nach, auch ohne laufende Session. Ist Claude Code im Terminal nicht angemeldet, zeigt es „Claude Code neu anmelden“ (die Antwort hat dann keine `subscription_type`). Probebilder: `dock-usage`, `dock-usage-narrow`, `dock-usage-login`.
- **Musik-Lippe (`DockMusic.swift`, `LipSpot`, `DockMusicWindow`)** sitzt senkrecht mittig am rechten Bildschirmrand: 9 × 80 pt, schwarz wie die Ruhe-Pille, immer da (auch ohne Musik), darin ▶ – grau ohne Musik, blau, wenn Musik läuft. Maus auf die Lippe → das Musik-Menü (Cover, Titel, Raumwahl, ⏮ ⏯ ⏭, Fortschritt; ohne Musik „Nichts läuft“ + „Spotify fortsetzen“ = `IslandModel.resumeMusic`) wächst wie das Dock nach 0,4 s Verweilen heraus (`LipSpot.openDelay`, Abfrage 15/s), verlässt die Maus Menü samt 12-pt-Puffer, fährt es sofort ein (`closeDelay` = 0). Die Bewegung ist eine einzige Form (`MusicLipMorph`/`LipForm`), gleichmäßig geschoben (`LipSpot.motion`, ease-in-out 0,35 s) statt gefedert; der Inhalt blendet verzögert ein. Nach dem Schrumpfen tauscht das Menü-Fenster gegen die 9-pt-Lippe (beim Schrumpfen nimmt es keine Klicks an). Die Insel am Notch verhält sich beim Hover genauso: gemeinsame Werte `IslandModel.hoverOpenDelay` (0,4 s, Vorgabe des Reglers `hoverDelay`; der alte Standard 0,2 wurde einmalig angehoben), `closeDelay` (0) und `hoverMotion` (ease-in-out 0,35 s). Nur Hover-Änderungen nutzen sie (`hoverDriven`); Hinweise, Ziehen, Tastenkürzel federn weiter mit `IslandModel.spring`/`closeSpring`. Einzelbilder der Bewegung: Modus `dock-music-lippe-film <ordner>`; solange das Raumwahl-Menü offen ist, bleibt es. Bildschirm: der mit dem Dock (Rahmen über die Bedienungshilfen, nur lesend), sonst der Hauptbildschirm. Das Menü-Fenster ist nur im Fenster-Stapel, solange es offen ist; die Lippe nimmt also nur ihre 9 pt Klicks weg. In Vollbild-Spaces ist die Lippe wie die Insel nicht zu sehen (`isOnActiveSpace`), dort öffnet auch nichts. Schalter: Einstellungen → Dock (`dockMusicOn`); ist er an, zeigt die Pille oben nur das Cover. Kein Boot an der Lippe. Probebilder: `dock-music-lippe-zu`, `-leer`, `-auf`, `-auf-leer`; `dock-music` = nur das Menü (die Raumwahl erscheint im Probebild als Verbotszeichen – das ist nur das Rendering von `Menu`).
- **Glas wie das Dock (`DockGlass`, `DockShadow`, `DockInk` in `DockMusic.swift`).** Termin, Nutzung und Ablage sind dem Dock-Glas von macOS 26 nachgemessen (Dunkelmodus, auf einfarbigem Grund grau/weiß/schwarz/dunkelgrau, Bildschirmfoto pro Pixel): klares Systemglas `.glassEffect(.clear)` minus 7 Stufen (`plusDarker`), 1-px-Lichtkante + 35 Stufen und zweite Reihe + 2 (`plusLighter`), Schatten sehr weich (Schwarz 2 %, Radius 14, 4 pt nach unten) in einem eigenen Fenster ohne Mausereignisse, damit er keine Klicks schluckt. Lage: Glas so groß wie die Symbolliste der Bedienungshilfen, oben 1 pt unter dem freigehaltenen Streifen; Ecken `DockSpot.radius` (0,31 × Höhe, 22 pt bei 70 pt), Abstand 8 pt. Zum Nachmessen ein Fenster mit einfarbiger Fläche unter das Dock legen (normale Ebene) und `screencapture` – auf Hintergrundbildern lassen sich Kanten und Schatten nicht sauber trennen. Hellmodus ist noch nicht nachgemessen. Der gelesene Dock-Rahmen steht im Protokoll („Dock-Rahmen …“). Probebilder zeigen das Systemglas nicht.
- **Abstände (`Raster` in `Views.swift`).** Inhalt hält zu jedem Rand der Inselfläche `Raster.edge` = 12 pt (links, rechts, unten), Karten untereinander `Raster.gap` = 10 pt. Die Fläche ist seitlich um die Ohren der Notch-Form (`NotchShape.earWidth`, 7 pt) schmaler als das Fenster: seitliche Polster daher `Raster.side` (= 19), der Inhaltsbereich `contentWidth − 2 × earWidth` breit. Dock-Widgets: seitlich so viel wie über und unter dem Inhalt (`DockSpot.inset`), außer in der schmalen Fassung. Musik-Menü: 14 pt rundum, Höhe aus dem Inhalt (`LipSpot.menuSize`). Nachmessen mit `LOTSE_H=1300 LOTSE_BG=key LOTSE_SCALE=1 … --snapshot`.
- **Schmale Fassung am Dock:** Passen 300 Punkt nicht neben das Dock (MacBook-Bildschirm), nehmen Nutzung und Termin die schmale Fassung mit 180 Punkt (`DockSpot.narrowWidth`, gekürzte Titel, weniger Knöpfe).
- **Termin am Dock (`DockEvent.swift`)** steht links neben dem Dock, wenn in den nächsten acht Stunden ein Termin ansteht oder rechts die Nutzung steht (dann „Heute nichts mehr“). Solange es steht, nennt die Laufschrift oben keinen Termin (`dockEventHint`); die Erinnerungskarte kurz vorher bleibt. Die Ablage am Dock setzt sich außen daneben oder liegt bei Platzmangel an seiner Stelle. Probebilder: `dock-event`, `dock-event-leave`, schmal mit Endung `-narrow`.
- **Raumwahl im Musik-Widget (`SpotifyConnect.swift`, `Sonos.swift`).** Spotify-Geräte über die Web-API (Client-ID legt die Person selbst auf developer.spotify.com an, Redirect `http://127.0.0.1:43821/callback`, Token im Schlüsselbund). Sonos meldet Spotify dort nicht zuverlässig, deshalb findet Lotse die Räume per SSDP und füllt die Warteschlange über UPnP (Spotify = Dienst 9, Kontonummer aus den Sonos-Favoriten). Braucht die Freigabe „Lokales Netzwerk“.
- **Datei auf eine Session ziehen (`ToClaude.give`).** Beim Hineinziehen stehen rechts die drei zuletzt aktiven, noch nicht fertigen Sessions; welche getroffen ist, entscheidet `HostView.draggingUpdated` anhand von `dropFrames`. Nach dem Loslassen kommt die Session nach vorn, die Pfade gehen als Text in die Zwischenablage (als „Transient“ markiert, also nicht im Verlauf), Lotse drückt ⌘V und legt danach den alten Inhalt zurück. Das ⌘V ist ein Tastendruck an die Claude-App bzw. das Terminal, nicht an die Insel; Wohin es geht, sagt `openSessionRoute` (dieselbe Weiche wie `openSession`): Eingefügt wird nur bei einer per Link geöffneten Unterhaltung (1,2 s Wartezeit, bis sie gewechselt hat) oder im Terminal der Session – ist nur „irgendeine“ Claude-Unterhaltung offen, bleibt es beim Kopieren mit Hinweis, ebenso ohne Bedienungshilfen. Probebild: `drop-session`.
- **Der Freigabe-Hook wartet höchstens 45 Sekunden** auf eine Antwort aus der Insel und endet sonst ohne Entscheidung – dann fragt Claude selbst. Bei `AskUserQuestion` wartet er gar nicht.
- **Außerhalb von „Dokumente“ signieren.** Der Finder hängt dort Attribute an, an denen `codesign` scheitert; `build.sh` baut deshalb in `$TMPDIR`.
- **Texte in der Oberfläche sind deutsch**, mit „du“. Keine Notizen, keine Aufgabenliste, das Pixel-Segelboot bleibt das Maskottchen.
