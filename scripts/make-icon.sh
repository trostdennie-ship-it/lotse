#!/bin/sh
# Schreibt Resources/Lotse.icns aus Lotse-Symbol.png (mit Glaslinse) und Lotse-Symbol-klein.png (bis 64 Pixel: nur der Ring, sonst wird es Matsch).
set -e
cd "$(dirname "$0")/.."
SET="$(mktemp -d)/Lotse.iconset"
mkdir -p "$SET"
bild() { if [ "$1" -le 64 ]; then SRC=Resources/Lotse-Symbol-klein.png; else SRC=Resources/Lotse-Symbol.png; fi; sips -z "$1" "$1" "$SRC" --out "$SET/$2.png" >/dev/null; }
for s in 16 32 128 256 512; do
    bild $s "icon_${s}x${s}"
    bild $((s * 2)) "icon_${s}x${s}@2x"
done
iconutil -c icns "$SET" -o Resources/Lotse.icns
echo "Geschrieben: Resources/Lotse.icns"
