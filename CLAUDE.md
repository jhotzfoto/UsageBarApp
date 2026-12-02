# UsageBarApp

## Current state / Next step
- 0.15.1 on this M1 Mac (Air and iMac still 0.14.3: click Update). 0.15.1 adds a two-copies guard (keeps the copy in ~/Applications on Josh's Macs, /Applications elsewhere). 0.15.0 added the one-click `.dmg` for friends (`scripts/make-installer.sh` → `dist/UsageBarApp-<ver>.dmg`), shared via GitHub Releases (repo is PUBLIC, v0.15.0 published) and iCloud. On a Mac without the project folder, Update checks GitHub Releases and opens the download page. 39 tests pass. History lives in ~/Library/Application Support/UsageBarApp, never inside the app.
- 0.12–0.14 added weekly top chats, History tabs/reorder/summaries, pace forecast, heatmap, chat search, 5-hour spans, and the other-Mac helper (`helper/`, via `sync/macs/`).
- Next: publish v0.15.1 .dmg as a GitHub Release (if Josh OKs it); friend installs it on Tahoe (Open Anyway once) and reports back. After Sun Dec 6 4 AM ET, confirm the week is saved under ‹.
- Older history (login renewal, iPhone widgets, git `.nosync`): see CHANGELOG and handoffs/. Latest handoff: handoffs/handoff_2026-12-01_usagebarapp-weekly-top-chats-multi-mac.md.
