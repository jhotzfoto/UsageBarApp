import XCTest
@testable import UsageCore

/// All tests use temporary folders and synthetic data. They never touch the real data files
/// (see UsageBar 1.2.1's incident).
final class UsageCoreTests: XCTestCase {
    var tmp: URL!
    let t0 = Date(timeIntervalSince1970: 1_793_570_000)   // 2026-11-01 ~17:13 local

    struct TempFolderNotWritable: Error, CustomStringConvertible {
        let path: String
        var description: String {
            "Can't write the test temp folder (\(path)). If this is Claude Code's sandbox, run the tests outside it."
        }
    }

    override func setUpWithError() throws {
        tmp = FileManager.default.temporaryDirectory.appendingPathComponent("usagecore-\(UUID().uuidString)")
        // Fail with a clear reason (not a crash) when the temp folder can't be written, e.g. in a sandbox.
        do {
            try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
            try Data().write(to: tmp.appendingPathComponent(".probe"))
        } catch {
            throw TempFolderNotWritable(path: tmp.path)
        }
    }
    override func tearDown() { try? FileManager.default.removeItem(at: tmp) }

    func iso(_ d: Date) -> String { ISO8601DateFormatter().string(from: d) }

    func raw(session: Double, sessionReset: Date, weekly: Double = 30, weeklyReset: Date? = nil, spend: Bool = false) -> [String: Any] {
        var r: [String: Any] = [
            "limits": [
                ["kind": "session", "percent": session, "resets_at": iso(sessionReset).replacingOccurrences(of: "Z", with: ".316268+00:00")],
                ["kind": "weekly_all", "percent": weekly, "resets_at": iso(weeklyReset ?? sessionReset.addingTimeInterval(5 * 86400))],
                ["kind": "weekly_scoped", "percent": 20, "resets_at": iso(weeklyReset ?? sessionReset.addingTimeInterval(5 * 86400)),
                 "scope": ["model": ["display_name": "Fable"]]],
            ],
            "seven_day_breakdown": ["rows": [["display_name": "Chats", "percent": 16], ["display_name": "Cowork", "percent": 81]]],
        ]
        if spend {
            r["spend"] = ["enabled": true, "percent": 94, "used": ["amount_minor": 468, "currency": "CAD", "exponent": 2],
                          "limit": ["amount_minor": 500, "currency": "CAD", "exponent": 2]]
        }
        return r
    }

    // MARK: parser

    func testParserReadsEveryLimitExtraAndBreakdown() throws {
        let reset = t0.addingTimeInterval(3600)
        let s = try UsageParser.snapshot(from: raw(session: 64, sessionReset: reset, spend: true), at: t0)
        XCTAssertEqual(s.limits.map(\.key), ["session", "weekly_all", "weekly_fable"])
        XCTAssertEqual(s.limits[2].label, "Weekly · Fable")
        XCTAssertEqual(s.session?.resetsAt?.timeIntervalSince1970 ?? 0, reset.timeIntervalSince1970, accuracy: 1)
        XCTAssertEqual(s.extra?.used ?? 0, 4.68, accuracy: 0.001)
        XCTAssertEqual(s.extra?.limit, 5)
        XCTAssertEqual(s.breakdown.first?.name, "Cowork")
    }

    func testLegacyFallbackAndEmpty() throws {
        let s = try UsageParser.snapshot(from: ["five_hour": ["utilization": 12, "resets_at": "2026-11-05T01:30:00+00:00"],
                                               "seven_day": ["utilization": 65, "resets_at": "2026-11-08T09:00:00.3+00:00"]])
        XCTAssertEqual(s.limits.map(\.key), ["session", "weekly_all"])
        XCTAssertNotNil(s.weekly?.resetsAt)
        XCTAssertThrowsError(try UsageParser.snapshot(from: [:]))
    }

    func testEffectivePercentAfterReset() {
        let l = UsageLimit(key: "session", label: "S", group: "session", percent: 80, resetsAt: t0)
        XCTAssertEqual(l.effectivePercent(at: t0.addingTimeInterval(-1)), 80)
        XCTAssertEqual(l.effectivePercent(at: t0.addingTimeInterval(1)), 0)
    }

    // MARK: log + history

    func snap(_ pct: Double, at ts: Date, reset: Date, weekly: Double = 30) -> Snapshot {
        Snapshot(fetchedAt: ts, limits: [
            UsageLimit(key: "session", label: "Session (5h)", group: "session", percent: pct, resetsAt: reset),
            UsageLimit(key: "weekly_all", label: "Weekly · all models", group: "weekly", percent: weekly, resetsAt: reset.addingTimeInterval(5 * 86400)),
        ], extra: nil, breakdown: [])
    }

    func testLogRoundTripAndRollup() throws {
        let log = ReadingsLog(directory: tmp)
        let now = t0.addingTimeInterval(40 * 86400)
        // 2 old windows (rolled up) + 1 recent
        try log.append(snap(30, at: t0, reset: t0.addingTimeInterval(3600)))
        try log.append(snap(55, at: t0.addingTimeInterval(1800), reset: t0.addingTimeInterval(3600)))
        try log.append(snap(10, at: t0.addingTimeInterval(86400), reset: t0.addingTimeInterval(86400 + 3600)))
        try log.append(snap(20, at: now.addingTimeInterval(-60), reset: now.addingTimeInterval(3600)))
        XCTAssertEqual(log.load().count, 8)
        XCTAssertEqual(log.rollup(now: now), 6)
        XCTAssertEqual(log.load().count, 2)
        XCTAssertEqual(log.rollup(now: now), 0, "second rollup is a no-op")
        let daily = log.loadDaily()
        XCTAssertEqual(daily.filter { $0.key == "session" }.map(\.maxPercent).sorted(), [10, 55])
        let wins = History.windows(readings: log.load(), daily: daily, now: now)
        XCTAssertEqual(wins.map(\.peak), [55, 10, 20])
        XCTAssertEqual(wins.last?.done, false)
        XCTAssertEqual(wins.first?.unused, 45)
    }

    func testCSVQuotesTitlesWithCommas() {
        let rows = CSV.rows("a,\"b, c\",\"say \"\"hi\"\"\"\n1,2,3\n")
        XCTAssertEqual(rows[0], ["a", "b, c", "say \"hi\""])
        XCTAssertEqual(rows.count, 2)
    }

    func testDaysIdleHours() throws {
        let log = ReadingsLog(directory: tmp)
        let cal = Calendar.current
        let day = cal.startOfDay(for: t0)
        let reset = day.addingTimeInterval(14 * 3600)        // window 09:00–14:00
        try log.append(snap(1, at: day.addingTimeInterval(1), reset: reset))
        try log.append(snap(40, at: day.addingTimeInterval(13 * 3600), reset: reset))
        let now = day.addingTimeInterval(20 * 3600)
        let days = History.days(readings: log.load(), daily: [], now: now)
        XCTAssertEqual(days.count, 1)
        XCTAssertEqual(days[0].windows, 1)
        XCTAssertEqual(days[0].idleHours, 15, accuracy: 0.01)   // 20 tracked - 5 active
        XCTAssertEqual(days[0].weeklyEnd, 30)
    }

    // MARK: pace

    func testPublicBuildSharesThroughTheAppsOwnFolder() {
        XCTAssertTrue(SnapshotStore.isTeamGroup("ABCDE12345.com.joshhotz.usagebarapp"))
        XCTAssertFalse(SnapshotStore.isTeamGroup("com.joshhotz.usagebarapp"))
        XCTAssertTrue(SnapshotStore.publicURL?.path.hasSuffix("/Library/Application Support/UsageBarApp/widget-snapshot.json") == true)
    }

