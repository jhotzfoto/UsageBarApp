#!/bin/zsh
# Builds UsageBarApp (Release, signed with the free personal team) and installs it to ~/Applications.
# Build products stay out of iCloud (DerivedData). Re-run after changing anything in mac/.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DD="$HOME/Library/Developer/Xcode/DerivedData/UsageBarApp"
cd "$ROOT/mac"
xcodegen generate >/dev/null
APP="$DD/Build/Products/Release/UsageBarApp.app"
rm -rf "$APP"   # so a failed build can never install the previous one
set +e
# ALWAYS both chip types (Apple silicon and Intel), so every version runs on every Mac and can be shared.
# There is no one-chip option on purpose: it left Intel Macs behind on 0.17.0 (see CHANGELOG 2026-12-30).
xcodebuild -project UsageBarApp.xcodeproj -scheme UsageBarApp -configuration Release -derivedDataPath "$DD" \
  -destination "generic/platform=macOS" ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO build \
  | grep -E "error:|BUILD (SUCCEEDED|FAILED)"
BUILD_STATUS=${pipestatus[1]}
set -e
[ "$BUILD_STATUS" -eq 0 ] && [ -d "$APP" ] || { echo "Build failed; nothing installed"; exit 1; }
# Stop here if any part is missing a chip type.
for BIN in "$APP/Contents/MacOS/UsageBarApp" "$APP"/Contents/PlugIns/*.appex/Contents/MacOS/*; do
  lipo "$BIN" -verify_arch arm64 x86_64 || { echo "$(basename "$BIN") isn't built for both Apple silicon and Intel; nothing installed"; exit 1; }
done
pkill -x UsageBarApp 2>/dev/null || true
# First install only: copy UsageBar's history (read only) so the app's history starts 2026-11-01.
# Done here, not in the app, so the app never needs access to iCloud Drive for it.
DATA="$HOME/Library/Application Support/UsageBarApp"
UB="$ROOT/../UsageBar/data"
mkdir -p "$DATA"
if [ ! -f "$DATA/usage_log.csv" ] && [ -f "$UB/usage_log.csv" ]; then
  cp "$UB/usage_log.csv" "$DATA/usage_log.csv"
  [ -f "$UB/usage_daily.csv" ] && [ ! -f "$DATA/usage_daily.csv" ] && cp "$UB/usage_daily.csv" "$DATA/usage_daily.csv"
  echo "Imported UsageBar history"
fi
mkdir -p "$HOME/Applications"
# Update in place (same path and bundle) so macOS and Ice keep the menu bar item's place.
rsync -a --delete "$APP/" "$HOME/Applications/UsageBarApp.app/"
open "$HOME/Applications/UsageBarApp.app"
echo "Installed ~/Applications/UsageBarApp.app"
# Keep a ready-built copy in the project folder (iCloud Drive) for your other Macs:
# scripts/install-prebuilt.sh installs it there, and their Update button uses it.
DIST="$ROOT/dist"
mkdir -p "$DIST"
VER="$(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist")"
ditto -c -k --keepParent "$APP" "$DIST/UsageBarApp.zip.tmp" && mv -f "$DIST/UsageBarApp.zip.tmp" "$DIST/UsageBarApp.zip"
echo "$VER" > "$DIST/version.txt"
echo "Saved the ready-built $VER for your other Macs (dist/)"
