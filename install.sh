#!/bin/zsh
# Installs (or updates) Applicata in /Applications from build/ (EDITION=ai-safety for that edition).
# Quits the running app gracefully first (it saves on quit), then reopens
# whatever document you name, e.g. ./install.sh "Project Tailwind Funding Proposal.md"
set -e
cd "$(dirname "$0")"
SRC="build${EDITION:+/$EDITION}/Applicata.app"   # EDITION=ai-safety ./install.sh for the AI Safety edition
DEST="/Applications/Applicata.app"
[ -d "$SRC" ] || { echo "No build found. Run ./build.sh first."; exit 1; }

# Quit an app gracefully by bundle id and wait for it to close.
quit_app() { # bundle id, executable path pattern, display name
  pgrep -f "$2" >/dev/null || return 0
  osascript -e "tell application id \"$1\" to quit"
  for i in {1..20}; do pgrep -f "$2" >/dev/null || return 0; sleep 0.5; done
  echo "$3 is still open (maybe waiting on a dialog). Quit it, then run this again."
  exit 1
}

quit_app local.applicata "Applicata.app/Contents/MacOS/Applicata" "Applicata"

# One-time move from the app's old name, Section Count: settings, save history, logs.
OLD_APP="/Applications/Section Count.app"
SUPPORT="$HOME/Library/Application Support"
if [ -d "$OLD_APP" ] || [ -d "$SUPPORT/Section Count" ]; then
  quit_app local.sectioncount "Section Count.app/Contents/MacOS/SectionCount" "Section Count"
  if ! defaults read local.applicata >/dev/null 2>&1 && defaults read local.sectioncount >/dev/null 2>&1; then
    defaults export local.sectioncount - | defaults import local.applicata -
    echo "Moved settings from Section Count"
  fi
  if [ -d "$SUPPORT/Section Count" ]; then
    mkdir -p "$SUPPORT/Applicata"
    if [ -d "$SUPPORT/Section Count/History" ] && [ ! -e "$SUPPORT/Applicata/History" ]; then
      mv "$SUPPORT/Section Count/History" "$SUPPORT/Applicata/History"
      echo "Moved save history to $SUPPORT/Applicata/History"
    fi
    rmdir "$SUPPORT/Section Count" 2>/dev/null || true
  fi
  [ -d "$HOME/Library/Logs/Section Count" ] && [ ! -e "$HOME/Library/Logs/Applicata" ] && \
    mv "$HOME/Library/Logs/Section Count" "$HOME/Library/Logs/Applicata"
  [ -d "$OLD_APP" ] && rm -rf "$OLD_APP" && echo "Removed old $OLD_APP"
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
$LSREG -u "$PWD/build/Section Count.app" 2>/dev/null || true

echo "Installed $DEST"
if [ -n "$1" ]; then open -a "$DEST" "$1"; else open "$DEST"; fi
