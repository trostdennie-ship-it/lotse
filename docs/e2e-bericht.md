# Lotse – Bericht zum Komplett-Test (20.12.2026)

## Was getestet wurde

- **Testmatrix:** In `docs/e2e-matrix.md` steht jede Ansicht, jeder Knopf, jede Geste und jedes Fenster aus dem Code, jeweils mit der Prüfung dazu.
- **Selbsttest (`--selftest`):** 15 neue Abläufe des Insel-Modells (`IslandFlow`) laufen jetzt bei jedem Bau ohne App und ohne Bildschirm. Die echten Zeitgeber laufen mit, nur kurz eingestellt. Ergebnis: grün.
- **In der laufenden App:** `scripts/e2e.sh` hat 21 Szenarien mit 121 Einzelprüfungen abgespielt. **Alle 21 sind bestanden.** Der Treiber hat nach jedem Schritt den Zustand als JSON und ein Bild des eigenen Insel-Fensters geschrieben, nach `~/Library/Application Support/Lotse/e2e/<szenario>/`.
- **Gegenprobe:** Ich habe die Korrektur (Festhalten beim Zuklappen beenden) vorübergehend herausgenommen. Danach waren Selbsttest und Szenario 10 rot. Die Tests erkennen den Fehler also wirklich.

### Wie der Treiber arbeitet
Eine Datei `{"hook_event_name":"LotseDrive","run":"…","steps":[…]}` im Ereignis-Ordner startet einen Lauf. Die echte Maus wird nicht bewegt und es wird nichts geklickt. Der Insel-Controller bekommt stattdessen eine virtuelle Maus und durchläuft damit dieselbe `checkMouse`-Prüfung wie mit der echten. Solange ein Lauf dauert, nimmt die Insel keine echten Klicks an. Knöpfe löst der Treiber über dieselben Modell-Funktionen aus, die die Knöpfe aufrufen. Dafür habe ich die Inline-Closures in benannte Funktionen umgezogen (`selectTab`, `toggleWeek`, `closeWeek`, `setWeekRole`, `toggleForecast`, `pressEscape`, `prepareForClaude`, `cancelForClaude`). Nach dem Lauf räumt der Treiber auf: echte Maus zurück, Testmitteilungen und Probedatei weg, Ablage, Filter, Fokus und Zähler wie vorher.

Schritte: `hover-in`, `hover-out`, `drag-start`, `drag-end`, `wait <s>`, `tab <name>`, `tap <knopf>`, `open-week-dock`, `pin`, `esc`, `collapse-direct`, `post system|brief|card`, `drop-file`, `expect k=v …`, `wired`, `snap`.

## Gefundene und behobene Fehler

1. **Festgehaltene Insel blieb nach dem Zuklappen „festgehalten“.**
   - Ablauf: Die Insel ist mit ⌃⌥I offen. Dann klappt sie auf anderem Weg zu, etwa über „An Claude → Starten“ oder eine Datei, die auf eine Session gezogen wird.
   - Folge: `pinnedOpen` blieb wahr. Die Insel war zu, Esc blieb aber systemweit von Lotse belegt und kam in keiner anderen App mehr an, bis man Esc einmal drückte. Außerdem hielt Lotse die Insel intern weiter offen.
   - Behoben: Siehe Punkt 3, Szenario 10 und Selbsttest 7.
2. **Härtung, kein echter Fehler:** Die Funktion hinter „Später“ auf der Karte „Während du weg warst“ wurde bisher erst beim Anzeigen der Karte gesetzt. Solange die Karte zu sehen war, war der Knopf also immer angeschlossen. Sie wird jetzt schon beim Start gesetzt. So greift der Knopf auch bei anderen Wegen zur Karte nicht ins Leere, und die Prüfung „alle Knöpfe angeschlossen“ ist eindeutig.
3. **Fehlerklasse an der Wurzel:** Es gibt jetzt eine einzige Stelle, `IslandModel.resetTransient()`, die beim Zuklappen alles Vorübergehende zurücksetzt: Woche, Vorhersage, Festhalten (mit Freigabe der Tastatur) und Ablage-Ziel. Eine Ausnahme gibt es: Ist die Insel nur gerade unsichtbar, etwa in einem Vollbild-Space, bleibt ⌃⌥I festgehalten. Sie geht beim Zurückkommen wieder auf, wie bisher (Selbsttest 7b). Sie läuft bei jedem Übergang von „aufgeklappt“ zu etwas anderem, egal auf welchem Weg. Bisher gab es dafür Einzelfixes an verschiedenen Stellen.
4. **Protokoll am Dock-Termin unklar:** „Dock nicht unten oder kein Platz“ heißt jetzt genauer:
   - „Dock seitlich oder automatisch ausgeblendet“
   - „kein Dock zu sehen (Vollbild, gesperrt oder Bildschirm aus)“
   - „kein Platz links neben dem Dock“

## Was nicht testbar war und warum

