#!/bin/sh
# Schreibt Resources/Lotse-Symbol.png und Lotse.icns aus der Zeichnung in Mascot.swift. Vorher bauen: swift build -c release
set -e
cd "$(dirname "$0")/.."
.build/release/Lotse --snapshot "$PWD/Resources/Lotse-Symbol.png" app-icon
SET="$(mktemp -d)/Lotse.iconset"
mkdir -p "$SET"
for s in 16 32 128 256 512; do
    sips -z $s $s Resources/Lotse-Symbol.png --out "$SET/icon_${s}x${s}.png" >/dev/null
    sips -z $((s * 2)) $((s * 2)) Resources/Lotse-Symbol.png --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o Resources/Lotse.icns
echo "Geschrieben: Resources/Lotse.icns"
