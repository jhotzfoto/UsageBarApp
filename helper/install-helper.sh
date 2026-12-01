#!/bin/zsh
# Run this on your OTHER Macs (MacBook Air, iMac), not on the Mac that runs UsageBarApp.
# It shares that Mac's Claude Code activity (titles, times, token counts; never message text) through
# iCloud Drive, so UsageBarApp can count it in Top chats. Runs every 10 minutes, starting now.
# Remove it with uninstall-helper.sh.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
OUT="$ROOT/sync/macs"
DEST="$HOME/Library/Application Support/UsageBarApp-helper"
LABEL="com.joshhotz.usagebarapp.helper"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
mkdir -p "$DEST" "$OUT" "$HOME/Library/LaunchAgents"
cp "$HERE/claude-activity-helper.js" "$DEST/"
cat > "$PLIST" <<PLISTEOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array>
    <string>/usr/bin/osascript</string><string>-l</string><string>JavaScript</string>
    <string>$DEST/claude-activity-helper.js</string>
    <string>$OUT</string>
  </array>
  <key>StartInterval</key><integer>600</integer>
  <key>RunAtLoad</key><true/>
  <key>StandardOutPath</key><string>$DEST/helper.log</string>
  <key>StandardErrorPath</key><string>$DEST/helper.log</string>
</dict>
</plist>
PLISTEOF
launchctl bootout "gui/$(id -u)" "$PLIST" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$PLIST"
sleep 3
echo "Installed. Last run: $(tail -1 "$DEST/helper.log" 2>/dev/null || echo 'starting…')"
echo "If macOS asks to let osascript access iCloud Drive, click Allow."