    func testWeeklyRunsOutOnlyWhenPaceBeatsReset() {
        let reset = t0.addingTimeInterval(2 * 86400)          // 5 days into the week
        func week(_ pct: Double) -> UsageLimit { UsageLimit(key: "weekly_all", label: "W", group: "weekly", percent: pct, resetsAt: reset) }
        func runs(_ pct: Double) -> Bool { Forecast.runsOut(week(pct), pace: Forecast.pace(for: week(pct), readings: [], now: t0), now: t0) }
        XCTAssertFalse(runs(50))                              // 10%/day, ends near 70%
        XCTAssertTrue(runs(80))                               // 16%/day, out before the reset
        XCTAssertTrue(runs(100))
        // Buffer: at ~97% projected it stays if already shown, but doesn't appear on its own.
        func kept(_ pct: Double) -> Bool { Forecast.runsOut(week(pct), pace: Forecast.pace(for: week(pct), readings: [], now: t0), wasShown: true, now: t0) }
        XCTAssertFalse(runs(69))
        XCTAssertTrue(kept(69))
        XCTAssertFalse(kept(60))                              // ends near 84%, hides
        XCTAssertFalse(Forecast.runsOut(week(100), pace: nil, now: reset.addingTimeInterval(1)))
    }

    func testPaceRecentAndAverage() {
        let reset = t0.addingTimeInterval(2.5 * 3600)        // window started 2.5 h ago
        let lim = UsageLimit(key: "session", label: "S", group: "session", percent: 60, resetsAt: reset)
        let readings = [Reading(ts: t0.addingTimeInterval(-3600), key: "session", label: "S", percent: 40, resetsAt: reset)]
        let p = Forecast.pace(for: lim, readings: readings, now: t0)!
        XCTAssertEqual(p.percentPerHour, 20, accuracy: 0.01)
        XCTAssertEqual(p.hitsLimitAt!.timeIntervalSince(t0), 2 * 3600, accuracy: 1)
        // No readings: average since the window started (60% in 2.5 h = 24%/h).
        let a = Forecast.pace(for: lim, readings: [], now: t0)!
        XCTAssertEqual(a.basis, "since the window started")
        XCTAssertEqual(a.percentPerHour, 24, accuracy: 0.01)
        // Idle: nothing used recently.
        let idle = [Reading(ts: t0.addingTimeInterval(-3600), key: "session", label: "S", percent: 60, resetsAt: reset)]
        let i = Forecast.pace(for: lim, readings: idle, now: t0)!
        XCTAssertNil(i.hitsLimitAt)
        XCTAssertEqual(i.projectedUnused, 40, accuracy: 0.01)
    }

    func testWeeklyPlan() {
        let w = UsageLimit(key: "weekly_all", label: "W", group: "weekly", percent: 40, resetsAt: t0.addingTimeInterval(3 * 86400))
        XCTAssertEqual(Forecast.weeklyPlan(w, now: t0), "60% left · about 20% per day for 3 days")
    }

    // MARK: alerts

    func testAlertsHighestThresholdOnceAndNewSession() {
        var st = AlertState()
        let c = AlertConfig()
        let reset = t0.addingTimeInterval(3 * 3600)
        let a1 = AlertEngine.evaluate(snap(96, at: t0, reset: reset), config: c, state: &st, now: t0)
        XCTAssertEqual(a1.map(\.title), ["Claude session at 96%"])
        XCTAssertTrue(a1[0].body.contains("95%"))
        XCTAssertTrue(AlertEngine.evaluate(snap(97, at: t0, reset: reset), config: c, state: &st, now: t0).isEmpty)
        let after = reset.addingTimeInterval(60)
        let a2 = AlertEngine.evaluate(snap(97, at: t0, reset: reset), config: c, state: &st, now: after)
        XCTAssertTrue(a2.contains { $0.title == "New Claude session available" })
        XCTAssertFalse(AlertEngine.evaluate(snap(97, at: t0, reset: reset), config: c, state: &st, now: after.addingTimeInterval(60))
            .contains { $0.title == "New Claude session available" })
    }

    func testEditableThresholdsAndDisabled() {
        var c = AlertConfig()
        c.sessionThresholds = AlertConfig.parseList("50, 70 ,x, 200")!
        XCTAssertEqual(c.sessionThresholds, [50, 70])
        var st = AlertState()
        let reset = t0.addingTimeInterval(3 * 3600)
        XCTAssertEqual(AlertEngine.evaluate(snap(55, at: t0, reset: reset), config: c, state: &st, now: t0).first?.title, "Claude session at 55%")
        c.sessionOn = false
        var st2 = AlertState()
        XCTAssertFalse(AlertEngine.evaluate(snap(99, at: t0, reset: reset), config: c, state: &st2, now: t0).contains { $0.title.hasPrefix("Claude session at") })
        XCTAssertNil(AlertConfig.parseList("abc"))
    }

    func testTimeLeftOnlyWhileUnder70AndStale() {
        var st = AlertState()
        let reset = t0.addingTimeInterval(14 * 60)
        let a = AlertEngine.evaluate(snap(30, at: t0, reset: reset), config: AlertConfig(), state: &st, now: t0)
        XCTAssertEqual(a.filter { $0.title.contains("min left") }.count, 1, "only one of 60/15 fires")
        var st2 = AlertState()
        XCTAssertTrue(AlertEngine.evaluate(snap(75, at: t0, reset: reset), config: AlertConfig(), state: &st2, now: t0)
            .filter { $0.title.contains("min left") }.isEmpty)
        var st3 = AlertState()
        let stale = AlertEngine.evaluate(snap(30, at: t0, reset: t0.addingTimeInterval(4 * 3600)), config: AlertConfig(), state: &st3, now: t0.addingTimeInterval(31 * 60))
        XCTAssertTrue(stale.contains { $0.title == "Claude usage not updating" })
    }

    func testExtraUsageAlerts() throws {
        var st = AlertState()
        let s = try UsageParser.snapshot(from: raw(session: 100, sessionReset: t0.addingTimeInterval(3600), spend: true), at: t0)
        let a = AlertEngine.evaluate(s, config: AlertConfig(), state: &st, now: t0)
        XCTAssertTrue(a.contains { $0.title == "Extra usage at 94% of monthly budget" && $0.body.contains("Passed 80%") })
    }

    func testStatusParseAndOutageAlertOnce() {
        let json = #"{"status":{"indicator":"minor","description":"Partially Degraded Service"},"incidents":[{"id":"abc","name":"Elevated errors","status":"investigating","impact":"minor"},{"id":"old","name":"x","status":"resolved","impact":"minor"}]}"#
        let s = ServiceStatus.parse(Data(json.utf8), at: t0)!
        XCTAssertEqual(s.incidents.map(\.id), ["abc"])
        XCTAssertFalse(s.isOperational)
        var st = AlertState()
        XCTAssertEqual(AlertEngine.evaluate(status: s, config: AlertConfig(), state: &st).count, 1)
        XCTAssertEqual(AlertEngine.evaluate(status: s, config: AlertConfig(), state: &st).count, 0)
    }

    // MARK: chat tracking

