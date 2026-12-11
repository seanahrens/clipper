#!/bin/zsh
# Installs (or updates) Applier in /Applications from build/ (EDITION=ai-safety for that edition).
# If Applier is open, it asks you whether to restart now or install when you next quit;
# after a restart it reopens whatever document you name, e.g. ./install.sh "Project Tailwind Funding Proposal.md"
# A copy from before the rename (/Applications/Clipper.app) is replaced the same way.
set -e
cd "$(dirname "$0")"
SRC="${SRC:-build${EDITION:+/$EDITION}/Applier.app}"   # EDITION=ai-safety ./install.sh for the AI Safety edition
DEST="${DEST:-/Applications/Applier.app}"
APP_ID="${APP_ID:-local.applicata}"   # DEST and APP_ID can be overridden to test on a separate copy
[ -d "$SRC" ] || { echo "No build found. Run ./build.sh first."; exit 1; }

# The app was called Clipper until 0.3 (same app ID, so settings carry over).
OLD="$(dirname "$DEST")/Clipper.app"
[ -d "$OLD" ] || OLD=""
[ "$APP_ID" = local.applicata ] && SUFFIX="" || SUFFIX=" ($APP_ID)"
SUPPORT="$HOME/Library/Application Support"
FLAGS=("$SUPPORT/Applier$SUFFIX/restart-requested" "$SUPPORT/Clipper$SUFFIX/restart-requested")
LSREG=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
STAGE="$PWD/build/.staged/Applier.app"
DOC="${1:-}"

running() { pgrep -f "$DEST/Contents/MacOS/Applier" >/dev/null || { [ -n "$OLD" ] && pgrep -f "$OLD/Contents/MacOS/Clipper" >/dev/null; } }

# Replace the installed app with the staged copy, then make it the one macOS uses.
swap_in() {
  [ -d "$STAGE" ] || return 0          # another waiting install already did it
  rm -rf "$DEST.new"
  mv "$STAGE" "$DEST.new"
  rm -rf "$DEST"
  mv "$DEST.new" "$DEST"
  if [ -n "$OLD" ] && [ -d "$OLD" ]; then
    $LSREG -u "$OLD" 2>/dev/null || true
    osascript -e "tell application \"Finder\" to delete POSIX file \"$OLD\"" >/dev/null 2>&1 || rm -rf "$OLD"
  fi
  $LSREG -f "$DEST"
  $LSREG -u "$PWD/build/Applier.app" "$PWD/build/ai-safety/Applier.app" 2>/dev/null || true
}

rm -rf "$STAGE"; mkdir -p "$(dirname "$STAGE")"
ditto "$SRC" "$STAGE"

if ! running; then
  swap_in
  echo "Installed $DEST${OLD:+ (moved the old Clipper.app to the Trash)}"
  if [ -n "$DOC" ]; then open -a "$DEST" "$DOC"; else open "$DEST"; fi
  exit 0
fi

# The app is open: never quit it. Ask it to offer a restart, and install whenever it quits.
# clipper:// reaches copies from before the rename as well as new ones.
rm -f "${FLAGS[@]}"
osascript -e "tell application id \"$APP_ID\" to open location \"clipper://update-ready\"" >/dev/null 2>&1 || true
(
  while running; do sleep 2; done
  swap_in
  for f in "${FLAGS[@]}"; do
    if [ -f "$f" ]; then          # you chose Restart Now
      rm -f "${FLAGS[@]}"
      if [ -n "$DOC" ]; then open -a "$DEST" "$DOC"; else open "$DEST"; fi
      break
    fi
  done
) >/dev/null 2>&1 &!
echo "The app is open, so it's asking whether to restart now. If you choose Later, the update installs when you next quit."
