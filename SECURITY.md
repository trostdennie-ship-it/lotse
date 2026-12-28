# Sicherheit

Lotse liest Mitteilungen und Termine, beantwortet Freigaben für Claude Code und gibt Nachrichten an laufende Sessions weiter. Fehler an diesen Stellen nehmen wir ernst.

**Bitte melde Sicherheitslücken nicht als öffentliches Issue**, sondern vertraulich über [Report a vulnerability](https://github.com/trostdennie-ship-it/lotse/security/advisories/new). Hilfreich sind die Version (Commit), die macOS-Version und die Schritte zum Nachstellen. Schick keine echten Termine, Mitteilungen oder Tokens mit.

Gepflegt wird der aktuelle Stand von `main`. Das Projekt ist ein Freizeitprojekt, feste Antwortzeiten gibt es nicht.

## Besonders interessant

- Befehle, die Lotse in einer Freigabe unvollständig oder falsch anzeigt
- Prompts, Dateiinhalte oder Zugangsdaten in Ablage oder Protokoll
- Wege, wie ein anderes Benutzerkonto oder ein Gerät im Netz Lotse steuern kann
- Wege, Claude über Lotses Postfach eine Nachricht unterzuschieben, die niemand in der Insel getippt hat

## Bekannte Grenzen

- Programme, die unter deinem Benutzerkonto laufen, können Lotses Ereignis-Ordner beschreiben. macOS trennt sie dort nicht voneinander. Ein solches Programm könnte auch eine wartende Freigabe oder Frage selbst beantworten, bei einer Frage nur mit einer der angebotenen Antworten. Es hat dann aber bereits Zugriff auf deinen Mac und deine Claude-Einstellungen.
- **Nachrichten an die laufende Session sind ein Weg, Claude Anweisungen zu geben.** Lotse nimmt sie nur aus dem Eingabefeld der Insel an, nie aus dem Netz, aus Links oder aus Testbefehlen. Sie liegen im Ordner `~/Library/Application Support/Lotse/messages/` (Rechte 0700, Dateien 0600), je eine Datei für genau eine Session und einen Auftrag, höchstens 1000 Zeichen und zehn Minuten gültig. Der Hook prüft das alles selbst noch einmal, folgt keinen Verweisen und löscht die Datei beim Abholen. **Das Restrisiko:** Ein Programm unter deinem Benutzerkonto kann eine solche Datei selbst anlegen, wenn es Session und Auftrag kennt, und Claude hielte den Text für deinen. Verhindern kann Lotse das nicht. Ein solches Programm könnte auch gleich deine Claude-Einstellungen ändern. Was Claude daraufhin tut, unterliegt weiter deinen Freigaben.
- Die Risiko-Erkennung arbeitet mit Mustern und kann Befehle übersehen.
- Die App ist mit einem selbst erzeugten Zertifikat signiert und nicht von Apple beglaubigt. Deshalb wird sie auf deinem Mac gebaut und nicht als fertiger Download angeboten.