    func testAttributionSumsToLoggedAndCarriesOver() {
        let reset = t0.addingTimeInterval(4 * 3600)
        let start = reset.addingTimeInterval(-5 * 3600)
        let r = { (m: Double, p: Double) in Reading(ts: start.addingTimeInterval(m * 60), key: "session", label: "S", percent: p, resetsAt: reset) }
        let readings = [r(10, 2), r(20, 2), r(30, 5)]
        let ev = [ChatTracking.Event(ts: start.addingTimeInterval(5 * 60), id: "a", title: "A", source: "chat", tokens: 300),
                  ChatTracking.Event(ts: start.addingTimeInterval(15 * 60), id: "b", title: "B", source: "chat", tokens: 100),
                  ChatTracking.Event(ts: start.addingTimeInterval(25 * 60), id: "b", title: "B renamed", source: "chat", tokens: 100)]
        let rows = ChatTracking.attribute(readings: readings, events: ev)
        let tot = ChatTracking.totals(rows, window: reset)
        XCTAssertEqual(tot.reduce(0) { $0 + $1.percent }, 5, accuracy: 1e-9)
        XCTAssertEqual(tot.first { $0.id == "a" }!.percent, 2, accuracy: 1e-9)
        XCTAssertEqual(tot.first { $0.id == "b" }!.percent, 3, accuracy: 1e-9, "b's 10-min activity carried to the next rise")
        XCTAssertEqual(tot.first { $0.id == "b" }!.title, "B renamed")
        let lone = ChatTracking.attribute(readings: [r(10, 3)], events: [])
        XCTAssertEqual(lone.first?.id, ChatTracking.unattributed)
    }

    func testWeeklyTopChatsMergeBothLimits() {
        let reset = t0.addingTimeInterval(2 * 86400)          // weekly reset in 2 days
        let start = reset.addingTimeInterval(-ChatWeeks.weekLength)
        let sReset = t0.addingTimeInterval(3600)               // current session
        let sStart = sReset.addingTimeInterval(-History.sessionLength)
        let wk = { (ts: Date, p: Double) in Reading(ts: ts, key: "weekly_all", label: "W", percent: p, resetsAt: reset) }
        let ss = { (ts: Date, p: Double) in Reading(ts: ts, key: "session", label: "S", percent: p, resetsAt: sReset) }
        let readings = [wk(sStart.addingTimeInterval(600), 40), wk(sStart.addingTimeInterval(1800), 41), wk(sStart.addingTimeInterval(3600), 43),
                        ss(sStart.addingTimeInterval(600), 2), ss(sStart.addingTimeInterval(1800), 10), ss(sStart.addingTimeInterval(3600), 20)]
        let ev = [ChatTracking.Event(ts: start.addingTimeInterval(-60), id: "old", title: "Before the week", source: "chat", tokens: 999),
                  ChatTracking.Event(ts: sStart.addingTimeInterval(1000), id: "a", title: "A", source: "chat", tokens: 300),
                  ChatTracking.Event(ts: sStart.addingTimeInterval(1000), id: "b", title: "B", source: "code", tokens: 100),
                  ChatTracking.Event(ts: sStart.addingTimeInterval(2000), id: "a", title: "A2", source: "chat", tokens: 100)]
        let sRows = ChatTracking.attribute(readings: readings, events: ev)
        let wRows = ChatWeeks.attribute(readings: readings, events: ev)
        let w = ChatWeeks.week(reset: reset, readings: readings, sessionRows: sRows, weeklyRows: wRows, events: ev)
        XCTAssertEqual(w.used, 43)
        XCTAssertEqual(w.chats.map(\.id), ["a", "b"], "largest weekly share first; the pre-week chat is left out")
        XCTAssertEqual(w.chats[0].title, "A2")
        XCTAssertEqual(w.chats[0].tokens, 400)
        XCTAssertEqual(w.chats[0].weekly + w.chats[1].weekly, 3, accuracy: 1e-9, "the week's rises after the first reading")
        XCTAssertEqual(w.chats[1].weekly, 0.25, accuracy: 1e-9)
        XCTAssertEqual(w.unattributedWeekly, 40, accuracy: 1e-9, "the first reading's 40% had no tracked activity")
        XCTAssertEqual(w.chats.reduce(0) { $0 + $1.session } + w.unattributedSession, 20, accuracy: 1e-9)
        let top1 = ChatWeeks.week(reset: reset, readings: readings, sessionRows: sRows, weeklyRows: wRows, events: ev, limit: 1)
        XCTAssertEqual(top1.chats.count, 1)
        XCTAssertEqual(top1.othersCount, 1)
        XCTAssertEqual(top1.othersWeekly, 0.25, accuracy: 1e-9)
    }

    func testWeeklyArchiveSavesFinishedWeeksOnce() throws {
        let past = t0.addingTimeInterval(-3600)                    // finished an hour ago
        let current = past.addingTimeInterval(ChatWeeks.weekLength)
        let old = past.addingTimeInterval(-ChatWeeks.weekLength)   // its activity is no longer fully kept
        let rd = { (ts: Date, p: Double, r: Date) in Reading(ts: ts, key: "weekly_all", label: "W", percent: p, resetsAt: r) }
        let readings = [rd(old.addingTimeInterval(-600), 70, old), rd(past.addingTimeInterval(-7200), 50, past),
                        rd(past.addingTimeInterval(-600), 52, past), rd(t0, 1, current)]
        let ev = [ChatTracking.Event(ts: past.addingTimeInterval(-3000), id: "a", title: "A", source: "chat", tokens: 10)]
        let wRows = ChatWeeks.attribute(readings: readings, events: ev)
        var saved = ChatWeeks.archive(stored: [], readings: readings, sessionRows: [], weeklyRows: wRows, events: ev, now: t0)
        XCTAssertEqual(saved.map(\.reset), [History.minute(past)], "only the finished, fully kept week")
        XCTAssertEqual(saved[0].used, 52)
        XCTAssertEqual(saved[0].chats.first?.weekly ?? 0, 2, accuracy: 1e-9)
        saved[0].chats[0].title = "Kept"
        let again = ChatWeeks.archive(stored: saved, readings: readings, sessionRows: [], weeklyRows: wRows, events: ev, now: t0)
        XCTAssertEqual(again.first?.chats.first?.title, "Kept", "a saved week is never recomputed")
        let url = tmp.appendingPathComponent("chat_weeks.json")
        try ChatWeeks.save(again, to: url)
        XCTAssertEqual(ChatWeeks.load(url), again)
        XCTAssertEqual(ChatWeeks.load(tmp.appendingPathComponent("missing.json")), [])
    }

    func testRebuildPastWeeksAndMergeKeepsSaved() {
        let r1 = t0.addingTimeInterval(-8 * 86400), r2 = t0.addingTimeInterval(-86400), r3 = t0.addingTimeInterval(6 * 86400)
        let rd = { (ts: Date, p: Double, r: Date) in Reading(ts: ts, key: "weekly_all", label: "W", percent: p, resetsAt: r) }
        let readings = [rd(r1.addingTimeInterval(-7200), 10, r1), rd(r1.addingTimeInterval(-600), 14, r1),
                        rd(r2.addingTimeInterval(-7200), 30, r2), rd(r2.addingTimeInterval(-600), 33, r2), rd(t0, 2, r3)]
        let ev = [ChatTracking.Event(ts: r1.addingTimeInterval(-3000), id: "a", title: "A", source: "chat", tokens: 10),
                  ChatTracking.Event(ts: r2.addingTimeInterval(-3000), id: "b", title: "B", source: "code", tokens: 10)]
        let rebuilt = ChatWeeks.rebuild(readings: readings, events: ev, now: t0)
        XCTAssertEqual(rebuilt.map(\.reset), [History.minute(r2), History.minute(r1)], "finished weeks only, newest first")
        XCTAssertEqual(rebuilt[1].chats.first?.id, "a")
        XCTAssertEqual(rebuilt[1].chats.first?.weekly ?? 0, 4, accuracy: 1e-9)
        XCTAssertEqual(rebuilt[0].chats.first?.id, "b")
        XCTAssertEqual(rebuilt[0].rebuilt, true)
        var saved = rebuilt[0]; saved.rebuilt = nil; saved.chats = []
        let merged = ChatWeeks.merge(stored: [saved], adding: rebuilt)
        XCTAssertEqual(merged.count, 2)
        XCTAssertNil(merged[0].rebuilt, "a week saved at its reset is kept as it was")
        XCTAssertEqual(merged[1].rebuilt, true)
    }

