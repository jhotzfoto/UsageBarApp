#!/bin/zsh
# Installs the ready-built UsageBarApp from this project folder (dist/, saved by install-mac.sh on the
# Mac that builds it), for Macs without Xcode. Safe to run again: it replaces the app in place.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ZIP="$ROOT/dist/UsageBarApp.zip"
[ -f "$ZIP" ] || { echo "No ready-built app in $ROOT/dist yet. Run install-mac.sh on the Mac that builds it, then let iCloud Drive sync."; exit 1; }
VER="$(cat "$ROOT/dist/version.txt" 2>/dev/null || echo '?')"
TMP="$(mktemp -d)"
ditto -x -k "$ZIP" "$TMP"
[ -d "$TMP/UsageBarApp.app" ] || { echo "The ready-built copy looks incomplete (iCloud may still be downloading it). Try again in a minute."; exit 1; }
codesign --verify --deep --strict "$TMP/UsageBarApp.app" || { echo "The ready-built copy failed its signature check; nothing was installed."; exit 1; }
pkill -x UsageBarApp 2>/dev/null || true
mkdir -p "$HOME/Applications"
# Update in place (same path and bundle) so macOS keeps the menu bar item's place.
rsync -a --delete "$TMP/UsageBarApp.app/" "$HOME/Applications/UsageBarApp.app/"
xattr -dr com.apple.quarantine "$HOME/Applications/UsageBarApp.app" 2>/dev/null || true
open "$HOME/Applications/UsageBarApp.app"
echo "Installed UsageBarApp $VER (ready-built) in ~/Applications"
