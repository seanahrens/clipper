#!/bin/zsh
# Installs (or updates) Clipper in /Applications from build/ (EDITION=ai-safety for that edition).
# Quits the running app gracefully first (it saves on quit), then reopens
# whatever document you name, e.g. ./install.sh "Project Tailwind Funding Proposal.md"
set -e
cd "$(dirname "$0")"
SRC="build${EDITION:+/$EDITION}/Clipper.app"   # EDITION=ai-safety ./install.sh for the AI Safety edition
DEST="/Applications/Clipper.app"
[ -d "$SRC" ] || { echo "No build found. Run ./build.sh first."; exit 1; }

# Quit an app gracefully by bundle id and wait for it to close.
quit_app() { # bundle id, executable path pattern, display name
  pgrep -f "$2" >/dev/null || return 0
  osascript -e "tell application id \"$1\" to quit"
  for i in {1..20}; do pgrep -f "$2" >/dev/null || return 0; sleep 0.5; done
  echo "$3 is still open (maybe waiting on a dialog). Quit it, then run this again."
  exit 1
}

quit_app local.applicata "Clipper.app/Contents/MacOS/Clipper" "Clipper"

# The app was called Applicata until 0.2. Same app ID, so settings carry over;
# Clipper moves its own support folder on first launch. Move the old copy to the Trash.
OLD_APP="/Applications/Applicata.app"
if [ -d "$OLD_APP" ]; then
  quit_app local.applicata "Applicata.app/Contents/MacOS/Applicata" "Applicata"
  osascript -e "tell application \"Finder\" to delete POSIX file \"$OLD_APP\"" >/dev/null && echo "Moved old $OLD_APP to the Trash"
fi

# Copy to a temp name, then swap, so a failed copy never leaves you without an app.
rm -rf "$DEST.new"
ditto "$SRC" "$DEST.new"
rm -rf "$DEST"
mv "$DEST.new" "$DEST"

# Make the installed copy the one macOS uses (for Open With, Spotlight, double-click).
LSREG=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
$LSREG -f "$DEST"
$LSREG -u "$PWD/$SRC" 2>/dev/null || true
$LSREG -u "$PWD/build/Applicata.app" "$PWD/build/ai-safety/Applicata.app" 2>/dev/null || true

echo "Installed $DEST"
if [ -n "$1" ]; then open -a "$DEST" "$1"; else open "$DEST"; fi
