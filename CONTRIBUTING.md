# Mitmachen

Schön, dass du helfen willst. Fehlerberichte und Pull Requests sind auf Deutsch oder Englisch willkommen.

## Bauen und testen

Du brauchst macOS 26 und Apples Command Line Tools.

```bash
./build.sh --no-install            # baut nach build/Lotse.app
.build/release/Lotse --selftest    # Regeln, Abläufe, Hooks, Abstände
shellcheck ./*.sh scripts/*.sh     # Skripte (brew install shellcheck)
```

`./build.sh` ohne Zusatz ersetzt die installierte App und startet sie neu. Abläufe in der laufenden App prüft `scripts/e2e.sh`, was dabei abgedeckt ist, steht in [docs/e2e-matrix.md](docs/e2e-matrix.md).

## Bevor du etwas änderst

Lies den Abschnitt „Weiterbauen“ in der [CLAUDE.md](CLAUDE.md). Die Fallstricke dort sind alle echt vorgekommen.

- Zu einem Fehler gehört ein Fall im Selbsttest, der ohne die Korrektur scheitert.
- Texte in der Oberfläche gibt es deutsch (mit „du“) und englisch, beide nebeneinander: `L("Später", "Later")`.
- Ins Protokoll kommen keine Termin-, Projekt-, Datei- oder Kontonamen.
- Neue Verbindungen nach außen gehören in die Tabelle „Datenschutz“ der README.
- Ändert sich die README, ändere beide Fassungen: `README.md` und `README.en.md`.
- Bilder und Testdaten zeigen nie echte Termine, Namen oder Mitteilungen.

## Pull Requests

Ein Thema je Pull Request, mit einem Satz zum Warum. Ändert sich etwas Sichtbares, häng ein Probebild an (`Lotse --snapshot <png> <modus> --notch`). Bei größeren Umbauten bitte zuerst ein Issue öffnen.
