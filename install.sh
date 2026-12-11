#!/bin/zsh
# Installs (or updates) Clipper in /Applications from build/ (EDITION=ai-safety for that edition).
# If Clipper is open, it asks you whether to restart now or install when you next quit;
# after a restart it reopens whatever document you name, e.g. ./install.sh "Project Tailwind Funding Proposal.md"
set -e
cd "$(dirname "$0")"
SRC="${SRC:-build${EDITION:+/$EDITION}/Clipper.app}"   # EDITION=ai-safety ./install.sh for the AI Safety edition
DEST="${DEST:-/Applications/Clipper.app}"
APP_ID="${APP_ID:-local.applicata}"   # DEST and APP_ID can be overridden to test on a separate copy
[ -d "$SRC" ] || { echo "No build found. Run ./build.sh first."; exit 1; }

# Quit an app gracefully by bundle id and wait for it to close.
quit_app() { # bundle id, executable path pattern, display name
  pgrep -f "$2" >/dev/null || return 0
  osascript -e "tell application id \"$1\" to quit"
  for i in {1..20}; do pgrep -f "$2" >/dev/null || return 0; sleep 0.5; done
  echo "$3 is still open (maybe waiting on a dialog). Quit it, then run this again."
  exit 1
}


# The app was called Applicata until 0.2. Same app ID, so settings carry over;
# Clipper moves its own support folder on first launch. Move the old copy to the Trash.
OLD_APP="/Applications/Applicata.app"
if [ -d "$OLD_APP" ]; then
  quit_app local.applicata "Applicata.app/Contents/MacOS/Applicata" "Applicata"
  osascript -e "tell application \"Finder\" to delete POSIX file \"$OLD_APP\"" >/dev/null && echo "Moved old $OLD_APP to the Trash"
fi

RUNNING="$DEST/Contents/MacOS/Clipper"
[ "$APP_ID" = local.applicata ] && SUPPORT_NAME=Clipper || SUPPORT_NAME="Clipper ($APP_ID)"
SUPPORT_DIR="$HOME/Library/Application Support/$SUPPORT_NAME"
FLAG="$SUPPORT_DIR/restart-requested"
LSREG=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
STAGE="$PWD/build/.staged/Clipper.app"
DOC="${1:-}"

# Replace the installed app with the staged copy, then make it the one macOS uses.
swap_in() {
  [ -d "$STAGE" ] || return 0          # another waiting install already did it
  rm -rf "$DEST.new"
  mv "$STAGE" "$DEST.new"
  rm -rf "$DEST"
  mv "$DEST.new" "$DEST"
  $LSREG -f "$DEST"
  $LSREG -u "$PWD/build/Clipper.app" "$PWD/build/ai-safety/Clipper.app" 2>/dev/null || true
}

rm -rf "$STAGE"; mkdir -p "$(dirname "$STAGE")"
ditto "$SRC" "$STAGE"

if ! pgrep -f "$RUNNING" >/dev/null; then
  swap_in
  echo "Installed $DEST"
  if [ -n "$DOC" ]; then open -a "$DEST" "$DOC"; else open "$DEST"; fi
  exit 0
fi

# Clipper is open: never quit it. Ask it to offer a restart, and install whenever it quits.
rm -f "$FLAG"
osascript -e "tell application id \"$APP_ID\" to open location \"clipper://update-ready\"" >/dev/null 2>&1 || true
(
  while pgrep -f "$RUNNING" >/dev/null; do sleep 2; done
  swap_in
  if [ -f "$FLAG" ]; then          # you chose Restart Now
    rm -f "$FLAG"
    if [ -n "$DOC" ]; then open -a "$DEST" "$DOC"; else open "$DEST"; fi
  fi
) >/dev/null 2>&1 &!
echo "Clipper is open, so it's asking whether to restart now. If you choose Later, the update installs when you next quit."
