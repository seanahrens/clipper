#!/bin/zsh
# Builds, signs, notarizes and zips both downloads into dist/:
#   Clipper.zip  and  Clipper-AI-Safety.zip
# Needs a Developer ID Application certificate in your keychain and notarization
# credentials saved once with:
#   xcrun notarytool store-credentials clipper --team-id <TEAM ID> --apple-id <Apple ID>
set -euo pipefail
cd "$(dirname "$0")"
PROFILE="${NOTARY_PROFILE:-clipper}"
security find-identity -v -p codesigning | grep -q "Developer ID Application" \
  || { echo "No Developer ID Application certificate in your keychain."; exit 1; }

rm -rf dist && mkdir dist
release() { # edition ("" for standard), zip name
  EDITION="$1" ./build.sh
  local app="build${1:+/$1}/Clipper.app"
  local tmp="dist/notarize-$2"
  ditto -c -k --keepParent "$app" "$tmp"
  echo "Notarizing $2 (usually a few minutes)..."
  xcrun notarytool submit "$tmp" --keychain-profile "$PROFILE" --wait
  rm "$tmp"
  xcrun stapler staple "$app"
  spctl --assess --type execute "$app" && echo "Gatekeeper accepts $app"
  ditto -c -k --keepParent "$app" "dist/$2"
}
release "" Clipper.zip
release ai-safety Clipper-AI-Safety.zip
ls -la dist
