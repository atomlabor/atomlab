#!/bin/bash
# Baut "Anmite Touch.app" für Apple Silicon und packt sie als ZIP nach dist/.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --arch arm64
APP="dist/Anmite Touch.app"
rm -rf dist && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --arch arm64 --show-bin-path)/AnmiteTouch" "$APP/Contents/MacOS/"
cp Resources/Info.plist "$APP/Contents/"
SET=$(mktemp -d)/AppIcon.iconset && mkdir "$SET"
for s in 16 32 128 256 512; do
  sips -z $s $s Resources/AppIcon.png --out "$SET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) Resources/AppIcon.png --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o "$APP/Contents/Resources/AppIcon.icns"
# Eigenes Zertifikat über SIGN_IDENTITY, sonst Ad-hoc. Mit festem Zertifikat bleiben die Rechte nach Updates erhalten.
codesign --force --options runtime --sign "${SIGN_IDENTITY:--}" "$APP"
codesign --verify --strict "$APP"
ditto -c -k --keepParent "$APP" dist/Anmite-Touch.zip
echo "Fertig: $APP"
