#!/bin/zsh
# Makes the one-click installer for sharing UsageBarApp with someone else's Mac:
#   dist/UsageBarApp-<version>.dmg  (the app, an Applications shortcut and an "If macOS blocks it" note).
# Uses the ready-built universal copy that install-mac.sh saves in dist/, so run install-mac.sh first.
# Then attach the .dmg to a GitHub Release (see README) or share it from iCloud Drive.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIST="$ROOT/dist"
ZIP="$DIST/UsageBarApp.zip"
SRC="$(sed -n 's/.*MARKETING_VERSION: *"\{0,1\}\([0-9.]*\)"\{0,1\}.*/\1/p' "$ROOT/mac/project.yml" | head -1)"
BUILT="$(cat "$DIST/version.txt" 2>/dev/null | tr -d '[:space:]')"
[ -f "$ZIP" ] || { echo "No ready-built app in dist/. Run scripts/install-mac.sh first."; exit 1; }
[ "$BUILT" = "$SRC" ] || { echo "dist/ has $BUILT but the code is $SRC. Run scripts/install-mac.sh first."; exit 1; }

STAGE="$(mktemp -d)/UsageBarApp"
mkdir -p "$STAGE"
ditto -x -k "$ZIP" "$STAGE"
APP="$STAGE/UsageBarApp.app"
[ -d "$APP" ] || { echo "The ready-built copy looks incomplete (iCloud may still be downloading it)."; exit 1; }
codesign --verify --deep --strict "$APP" || { echo "The ready-built copy failed its signature check."; exit 1; }
ARCHS="$(lipo -archs "$APP/Contents/MacOS/UsageBarApp")"
[[ "$ARCHS" == *arm64* && "$ARCHS" == *x86_64* ]] || { echo "The ready-built copy isn't universal ($ARCHS). Run scripts/install-mac.sh."; exit 1; }

# This file is shared publicly: refuse if the app holds anything listed in private/blocked-words.txt
# (Josh's email addresses or Apple IDs, including in its signature).
WORDS="$ROOT/private/blocked-words.txt"
[ -s "$WORDS" ] || { echo "private/blocked-words.txt is missing, so this can't be checked. No installer made."; exit 1; }
if LC_ALL=C grep -rlaE -f "$WORDS" "$APP" >/dev/null || codesign -dvvv "$APP" 2>&1 | grep -qE -f "$WORDS"; then
  echo "This copy contains Josh's private details (email or Apple ID). No installer made."; exit 1
fi

ln -s /Applications "$STAGE/Applications"
cat > "$STAGE/Read me first.txt" <<EOF
UsageBarApp $SRC
Live Claude usage in your Mac's menu bar.

INSTALL
1. Drag UsageBarApp onto the Applications folder in this window.
2. Open Applications and double-click UsageBarApp.

IF MACOS BLOCKS IT (it will, the first time)
UsageBarApp is a free personal app, not from the App Store, so macOS asks once.
1. On the warning, click Done.
2. Open System Settings > Privacy & Security.
3. Scroll down to Security. Next to "UsageBarApp was blocked", click Open Anyway.
4. Enter your Mac's password, then click Open Anyway again.
You only do this once. After that it opens normally.

YOU NEED
- macOS 15 or newer.
- Claude Code installed and signed in (UsageBarApp reads your usage from its login).
  Not installed yet? Open the menu and click "Install Claude Code and sign in": a Terminal
  window installs it and opens your browser to sign in. Only once.
- Optional, for "Top chats": Google Chrome with claude.ai open, and in Chrome
  View > Developer > Allow JavaScript from Apple Events turned on.

WHERE IT IS
It lives in the menu bar (top right), not the Dock. Look for "S 12% · W 40%".
Settings: click it, then Settings. To start it at login: Settings > Open at login.

UPDATES
When a new version is out, the menu shows "Update available". Click Update to open the
download page, then drag the new copy into Applications and choose Replace.
Your settings and history stay.
EOF

mkdir -p "$DIST"
DMG="$DIST/UsageBarApp-$SRC.dmg"
hdiutil create -volname "UsageBarApp $SRC" -srcfolder "$STAGE" -ov -format UDZO "$DMG.tmp.dmg" >/dev/null
mv -f "$DMG.tmp.dmg" "$DMG"
rm -rf "$(dirname "$STAGE")"
hdiutil verify "$DMG" >/dev/null && echo "Made $DMG ($(du -h "$DMG" | cut -f1 | tr -d ' '), Apple silicon + Intel)"
