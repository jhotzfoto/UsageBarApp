# UsageBarApp

## Current state / Next step
- 0.15.3 built on this M1 Mac (Air and iMac still 0.14.3: click Update). 0.15.3: the orange "Chat tracking paused" note is clickable; it opens claude.ai in Chrome, retries, or opens a floating steps window (Chrome's Allow JavaScript setting, macOS Automation, no Chrome) that rechecks every 10 s for 2 min (`ChatTrackingFix` in UsageCore, `ChatFixView.swift`). 0.15.2: "Install Claude Code and sign in" on a Mac without Claude Code. 0.15.1: two-copies guard; 0.15.0: one-click `.dmg` (`scripts/make-installer.sh` → `dist/UsageBarApp-<ver>.dmg`), shared via GitHub Releases (repo is PUBLIC) and iCloud. 41 tests pass. History lives in ~/Library/Application Support/UsageBarApp, never inside the app.
- 0.12–0.14 added weekly top chats, History tabs/reorder/summaries, pace forecast, heatmap, chat search, 5-hour spans, and the other-Mac helper (`helper/`, via `sync/macs/`).
- Next: Josh tries 0.15.3 (click each orange note case; the new Mac is the real test), then push + publish the v0.15.3 release if he OKs it; friend installs on Tahoe (Open Anyway once). After Sun Dec 6 4 AM ET, confirm the week is saved under ‹.
- Older history (login renewal, iPhone widgets, git `.nosync`): see CHANGELOG and handoffs/. Latest handoff: handoffs/handoff_2026-12-01_usagebarapp-weekly-top-chats-multi-mac.md.