    func testBackfillQueueTimeoutsAndCombine() {
        var st = ChatTracking.Store()
        var a = ChatTracking.ChatInfo(); a.stale = true; a.updatedAt = "2026-11-03"
        var b = ChatTracking.ChatInfo(); b.stale = true; b.updatedAt = "2026-11-02"
        st.chats = ["a": a, "b": b]
        var state = ChatBackfill.State(from: t0.addingTimeInterval(-30 * 86400), started: t0)
        XCTAssertEqual(ChatBackfill.want(st, state), ["b", "a"], "oldest change first")
        XCTAssertFalse(ChatBackfill.finished(st, state, now: t0), "not listed yet")
        for _ in 0..<ChatBackfill.maxAttempts { ChatBackfill.noteTimeout(sent: ["b"], state: &state, store: &st) }
        XCTAssertEqual(ChatBackfill.want(st, state), ["a"], "gives up on a chat that keeps timing out")
        state.listed = true
        st.chats["a"]!.stale = false
        XCTAssertTrue(ChatBackfill.finished(st, state, now: t0))
        var never = ChatBackfill.State(from: t0, started: t0)
        never.listed = false
        XCTAssertTrue(ChatBackfill.finished(st, never, now: t0.addingTimeInterval(ChatBackfill.giveUpAfter + 1)), "stops after 2 days")

        var bf = ChatTracking.Store(); var old = ChatTracking.ChatInfo(); old.title = "Old"; old.events = [[100, 5], [200, 5]]; bf.chats["c"] = old
        var cur = ChatTracking.Store(); var now = ChatTracking.ChatInfo(); now.title = "New title"; now.events = [[200, 5], [300, 7]]; cur.chats["c"] = now
        var code = ChatTracking.Store(); code.code["s"] = ChatTracking.CodeSession(title: "S", events: ["m": [150, 9]])
        let all = ChatBackfill.combined(backfill: bf, current: cur, code: code)
        XCTAssertEqual(all.chats["c"]?.events.map { $0[0] }, [100, 200, 300], "each message once")
        XCTAssertEqual(all.chats["c"]?.title, "New title")
        XCTAssertEqual(ChatTracking.events(all).count, 4)

        let r = Reading(ts: t0, key: "weekly_all", label: "W", percent: 1, resetsAt: nil)
        XCTAssertEqual(ChatBackfill.mergeReadings([r], [r, Reading(ts: t0, key: "session", label: "S", percent: 1, resetsAt: nil)]).count, 2)

        let args = ChatTracking.pageArguments(ChatTracking.Store(), now: t0, since: Date(timeIntervalSince1970: 1_793_523_600), want: ["x"], max: 5, limit: 50, pages: 12)
        XCTAssertTrue(args.contains("\"pages\":12"))
        XCTAssertTrue(args.contains("\"limit\":50"))
        XCTAssertTrue(args.contains("\"want\":[\"x\"]"))
        XCTAssertTrue(args.contains("2026-11-01T09:00:00"))
    }

