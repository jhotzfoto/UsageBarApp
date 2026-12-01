#!/bin/zsh
# Stops the UsageBarApp helper on this Mac. Its shared file in iCloud Drive is left for you to delete.
LABEL="com.joshhotz.usagebarapp.helper"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
launchctl bootout "gui/$(id -u)" "$PLIST" 2>/dev/null || true
mv "$PLIST" "$HOME/.Trash/" 2>/dev/null || true
echo "Helper stopped. Its files are in ~/Library/Application Support/UsageBarApp-helper (safe to delete)."
