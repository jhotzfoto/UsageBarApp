# UsageBarApp

## Current state / Next step
- 0.17.0 is installed on this M1 Mac and published on GitHub as Latest (2026-12-30). It includes 0.16.0 (menu bar layout, items, color) and the weekly hide (95% flicker buffer); weekly appearing on screen not yet verified. Install location stays ~/Applications on Josh's Macs (decided 2026-12-14). History lives in ~/Library/Application Support/UsageBarApp.
- 0.12–0.14 added weekly top chats, History tabs/reorder/summaries, pace forecast, heatmap, chat search, 5-hour spans, and the other-Mac helper (`helper/`, via `sync/macs/`).
- **Every build must be universal (Apple silicon + Intel) and refresh `dist/`.** Never add a one-chip build back: the Intel iMac has no Xcode and installs from `dist/` (Josh, 2026-12-30). `install-mac.sh` stops if a chip type is missing.
- **This repo is public.** Handoffs, reports, notes and real usage data are git-ignored and stay local. Never force-add them, and never bypass `scripts/hooks/pre-push`. Email addresses and Apple IDs live only in `private/` (git-ignored) and must never reach GitHub, including inside a released `.dmg` (Josh, 2026-12-30). Commits use the GitHub no-reply address. A fresh clone needs `git config core.hooksPath scripts/hooks`. No Claude session links in commit messages.
- Next: Josh answers the open decision in the latest handoff (Open work, item 1). Then, when he's back at them: iMac and Air on 0.17.0, 0.15.3 orange-note and sign-in tests on the new Mac, friend's Tahoe install.
- Older history (login renewal, iPhone widgets, git `.nosync`): see CHANGELOG and handoffs/. Latest handoff, the one master file for all chats: handoffs/handoff_2026-12-30_usagebarapp-weekly-top-chats-multi-mac_2.md (untracked: repo is public; never commit handoffs).
