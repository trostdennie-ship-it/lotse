#!/bin/sh
# Richtet die Anzeige der Claude-Arbeiten aus der Cloud ein: Schlüsselpaar, zwei Zugangswörter und das Plugin als ZIP.
# Aufruf: scripts/cloud-einrichten.sh https://<name>.<konto>.workers.dev <Zielordner für das ZIP>
# Der private Schlüssel und das Lesewort bleiben auf diesem Mac. Ausgegeben werden nur die Prüfsummen für den Worker (cloud/worker.js).
set -eu
umask 077
URL=${1:?Adresse des Workers fehlt}
OUT=${2:?Zielordner für das ZIP fehlt}
case "$URL" in https://*) ;; *) echo "Die Adresse muss mit https:// beginnen." >&2; exit 1 ;; esac
case "$URL" in *[!A-Za-z0-9.:/-]*) echo "Die Adresse enthält unerlaubte Zeichen." >&2; exit 1 ;; esac
HERE=$(cd "$(dirname "$0")/.." && pwd)
DIR="$HOME/Library/Application Support/Lotse/cloud"
if [ -e "$DIR/privat.pem" ]; then
    echo "Schon eingerichtet: $DIR. Für einen neuen Schlüssel den Ordner vorher umbenennen." >&2; exit 1
fi
mkdir -p "$DIR" "$OUT"
OUT=$(cd "$OUT" && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
openssl genrsa -out "$TMP/privat.pem" 4096 2>/dev/null
cp -R "$HERE/cloud/plugin" "$TMP/lotse-melder"
openssl rsa -in "$TMP/privat.pem" -pubout -out "$TMP/lotse-melder/melder.pem" 2>/dev/null
WRITE=$(openssl rand -hex 32)
READ=$(openssl rand -hex 32)
printf '{"url":"%s","token":"%s"}\n' "$URL" "$WRITE" > "$TMP/lotse-melder/melder.json"
printf '{"url":"%s","token":"%s"}\n' "$URL" "$READ" > "$TMP/lotse.json"
(cd "$TMP/lotse-melder" && zip -qr "$OUT/lotse-melder.zip" . -x '*__pycache__*' '*.DS_Store')
mv "$TMP/privat.pem" "$TMP/lotse.json" "$DIR/"
sum() { printf '%s' "$1" | openssl dgst -sha256 | sed 's/^.*= *//'; }
echo "WRITE_HASH=$(sum "$WRITE")"
echo "READ_HASH=$(sum "$READ")"
echo "Plugin: $OUT/lotse-melder.zip"