    func testTrendsHeatmapMoversBudget() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "America/Toronto")!
        let mon = cal.date(from: DateComponents(year: 2026, month: 11, day: 23, hour: 10, minute: 5))!   // a Monday
        let reset = mon.addingTimeInterval(4 * 3600)
        let r = { (min: Double, p: Double, rs: Date) in Reading(ts: mon.addingTimeInterval(min * 60), key: "session", label: "S", percent: p, resetsAt: rs) }
        let next = reset.addingTimeInterval(5 * 3600)
        let hm = Trends.heatmap(readings: [r(0, 10, reset), r(30, 15, reset), r(70, 25, reset), r(300, 4, next)], calendar: cal)
        XCTAssertEqual(hm.days[0], 1)
        XCTAssertEqual(hm.cells[0][10], 15, accuracy: 1e-9, "10:05 first reading counts from 0, 10:35 adds 5")
        XCTAssertEqual(hm.cells[0][11], 10, accuracy: 1e-9)
        XCTAssertEqual(hm.cells[0][15], 4, accuracy: 1e-9, "a new session starts from 0")
        XCTAssertEqual(hm.peak?.row, 0); XCTAssertEqual(hm.peak?.hour, 10)

        let wk = History.Week(reset: t0, windows: 3, avgPeak: 20, idleHours: 1, weeklyPeak: 50,
                              trend: [(t0.addingTimeInterval(-6 * 86400), 10), (t0.addingTimeInterval(-5 * 86400), 30)])
        XCTAssertEqual(Trends.weekly(at: 1.5 * 86400, in: wk), 10)
        XCTAssertEqual(Trends.weekly(at: 2.5 * 86400, in: wk), 30)
        XCTAssertNil(Trends.weekly(at: 0.5 * 86400, in: wk))

        let c = { (id: String, w: Double) in ChatWeeks.Chat(id: id, title: id.uppercased(), source: "chat", tokens: 1, session: 0, weekly: w) }
        let last = ChatWeeks.Week(reset: t0, used: 50, chats: [c("a", 10), c("b", 4)])
        let cur = ChatWeeks.Week(reset: t0.addingTimeInterval(7 * 86400), used: 30, chats: [c("a", 2), c("c", 6)])
        let mv = Trends.movers(current: cur, previous: last)
        XCTAssertEqual(mv.map(\.id), ["a", "c", "b"])
        XCTAssertEqual(mv[0].change, -8, accuracy: 1e-9)
        let tr = Trends.chatTrends([cur, last], limit: 2)
        XCTAssertEqual(tr.map(\.chat.id), ["a", "c"])
        XCTAssertEqual(tr[0].perWeek, [10, 2], "oldest week first")

        let b = Trends.dailyBudget(percent: 40, resetsAt: t0.addingTimeInterval(3 * 86400), now: t0)!
        XCTAssertEqual(b.perDay, 20, accuracy: 1e-9)
        XCTAssertNil(Trends.dailyBudget(percent: 100, resetsAt: t0.addingTimeInterval(86400), now: t0))
    }

    func testHeavyChatsAndProjects() {
        let e = { (id: String, minAgo: Double, tok: Double) in
            ChatTracking.Event(ts: self.t0.addingTimeInterval(-minAgo * 60), id: id, title: id.uppercased(), source: id == "c" ? "code" : "chat", tokens: tok)
        }
        let ev = [e("a", 50, 30_000), e("a", 40, 40_000), e("a", 30, 50_000), e("a", 20, 200_000), e("a", 10, 250_000), e("a", 5, 300_000),
                  e("b", 10, 40_000), e("b", 5, 45_000),
                  e("c", 30, 100_000), e("c", 20, 120_000), e("c", 10, 400_000), e("c", 5, 450_000),
                  e("big", 20, 900_000), e("big", 15, 950_000), e("big", 10, 1_000_000), e("big", 5, 1_000_000),
                  e("old", 3000, 50_000), e("old", 2990, 900_000), e("old", 2980, 900_000), e("old", 2970, 900_000)]
        let h = ChatInsights.heavy(events: ev, now: t0)
        XCTAssertEqual(h.map(\.id), ["c", "a"], "b is light; big was big from the start; old isn't active in the last day")
        XCTAssertEqual(h[1].perReply, 250_000, accuracy: 1e-6, "latest 3 replies")
        XCTAssertEqual(h[1].early, 40_000, accuracy: 1e-6, "first 3 replies")
        XCTAssertEqual(h[1].saving, 0.84, accuracy: 1e-9)
        XCTAssertEqual(h[0].growth, 425.0 / 110.0, accuracy: 1e-9)
        XCTAssertEqual(ChatInsights.project(id: "c", source: "code", codeFolders: ["c": "/Users/x/Proj"], chatProjects: [:]), "Proj")
        XCTAssertEqual(ChatInsights.project(id: "a", source: "chat", codeFolders: [:], chatProjects: ["a": "Clients"]), "Clients")
        XCTAssertEqual(ChatInsights.project(id: "b", source: "chat", codeFolders: [:], chatProjects: ["b": ""]), "No project")

        var st = ChatTracking.Store()
        let out = #"{"ok":true,"org":"o","items":[{"uuid":"p1","title":"T","updated_at":"\#(iso(t0))","platform":"","project":"Clients"}],"details":{}}"#
        ChatTracking.apply(pageOutput: out, to: &st, now: t0)
        XCTAssertEqual(st.chats["p1"]?.project, "Clients")
    }

    func testRemoteMacsLoadAndMerge() throws {
        let dir = tmp.appendingPathComponent("macs")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // The helper's output format (helper/claude-activity-helper.js).
        try #"{"device":"MacBook Air","updated":1793570000,"sessions":{"r1":{"project":"/Users/x/Proj","created":1,"events":{"m1":[1793569000,5000]},"models":{"m1":"claude-opus-5-5"}},"dup":{"title":"Same","events":{"m9":[1793569000,1]},"models":{}}}}"#
            .write(to: dir.appendingPathComponent("MacBook Air.json"), atomically: true, encoding: .utf8)
        try #"{"device":"This Mac","updated":1,"sessions":{}}"#.write(to: dir.appendingPathComponent("This Mac.json"), atomically: true, encoding: .utf8)
        try "not json".write(to: dir.appendingPathComponent("broken.json"), atomically: true, encoding: .utf8)
        let macs = RemoteMacs.load(dir: dir, excluding: "This Mac")
        XCTAssertEqual(macs.map(\.device), ["MacBook Air"])
        var st = ChatTracking.Store()
        st.code["dup"] = ChatTracking.CodeSession(title: "Local", events: ["m8": [1, 1]])
        let m = RemoteMacs.merged(st, with: macs)
        XCTAssertEqual(m.code["r1"]?.title, "Proj · MacBook Air")
        XCTAssertEqual(m.code["dup"]?.title, "Local", "a session this Mac has stays as it is")
        let ev = ChatTracking.events(m)
        XCTAssertEqual(ev.first { $0.id == "r1" }?.tokens, 5000)
        XCTAssertEqual(ev.first { $0.id == "r1" }?.model, "claude-opus-5-5")
    }

    func testAppUpdateVersionAndCompare() {
        XCTAssertEqual(AppUpdate.version(inProjectYML: "settings:\n  base:\n    MARKETING_VERSION: \"0.14.2\"\n    CURRENT_PROJECT_VERSION: \"26\""), "0.14.2")
        XCTAssertNil(AppUpdate.version(inProjectYML: "name: x"))
        XCTAssertTrue(AppUpdate.isNewer("0.14.10", than: "0.14.9"))
        XCTAssertTrue(AppUpdate.isNewer("0.15", than: "0.14.9"))
        XCTAssertFalse(AppUpdate.isNewer("0.14.1", than: "0.14.1"))
        XCTAssertFalse(AppUpdate.isNewer("0.13.9", than: "0.14"))
        XCTAssertEqual(AppUpdate.version(inReleaseJSON: Data(#"{"tag_name":"v0.15.0","html_url":"x"}"#.utf8)), "0.15.0")
        XCTAssertEqual(AppUpdate.version(inReleaseJSON: Data(#"{"tag_name":"0.15.1"}"#.utf8)), "0.15.1")
        XCTAssertNil(AppUpdate.version(inReleaseJSON: Data(#"{"message":"Not Found"}"#.utf8)))
        XCTAssertNil(AppUpdate.version(inReleaseJSON: Data("not json".utf8)))
        let sh = AppUpdate.commandScript(installer: "/Users/x/Mobile Documents/a'b/install-mac.sh")
        XCTAssertTrue(sh.hasPrefix("#!/bin/zsh"))
        XCTAssertTrue(sh.contains("zsh '/Users/x/Mobile Documents/a'\\''b/install-mac.sh'"), "path quoted for the shell")
    }

    func testCodeTranscriptsDedupeAndIncremental() throws {
        let proj = tmp.appendingPathComponent("projects/-Users-x-Proj")
        try FileManager.default.createDirectory(at: proj, withIntermediateDirectories: true)
        let ts = iso(t0)
        func line(_ sid: String, _ mid: String, _ out: Int) -> String {
            #"{"type":"assistant","sessionId":"\#(sid)","cwd":"/Users/x/Proj","timestamp":"\#(ts)","message":{"id":"\#(mid)","model":"claude-opus-5-5","usage":{"input_tokens":0,"output_tokens":0,"iterations":[{"input_tokens":2,"output_tokens":\#(out),"cache_read_input_tokens":1000,"cache_creation_input_tokens":0}]}}}"#
        }
        let a = proj.appendingPathComponent("s1.jsonl"), b = proj.appendingPathComponent("s2.jsonl")
        try (line("s1", "m1", 10) + "\n" + line("s1", "m1", 50) + "\n" + #"{"type":"ai-title","aiTitle":"Fix bug","sessionId":"s1"}"# + "\n").write(to: a, atomically: true, encoding: .utf8)
        // s2 continues s1: copies m1, adds m2. Written later so s1 counts as first.
        try (line("s2", "m1", 50) + "\n").write(to: b, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.creationDate: t0.addingTimeInterval(-100)], ofItemAtPath: a.path)
        try FileManager.default.setAttributes([.creationDate: t0], ofItemAtPath: b.path)
        var st = ChatTracking.Store()
        ChatTracking.updateCode(&st, root: tmp.appendingPathComponent("projects"), now: t0)
        XCTAssertEqual(st.code["s1"]?.title, "Fix bug")
        XCTAssertEqual(st.code["s1"]?.events["m1"]?[1], 1052)
        var ev = ChatTracking.events(st)
        XCTAssertEqual(ev.count, 1, "copied message counted once")
        XCTAssertEqual(ev.first?.id, "s1")
        XCTAssertEqual(ev.first?.model, "claude-opus-5-5")
        // Append to s2 and re-read: only the new line is parsed.
        let h = try FileHandle(forWritingTo: b); try h.seekToEnd(); try h.write(contentsOf: Data((line("s2", "m2", 8) + "\n").utf8)); try h.close()
        ChatTracking.updateCode(&st, root: tmp.appendingPathComponent("projects"), now: t0)
        ev = ChatTracking.events(st)
        XCTAssertEqual(ev.filter { $0.id == "s2" }.map(\.tokens), [1010])
    }

    func testPageOutputApply() {
        var st = ChatTracking.Store()
        XCTAssertEqual(ChatTracking.apply(pageOutput: "NO_TAB", to: &st, now: t0), ChatTracking.pausedNoTab)
        let out = #"{"ok":true,"org":"o1","items":[{"uuid":"c1","title":"Trip","updated_at":"\#(iso(t0))","platform":"CLAUDE_AI"},{"uuid":"c2","title":"Two","updated_at":"\#(iso(t0))","platform":""}],"details":{"c1":[["\#(iso(t0))",12000]]}}"#
        XCTAssertNil(ChatTracking.apply(pageOutput: out, to: &st, now: t0))
        XCTAssertEqual(st.org, "o1")
        XCTAssertFalse(st.chats["c1"]!.stale)
        XCTAssertTrue(st.chats["c2"]!.stale, "listed but not read yet -> read next pass")
        XCTAssertEqual(st.chats["c1"]!.events.first?[1], 12000)
        let args = ChatTracking.pageArguments(st, now: t0)
        XCTAssertTrue(args.contains("\"want\":[\"c2\"]"))
        XCTAssertFalse(args.contains("__ARGS__"))
        XCTAssertFalse(args.contains("XMLHttpRequest"), "no synchronous XHR: it freezes the claude.ai tab")
        XCTAssertNotNil(ChatTracking.apply(pageOutput: "TIMEOUT", to: &st, now: t0))
    }

    func testPageJobWrapsBodyAndPollsSameKey() {
        let job = ChatTracking.pageJob("return \"x\";", id: "ab-12")
        XCTAssertTrue(job.start.contains("__usagebarapp_ab12"))
        XCTAssertTrue(job.poll.contains("__usagebarapp_ab12"))
        XCTAssertTrue(job.start.contains("return \"x\";"))
        XCTAssertTrue(job.start.contains("return \"PENDING\""))
        let a = ChatTracking.osascriptArguments("return 1;")
        XCTAssertEqual(a.count, 4)
        XCTAssertEqual(a[0], "-e")
    }

    func testTokensPerPercentCalibration() {
        let reset = t0.addingTimeInterval(-3600)
        let w = History.Window(reset: reset, peak: 50, done: true)
        let ev = [ChatTracking.Event(ts: reset.addingTimeInterval(-1000), id: "a", title: "A", source: "chat", tokens: 5_000_000)]
        let c = ChatTracking.tokensPerPercent(windows: [w], events: ev, now: t0)!
        XCTAssertEqual(c.rate, 100_000)
        XCTAssertEqual(c.windows, 1)
    }

    // MARK: pre-mortem fixes

    func testSingleFailedFetchIsNotStale() {
        var s = snap(30, at: t0, reset: t0.addingTimeInterval(3600))
        s.error = "offline"; s.errorAt = t0.addingTimeInterval(60)
        XCTAssertNil(s.staleReason(staleAfter: 600, now: t0.addingTimeInterval(120)), "fresh reading + one error isn't stale")
        XCTAssertEqual(s.lastError, "offline")
        XCTAssertEqual(s.staleReason(staleAfter: 600, now: t0.addingTimeInterval(700)), "offline")
        var st = AlertState()
        XCTAssertFalse(AlertEngine.evaluate(s, config: AlertConfig(), state: &st, now: t0.addingTimeInterval(120))
            .contains { $0.title == "Claude usage not updating" })
    }

    func testDateFractionsAndCSVMixedQuoting() {
        XCTAssertEqual(UsageParser.date("2026-11-02T04:00:00.316268+00:00")?.timeIntervalSince1970, 1_793_592_000)
        XCTAssertEqual(UsageParser.date("2026-11-02T04:00:00.3Z")?.timeIntervalSince1970, 1_793_592_000)
        XCTAssertEqual(UsageParser.date("2026-11-02T04:00:00+00:00")?.timeIntervalSince1970, 1_793_592_000)
        XCTAssertNil(UsageParser.date(""))
        let rows = CSV.rows("h1,h2\r\na,b\n\"x, y\",z\n")
        XCTAssertEqual(rows, [["h1", "h2"], ["a", "b"], ["x, y", "z"]])
    }

    func testLogLoadSpeed() throws {
        let log = ReadingsLog(directory: tmp)
        var text = "fetched_at,key,label,percent,resets_at\n"
        for i in 0..<30000 { text += "\(CSV.iso(t0.addingTimeInterval(Double(i) * 120))),session,Session (5h),12.0,\(CSV.iso(t0.addingTimeInterval(18000)))\n" }
        try text.write(to: log.url, atomically: true, encoding: .utf8)
        let start = Date()
        XCTAssertEqual(log.load().count, 30000)
        XCTAssertLessThan(Date().timeIntervalSince(start), 1.0, "30k rows should load well under a second")
    }

    // MARK: status line

    func testStatuslineText() {
        let reset = t0.addingTimeInterval(2 * 3600 + 14 * 60 + 30)
        let s = snap(64, at: t0, reset: reset, weekly: 33)
        XCTAssertEqual(Statusline.text(s, sessionPace: nil, staleAfter: 600, now: t0, color: false), "S 64% 2h14m · W 33%")
        XCTAssertTrue(Statusline.text(s, sessionPace: nil, staleAfter: 600, now: t0.addingTimeInterval(700), color: false).contains("(as of"))
        XCTAssertEqual(Statusline.text(nil, sessionPace: nil, staleAfter: 600), "Claude usage: no reading yet")
    }

    func testPhoneKeyLifetimeAndFailureID() {
        func h(_ n: Double) -> String { iso(t0.addingTimeInterval(n * 3600)) }
        let json = """
        {"current":{"savedAt":"\(h(0))","lastOkAt":"\(h(30))","firstFailAt":null,"expiresAt":"\(h(720))"},
         "past":[{"savedAt":"\(h(-600))","lastOkAt":"\(h(-48))","firstFailAt":"\(h(-47.5))","endedBy":"expired"},
                 {"savedAt":null,"lastOkAt":"\(h(-700))","endedBy":"replaced"}],
         "updatedAt":"\(h(30))"}
        """
        var s = PhoneKey.parse(Data(json.utf8))!
        XCTAssertEqual(PhoneKey.lifetimeText(s.current!, now: t0), "working for 30 h so far")
        XCTAssertEqual(PhoneKey.lifetimeText(s.past[0], now: t0), "lasted about 23 days")
        XCTAssertEqual(PhoneKey.lifetimeText(PhoneKey.Key(savedAt: t0, lastOkAt: t0.addingTimeInterval(40 * 3600),
                                                           firstFailAt: t0.addingTimeInterval(50 * 3600)), now: t0),
                       "lasted between 40 h and 2 days")
        XCTAssertNil(PhoneKey.failureID(s))
        let lines = PhoneKey.summary(s, now: t0)
        XCTAssertEqual(lines.count, 3, "current, expiry, earlier keys (untracked one left out)")
        s.current!.firstFailAt = t0.addingTimeInterval(31 * 3600)
        XCTAssertNotNil(PhoneKey.failureID(s))
        XCTAssertTrue(PhoneKey.summary(s, now: t0)[0].hasPrefix("Session key stopped working"))
        XCTAssertEqual(PhoneKey.lifetimeText(PhoneKey.Key(savedAt: t0, lastOkAt: t0.addingTimeInterval(7200), endedBy: "replaced"), now: t0),
                       "replaced while still working, after 2 h")
        XCTAssertNil(PhoneKey.parse(Data("nope".utf8)))
    }

    func testDayTimelineSlotsUsageIdleAndUnused() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let day = cal.startOfDay(for: t0)
        func at(_ h: Double) -> Date { day.addingTimeInterval(h * 3600) }
        let reset = at(10)
        var rs: [Reading] = []
        // Mac awake 0:00–12:00 (weekly readings every 30 min), asleep after.
        for i in 0..<24 { rs.append(Reading(ts: at(Double(i) * 0.5 + 0.1), key: "weekly_all", label: "W", percent: 50, resetsAt: nil)) }
        for (h, p) in [(5.6, 10.0), (6.2, 30.0), (7.0, 30.0), (9.8, 60.0)] {
            rs.append(Reading(ts: at(h), key: "session", label: "S", percent: p, resetsAt: reset))
        }
        let now = at(20)
        let wins = History.windows(readings: rs, daily: [], now: now)
        let tl = History.timeline(day: day, slotMinutes: 30, readings: rs, windows: wins, now: now, calendar: cal)
        XCTAssertEqual(tl.slots.count, 48)
        XCTAssertEqual(tl.slots[11].used, 10)   // 5:30 slot
        XCTAssertEqual(tl.slots[12].used, 20)   // 6:00 slot
        XCTAssertEqual(tl.slots[19].used, 30)   // 9:30 slot
        XCTAssertEqual(tl.used, 60)
        XCTAssertEqual(tl.unusedAtReset, 40)
        XCTAssertEqual(tl.slots[2].state, .idle)
        XCTAssertEqual(tl.slots[12].state, .active)
        XCTAssertEqual(tl.slots[30].state, .noData)
        XCTAssertEqual(tl.slots[44].state, .future)
        XCTAssertEqual(tl.idleHours, 7, accuracy: 0.01)     // 0–5 and 10–12
        XCTAssertEqual(tl.noDataHours, 8, accuracy: 0.01)   // 12–20
        let hourly = History.timeline(day: day, slotMinutes: 60, readings: rs, windows: wins, now: now, calendar: cal)
        XCTAssertEqual(hourly.slots.count, 24)
        XCTAssertEqual(hourly.slots[6].used, 20)

        // The iPhone history: today in 30-min slots + 7 days, round-trips through JSON.
        let ph = PhoneHistory.build(readings: rs, windows: wins, now: now, calendar: cal)
        XCTAssertEqual(ph.slots.count, 48)
        XCTAssertEqual(ph.days.count, 7)
        XCTAssertEqual(ph.days.last?.date, day)
        XCTAssertEqual(ph.today.used, 60)
        XCTAssertEqual(ph.today.windows, 1)
        XCTAssertEqual(ph.resets.first?.unused, 40)
        XCTAssertEqual(ph.line.map(\.p).max(), 60)
        XCTAssertEqual(ph.line.first?.m, 336)   // 5.6 h after midnight
        XCTAssertEqual(ph.days.first?.noDataHours ?? 0, 24, accuracy: 0.01, "a day with no readings is all not recorded")
        let back = try? SnapshotStore.decoder.decode(PhoneHistory.self, from: SnapshotStore.encoder.encode(ph))
        XCTAssertEqual(back?.slots, ph.slots)
        XCTAssertEqual(back?.days.count, 7)
    }

    func testSessionLineStepsAtResetAndBreaksAtGaps() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let day = cal.startOfDay(for: t0)
        func at(_ h: Double) -> Date { day.addingTimeInterval(h * 3600) }
        let reset = at(10)
        var rs: [Reading] = []
        // Every 10 min 4:00–12:00: no session before 5:30, rising to 60% until the 10:00 reset, then none.
        var h = 4.0
        while h < 12 {
            let inWindow = h >= 5.5 && h < 10
            rs.append(Reading(ts: at(h), key: "session", label: "S", percent: inWindow ? min(60, (h - 5.5) * 15) : (h >= 10 ? 60 : 0),
                              resetsAt: inWindow || h >= 10 ? reset : nil))
            h += 1.0 / 6
        }
        // Back after a sleep at 15:00.
        rs.append(Reading(ts: at(15), key: "session", label: "S", percent: 0, resetsAt: nil))
        let line = History.sessionLine(day: day, readings: rs, now: at(20), calendar: cal)
        XCTAssertEqual(line.first?.percent, 0)
        let drop = line.filter { $0.ts == reset }
        XCTAssertEqual(Array(drop.map(\.percent).prefix(2)), [60, 0], "vertical step down at the reset")
        XCTAssertTrue(line.filter { $0.ts > reset && $0.ts < at(12) }.allSatisfy { $0.percent == 0 }, "stale % after reset reads 0")
        XCTAssertEqual(Set(line.map(\.segment)).count, 2, "the 12:00–15:00 gap breaks the line")
        XCTAssertEqual(line.last?.segment, 1)
    }

    func testModelUsageNamesRowsMergeAndLimitGains() throws {
        XCTAssertEqual(ModelUsage.displayName("claude-opus-5-5"), "Opus 5.5")
        XCTAssertEqual(ModelUsage.displayName("claude-sonnet-4-5-20250929"), "Sonnet 4.5")
        XCTAssertEqual(ModelUsage.displayName("claude-3-5-haiku-20241022"), "Haiku 3.5")
        XCTAssertEqual(ModelUsage.displayName(nil), "Unknown")

        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let day = cal.startOfDay(for: t0)
        func ev(_ h: Double, _ model: String?, _ src: String, _ n: Double) -> ChatTracking.Event {
            ChatTracking.Event(ts: day.addingTimeInterval(h * 3600), id: "x", title: "x", source: src, tokens: n, model: model)
        }
        let events = [ev(1, "claude-opus-5-5", "code", 100), ev(2, "claude-opus-5-5", "code", 50),
                      ev(3, "claude-fable-5-1", "chat", 30), ev(4, nil, "chat", 20), ev(30, "claude-opus-5-5", "code", 10)]
        let rows = ModelUsage.rows(events: events, calendar: cal)
        XCTAssertEqual(rows.count, 4)
        let days = ModelUsage.days(rows, calendar: cal)
        XCTAssertEqual(days.count, 2)
        XCTAssertEqual(days[0].models.map(\.name), ["Opus 5.5", "Fable 5.1", "Unknown"])
        XCTAssertEqual(days[0].total, 200)

        // Stored older days survive; covered days are replaced by fresh numbers.
        let old = ModelUsage.Row(date: "2026-10-01", model: "claude-opus-5-5", source: "code", tokens: 7)
        let stale = ModelUsage.Row(date: rows[0].date, model: "claude-opus-5-5", source: "code", tokens: 1)
        let merged = ModelUsage.merge(stored: [old, stale], fresh: rows, coveredFrom: rows[0].date)
        XCTAssertEqual(merged.first, old)
        XCTAssertFalse(merged.contains(stale))
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("mu-\(UUID().uuidString).csv")
        defer { try? FileManager.default.removeItem(at: tmp) }
        try ModelUsage.save(merged, to: tmp)
        XCTAssertEqual(ModelUsage.load(tmp), merged)

        // Official limits: rises per day, a new weekly window counts from 0.
        let r1 = day.addingTimeInterval(7 * 86400), r2 = day.addingTimeInterval(14 * 86400)
        let rs = [Reading(ts: day.addingTimeInterval(3600), key: "weekly_all", label: "Weekly · all models", percent: 10, resetsAt: r1),
                  Reading(ts: day.addingTimeInterval(7200), key: "weekly_all", label: "Weekly · all models", percent: 25, resetsAt: r1),
                  Reading(ts: day.addingTimeInterval(7200), key: "weekly_fable", label: "Weekly · Fable", percent: 5, resetsAt: r1),
                  Reading(ts: day.addingTimeInterval(9000), key: "weekly_scoped", label: "Weekly · Fable", percent: 9, resetsAt: r1),
                  Reading(ts: day.addingTimeInterval(90000), key: "weekly_all", label: "Weekly · all models", percent: 3, resetsAt: r2)]
        let g = ModelUsage.limitGains(readings: rs, calendar: cal)
        XCTAssertEqual(g[day]?["All models"], 15)
        XCTAssertEqual(g[day]?["Fable"], 4)
        XCTAssertEqual(g[cal.startOfDay(for: day.addingTimeInterval(90000))]?["All models"], 3)
    }

    // MARK: Login renewal

    func testLoginParseReadsOnlyTokenAndExpiry() {
        let json = #"{"claudeAiOauth":{"accessToken":"tok","refreshToken":"never-used","expiresAt":1800000000000}}"#
        let l = LoginRenewal.parse(json)
        XCTAssertEqual(l?.accessToken, "tok")
        XCTAssertEqual(l?.expiresAt, Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertNil(LoginRenewal.parse(#"{"claudeAiOauth":{"accessToken":""}}"#))
        XCTAssertNil(LoginRenewal.parse("not json"))
    }

    func testRenewalTiming() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func login(_ minutesLeft: Double) -> LoginRenewal.Login {
            .init(accessToken: "t", expiresAt: now.addingTimeInterval(minutesLeft * 60))
        }
        XCTAssertNil(LoginRenewal.reason(login: login(120), now: now, lastAttempt: nil))
        // Claude Code only renews in its last ~5 minutes, so don't ask at 20 or 10 minutes left.
        XCTAssertNil(LoginRenewal.reason(login: login(20), now: now, lastAttempt: nil))
        XCTAssertNil(LoginRenewal.reason(login: login(10), now: now, lastAttempt: nil))
        XCTAssertEqual(LoginRenewal.reason(login: login(3), now: now, lastAttempt: nil), .expiringSoon)
        XCTAssertEqual(LoginRenewal.reason(login: login(-5), now: now, lastAttempt: nil), .expired)
        XCTAssertEqual(LoginRenewal.reason(login: login(120), refused: true, now: now, lastAttempt: nil), .refused)
        // Never more than once per 10 minutes, whatever the reason.
        XCTAssertNil(LoginRenewal.reason(login: login(-5), refused: true, now: now, lastAttempt: now.addingTimeInterval(-300)))
        XCTAssertEqual(LoginRenewal.reason(login: login(-5), now: now, lastAttempt: now.addingTimeInterval(-601)), .expired)
        XCTAssertNil(LoginRenewal.reason(login: nil, now: now, lastAttempt: nil))
        XCTAssertNil(LoginRenewal.reason(login: .init(accessToken: "t", expiresAt: nil), now: now, lastAttempt: nil))
    }

    func testRenewalLogIsShortAndSecretFree() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let ok = LoginRenewal.logLine(at: now, reason: .expired, newExpiry: now.addingTimeInterval(8 * 3600), error: nil)
        XCTAssertTrue(ok.contains("expired") && ok.contains("renewed, good until"))
        let bad = LoginRenewal.logLine(at: now, reason: .refused, newExpiry: nil, error: "line1\nline2")
        XCTAssertTrue(bad.contains("failed: line1 line2"))
        for i in 0..<(LoginRenewal.maxLogLines + 20) { LoginRenewal.appendLog("line \(i)", directory: tmp) }
        let lines = try String(contentsOf: tmp.appendingPathComponent("login_renewals.log"), encoding: .utf8)
            .split(separator: "\n")
        XCTAssertEqual(lines.count, LoginRenewal.maxLogLines)
        XCTAssertEqual(lines.last, "line \(LoginRenewal.maxLogLines + 19)")
    }

    func testClaudeCandidatePathsIncludeHomebrew() {
        XCTAssertEqual(LoginRenewal.candidatePaths(home: "/Users/x").first, "/opt/homebrew/bin/claude")
        XCTAssertTrue(LoginRenewal.candidatePaths(home: "/Users/x").contains("/Users/x/.local/bin/claude"))
    }

    func testSingleCopyKeepsTheExpectedLocation() {
        let home = "/Users/x", user = "/Users/x/Applications/UsageBarApp.app", sys = "/Applications/UsageBarApp.app"
        // Josh's Macs: ~/Applications wins, whichever started first.
        XCTAssertTrue(SingleCopy.keepRunningCopy(running: user, launching: sys, home: home, projectMac: true))
        XCTAssertFalse(SingleCopy.keepRunningCopy(running: sys, launching: user, home: home, projectMac: true))
        // A friend's Mac: /Applications wins.
        XCTAssertTrue(SingleCopy.keepRunningCopy(running: sys, launching: user, home: home, projectMac: false))
        XCTAssertFalse(SingleCopy.keepRunningCopy(running: user, launching: sys, home: home, projectMac: false))
        // Neither in the expected place (say Downloads): keep the one already running.
        XCTAssertTrue(SingleCopy.keepRunningCopy(running: "/Users/x/Downloads/UsageBarApp.app",
                                                 launching: "/Users/x/Desktop/UsageBarApp.app", home: home, projectMac: true))
        // Same app reopened by the install scripts is not another copy (trailing slash too).
        XCTAssertFalse(SingleCopy.isOtherCopy(user + "/", mine: user))
        XCTAssertTrue(SingleCopy.isOtherCopy(sys, mine: user))
        XCTAssertEqual(SingleCopy.display(user, home: home), "~/Applications/UsageBarApp.app")
        XCTAssertEqual(SingleCopy.display(sys, home: home), "/Applications/UsageBarApp.app")
        XCTAssertEqual(SingleCopy.expectedFolder(home: home, projectMac: true), "/Users/x/Applications")
    }

    func testSignInScriptInstallsClaudeCodeWhenMissing() {
        // Claude Code found: just sign in with it, no install.
        let found = LoginRenewal.signInScript(claudePath: "/Users/x/.local/bin/claude")
        XCTAssertTrue(found.contains("'/Users/x/.local/bin/claude' auth login"))
        XCTAssertFalse(found.contains("install.sh"))
        // New Mac without Claude Code: official installer first, then sign in with the installed tool.
        let missing = LoginRenewal.signInScript(claudePath: nil)
        XCTAssertTrue(missing.hasPrefix("#!/bin/zsh\n"))
        let install = missing.range(of: "curl -fsSL https://claude.ai/install.sh | bash")
        let signIn = missing.range(of: "\"$HOME/.local/bin/claude\" auth login")
        XCTAssertNotNil(install); XCTAssertNotNil(signIn)
        XCTAssertLessThan(install!.lowerBound, signIn!.lowerBound)
        XCTAssertTrue(missing.contains("exit 1"))   // a failed install stops before signing in
    }

    func testChatTrackingNoteMapsToItsFix() {
        // Each paused message gets the right fix; only the ones you act on outside the app get steps.
        XCTAssertEqual(ChatTrackingFix.kind(for: ChatTracking.pausedNoTab), .openClaude)
        XCTAssertEqual(ChatTrackingFix.kind(for: ChatTracking.pausedJSOff), .chromeSetting)
        XCTAssertEqual(ChatTrackingFix.kind(for: ChatTracking.pausedAutomation), .automation)
        XCTAssertEqual(ChatTrackingFix.kind(for: ChatTracking.pausedNoChrome), .getChrome)
        XCTAssertEqual(ChatTrackingFix.kind(for: "Chat tracking paused: claude.ai didn't answer in time"), .retry)
        XCTAssertEqual(ChatTrackingFix.kind(for: "Chat tracking paused: claude.ai HTTP 500 usage"), .retry)
        // Nothing to fix: no note, or tracking turned off on purpose in Settings.
        XCTAssertNil(ChatTrackingFix.kind(for: nil))
        XCTAssertNil(ChatTrackingFix.kind(for: ""))
        XCTAssertNil(ChatTrackingFix.kind(for: ChatTracking.trackingOff))
        XCTAssertNil(ChatTrackingFix.openClaude.popup)
        XCTAssertNil(ChatTrackingFix.retry.popup)
        for f in [ChatTrackingFix.chromeSetting, .automation, .getChrome] {
            let p = f.popup
            XCTAssertNotNil(p)
            XCTAssertEqual(p?.steps.count, 3)
            XCTAssertTrue(p?.steps.first?.contains(p?.action ?? "?") ?? false)   // step 1 names the button
        }
        XCTAssertTrue(ChatTrackingFix.chromeSetting.popup!.steps.joined().contains("Allow JavaScript from Apple Events"))
        // The page's own "no tab" answer is the same message the click knows how to fix.
        var st = ChatTracking.Store()
        XCTAssertEqual(ChatTrackingFix.kind(for: ChatTracking.apply(pageOutput: "NO_TAB", to: &st, now: Date())), .openClaude)
        XCTAssertEqual(ChatTrackingFix.kind(for: ChatTracking.apply(pageOutput: "TIMEOUT", to: &st, now: Date())), .retry)
    }
}
