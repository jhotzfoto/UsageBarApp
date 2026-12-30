#!/bin/zsh
# Makes the one-click installer for sharing UsageBarApp with someone else's Mac:
#   dist/UsageBarApp-<version>.dmg  (the app, an Applications shortcut and an "If macOS blocks it" note).
# Builds its own PUBLIC copy: signed anonymously, with no email, Apple ID or Mac paths inside. It never uses the copy
# in dist/UsageBarApp.zip, which is signed with Josh's Apple ID and is only for his own Macs. Installs nothing here.
# Then attach the .dmg to a GitHub Release (see README) or share it from iCloud Drive.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIST="$ROOT/dist"
SRC="$(sed -n 's/.*MARKETING_VERSION: *"\{0,1\}\([0-9.]*\)"\{0,1\}.*/\1/p' "$ROOT/mac/project.yml" | head -1)"
DD="$HOME/Library/Developer/Xcode/DerivedData/UsageBarApp-public"
BUILT="$DD/Build/Products/Release/UsageBarApp.app"
rm -rf "$BUILT"
(cd "$ROOT/mac" && xcodegen generate >/dev/null && xcodebuild -project UsageBarApp.xcodeproj -scheme UsageBarApp \
  -configuration Release -derivedDataPath "$DD" -destination "generic/platform=macOS" ARCHS="arm64 x86_64" \
  ONLY_ACTIVE_ARCH=NO CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= APP_GROUP=com.joshhotz.usagebarapp \
  DEPLOYMENT_POSTPROCESSING=YES STRIP_INSTALLED_PRODUCT=YES CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO build \
  | grep -E "error:|BUILD (SUCCEEDED|FAILED)") || true
[ -d "$BUILT" ] || { echo "Build failed. No installer made."; exit 1; }

STAGE="$(mktemp -d)/UsageBarApp"
mkdir -p "$STAGE"
ditto "$BUILT" "$STAGE/UsageBarApp.app"
APP="$STAGE/UsageBarApp.app"
# Anonymous signature without the shared App Group (see SnapshotStore in UsageCore).
codesign -f -s - --entitlements "$ROOT/mac/PublicWidget.entitlements" "$APP/Contents/PlugIns/UsageWidget.appex"
codesign -f -s - "$APP"
codesign --verify --deep --strict "$APP" || { echo "The public copy failed its signature check."; exit 1; }
[ "$(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist")" = "$SRC" ] || { echo "Wrong version built."; exit 1; }
for BIN in "$APP/Contents/MacOS/UsageBarApp" "$APP"/Contents/PlugIns/*.appex/Contents/MacOS/*; do
  lipo "$BIN" -verify_arch arm64 x86_64 || { echo "Not built for both Apple silicon and Intel. No installer made."; exit 1; }
done

# This file is shared publicly: refuse if the app holds anything listed in private/blocked-words.txt
# (Josh's email addresses or Apple IDs, including in its signature).
WORDS="$ROOT/private/blocked-words.txt"
SIG="$(codesign -dvvv "$APP" 2>&1; codesign -dvvv "$APP"/Contents/PlugIns/*.appex 2>&1)"   # read once: piping codesign into grep -q can misreport
[ -s "$WORDS" ] || { echo "private/blocked-words.txt is missing, so this can't be checked. No installer made."; exit 1; }
if LC_ALL=C grep -rlaE -f "$WORDS" "$APP" >/dev/null || grep -qE -f "$WORDS" <<<"$SIG"; then
  echo "This copy contains Josh's private details (email or Apple ID). No installer made."; exit 1
fi
if LC_ALL=C grep -rlaF "$HOME" "$APP" >/dev/null || [ "$(grep -c "^Signature=adhoc" <<<"$SIG")" -ne 2 ]; then
  echo "This copy holds Mac paths or isn't signed anonymously. No installer made."; exit 1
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
