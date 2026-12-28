#!/bin/sh
# Entfernt Lotse: beendet die App, nimmt die Hooks aus Claude Code und den anderen Coding-KIs und löscht die App.
# Einstellungen, Protokoll und Mitschnitte bleiben liegen – die Pfade stehen am Ende.
# Meldungen in der Sprache des Macs: Deutsch oder Englisch. Von Hand: LOTSE_LANG=de|en
case "${LOTSE_LANG:-$(defaults read -g AppleLanguages 2>/dev/null | tr -d ' "()\n' | cut -c1-2)}" in de) DE=1 ;; *) DE=0 ;; esac
t() { if [ "$DE" = 1 ]; then printf '%s\n' "$1"; else printf '%s\n' "$2"; fi; }
APP=/Applications/Lotse.app
osascript -e 'quit app "Lotse"' 2>/dev/null || true
sleep 1
if [ -x "$APP/Contents/MacOS/Lotse" ]; then
    # Alles in einem Aufruf: Eine ältere Lotse-Fassung kennt nur den ersten Schalter und übergeht den Rest.
    "$APP/Contents/MacOS/Lotse" --disconnect-claude --disconnect-codex --disconnect-copilot --disconnect-grok --disconnect-antigravity \
        || t "Hinweis: Hooks aus der oben genannten Datei bitte von Hand entfernen." "Note: please remove the hooks from the file named above by hand."
fi
rm -rf "$APP"
if [ "$DE" = 1 ]; then cat <<'TXT'
Lotse ist entfernt. Liegen geblieben (bei Bedarf selbst löschen):
  ~/Library/Application Support/Lotse      Hook-Skripte, Filterregeln, Spotify-Anmeldung
  ~/Library/Logs/Lotse.log, Lotse.log.1    Protokoll
  ~/.claude/settings.json.vor-lotse        Sicherung von vor dem Verbinden
  ~/Documents/Lotse Mitschnitte            deine Aufnahmen
  Einstellungen:  defaults delete local.lotse.app
  Zertifikat „Lotse Dev“ in der Schlüsselbundverwaltung (Anmeldung)
TXT
else cat <<'TXT'
Lotse has been removed. Left in place (delete yourself if you like):
  ~/Library/Application Support/Lotse      hook scripts, filter rules, Spotify sign-in
  ~/Library/Logs/Lotse.log, Lotse.log.1    log
  ~/.claude/settings.json.vor-lotse        backup from before connecting
  ~/Documents/Lotse Mitschnitte            your recordings
  Settings:  defaults delete local.lotse.app
  Certificate “Lotse Dev” in Keychain Access (login)
TXT
fi
