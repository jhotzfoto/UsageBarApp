# UsageBarApp helper for your other Macs

Claude Code keeps its logs on the Mac where it runs, so UsageBarApp (on the main Mac) can't see Claude
Code used on your MacBook Air or iMac. This helper shares that activity through iCloud Drive.

**What it shares:** session titles, project folder paths, message times, token counts and model names
from `~/.claude/projects`, for the last 8 days. Never any message text. It writes one file per Mac to
`sync/macs/<Mac name>.json` in this project folder (kept out of git).

**Install (on the MacBook Air and on the iMac, not on the main Mac):** open Terminal and run

    zsh "$HOME/Library/Mobile Documents/com~apple~CloudDocs/01_ClaudeCoWork/Workspace/03_Projects/UsageBarApp/helper/install-helper.sh"

It runs now and then every 10 minutes while that Mac is awake. If macOS asks to let `osascript` access
iCloud Drive, click Allow. Nothing to build; it uses macOS's own JavaScript (osascript).

**Check:** on the main Mac, UsageBarApp > Settings > General > Other Macs lists each Mac and when it
last reported. Its Claude Code sessions show in Top chats as "<title> · <Mac name>".

**Remove:** `zsh .../helper/uninstall-helper.sh` on that Mac.
