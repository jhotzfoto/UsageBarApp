# HANDOFF: UsageBarApp git out of iCloud, phone tests fixed, Claude limits report (saved 2026-11-26 21:15 ET)
Status: DONE
Next move: nothing required. Optionally try the report's top fixes for a week and watch the weekly bar.

This session resumed from the iPhone History widget handoff and did three things. (1) **Git kept losing its index file in iCloud** (all files looked "deleted"). It was restored, and the fix is now in place: UsageBarApp's and PingPlace's git folders are renamed `.git.nosync` (iCloud skips them), with a one-line `.git` file pointing to each. (2) **Three phone-script tests failed once their test data was over 30 minutes old.** They now use a pinned fake clock, and a new check covers the ⚠︎ warning (21/21 pass). (3) **A research report on Claude's 5-hour vs weekly limits** was written using this app's own readings, then a shorter v2. Everything is committed and on GitHub (Josh ran the last push himself). The Mac app is still 0.11.1, and nothing needs rebuilding or reinstalling.

## Next steps
1. Nothing pending. Optional: try the report's top 4 fixes (Sonnet by default, connectors "On demand", lower effort, short scoped Cowork tasks) and see whether the per-session weekly cost drops from ~16% toward ~8%. Details: Chat-only content, item 1.
2. Optional: glance that git stays clean after the next few commits (the `.nosync` fix isn't proven over time yet).
3. Optional ideas raised in the report, not asked for: a weekly pace marker in UsageBarApp ("84% used · 66% of week gone"), and a Sonnet-chat vs Cowork test of the ratio.
- Do not: rename `.git.nosync` back or delete the one-line `.git` file. Git would break or go back into iCloud.
- Do not: expect Claude to `git push` anything with usage data in it. Auto mode's safety check blocks it. Josh runs the push himself (Decisions, item 8).
- Do not: edit the installed Scriptable copy by hand without also updating `iphone/ClaudeHistory.js` (carried over).

## How to resume
- Start a new Claude Code session in `03_Projects/UsageBarApp` and run /resume-session. Read this file, then `CLAUDE.md`. App rules and build steps: `handoffs/handoff_2026-11-16_usagebarapp-0.11.1.md` (still valid).
- Phone tests (Node, sandbox is fine; zsh needs each path listed, not one variable):
  `node iphone/tests/history-widget.test.mjs iphone/ClaudeHistory.js iphone/tests/fixtures/history-2026-11-25-2350.json iphone/tests/fixtures/phone-reading-2026-11-25-2354.json` (14 PASS)
  `node iphone/tests/history-phone-merge.test.mjs iphone/ClaudeHistory.js iphone/tests/fixtures/history-2026-11-25-2350.json iphone/tests/fixtures/phone-reading-2026-11-25-2354.json` (7 PASS)
- Mac tests: `cd mac/UsageCore && swift test --scratch-path ~/Library/Developer/Xcode/DerivedData/UsageCore-spm` (unsandboxed, 30 pass).
- Skills: none needed for app work. `anthropic-skills:deep-research` only if the limits report is redone. handoff-session at the end.
- Needs: unsandboxed Bash for the Scriptable folder, Mac tests, renaming git folders and `git push`. The push of anything containing usage data has to be run by Josh.

---
# REFERENCE

## Original ask and standing rules (verbatim)
The session was started by another session (the History widget session) with this task:
> Continue my UsageBarApp project. Run /resume-session and load the newest handoff, `handoffs/handoff_2026-11-26_usagebarapp-iphone-history-widget.md`. Also read `CLAUDE.md`, and the 0.11.1 handoff for the app rules and build steps.
>
> Where it stands as of 2026-11-26: the iPhone Claude History widget fixes are live (saved copy on the phone, "sessions used" instead of %, and the phone's own live reading for right now). I confirmed the header shows "Phone · 2m ago". Everything is pushed to GitHub, git is clean, and the Mac app is still 0.11.1. The phone-script tests are in `iphone/tests/`.
>
> Give me a short snapshot, then ask me with multiple-choice buttons what I want to do next: add a feature, fix something, or run a health check. Don't change anything until I answer.

Josh's answers and instructions, in order:
- To "OK to put [the git index] back the same way as last time?":
  > Yes, restore it - and figure out a fix so that this stops happening. Report it to me an dI'll approve the update.
- To "What do you want to do next?": "Health check (Recommended)".
- To "Apply the iCloud-proof git fix to UsageBarApp?":
  > Also PingPlace
- To "Fix the 3 time-dependent phone tests now?":
  > Yes, fix them
- New request (pasted):
  > I don't fully understand how five hour session usage Phil's weekly usage when I think about it. If I max out every single five hour session over a fifteen hour period, I would use up my weekly allowance extremely quickly. Can you explain this to me in Full as well as providing explanation for the types of sessions I engage in. Would impact weekly usage amounts differently. Tell me what I can do, how I can communicate. and when I can time my heavier workloads in order to maximize my session usage without wasting my weekly usage. I find I run out of weekly usage too soon. Use deep research and current anthropic documentation. as well as any relevant Reddit posts. The information you respond to me with must be completely accurate. and substantiated. Leverage any known skills and connectors to ensure your response is as perfect, accurate, and actionable as it can possibly be
- To "Which Claude plan are you on?": "Max 5x".
- To "Add the report to the private GitHub repo?":
  > Yes, commit it
- > le tme see the report
- > the report is too verbose, make it more concise and actionable at a glance without omitting any info. use better design within the current format. save it as v2
- > Fix the push block, I'm here right now
- Josh then ran the push himself (`! git -C ... push origin main`), output `0918b3b..861588f  main -> main`.
- Then `/handoff-session`.

Rules carried over (still in force):
- Never write the "Claude Code-credentials" Keychain item or use the refresh token.
- Never get past claude.ai's Cloudflare check. Never ask Josh to paste keys into chat.
- Tests never touch real data files.
- Confirm before deleting, sending, publishing or spending. Never edit an old handoff.
- Plain, short language with no code in chat, and every decision as a multiple-choice question.
- Keep the installed Scriptable `Claude History.js` identical to `iphone/ClaudeHistory.js` below Scriptable's 3-line header.

## Decisions
1. **Restore the index from the leftover lock (Josh approved).** Found: `.git/index` missing, `.git/index.lock` (7586 bytes, 00:02) present, holding 65 entries that matched HEAD exactly (`GIT_INDEX_FILE=.git/index.lock git status` was clean). Backed up the lock to the session scratchpad, then `mv .git/index.lock .git/index`. git clean again, 65 files, HEAD = origin/main = d9ebfd3. (Same repair as 2026-11-17.)
2. **Cause (likely, not proven):** iCloud undoes git's last rename. Git writes `index.lock`, then renames it over `index`. Both times the leftover lock held the complete, newest index and `index` was gone, which fits iCloud reverting that rename. Both times it followed a commit plus push at the end of a session. (Claude)
3. **Fix chosen: rename `.git` to `.git.nosync` plus a one-line `.git` file `gitdir: .git.nosync`.** Why: iCloud skips names ending in `.nosync`, the repo stays inside the project folder (Josh's "everything lives in 01_ClaudeCoWork" rule), GitHub is the backup, and it's reversible. Josh already uses `.nosync` folders (Safari_Tab_Triage `99_Build_Workspace.nosync`, Lip-Reader `runtime.nosync`). Rejected: a separate git dir outside 01_ClaudeCoWork (breaks his folder rule); a symlink `.git` → `.git.nosync` (a plain gitfile is safer in iCloud than a symlink). Downside accepted: git history no longer syncs via iCloud to other devices. Josh approved, and asked for PingPlace too ("Also PingPlace"). (Josh)
4. **Fix details:** `.git.nosync/` added to `.gitignore` in both repos (otherwise it shows as untracked). PingPlace hooks live in `scripts/hooks` (`core.hooksPath`) and its post-commit hook finds the log via `git rev-parse --git-dir`, so it keeps working; the README line about the log path was updated to `.git.nosync/auto-push.log`. A stray `.DS_Store` in UsageBarApp's `refs/` (from Nov 16 16:13) made `git fsck` fail with `badRefName`, so it was moved to the session scratchpad. fsck is clean in both repos. (Claude)
5. **Health check:** all fine (Verified list). The 3 failing phone checks (G, H, I) were a test flaw: they checked the header starts with "Phone · "/"Mac · ", but once the fixture is over 30 min old the widget correctly adds "⚠︎ ". (Claude)
6. **Test fix: pin the clock instead of loosening the checks.** The script gets a fake `Date` (pinned to the phone fixture's `fetchedAt` + 2 min) as a parameter of the sandboxed function. Dates built with arguments pass through unchanged. `process.env.TZ = 'America/Toronto'`. New check J runs at +45 min and expects "⚠︎ Phone · ". Rejected: making checks accept an optional ⚠︎ (it would hide real timing changes). Josh: "Yes, fix them". (Claude designed)
7. **Limits research: one round of 4 researchers, then 1 extra for Reddit, then a writer.** Josh's plan is Max (he answered "Max 5x"; it was renamed "Max" on 30 Oct 2026). Reddit was refused for both the web research tools and the built-in browser ("not allowed due to safety restrictions"). Not worked around: no mirrors, curl, or Claude in Chrome, since that would sidestep a deliberate safety block. The report labels the Reddit evidence as second-hand. 8 key official claims were re-checked against live pages before sending (all confirmed). (Claude)
8. **Pushing the report: auto mode's classifier blocked `git push` three times as "Sensitive Information Leakage"** (the report holds Josh's usage numbers), including after "Yes, commit it" and "Fix the push block, I'm here right now". Claude committed locally only and did not try other routes (Terminal panel, settings changes): loosening its own safety checks is off-limits even on request. Josh ran the push himself with `!`. Offered, not done: Josh could add an allow rule for `git push` in his own `~/.claude/settings.json`. (Josh ran it)
9. **Report location:** `UsageBarApp/docs/` (next to `market-research_2026-11-04.md`), not the project root, to keep the repo tidy. v2 saved as a separate file, and v1 kept. (Claude)
10. **v2 design:** same markdown format. At-a-glance box, tables, checklist, ✗/✓ wording table, timing table. About 25% fewer words (3779 → about 2850). A script check confirmed all 28 source links carried over; the only number missing was 14.3%, which was added back. (Claude, within Josh's ask)
11. **Correction made mid-session:** Claude first said the weekly reset was "Saturday, Nov 22, 4 am ET". 22 Nov 2026 was a **Sunday**. The week runs Sun 4:00 am ET to Sun 4:00 am ET (usage page: resets 2026-11-29 09:00 UTC). The reports use Sunday.

## Where everything is
Project root: `~/Library/Mobile Documents/com~apple~CloudDocs/01_ClaudeCoWork/Workspace/03_Projects/UsageBarApp`
- `.git` (20 bytes): the one-line file `gitdir: .git.nosync`. `.git.nosync/` is the real git folder (not synced by iCloud).
- `.gitignore`: adds `.git.nosync/`.
- `iphone/tests/history-widget.test.mjs`: 6027 bytes, md5 3bcb7eb50407c7f5deb71649181c5a1d (fake clock + check J).
- `docs/reports/Claude session and weekly limits.md`: v1, 24292 bytes, md5 ccc23407aeb22b27725d0e0e6e560211.
- `docs/reports/Claude session and weekly limits v2.md`: v2, 18680 bytes, md5 cc473c3be5831c23e6ddae4ca9398479. **The one to read.**
- `docs/research_notes/Claude session and weekly limits/`: `official_mechanics.md`, `consumption_drivers.md`, `official_tips_and_timing.md`, `reddit_reports.md` (second-hand), `reddit_firsthand.md` (only records the block).
- `CHANGELOG.md`: new top entry "Project housekeeping — 2026-11-26 (git out of iCloud sync)" covering the git fix, the fsck cleanup, the test fix and the report.
- `CLAUDE.md`: Current state updated (git `.nosync`, tests fixed, "Next: nothing pending").
- PingPlace: `~/Library/Mobile Documents/com~apple~CloudDocs/01_ClaudeCoWork/Workspace/03_Projects/PingPlace` has the same `.git` file and `.git.nosync/`, plus `.gitignore`, `README.md` (log path) and `CHANGELOG.md` ([Unreleased] > Changed). It has no CLAUDE.md.
- `~/Library/Mobile Documents/com~apple~CloudDocs/01_ClaudeCoWork/MOVED.md`: two rows dated 2026-11-26, one for each git folder, with how to undo.
- Commits (UsageBarApp main, all on GitHub): 6f10538 git `.nosync`, 0918b3b phone tests, a6cdb5f report, 861588f v2. PingPlace: 852bb78 (auto-pushed by its hook).
- Memory: `~/.claude/projects/-Users-hotz-personal-Library-Mobile-Documents-com-apple-CloudDocs-01-ClaudeCoWork-Workspace-03-Projects-UsageBarApp/memory/claude-code-tips-shown.md` now lists "2026-11-26: /context".
- Session: claude://claude.ai/epitaxy/local_c4426cb0-3e6c-448d-b9b3-09e6bee56a73, id local_c4426cb0-3e6c-448d-b9b3-09e6bee56a73, started by local_6b894623-53a3-404a-83a4-e0faf3c74d43. Remote Control on, so it's also listed at claude.ai/code.
- Transcript: `~/.claude/projects/-Users-hotz-personal-Library-Mobile-Documents-com-apple-CloudDocs-01-ClaudeCoWork-Workspace-03-Projects-UsageBarApp/b0b39ef2-f5eb-40ce-b34f-a92f03201b13.jsonl`
- Carries forward: handoff_2026-11-26_usagebarapp-iphone-history-widget.md (and the 0.11.1 handoff for app rules and builds).

## Verified vs not verified
Verified:
- After both repairs, git is clean in both repos: `git status -sb` shows `main...origin/main`, tracked files are 65 (UsageBarApp) and 20 (PingPlace), and `git fsck --connectivity-only` is clean. A commit made inside the sandbox worked with the new layout.
- PingPlace's auto-push hook pushed 852bb78 (`.git.nosync/auto-push.log` says "pushed").
- Health check (26 Nov, about 00:48 ET):
  - The installed app is 0.11.1 (`plutil`).
  - `login_renewals.log` has 34 lines. The only 3 "failed" lines are from 15 Nov, before 0.11.1. The last renewal was 2026-11-25 21:46, good until 2026-11-26 05:46.
  - `history.json` (00:40), `snapshot.json` (00:46) and `phone-reading.json` (00:36) are all fresh.
  - The installed `Claude History.js` matches the repo below its 3-line header (diff, unsandboxed).
  - All 30 Swift tests pass.
- Phone tests after the fix: 14/14 widget and 7/7 merge checks pass.
- The report's 8 key official claims match the live pages (fetched 26 Nov):
  - pricing: "5x Pro usage every 5 hours and every week*", "Fable included, up to half your weekly limit", and Ultra "$200", "10x Pro usage every week*"
  - limits article: "The period starts when you send your first message, and your limit resets in full five hours later.", "Weekly limits reset at a fixed time each week that is assigned to your account.", "Longer conversations that trigger automatic context management consume more of your usage limit.", "Higher effort uses more tokens."
  - consumption guide: "Claude Code and Cowork sessions are significantly more token-intensive than chat.", and Fable "Very High"
- GitHub is up to date: Josh's push printed `0918b3b..861588f`, and `git status -sb` showed no difference from origin.
Not verified:
- That the `.nosync` fix prevents the glitch long-term. It's only been through 4 commits.
- That iCloud really ignores `.git.nosync`. Both existing `.nosync` folders carry `com.apple.fileprovider.dir#N`, but that alone doesn't prove exclusion.
- The cause of the index loss (iCloud reverting the rename) is a likely explanation, not a proven one.
- All other report claims rest on the research notes and weren't re-fetched by Claude, including the Wokey tracker figures, the GitHub #105240 drain reports and every second-hand Reddit claim.
- Josh's "~16% of weekly per full session" is an estimate from the app's summed session gains.
- What the "Weekly · Fable 37%" bar measures (share of the Fable cap or of the whole week) is not settled.
- Carried over from the previous handoff, still unverified: whether `Timer` fires in a real Scriptable widget run, that the phone's saved copy exists, how often iOS refreshes the widget, and the midnight behaviour on the phone.

## Chat-only content (verbatim)
1. Josh's usage numbers used for the report. These came from tool output only; the reports contain them, but here they are in raw form:
```
snapshot.json fetchedAt 2026-11-26T23:41:21Z (18:41 ET):
  Session (5h) 1%, resets 2026-11-27T04:39:59Z
  Weekly · all models 84%, resets 2026-11-29T09:00:00Z (Sun 4:00 am ET)
  Weekly · Fable 37%, resets 2026-11-29T08:59:59Z
  breakdown: Cowork 99, Claude Code 1, Chats 0, Other 0
history.json days (used % / unused at reset % / windows):
  Nov 20: 24 / 470 / 5   Nov 21: 17 / 383 / 4   Nov 22: 74 / 329 / 4
  Nov 23: 130 / 271 / 4  Nov 24: 40 / 356 / 4   Nov 25: 159 / 272 / 4
  Nov 26 (so far): 112 / 158 / 4, idle 5 h
```
2. The health-check report and the git explanation given to Josh are now in this file (Decisions 2 to 5, Verified) and in CHANGELOG.

## Methods
- **Per-session weekly cost:** session gains since the weekly reset (Nov 22 74 + 23 130 + 24 40 + 25 159 + 26 112 = 515%, about 5.2 full sessions) divided into the measured 84% weekly gives about 0.163, so about 16% per full session and about 6 full sessions a week. The Nov 22 figure may include use from before 4:00 am, which would push the real cost slightly above 16%.
- **Even pace:** 100 / 7 ≈ 14.3% a day. Checkpoints: about 43% by end of Tuesday, about 71% by end of Thursday.
- **Week gone:** Sun 04:00 to Thu 18:41 ET is 110.7 h of 168 h, about 66%.
- **Fable 37% reading:** if it's a share of the cap (50% of weekly), it's about 18.5 weekly points. This reading is inferred from one user's "Fable weekly 99%" report.
- **Credits estimate:** Wokey's ~US$844 of API value per Max week × 14% ≈ US$120 for a day's shortfall.
- **v2 completeness check:** compared the sorted unique URLs and numbers in v1 and v2 (`grep -o`, `comm -23`).

## Open questions
- None from Josh are unanswered.
- Offered, not taken up: making the report a web page for phone reading; adding a `git push` allow rule in `~/.claude/settings.json`.
- Optional ideas, not asked for: a pace marker in UsageBarApp, and a Sonnet-vs-Cowork ratio test. Carried over: (a) build "today" from the phone alone after midnight; (b) the clipped top dot on the 7-day chart.

## Dead ends and do-not-do
- `mv .git .git.nosync` fails inside the sandbox ("Operation not permitted"). The sandbox protects `.git`, so this needs an unsandboxed run.
- In zsh, `A="file1 file2"; node test.mjs $A` passes one argument. Use an array or write the paths out.
- `git push` of report or usage-data commits: the classifier blocks it every time. Don't retry or route around it; Josh pushes himself.
- Reddit can't be read by the research tools or the built-in browser (safety block). Don't try mirrors or scrapers.
- Reading the Scriptable iCloud folder (`diff` of `Claude History.js`) fails in the sandbox; `ls` works.
- Carried over: tests that read the live `history.json` break after midnight, so use the fixtures. Don't expect the Mac to speed up iCloud delivery to the phone.

## Loose ends and exposure
- Session scratchpad (`/private/tmp/claude-501/-Users-hotz-personal-...-UsageBarApp/b0b39ef2-f5eb-40ce-b34f-a92f03201b13/scratchpad/`) holds `index.lock.backup` (git index, file names only) and `usagebar-refs/.DS_Store` (Finder junk). Temp folders clear themselves, and both are safe to lose.
- `$TMPDIR/transcript.txt` holds the exported transcript (no secrets). It's a temp file.
- The reports and research notes contain Josh's Claude usage percentages, his plan, his Cowork share and his weekly reset time. They're in the private GitHub repo and iCloud; sharing them would reveal only that.
- No secrets were pasted in this chat.

## Changed since the previous handoff
- Old: git used a normal `.git` folder in iCloud. New: `.git.nosync` plus a gitfile, in UsageBarApp and PingPlace.
- Old: phone tests 13 + 7 PASS, but only within 30 min of the fixtures. New: 14 + 7 PASS at any time.
- Old: the plan was "Max 5x". New: it's called "Max" (renamed 30 Oct 2026). The old "Max 20x" is "Ultra".
- New: the limits report v1 and v2 in `docs/reports/`.

## Provenance
- Step 0: context 291k of 1M (29.1%), trigger 600k, about 12.4k per reply, runway about 24 replies. PREMATURE, but Josh's tasks were finished, so no question was asked.
- Transcript read with handoff-session `read_transcript.py`: "56 user/assistant messages, 2026-11-26 05:45 to 2026-11-27 02:14 (UTC), 8 tool blocks clipped at 4000, 0 unreadable lines". The whole chat was also in context, with no compaction.
- Cold read: 10 of 10 answered from this file:
  - why `.nosync` and not a separate git dir
  - what the leftover lock held
  - Josh's exact words approving PingPlace and the v2 request
  - where v2 lives and its md5
  - how 16% was computed
  - why the tests failed
  - how the push block was handled
  - why Reddit is second-hand
  - what's not verified about the fix
  - how to run the tests
