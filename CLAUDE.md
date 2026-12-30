# UsageBarApp

## Current state / Next step
- 0.17.0 (weekly can stay hidden until pace would use it up, with a 95% flicker buffer) and 0.16.0 (menu bar layout, items, color) are committed; weekly appearing on screen not yet verified. Latest GitHub Release is still 0.15.3. Install location stays ~/Applications on Josh's Macs (decided 2026-12-14). History lives in ~/Library/Application Support/UsageBarApp.
- 0.12–0.14 added weekly top chats, History tabs/reorder/summaries, pace forecast, heatmap, chat search, 5-hour spans, and the other-Mac helper (`helper/`, via `sync/macs/`).
- **Every build must be universal (Apple silicon + Intel) and refresh `dist/`.** Never add a one-chip build back: the Intel iMac has no Xcode and installs from `dist/` (Josh, 2026-12-30). `install-mac.sh` stops if a chip type is missing.
- Next: Josh clicks Update on the Intel iMac and confirms 0.17.0 opens; then publish v0.17.0 (`dist/UsageBarApp-0.17.0.dmg` is built, 42 tests pass) once he OKs. Still open: weekly appearing on screen; 0.15.3 orange-note and sign-in tests on the new Mac; friend's Tahoe install.
- Older history (login renewal, iPhone widgets, git `.nosync`): see CHANGELOG and handoffs/. Latest handoff: handoffs/handoff_2026-12-08_usagebarapp-weekly-top-chats-multi-mac_3.md (final; untracked: repo is public).
