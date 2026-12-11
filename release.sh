#!/bin/zsh
# Builds, signs, notarizes and zips both downloads into dist/:
#   Clipper.zip  and  Clipper-AI-Safety.zip
# Needs a Developer ID Application certificate in your keychain, and notarization credentials:
#   Preferred: an App Store Connect API key, named in .notary.env (kept out of git):
#     NOTARY_KEY=/path/to/AuthKey_XXXX.p8
#     NOTARY_KEY_ID=XXXX
#     NOTARY_ISSUER=<issuer id>
#   A key file on disk can't silently disappear the way a saved keychain profile can.
#   Fallback: a keychain profile saved with
#     xcrun notarytool store-credentials clipper --team-id <TEAM ID> --apple-id <Apple ID>
set -euo pipefail
cd "$(dirname "$0")"
[ -f .notary.env ] && source .notary.env
if [ -n "${NOTARY_KEY:-}" ]; then
  [ -f "$NOTARY_KEY" ] || { echo "Notarization key not found: $NOTARY_KEY"; exit 1; }
  NOTARY_AUTH=(--key "$NOTARY_KEY" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER")
else
  NOTARY_AUTH=(--keychain-profile "${NOTARY_PROFILE:-clipper}")
fi
security find-identity -v -p codesigning | grep -q "Developer ID Application" \
  || { echo "No Developer ID Application certificate in your keychain."; exit 1; }

rm -rf dist && mkdir dist
release() { # edition ("" for standard), zip name
  EDITION="$1" ./build.sh
  local app="build${1:+/$1}/Clipper.app"
  local tmp="dist/notarize-$2"
  ditto -c -k --keepParent "$app" "$tmp"
  echo "Notarizing $2 (usually a few minutes)..."
  xcrun notarytool submit "$tmp" "${NOTARY_AUTH[@]}" --wait
  rm "$tmp"
  xcrun stapler staple "$app"
  spctl --assess --type execute "$app" && echo "Gatekeeper accepts $app"
  ditto -c -k --keepParent "$app" "dist/$2"
}
release "" Clipper.zip
release ai-safety Clipper-AI-Safety.zip
ls -la dist
