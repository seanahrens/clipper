#!/bin/zsh
# Opens a throwaway copy of the latest build that behaves like a brand-new install:
# its own app ID (local.applicata.test), fresh settings, empty history, and the
# edition's packs set up on first launch. Your real Applier and its data are never touched.
#   scripts/test-copy.sh            AI Safety edition (default)
#   EDITION= scripts/test-copy.sh   standard app
#   scripts/test-copy.sh --clean    quit and remove the test copy and everything it saved
set -e
cd "$(dirname "$0")/.."
ID=local.applicata.test
DIR="${TMPDIR:-/tmp}/applier-test-copy"
SUPPORT="$HOME/Library/Application Support/Applier ($ID)"

clean() {
  osascript -e "tell application id \"$ID\" to quit" >/dev/null 2>&1 || true
  for i in {1..20}; do pgrep -f "$DIR/Applier.app" >/dev/null || break; sleep 0.3; done
  rm -rf "$DIR" "$SUPPORT" "$HOME/Library/Saved Application State/$ID.savedState"
  defaults delete "$ID" >/dev/null 2>&1 || true
}
clean
[ "$1" = "--clean" ] && { echo "Test copy removed."; exit 0; }

EDITION="${EDITION-ai-safety}"
SRC="build${EDITION:+/$EDITION}/Applier.app"
[ -d "$SRC" ] || EDITION="$EDITION" ./build.sh
mkdir -p "$DIR"
ditto "$SRC" "$DIR/Applier.app"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $ID" "$DIR/Applier.app/Contents/Info.plist"
codesign --force --sign - "$DIR/Applier.app" 2>/dev/null
open "$DIR/Applier.app" --args -ApplePersistenceIgnoreState YES   # never reopen earlier test windows
echo "Opened a fresh test copy (${EDITION:-standard}). Remove it with: scripts/test-copy.sh --clean"
