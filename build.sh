#!/bin/zsh
# Builds Applicata.app (Apple silicon + Intel).
#   ./build.sh                     standard app        -> build/Applicata.app
#   EDITION=ai-safety ./build.sh   with an edition     -> build/ai-safety/Applicata.app
# An edition is the same app plus editions/<name>.json and snapshots of the packs it
# names (from packs/), installed on first launch and kept up to date from their source.
set -euo pipefail
cd "$(dirname "$0")"
EDITION="${EDITION:-}"
OUT="build${EDITION:+/$EDITION}"
APP="$OUT/Applicata.app"
VERSION="$(cat VERSION 2>/dev/null || echo 0.1.0)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
cp -R Resources/Fonts "$APP/Contents/Resources/Fonts"
cp -R Resources/Templates "$APP/Contents/Resources/Templates"

if [ -n "$EDITION" ]; then
  ED="editions/$EDITION.json"
  [ -f "$ED" ] || { echo "No edition file $ED"; exit 1; }
  mkdir -p "$APP/Contents/Resources/Edition/Packs"
  cp "$ED" "$APP/Contents/Resources/Edition/edition.json"
  for pack in $(/usr/bin/python3 -c 'import json,sys; print(" ".join(p["folder"] for p in json.load(open(sys.argv[1]))["packs"]))' "$ED"); do
    cp -R "packs/$pack" "$APP/Contents/Resources/Edition/Packs/$pack"
  done
fi

TMP="$(mktemp -d)"
for arch in arm64 x86_64; do
  swiftc -parse-as-library -O -target "$arch-apple-macos15.0" Sources/*.swift -o "$TMP/Applicata-$arch"
done
lipo -create "$TMP/Applicata-arm64" "$TMP/Applicata-x86_64" -output "$APP/Contents/MacOS/Applicata"
rm -rf "$TMP"
codesign --force --sign - "$APP" >/dev/null
echo "Built $APP ($VERSION${EDITION:+, edition $EDITION})"
