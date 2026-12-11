#!/bin/zsh
# Builds Applier.app (Apple silicon + Intel).
#   ./build.sh                     standard app        -> build/Applier.app
#   EDITION=ai-safety ./build.sh   with an edition     -> build/ai-safety/Applier.app
# An edition is the same app plus editions/<name>.json and snapshots of the packs it
# names (from packs/), installed on first launch and kept up to date from their source.
set -euo pipefail
cd "$(dirname "$0")"
EDITION="${EDITION:-}"
OUT="build${EDITION:+/$EDITION}"
APP="$OUT/Applier.app"
VERSION="$(cat VERSION 2>/dev/null || echo 0.1.0)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
# Which release download this copy updates itself from (an edition names its own).
ASSET="Applier.zip"
[ -n "$EDITION" ] && ASSET="$(/usr/bin/python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("asset","Applier.zip"))' "editions/$EDITION.json")"
/usr/libexec/PlistBuddy -c "Add :ApplierUpdateAsset string $ASSET" "$APP/Contents/Info.plist"
cp -R Resources/Fonts "$APP/Contents/Resources/Fonts"
cp -R Resources/Templates "$APP/Contents/Resources/Templates"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp Resources/Icon/wordmark.svg Resources/Icon/pliers.svg "$APP/Contents/Resources/"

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
  swiftc -parse-as-library -O -target "$arch-apple-macos15.0" Sources/*.swift -o "$TMP/Applier-$arch"
done
lipo -create "$TMP/Applier-arm64" "$TMP/Applier-x86_64" -output "$APP/Contents/MacOS/Applier"
rm -rf "$TMP"
# Sign with your Developer ID if this Mac has one (needed for notarization), otherwise ad hoc.
SIGN_ID="${SIGN_ID:-$(security find-identity -v -p codesigning 2>/dev/null | grep -o '"Developer ID Application: [^"]*"' | head -1 | tr -d '"')}"
if [ -n "$SIGN_ID" ]; then
  codesign --force --options runtime --timestamp --sign "$SIGN_ID" "$APP"
  SIGNED="signed: $SIGN_ID"
else
  codesign --force --sign - "$APP" >/dev/null
  SIGNED="ad hoc signature"
fi
echo "Built $APP ($VERSION${EDITION:+, edition $EDITION}; $SIGNED)"
