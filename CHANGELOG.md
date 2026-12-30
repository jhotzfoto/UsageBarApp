# Changelog

All changes to UsageBarApp, newest first, release-note style. Every change gets an entry.

## 0.17.1 — 2026-12-30 (anonymous public download)
**Changed**
- The download on GitHub no longer contains personal contact or signing details. What the app does is the same,
  and your settings and history stay.
- **Contact** in About opens the project's GitHub page.
- After installing, macOS may ask again to open the app and to let it control Google Chrome. Say yes to both.
- Mac desktop widgets in the public download now read from the app's own folder. Not checked on a friend's Mac yet.

## Private files stay private — 2026-12-30 (repo only, still 0.17.0)
**Changed**
- Working notes, handoffs, usage reports and research are no longer part of the public project. They stay
  on Josh's Mac. The iPhone widget tests now use made-up data.
- A check runs before every push to GitHub and stops it if private files or personal details are included.
- Personal contact and signing details moved out of the code. 
- The published app is unchanged: same version, same download, nothing to reinstall.

## Every build runs on Intel too — 2026-12-30 (build scripts only, still 0.17.0)
**Fixed**
- **Intel Macs were left behind on 0.17.0.** Since 2026-12-01, the Update button on a Mac with Xcode built
  for that Mac's chip only and didn't refresh the shared copy in `dist/`. 0.17.0 was only installed that
  way, so Macs without Xcode (the Intel iMac) stayed on 0.15.3 and were told they were up to date.
- Every build is now for both Apple silicon and Intel, and always refreshes the shared copy. The one-chip
  option is gone, and the build stops if any part of the app is missing a chip type.
- Both ways to update stay: build with Xcode, or install the ready-built copy without it.

**Changed**
- The Xcode project file no longer changes on every build (it was picking up an empty `.claude` folder).

## 0.17.0 — 2026-12-14 (weekly hides until it matters)
**New**
- **Weekly can stay hidden until it matters.** Settings > Menu bar > "Only when on pace to run out"
  shows weekly usage only while your recent pace would use it all before the weekly reset (or it's
  already used up). Once shown, it hides again only when the projected use at reset drops below 95%,
  so it doesn't flicker. Off by default.

## 0.16.0 — 2026-12-14 (menu bar display options)
**New**
- **Settings > General > Menu bar** lets you choose what the menu bar item shows:
  - **Layout:** Full text (as before), Compact (just the highest number, like "64%"), or Mini bars.
  - **Items:** switch session %, session countdown, weekly % and extra usage % on or off.
  - **Color by usage:** off gives plain text that matches the menu bar (white or black).
- Defaults match today's look, so nothing changes until you pick something.

## 0.15.3 — 2026-12-04 (fix paused chat tracking in one click)
**Improved**
- **The orange "Chat tracking paused" note is now a button.** It wraps instead of being cut off, shows a
  pointing hand, and clicking it starts the fix:
  - **claude.ai isn't open:** opens claude.ai in Chrome (starting Chrome if needed).
  - **Chrome's "Allow JavaScript from Apple Events" is off:** a small window with three numbered steps
    and an **Open Chrome** button. UsageBarApp can't flip Chrome's setting itself (it's Chrome's own
    security setting), so the window stays on top while you do it.
  - **macOS blocked UsageBarApp from controlling Chrome:** steps plus **Open Settings**, which goes
    straight to Privacy & Security > Automation.
  - **Chrome isn't installed:** explains that Top chats needs Chrome, with a **Get Chrome** button.
  - **claude.ai didn't answer:** tries again right away.
- After a click, it checks every 10 seconds for 2 minutes. The window shows a tick and the note goes
  away once chats are being read again. Every window also has **Turn Off Chat Tracking**.
- While paused with nothing tracked, the empty "0.00% tracked", "No tracked activity yet" and
  "Unattributed" lines are hidden. "Chat tracking is off (Settings)" now shows in grey, since that's
  your choice, not a problem.

## 0.15.2 — 2026-12-04 (Sign in works on a brand new Mac)
**Fixed**
- **Sign in did nothing on a Mac without Claude Code.** UsageBarApp reads your usage through Claude
  Code's sign-in, and on a new Mac (or a friend's) Claude Code often isn't installed yet. The button
  quietly gave up. Now the menu says Claude Code isn't installed and the button reads **Install Claude
  Code and sign in**: it opens Terminal, runs Claude Code's official installer, then opens your browser
  to sign in. If the install fails, it stops and says so. With Claude Code already there, Sign in works
  as before.

