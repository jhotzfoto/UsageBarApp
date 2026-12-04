# UsageBarApp

## Current state / Next step
- 0.15.2 on this M1 Mac (Air and iMac still 0.14.3: click Update). 0.15.2: on a Mac without Claude Code, the menu now says so and "Install Claude Code and sign in" installs it (official installer) and signs in; before, Sign in did nothing (Josh hit this on a brand new Mac, 2026-12-04). 0.15.1 added the two-copies guard; 0.15.0 the one-click `.dmg` (`scripts/make-installer.sh` → `dist/UsageBarApp-<ver>.dmg`), shared via GitHub Releases (repo is PUBLIC) and iCloud. 40 tests pass. History lives in ~/Library/Application Support/UsageBarApp, never inside the app.
- 0.12–0.14 added weekly top chats, History tabs/reorder/summaries, pace forecast, heatmap, chat search, 5-hour spans, and the other-Mac helper (`helper/`, via `sync/macs/`).
- Next: publish v0.15.2 .dmg as a GitHub Release (if Josh OKs it); Josh tries it on the new Mac; friend installs it on Tahoe (Open Anyway once) and reports back. After Sun Dec 6 4 AM ET, confirm the week is saved under ‹.
- Older history (login renewal, iPhone widgets, git `.nosync`): see CHANGELOG and handoffs/. Latest handoff: handoffs/handoff_2026-12-01_usagebarapp-weekly-top-chats-multi-mac.md.
