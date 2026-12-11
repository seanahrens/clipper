#!/bin/zsh
# Builds, signs, notarizes and zips both downloads into dist/:
#   Applier.zip  and  Applier-AI-Safety.zip
# plus Clipper.zip and Clipper-AI-Safety.zip: the same signed app as Clipper.app, the names
# copies from before the rename (0.2.x) look for. Upload all four to the GitHub release.
# Needs a Developer ID Application certificate in your keychain, and notarization credentials:
#   Preferred: an App Store Connect API key, named in .notary.env (kept out of git):
#     NOTARY_KEY=/path/to/AuthKey_XXXX.p8
#     NOTARY_KEY_ID=XXXX
#     NOTARY_ISSUER=<issuer id>
#   A key file on disk can't silently disappear the way a saved keychain profile can.
#   Fallback: a keychain profile saved with
#     xcrun notarytool store-credentials applier --team-id <TEAM ID> --apple-id <Apple ID>
set -euo pipefail
cd "$(dirname "$0")"
[ -f .notary.env ] && source .notary.env
if [ -n "${NOTARY_KEY:-}" ]; then
  [ -f "$NOTARY_KEY" ] || { echo "Notarization key not found: $NOTARY_KEY"; exit 1; }
  NOTARY_AUTH=(--key "$NOTARY_KEY" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER")
else
  NOTARY_AUTH=(--keychain-profile "${NOTARY_PROFILE:-applier}")
fi
security find-identity -v -p codesigning | grep -q "Developer ID Application" \
  || { echo "No Developer ID Application certificate in your keychain."; exit 1; }

rm -rf dist && mkdir dist
release() { # edition ("" for standard), zip name, zip name for pre-rename copies
  EDITION="$1" ./build.sh
  local app="build${1:+/$1}/Applier.app"
  local tmp="dist/notarize-$2"
  ditto -c -k --keepParent "$app" "$tmp"
  echo "Notarizing $2 (usually a few minutes)..."
  xcrun notarytool submit "$tmp" "${NOTARY_AUTH[@]}" --wait
  rm "$tmp"
  xcrun stapler staple "$app"
  spctl --assess --type execute "$app" && echo "Gatekeeper accepts $app"
  ditto -c -k --keepParent "$app" "dist/$2"
  # Renaming the bundle folder leaves the signature and stapled ticket intact.
  local old="dist/legacy/Clipper.app"
  rm -rf dist/legacy && mkdir -p dist/legacy && ditto "$app" "$old"
  codesign --verify --strict "$old"
  ditto -c -k --keepParent "$old" "dist/$3"
  rm -rf dist/legacy
}
release "" Applier.zip Clipper.zip
release ai-safety Applier-AI-Safety.zip Clipper-AI-Safety.zip
ls -la dist
