#!/bin/sh
# Installiert Lotse auf diesem Mac: prüft die Voraussetzungen, legt einmalig ein eigenes
# Signatur-Zertifikat an, baut die App und startet sie.  Aufruf: ./install.sh
set -e
cd "$(dirname "$0")"
# Meldungen in der Sprache des Macs: Deutsch oder Englisch. Von Hand: LOTSE_LANG=de|en
case "${LOTSE_LANG:-$(defaults read -g AppleLanguages 2>/dev/null | tr -d ' "()\n' | cut -c1-2)}" in de) DE=1 ;; *) DE=0 ;; esac
t() { if [ "$DE" = 1 ]; then printf '%s\n' "$1"; else printf '%s\n' "$2"; fi; }

say() { printf '\n== %s\n' "$1"; }
die() { printf '\n%s: %s\n' "$(t ABBRUCH STOPPED)" "$1" >&2; exit 1; }

say "$(t "Voraussetzungen" "Requirements")"
major=$(sw_vers -productVersion | cut -d. -f1)
[ "$major" -ge 26 ] || die "$(t "Lotse braucht macOS 26 (Tahoe) oder neuer. Hier läuft" "Lotse needs macOS 26 (Tahoe) or later. This Mac runs") $(sw_vers -productVersion)."
echo "macOS $(sw_vers -productVersion)$(t " – passt." ": fine.")"
if ! xcode-select -p >/dev/null 2>&1 || ! xcrun --find swift >/dev/null 2>&1; then
    xcode-select --install >/dev/null 2>&1 || true
    die "$(t "Die Command Line Tools von Apple fehlen. Es hat sich ein Fenster zum Installieren geöffnet – das dauert einige Minuten. Danach ./install.sh noch einmal starten." \
           "Apple’s Command Line Tools are missing. A window has opened to install them, which takes a few minutes. Then run ./install.sh again.")"
fi
echo "Swift: $(xcrun swift --version 2>&1 | head -1)"
[ -x /usr/bin/jq ] || die "$(t "/usr/bin/jq fehlt (gehört ab macOS 15 zum System). Ohne jq können die Claude-Hooks nichts melden." \
                              "/usr/bin/jq is missing (part of macOS since version 15). Without jq the Claude hooks can’t report anything.")"

# Eigenes Zertifikat: Damit erkennt macOS Lotse nach jedem Neubau wieder, und erteilte Freigaben
# (Kalender, Festplattenvollzugriff, Bedienungshilfen …) bleiben erhalten. Es verlässt diesen Mac nie.
# shellcheck disable=SC1111  # deutsche Anführungszeichen sind gewollt
say "$(t "Signatur-Zertifikat „Lotse Dev“" "Signing certificate “Lotse Dev”")"
if security find-identity -p codesigning | grep -q "Lotse Dev"; then
    t "Schon vorhanden." "Already there."
else
    T=$(mktemp -d)
    trap 'rm -rf "$T"' EXIT
    cat > "$T/cfg" <<'CFG'
[req]
distinguished_name=dn
x509_extensions=ext
prompt=no
[dn]
CN=Lotse Dev
[ext]
basicConstraints=critical,CA:false
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
CFG
    /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -keyout "$T/key.pem" -out "$T/cert.pem" -days 3650 -config "$T/cfg" >/dev/null 2>&1 \
        || die "$(t "Zertifikat konnte nicht erzeugt werden" "The certificate could not be created") (openssl)."
    P=$(uuidgen)
    /usr/bin/openssl pkcs12 -export -inkey "$T/key.pem" -in "$T/cert.pem" -name "Lotse Dev" -out "$T/lotse.p12" -passout "pass:$P" >/dev/null 2>&1 \
        || die "$(t "Zertifikat konnte nicht verpackt werden" "The certificate could not be packed") (openssl pkcs12)."
    security import "$T/lotse.p12" -k "$HOME/Library/Keychains/login.keychain-db" -P "$P" -T /usr/bin/codesign >/dev/null \
        || die "$(t "Zertifikat ließ sich nicht in den Anmelde-Schlüsselbund legen." "The certificate could not be added to the login keychain.")"
    security find-identity -p codesigning | grep -q "Lotse Dev" || die "$(t "Zertifikat wurde angelegt, wird aber nicht gefunden." "The certificate was created but can’t be found.")"
    # shellcheck disable=SC1111
    t "Angelegt. Fragt macOS beim Signieren nach dem Schlüsselbund, bitte „Immer erlauben“ wählen." "Created. If macOS asks about the keychain while signing, please choose “Always Allow”."
fi

say "$(t "Bauen und installieren" "Build and install")"
./build.sh

say "$(t "Fertig" "Done")"
if [ "$DE" = 1 ]; then cat <<'TXT'
Lotse liegt in /Programme und läuft. Beim ersten Start öffnet sich der Einrichtungsassistent
(sonst: Rechtsklick auf die Insel → Einstellungen … → Hilfe → „Einrichtung erneut öffnen“).

Stand der Einrichtung, jederzeit:
  cat "$HOME/Library/Application Support/Lotse/einrichtung.txt"
Protokoll:
  tail -30 "$HOME/Library/Logs/Lotse.log"
TXT
else cat <<'TXT'
Lotse is in /Applications and running. The setup assistant opens on first launch
(otherwise: right-click the island → Settings … → Help → “Open setup again”).

Setup status, at any time:
  cat "$HOME/Library/Application Support/Lotse/einrichtung.txt"
Log (in German):
  tail -30 "$HOME/Library/Logs/Lotse.log"
TXT
fi