## 0.15.1 — 2026-12-02 (only one copy runs at a time)
**Added**
- **Two-copies guard.** If a second copy of the app is opened from somewhere else (say a .dmg copy
  dragged into Macintosh HD > Applications while yours runs from your user Applications folder), it
  says so and keeps one: the copy in the usual place (your user Applications folder on your Macs,
  Applications on anyone else's). You can pick the other one instead. History isn't affected: it lives
  in ~/Library/Application Support/UsageBarApp, and every copy uses the same files.
- The install scripts (same place, same app) never trigger it.

**Changed**
- `.build/` (the test build cache) is no longer tracked by git.

**Checked:** 39 tests pass; built universal and installed here (0.15.1 running from ~/Applications);
opened a second copy from a temp folder and the warning showed with the right wording, then closed it.
**Not checked:** clicking the warning's buttons (checked by reading the code only); copies older than
0.15.1 don't have the guard.

## 0.15.0 — 2026-12-02 (one-click installer for other people's Macs)
**Added**
- **A .dmg installer.** `scripts/make-installer.sh` packs the ready-built universal app (Apple silicon +
  Intel) into `dist/UsageBarApp-<version>.dmg` with an Applications shortcut and a "Read me first" note:
  how to drag it in, the one-time Open Anyway step on macOS 15 and Tahoe, and what it needs.
- **Updates on a friend's Mac.** When the project folder in iCloud Drive isn't there, the app checks
  GitHub Releases every 30 minutes instead, and Update opens the download page. Your own Macs work as
  before (Terminal installer from iCloud Drive).
- README: "Install on any Mac".

**Changed**
- Settings > Other Macs only shows on your own Macs (it shares through your iCloud Drive).

**Checked:** 38 tests pass; built and installed here (0.15.0 running); the .dmg opens, holds a
universal, correctly signed app and the note. **Not checked:** the friend's-Mac path on a real other
Mac (GitHub check, download page, Open Anyway on Tahoe).

 — 2026-12-01 (scripts only, no new app version)
**Changed**
- **The Update button only builds when it has to.** `update-mac.sh` now:
  1. installs the ready-built copy (seconds) when it's already the latest version;
  2. otherwise, on a Mac with Xcode, builds for that Mac's chip only (about twice as fast) and doesn't
     replace the shared copy (a one-chip build wouldn't run on the other kind of Mac);
  3. otherwise installs the newest ready-built copy.
- `install-mac.sh` takes `NATIVE_ONLY=1` for that one-chip build; without it (builds on the main Mac) it
  still builds for both chips and saves the shared copy.
- Checked with a dry run of both choices. The MacBook Air is on 0.14.3 (built there before this change).

## 0.14.3 — 2026-12-01 (install on Macs without Xcode)
**Added**
- **Ready-built copy for your other Macs.** Each `install-mac.sh` run now also saves the built app to
  `dist/` in the project folder in iCloud Drive (`UsageBarApp.zip` + `version.txt`; kept out of git).
- **`scripts/install-prebuilt.sh`** installs that copy on a Mac without Xcode: checks its signature,
  replaces the app in place, clears the "downloaded" flag and opens it.
- **`scripts/update-mac.sh`** (what the Update button runs) builds from source when the Mac has Xcode
  and xcodegen, and installs the ready-built copy otherwise. On a Mac without Xcode the update check
  compares with the ready-built version.
- Tested on this Mac: the ready-built install replaced the app, passed its signature check and reopened.
  Not yet tried on another Mac.
**Fixed**
- **The app now runs on Intel Macs too.** It was built for Apple silicon only, so the iMac said "incorrect
  executable format". `install-mac.sh` now builds for both (arm64 + x86_64); the app, its widget and the
  ready-built copy in `dist/` are all universal.

## 0.14.2 — 2026-12-01 (update button)
**Added**
- **Update button.** The app compares its version with the latest code in the project folder in iCloud
  Drive (`mac/project.yml`, checked at launch and every 30 minutes). When a newer one is there:
  - the dropdown shows "Update available: x.y.z" with an **Update** button;
  - About and Settings > General > App updates show it too, with **Check** and **Update now**
    (or **Reinstall** when already up to date).
- Update opens Terminal and runs `scripts/install-mac.sh` (it needs Xcode on that Mac), which builds,
  installs and reopens the app; settings and history stay. The window says whether it finished.

## 0.14.1 — 2026-12-01 (5-hour sessions: 1D to All)
**Added**
- **Time span buttons on the 5-hour sessions card, like a stock chart:** 1D · 2D · 3D · 1W · 2W · 1M ·
  All (remembered; 1W to start). The chart, its axis (hours for short spans, dates for longer ones),
  the stats and the folded summary follow the span. This card no longer follows the 7/14/30-day range.
- For 1D to 3D in bar view, each session is drawn as a block across its real 5 hours (blue up to its
  peak, amber for what was left), so gaps between blocks are idle time.

## 0.14.0 — 2026-12-01 (Claude Code on your other Macs)
**Added**
- **Claude Code used on your MacBook Air and iMac now counts in Top chats.** A small helper
  (`helper/`, see its README) runs every 10 minutes on each of those Macs and writes that Mac's Claude
  Code activity (titles, project folders, message times, token counts, models; never message text) to
  `sync/macs/` in this project folder in iCloud Drive. UsageBarApp merges it: those sessions appear as
  "<title> · <Mac name>", take their share of the session and weekly %, and count in Models by day and
  project groups. Each message counts once. Settings > General > Other Macs shows when each last reported.
- The helper uses macOS's own JavaScript (osascript), so nothing needs building on the other Macs.
  Checked on this Mac: same sessions and messages as UsageBarApp's own reading; and a relabelled copy
  merged correctly. Not yet run on the MacBook Air or iMac.
- Claude Code on the web doesn't appear in claude.ai's chat list (only chats and voice do), so it
  still shows as "no tracked chat".
- `sync/` is in .gitignore, so shared usage data is never committed.

## 0.13.1 — 2026-12-01 (chat search, projects, heavy chats)
**Added**
- **Search and filter top chats:** search by chat or project name; show All, Chat or Code only. The
  totals line then shows how much of the weekly limit and of session use the matches account for.
- **Group by project:** Claude Code chats by their project folder; claude.ai chats by their claude.ai
  project when the chat list provides it (read from now on), otherwise "No project". Each group shows
  its chat count and totals.
- **Heavy-chat warnings:** a chat is flagged when its latest replies cost 150k+ tokens each and at least
  3× what its first replies did (it grew, so a fresh chat would help; chats that were big from the
  start, like tool-heavy ones, aren't flagged). The Top chats card lists them with tokens per reply,
  growth, and how much less a fresh chat would use; ⚠︎ marks them in the tables and in the dropdown.
  Optional notification (Settings > Alerts > Heavy chat, off by default), at most once a day per chat.

## 0.13.0 — 2026-12-01 (History tabs, reordering, trends)
**Added**
- **Tabs in History:** Today (Your day, 5-hour sessions) · This week (Weekly limit, Days) · Trends
  (This week vs last week, When you work, Models by day) · Chats (Top chats, Chats by session). The
  summary tiles stay above the tabs. The last tab you used is remembered.
- **Reorder cards:** drag a card by its title and drop it on another card to go before it, or on the
  space under the last card to go to the end. Right-click a title for Move up / Move down / Move to tab /
  Reset order. The order is saved.
- **Folded cards show a one-line summary** (e.g. "Weekly limit: 17% used · at this pace ~59% at reset ·
  19% a day to spare"). **Fold all / Unfold all** per tab.
- **Weekly pace forecast** on the Weekly limit card: when you'd hit 100% at the current pace (or where
  you'd end up at reset), and the daily budget that lasts until the reset.
- **This week vs last week:** this week so far against the same point last week, the chats whose share
  of the weekly limit changed most, and the top chats' share of each saved week side by side.
- **When you work:** an hour × weekday heatmap of average session % used over the last 30 days, with
  the busiest hour and quietest day in its summary.

## 0.12.4 — 2026-12-01 (faster rebuild of past weeks)
**Changed**
- **The one-time rebuild of past weeks reads claude.ai chats much faster.** Instead of 20 chats every
  5 minutes, each pass now reads batches of 8 back to back (half a second apart) for up to 4 minutes,
  saving progress after each batch. It still stops for that pass at the first error from claude.ai.

## 0.12.3 — 2026-12-01 (Days list: this week first)
**Changed**
- **The Days card's day-by-day list (the hour-by-hour coloured squares) now shows only the current
  weekly-limit week** (since the last weekly reset; a day counts if any of it is in the
  week). Days before that sit under their own fold, "Earlier days (N)", folded each time History opens.
  The chart above still covers the whole 7/14/30-day range.

## 0.12.2 — 2026-12-01 (History cards fold)
**Changed**
- **Every History card now folds, like the dropdown's chat lists.** History opens as a short list of
  titles (Your day, 5-hour sessions, Days, Models by day, Weekly limit, Top chats, Chats by session);
  click a title or its arrow to unfold it. Cards fold again the next time History opens. The four
  summary tiles at the top stay visible.
- The top chats card is titled "Top chats this week" when no past week is saved yet.
- Design-check renders (`--render-history`) show every card unfolded and now wait for the chat data.

## 0.12.1 — 2026-12-01 (past weeks rebuilt)
**Added**
- **One-time rebuild of the past weeks** (Nov 1 to now: 4 finished weeks), so the History card's ‹ goes
  back to the start of the app's readings. Nothing older exists anywhere on the Mac.
  - Weekly and session %: a copy of the detailed readings taken today (`backfill/usage_log.csv`), before
    the 30-day rollup squeezes early November into one line per day.
  - Claude Code: every transcript still on disk (Claude Code deletes them after about 30 days, so the
    first days of November are already gone).
  - claude.ai: every chat updated since Nov 1 is read again from the open claude.ai tab in Chrome
    (message times and token estimates only, same as normal tracking), up to 20 chats every 5 minutes.
    A chat that keeps timing out is skipped after 3 tries; archived or deleted chats can't be read.
  - Progress shows on the History card. When every chat is read (or after 2 days at most), the weeks
    are rebuilt and saved, marked "Rebuilt afterwards". Weeks saved at their reset are never changed.
- The claude.ai chat list can now be read past the first 30 chats (only the rebuild uses this).

## 0.12.0 — 2026-12-01 (top chats per weekly limit)
**Added**
- **Top chats against the weekly limit.** Each rise in your weekly % is now split among the chats active
  at the time, the same way the session % already was. The History window's top chats card shows both:
  a Session column and a new **Weekly limit** column (largest weekly share first). The weekly % only
  moves in whole steps, so that column is rougher than the session one.
- **Past weeks.** At each weekly reset the week's top 25 chats are saved (titles and numbers only, in
  `chat_weeks.json`, last 26 weeks). Use ‹ › on the card to step through them. The first saved week
  will be the current one, after its reset. A week is only saved if the Mac sees its reset within a day
  (chat activity is kept for 8 days).
- **Dropdown: "Top chats this week (est.)"** under the session list, with the same top-N setting.

**Changed**
- Both top chats lists in the dropdown are now folded by default, so the menu opens clean. Click the
  title to unfold; they fold again the next time the menu opens.
- History tables now read Chat · Tokens · Session · Weekly limit · Type (Type moved to the end, also in
  "Chats by session").
- Mockup used to agree the design: `docs/mockups/weekly-top-chats.html` (sample data).

## Project housekeeping — 2026-11-26 (git out of iCloud sync)
**Fixed**
- **Git no longer shows every file as "deleted" after a commit.** It happened twice (Nov 17 and Nov 26):
  iCloud seems to undo git's last rename of its file list, leaving only the temporary copy. Git's folder
  is now `.git.nosync` (iCloud skips anything ending in `.nosync`), with a one-line `.git` file pointing
  to it. Same fix applied to PingPlace. Nothing about the app changes, and GitHub stays the backup.
- Moved a stray Finder file (`.DS_Store`) out of git's refs folder; `git fsck` is now clean.
- **Phone-script tests no longer fail depending on the time of day.** Three History widget checks (G, H, I)
  passed only within 30 minutes of the saved test data; after that the widget rightly adds ⚠︎ and the
  checks didn't expect it. The tests now give the script a fake clock pinned 2 minutes after the saved
  phone reading, and a new check (J) confirms the ⚠︎ appears when the same data is 45 minutes old.
  14 widget checks and 7 accuracy checks pass. The widget itself is unchanged.

## iPhone Claude History widget — 2026-11-26 (right now comes from the phone)
**Added**
- **The History widget now uses the phone's own live reading for "right now".** On the phone, the
  first fix showed the Mac's history was 34 minutes old: the Mac uploads every 10 minutes, but iCloud
  was slow to bring those updates down to the phone. The Claude Usage script already reads claude.ai
  itself and saves that reading on the phone, so the History widget now uses it when it's newer than
  the Mac's history. Today's line and dot, the day's total and the 7-day total are brought up to that
  reading, counting the same way the Mac does. The header says "Phone · 4m ago" when that happens.
- Checked against real data: with the Mac's history cut off 5 to 60 minutes early, the phone reading
  brought today's total back to exactly the Mac's real number. If a session reset in between, only the
  new session can be counted (2 to 3% short in the test) until the Mac's update arrives.
- Only works while the Claude Usage script can read claude.ai on the phone. Otherwise it shows the
  Mac's history as before. Just after midnight it keeps showing yesterday until the Mac's new day arrives.

## iPhone Claude History widget — 2026-11-25 (no more blank widget, clearer numbers)
**Fixed**
- **The widget no longer sits blank or says "no info" until you tap it.** In the background iOS gives a
  widget only a few seconds, and iCloud often hadn't handed over the Mac's newest file in time, so the
  widget had nothing to show. It now keeps its own copy of the last good history on the phone and shows
  that when iCloud is slow. It gives up waiting on iCloud after 5 seconds instead of hanging. The age text
  ("Mac · 14m ago") gets a ⚠︎ when what it shows is over 30 minutes old.
- **Asks iOS to refresh every 10 minutes** (was 30), to match how often the Mac shares. iOS still decides
  the real timing and often waits longer.

**Changed**
- **"144%" is now "1.4 sessions used".** The number was always right: it adds up how much of each 5-hour
  session you used today, so it passes 100% once you've used more than one session's worth. Shown as
  sessions it reads plainly. "Unused at reset" is in sessions too. The live session line in the chart
  stays in % (0 to 100% of the current session).
- The Mac app is unchanged (still 0.11.1). The updated script was copied into Scriptable's iCloud folder,
  so the phone picks it up on its own.

## Tests only — 2026-11-16 (no more test crash reports)
**Fixed**
- **The tests no longer crash when they can't write their temp folder** (as happens inside Claude
  Code's sandbox). On 2026-11-15 a sandboxed run crashed the test runner and left a macOS crash report
  for `xctest`. Now every test fails with a plain message saying the temp folder can't be written and to
  run the tests outside the sandbox. The app itself is unchanged (still 0.11.1); nothing to reinstall.

## 0.11.1 — 2026-11-15 (quieter, better-timed login renewal)
**Changed**
- **The app now renews Claude Code's login only in its last few minutes (or once it has run out),
  instead of 30 minutes early.** Tonight's first real run showed Claude Code ignores renewal requests
  until about 5 minutes are left: the tries at 29 and 17 minutes left did nothing and were logged as
  "failed"; the one at under 5 minutes renewed it (good for another 8 hours). Asking at the right time
  means no wasted runs and no misleading "failed" lines in the renewal log. If a check misses that short
  window, the app renews right before its next reading, so the menu bar still doesn't go stale.

## 0.11.0 — 2026-11-15 (no more "Claude Code login expired")
**Fixed**
- **The menu bar no longer goes stale when Claude Code's login runs out.** That login lasts a few hours
  and only renewed when you ran Claude Code in Terminal (the Code tab in the Claude app keeps its own login,
  so using it never helped). Now, when the login has under 30 minutes left, the app runs Claude Code's own
  `/usage` command (`claude -p /usage`) in the background and Claude Code renews itself. No model
  request, no usage cost, at most once every 10 minutes. The app still never touches the login itself.
- **"Login refused" errors now heal themselves too:** the app renews and retries once before giving up.
- **Chrome backup:** if Chrome doesn't answer, the error says so plainly instead of claiming the login expired.

**New**
- **One-click Sign in**, shown only if Claude Code was fully signed out (password change, "log out of all
  devices"), plus one notification. Opens Terminal on `claude auth login`.
- **Renewal log** at `~/Library/Application Support/UsageBarApp/login_renewals.log`: when, why, and the
  result of each renewal (times only, no secrets), so it's easy to check it's working.

## 0.10.0 — 2026-11-06
**New**
- **Models by day** in History: tokens per model each day (a line per model, or stacked bars), a row
  per day with a coloured split ("Opus 5.5 82% · Sonnet 4.5 18%") and total tokens, and the official
  numbers Anthropic tracks: how much of the all-models and per-model (Fable) weekly limits you used
  that day. Hover for each model's tokens and share.
- Claude Code: the exact model of every reply is now recorded (past 8 days filled in once from your
  transcripts). claude.ai chats: each chat's model is recorded from now on; older chat use shows as
  "Unknown".
- A small long-term summary (model_daily.csv: date, model, source, tokens) keeps this beyond the chat
  tracker's 8 days.

## 0.9.0 — 2026-11-06
**New**
- **History opens right from the menu bar.** Clicking History turns the dropdown into a large History
  panel under the menu bar, no separate window. **Back** returns to the usual menu; **Open in
  window** keeps it open as its own window. Clicking anywhere else closes it, and the menu opens on
  the usual summary next time.

## 0.8.1 — 2026-11-06
**New**
- **Hover over any History chart for details.** A guide line follows the pointer with a small card:
  - Your day: the time, session %, whether a session was running (or idle, or not recorded), usage
    in that half hour and when the session resets.
  - 5-hour sessions: when the nearest session ran, its peak and how much was left unused.
  - Days: hours with a session running, idle hours, sessions and average peak for that day.
  - Weekly limit: the weekly % at that point and which week it belongs to.

## 0.8.0 — 2026-11-06 (History redesign)
**New**
- **Redesigned History window.** Four summary tiles at the top answer "how am I doing?" first: weekly
  limit used, average session peak, capacity left unused per session, and idle hours per day. Below,
  each chart sits in its own card with a plain-English title and a one-line "what to look for".
- **Line charts everywhere**, with one switch (top right) to turn every chart back into bars. Your
  choice is remembered.
- **Days as a visual list**: each day gets a 24-hour strip (blue = usage, green = session running,
  amber = idle, grey = not recorded) next to sessions, an average-peak bar, idle hours and weekly %.
- One colour language throughout: blue = your usage, green = session running, amber = missed
  capacity, grey = not recorded.
- **iPhone Claude History widget uses lines too**; type `bars` in the widget's Parameter field to
  switch back.

**Changed**
- Top chats leaves out "no tracked activity" (now a footnote) and shows a bar per chat.
- Chats by session shows the latest 8, with "Show all".

## 0.7.2 — 2026-11-06
**Changed**
- **Day timeline is now a line graph** of your session % through the day: it climbs as you use
  Claude and drops to 0 at each reset, with today's current % marked. The shading behind it (session
  running, idle, not recorded) and the reset labels stay. The line breaks where the Mac wasn't
  recording instead of drawing across the gap. The 30 min / 1 hour switch is gone (no longer needed).

## 0.7.1 — 2026-11-06
**New**
- **Pick any day in the Day timeline.** Click the date in History > Day timeline to open a calendar
  (from the first tracked day to today). A **Today** button jumps back. The arrows still step day by day.

## 0.7.0 — 2026-11-06
**New**
- **Claude History widget for iPhone**, separate from Claude Usage (Scriptable > Claude History).
  Large: today in half-hour slots (session % used, session running, idle = missed capacity, not
  recorded, resets and now) plus the last 7 days (used and idle hours) with a 7-day total. Medium:
  today's timeline. Small: today's numbers with a mini timeline. Lock Screen: a one-line summary.
- The Mac shares that history with the iPhone every 10 minutes (UsageBarApp/history.json in
  Scriptable's iCloud folder: usage numbers and times only, no chat titles).

## 0.6.0 — 2026-11-06
**New**
- **Day timeline** at the top of History: one day in 30-minute (or 1-hour) slots, with arrows to step
  back through earlier days. Bars show how much session % you used in each slot. The background shows
  when a 5-hour session was running, when none was (idle: capacity you could have used, in amber) and
  when the Mac wasn't recording. Each reset is marked with how much was left unused, plus a line
  summing up the day: used, unused at resets, idle hours and how many more sessions would have fit.

**Changed**
- Missed capacity is amber throughout History: unused-at-reset in the 5-hour chart and idle hours in
  the days chart, each with a legend.

## 0.5.1 — 2026-11-06
**Changed**
- In the menu, **Top chats** now comes right after your limits and **Planning** moves to the bottom.

## 0.5.0 — 2026-11-05 (UsageBarApp replaces UsageBar)
**New**
- **Stays visible in the menu bar.** The app backs up where you put its menu bar item and, at every
  launch and after updates, puts back a lost position and turns the item back on if it was removed,
  so a menu bar manager such as Ice is less likely to tuck it into its hidden section.

**Changed**
- **The old UsageBar (SwiftBar) is retired** and uninstalled, together with SwiftBar, which only ran
  it. This app is now the only Claude usage item, so alerts are on by default again.
- Removed the "Claude Login Test" iPhone script (the in-app sign-in experiment). Replacing the session
  key lives in Claude Usage: run it and tap Change session key.

## 0.4.0 — 2026-11-05
**New**
- **iPhone session key tracker.** The iPhone script now records when you saved the key, when it last
  worked and when it first stopped working (times only, never the key), on every run and widget
  refresh. Settings > iPhone session key shows how long each key has lasted, plus the expiry date
  claude.ai gives, when it sends one. Over time this tells you how long a claude.ai sign-in really lasts.
- **"iPhone session key stopped working" notification** on the Mac, once per key, with how long it
  lasted. Its own switch, on by default, and it works even while the other alerts are off.

**Changed**
- Update the iPhone script (Scriptable > Claude Usage) to this version to start tracking.

## 0.3.0 — 2026-11-05
**New**
- **About window** (menu > About, or Settings > General): version, privacy policy, terms,
  acknowledgements and these release notes.
- **App icon**: a gauge on a terracotta tile, in Finder, Settings and the About window.
- **Optional menu bar icon** (Settings > General > Show icon in the menu bar), to tell this item
  apart from UsageBar while both run. Off by default.
- **iPhone copy status** in Settings: when the copy your iPhone widget falls back to was last written.

**Changed**
- **claude.ai tab no longer freezes during chat tracking.** The page script used to wait on each
  request (synchronous XHR), which could lock the tab for a few seconds. It now runs in the background
  and the app checks back for the answer.
- The Chrome fallback for usage uses the same claude.ai organization that chat tracking found, instead
  of picking the first one.

**Fixed**
- Alerts now check notification permission first. If notifications are off, Settings > Alerts says
  so instead of alerts silently going nowhere.
- "Open at login" shows why it didn't work (or asks you to approve it in Login Items) instead of
  quietly switching back off.

## 0.2.3 — 2026-11-05 (fixes from an independent pre-mortem review)
**Fixed**
- **Freezes as history grows.** Loading 30,000 log rows took 2.2 s on the main thread. A faster date
  parser and CSV fast path brought it to 0.31 s, and loading now runs off the main thread. New readings are
  added in memory instead of re-reading the file.
- **False "not updating" alerts.** One failed fetch (e.g. right after wake) no longer counts as stale; only
  a reading older than the stale limit does. After wake the app waits 10 s before fetching.
- **Hammering the API while failing.** Repeated errors now back off 2 → 4 → 8 → 15 min instead of
  retrying every minute.
- **Possible permanent hang.** Child processes (Keychain read, osascript) can no longer block forever,
  and a fetch stuck for over 3 min no longer blocks the next one. The Keychain read waits up to 2 min, so
  you have time to click Always Allow if macOS ever asks.
- **Install script could reinstall the old build** when a build failed. It now deletes the old product
  first and checks the build result.
- **Menu bar item moving after updates.** The app is now updated in place, keeping the same path and
  bundle. Checked after this update: the item stayed visible.
- **Mac widgets:** reloaded only when what they show changes (to save their refresh budget), and they turn
  amber on time when the reading is 20 min old.
- **iPhone widget:** refreshes right after the session resets, so 0% shows on time.

**New**
- When the Claude Code login has expired (e.g. overnight), usage is read through the open claude.ai tab in
  Chrome instead, so the menu bar doesn't go grey until you use Claude Code.
- Chat tracking reads Chrome at most every 5 minutes, whatever the check interval.

**Verified**
- 21/21 tests, including new ones for staleness, date and CSV parsing, and 30k-row load speed. Two of
  them found real bugs (CRLF line endings; the 2.2 s load).
- Live after the update: fetching, logging, status line written, memory 68 MB (was 97 MB), menu bar item
  visible.

## 0.2.2 — 2026-11-05
**Changed**
- iPhone `Claude Usage` no longer signs in through Scriptable's built-in browser. Google blocks it, and the
  email login never arrived. You now paste your claude.ai session key once; it's stored in the iOS
  Keychain and sent only to claude.ai in a plain request (no faked browser identity). If claude.ai's bot
  check blocks the request, the widget says so and shows the Mac's reading. Route chosen after a research
  agent reviewed existing Scriptable widgets that work the same way.

## 0.2.1 — 2026-11-05
**Fixed**
- iPhone scripts failed with "JavaScript execution returned a result of an unsupported type". The page
  script's last value was a Promise; it now ends on a plain string, and the result still arrives through
  `completion()`. Found in the first test on the phone.
- "Sign in with Google" fails in Scriptable's built-in browser (Google blocks embedded browsers). Both
  scripts now offer email sign-in, with a "Paste login link" option that opens the emailed link inside
  Scriptable. Only claude.ai links are accepted.

## 0.2.0 — 2026-11-05
**New**
- **History window** (dropdown > History), with Swift Charts:
  - 5-hour windows: peak and unused at reset
  - days: idle vs active hours, windows used, average peak, weekly % at end of day
  - weekly windows: trend chart and table
  - estimated top chats this week, and a breakdown by chat for each window
  - 7 / 14 / 30 day range
- **Pace forecast** under Session and Weekly: "At this pace: 100% at 9:40 PM" (amber) or "~37% at reset
  (62% unused)". Uses the last 60 min (session) or 24 h (weekly), else the average since the window
  started.
- **Planning**: when the next session can start, your usual start hour (from the last 14 days), weekly %
  left per remaining day, and Anthropic's split by product.
- **Per-chat tracking** (port of UsageBar 1.4.2): claude.ai via the open Chrome tab, Claude Code
  transcripts, "Chats: X% tracked vs Y% logged · token estimate: W%" (amber when more than 5 points
  off), top chats (1–25, default 5), top-N total, others, unattributed.
- **Claude outage alerts and banner** from status.anthropic.com (checked every 5 min), once per incident.
- **Editable alerts** (Settings > Alerts): toggle and thresholds for each alert, plus session time left
  60/15 min while under 70% and weekly reset within 24 h (both from UsageBar), restore defaults.
- **Claude Code status line**: the app writes `statusline.txt` every minute; Settings > Status line shows
  the snippet for `~/.claude/settings.json`.
- **Readings log** with 30-day rollup (UsageBar's CSV format). The first install imports UsageBar's history
  (read only), so history starts 2026-11-01.

**Changed**
- Logic moved into a tested Swift package, `mac/UsageCore` (18 tests, run on temporary data only).
- Claude Code sessions that continue another session are ordered by transcript creation time, so copied
  messages count once, for the original session. Found by a test: copied messages keep their original
  timestamps.

**Fixed (found during install)**
- The app froze at first launch while copying UsageBar's history from iCloud Drive on the main thread
  (most likely waiting on macOS's iCloud Drive privacy prompt). The import now runs in `install-mac.sh`,
  and the iPhone copy is written off the main thread.

**Verified**
- `swift test`: 18/18 passed. Release build with no warnings.
- Live: readings logged (7,798 rows including the import), status line written ("S 13% 2h46m · W 69%"),
  2 Claude Code sessions read.
- History on real data:
  - daylight-saving day, weekly trend and pace all shown correctly
- Not yet verified:
  - claude.ai chat tracking, waiting for you to allow "control Google Chrome"
  - the History window and dropdown layout, by eye
  - iPhone

## 0.1.0 — 2026-11-04
**New: Mac app** (`mac/`, SwiftUI, built with XcodeGen, signed with the free personal team)
- Menu bar text with exact colors (rendered as an image), stale state in grey.
- Dropdown: every limit with bar, reset time and countdown; extra usage budget; Anthropic's weekly split
  by product (`seven_day_breakdown`); Refresh, claude.ai link, Settings, Quit.
- Fetching: Claude Code login read-only via `/usr/bin/security`; every 5 min (2–60 in Settings), on
  menu open after 30 s, and on wake. 429 backoff. One-minute tick for countdowns and alerts.
- Alerts with the same rules as UsageBar plus extra usage 80/95/100%. Off by default; sound picker,
  preview, test notification.
- Open at login toggle (off by default).
- Shares each reading with the widgets (App Group) and the iPhone (Scriptable's iCloud folder, once it
  exists).

**New: Mac widgets**
- "Claude session" (small) and "Claude usage" (medium/large). Live countdowns; an extra timeline entry
  at each reset.

**New: iPhone**
- `iphone/UsageBarApp.js`: Home Screen (small, medium) and Lock Screen (circular, rectangular, inline)
  widgets.
- Uses the phone's own claude.ai login first, then the Mac reading, and shows the source and age.
- Not tested on a phone yet.

**New: scripts**
- `scripts/install-mac.sh`, `scripts/uninstall-mac.sh`.

**Verified**
- Clean Release build with no warnings. Parser checked against live data: session 12%, weekly 65%,
  Fable 28%, breakdown Cowork 79 / Chats 18 / Claude Code 2 / Other 1, matching UsageBar's reading of the
  same minute.
- The installed app fetched live with no Keychain prompt and wrote the snapshot. macOS registered the
  widget extension.
- Ice placed the new menu bar item in its hidden section.

## 0.0.2 — 2026-11-04
**New**
- Market research: top 5 competing apps, how UsageBar differs, feature ideas.

## 0.0.1 — 2026-11-04
**New**
- Project folder, git history, `PLAN.md` with the agreed decisions, architecture and phases.
- `iphone/login-test.js`: phase 0 test of whether Scriptable can read Claude usage through its own
  claude.ai login, in the app and from a widget.