- **Ob ein echter Klick den Knopf trifft** (Trefferfläche, Überdeckung): Synthetische Klicks landen in der App darunter (siehe CLAUDE.md), und die Insel ist für Bildschirm-Werkzeuge unsichtbar. Der Treiber prüft deshalb die Logik hinter dem Knopf, nicht die Klickfläche.
- **Alles mit Außenwirkung:**
  - Betroffen sind Musik (Sonos, Spotify), Claude-Freigaben und -Fragen, Sprung zur Session, Mitschnitt und Mitschreiben, „Beitreten“, „Route“ und Apps öffnen.
  - Geprüft habe ich nur, dass alle 27 Knopf-Funktionen angeschlossen sind (Szenario 21). Ausgelöst wurde keine davon.
- **Textfelder** (Notiz, Suche der Zwischenablage) und **Menüs** (Ordner-Schnellzugriff, Menüleiste): Dafür bräuchte es echte Tastatur oder Klicks.
- **Echtes Ziehen von Dateien und Fenstern, Vollbild-Spaces, Besprechungsmodus im echten Call:** Das lässt sich ohne echte Eingabe oder echten Call nicht herstellen. Den Ablauf beim Ziehen (Ablage-Ziel auf und zu) prüfen S11 und E16.
- **Einstellungen und Assistent:** Die Schalter ändern echte Einstellungen. Den Assistenten gibt es weiter als Probebild (`--snapshot-setup`).

## Dock-Frage vom 15.12.: „Wo ist der untere Teil von Lotse im Dock-Bereich?“

Am Dock gibt es drei Fenster. Keines davon steht immer da.

| Fenster | Steht nur, wenn … |
|---|---|
| Termin (links) | in den nächsten 8 Stunden ein Termin ansteht oder rechts Musik läuft |
| Musik (rechts) | Spotify oder Sonos gerade einen Titel hat |
| Ablage | gerade eine Datei gezogen wird |

Zusätzlich stehen sie nur, wenn das Dock unten steht, nicht automatisch ausgeblendet ist und daneben Platz ist.

Was das Protokoll zeigt:
- Fast immer läuft Lotse am breiten Bildschirm (2560 Punkt breit). Dort ist neben dem Dock Platz genug, und Termin und Musik standen tagsüber.
- Lücken gibt es bei gesperrtem Bildschirm, im Ruhezustand, im Vollbild und abends, wenn kein Termin mehr ansteht und keine Musik läuft. Dann steht dort mit Absicht nichts.
- Eine echte Grenze gibt es am **eingebauten MacBook-Bildschirm** (1512 Punkt breit): Damit ein Widget daneben passt, darf das Dock höchstens 896 Punkt breit sein (300 Punkt Widget + 8 Punkt Abstand auf jeder Seite). Dein Dock war laut Protokoll 870 bis 1310 Punkt breit, fast immer über 896. Am MacBook allein passt deshalb so gut wie nie eines der beiden Widgets.
- Bei gesperrtem Bildschirm schreibt die Dock-Musik „kein Platz neben dem Dock“, obwohl gar kein Dock zu sehen ist. Das ist nur eine ungenaue Protokollzeile.

**Antwort:** Einen Programmfehler finde ich nicht. Den genauen Zeitpunkt deiner Frage kenne ich nicht. Am wahrscheinlichsten war einer dieser Fälle: abends ohne Termin und Musik, oder du warst am MacBook ohne externen Bildschirm. Im zweiten Fall ist der Platz zu knapp. Ab jetzt nennt das Protokoll beim Termin den genauen Grund (siehe Punkt 4). Jedes Schritt-JSON des Treibers listet alle Lotse-Fenster mit Rahmen und Sichtbarkeit (`EventPanel` = Termin, `DockPanel` = Musik, `ShelfPanel` = Ablage).

**Umgesetzt nach deiner Wahl („Schmaler am MacBook“):** Passt die volle Breite (300 Punkt) nicht neben das Dock, nehmen Musik und Termin eine schmale Fassung mit 180 Punkt. Titel werden gekürzt. Die Musik zeigt dann nur ⏯ und ⏭ (Raumwahl und ⏮ gibt es in der Insel), der Termin zeigt rechts nur das Symbol. Am breiten Bildschirm bleibt alles wie bisher. Mit 180 Punkt passt ein Widget am MacBook, solange das Dock höchstens 1136 Punkt breit ist. Bei einem sehr vollen Dock bleibt es weiterhin weg. Geprüft im Selbsttest (`DockSpot`: schmal rechts, schmal links, breit links), Probebilder `dock-music-narrow`, `dock-event-narrow`, `dock-event-leave-narrow`.

## Stand auf dem Mac

`/Applications/Lotse.app` läuft jetzt mit dem Bau dieses Branches, also mit Testtreiber, und nicht mit `main`.

## Hinweis zum Datenschutz

Die Bilder und JSON-Dateien unter `~/Library/Application Support/Lotse/e2e/` zeigen echte Termine und Mitteilungen. Sie liegen nur auf dem Mac und gehören nicht ins öffentliche Repo.
