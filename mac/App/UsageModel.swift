import AppKit
import Foundation
import UsageCore
import WidgetKit

/// Owns the current reading: polls on the chosen interval, logs readings, tracks chats, checks Claude's
/// status page, shares the snapshot (widgets, iPhone, Claude Code status line) and runs alerts.
/// A one-minute tick keeps countdowns current without API calls.
@MainActor
final class UsageModel: ObservableObject {
    static let refreshChoices = [2, 5, 10, 15, 30, 60]
    static let clickFetchGap: TimeInterval = 30
    static let minFetchGap: TimeInterval = 115   // the endpoint answers 429 after a handful of quick calls

    @Published private(set) var snapshot: Snapshot?
    @Published private(set) var isFetching = false
    @Published private(set) var now = Date()
    @Published private(set) var readings: [Reading] = []
    @Published private(set) var daily: [DailyRow] = []
    @Published private(set) var windows: [History.Window] = []
    @Published private(set) var chats: ChatTracker.Result?
    @Published private(set) var status: ServiceStatus?
    /// When the iPhone copy (Scriptable's iCloud folder) was last written; nil if not this run.
    @Published private(set) var iphoneCopyAt: Date?
    /// The iPhone's session-key lifetime record (written by the iPhone script).
    @Published private(set) var phoneKey: PhoneKey.Status?
    /// Claude Code is fully signed out (automatic renewal can't fix it); the menu shows Sign in.
    @Published private(set) var needsSignIn = false
    private var signInNotified = false
    private var lastRenewAttempt: Date?
    @Published var phoneKeyAlert: Bool { didSet { UserDefaults.standard.set(phoneKeyAlert, forKey: "phoneKeyAlert") } }

    @Published var refreshMinutes: Int { didSet { UserDefaults.standard.set(refreshMinutes, forKey: "refreshMinutes") } }
    @Published var menuBarIcon: Bool { didSet { UserDefaults.standard.set(menuBarIcon, forKey: "menuBarIcon") } }
    // Menu bar display options (parts, layout, color).
    @Published var mbSession: Bool { didSet { UserDefaults.standard.set(mbSession, forKey: "mbSession") } }
    @Published var mbCountdown: Bool { didSet { UserDefaults.standard.set(mbCountdown, forKey: "mbCountdown") } }
    @Published var mbWeekly: Bool { didSet { UserDefaults.standard.set(mbWeekly, forKey: "mbWeekly") } }
    /// Show weekly only when the current pace would use it up before the reset.
    @Published var mbWeeklyAuto: Bool { didSet { UserDefaults.standard.set(mbWeeklyAuto, forKey: "mbWeeklyAuto") } }
    private var weeklyAutoShown = false   // remembered for the flicker buffer
    /// Whether the menu bar should show weekly usage.
    func showsWeekly(_ w: UsageLimit, now: Date) -> Bool {
        guard mbWeeklyAuto else { return true }
        weeklyAutoShown = Forecast.runsOut(w, pace: pace(for: w), wasShown: weeklyAutoShown, now: now)
        return weeklyAutoShown
    }
    @Published var mbExtra: Bool { didSet { UserDefaults.standard.set(mbExtra, forKey: "mbExtra") } }
    /// "full", "compact" (just the highest number) or "bars".
    @Published var mbStyle: String { didSet { UserDefaults.standard.set(mbStyle, forKey: "mbStyle") } }
    @Published var mbColored: Bool { didSet { UserDefaults.standard.set(mbColored, forKey: "mbColored") } }
    @Published var chromeTracking: Bool { didSet { UserDefaults.standard.set(chromeTracking, forKey: "chromeTracking") } }
    /// Notify when a chat active in the last hour gets heavy (off by default; History always flags them).
    @Published var heavyChatAlert: Bool { didSet { UserDefaults.standard.set(heavyChatAlert, forKey: "heavyChatAlert") } }
    @Published var topChats: Int { didSet { UserDefaults.standard.set(topChats, forKey: "topChats") } }

    let alerts = AlertManager()
    private var timer: Timer?
    private var backoffUntil = Date.distantPast
    private var lastStatusCheck = Date.distantPast
    private var lastRollup = Date.distantPast
    private var fetchStartedAt = Date.distantPast
    private var lastAttemptAt = Date.distantPast
    private var errorStreak = 0
    private var lastWidgetKey = ""
    private var lastChatPass = Date.distantPast
    private var lastHistoryWrite = Date.distantPast

    static let dataDir = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/UsageBarApp")
    /// Scriptable's iCloud Documents folder; the iPhone widget reads the snapshot from here.
    static let iphoneMirror = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Mobile Documents/iCloud~dk~simonbs~Scriptable/Documents")
    static var statuslineURL: URL { dataDir.appendingPathComponent("statusline.txt") }

    let log = ReadingsLog(directory: UsageModel.dataDir)
    let tracker = ChatTracker(directory: UsageModel.dataDir)

    init() {
        let d = UserDefaults.standard
        let saved = d.integer(forKey: "refreshMinutes")
        refreshMinutes = Self.refreshChoices.contains(saved) ? saved : 5
        chromeTracking = d.object(forKey: "chromeTracking") as? Bool ?? true
        heavyChatAlert = d.object(forKey: "heavyChatAlert") as? Bool ?? false
        menuBarIcon = d.bool(forKey: "menuBarIcon")
        mbSession = d.object(forKey: "mbSession") as? Bool ?? true
        mbCountdown = d.object(forKey: "mbCountdown") as? Bool ?? true
        mbWeekly = d.object(forKey: "mbWeekly") as? Bool ?? true
        mbWeeklyAuto = d.bool(forKey: "mbWeeklyAuto")
        mbExtra = d.object(forKey: "mbExtra") as? Bool ?? true
        let st = d.string(forKey: "mbStyle") ?? "full"
        mbStyle = ["full", "compact", "bars"].contains(st) ? st : "full"
        mbColored = d.object(forKey: "mbColored") as? Bool ?? true
        phoneKeyAlert = d.object(forKey: "phoneKeyAlert") as? Bool ?? true
        let tc = d.integer(forKey: "topChats")
        topChats = (1...25).contains(tc) ? tc : 5
        snapshot = SnapshotStore.load()
        Task { await reloadLog() }   // off the main thread: the log grows to tens of thousands of rows
    }

    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            // Give the network a moment after wake, so the first fetch doesn't just fail.
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                await self?.refresh(minGap: Self.clickFetchGap)
            }
        }
        writeStatusline()
        Task { await refresh(minGap: Self.minFetchGap) }
        Task { await checkStatus() }
        loadPhoneKey()
    }

    /// Reads the iPhone's key record from iCloud (off the main thread) and alerts once when the key
    /// stops working. This alert has its own switch: UsageBar has nothing like it, so no duplicates.
    private func loadPhoneKey() {
        let url = Self.iphoneMirror.appendingPathComponent("UsageBarApp/key-status.json")
        DispatchQueue.global(qos: .utility).async {
            try? FileManager.default.startDownloadingUbiquitousItem(at: url)
            let s = (try? Data(contentsOf: url)).flatMap(PhoneKey.parse)
            DispatchQueue.main.async {
                self.phoneKey = s
                let d = UserDefaults.standard
                guard let id = PhoneKey.failureID(s), id != d.string(forKey: "phoneKeyAlerted") else { return }
                d.set(id, forKey: "phoneKeyAlerted")
                if self.phoneKeyAlert, let c = s?.current {
                    self.alerts.notify("iPhone session key stopped working",
                                       "It " + PhoneKey.lifetimeText(c, now: Date()) + ". Paste a new key in Scriptable > Claude Usage.",
                                       force: true)
                }
            }
        }
    }

    var staleAfter: TimeInterval { max(600, Double(refreshMinutes) * 60 + 300) }
    var staleReason: String? { snapshot?.staleReason(staleAfter: staleAfter, now: now) }

    private func tick() {
        now = Date()
        if windows.contains(where: { !$0.done && $0.reset <= now }) { windows = History.windows(readings: readings, daily: daily, now: now) }
        alerts.check(snapshot, now: now)
        writeStatusline()
        Task { await refresh(minGap: max(Self.minFetchGap, Double(refreshMinutes) * 60 - 30)) }
        if now.timeIntervalSince(lastStatusCheck) >= 5 * 60 { Task { await checkStatus() } }
        loadPhoneKey()
        MenuBarPosition.save()
    }

    /// Fetches if the reading is at least `minGap` seconds old, we're not backing off (429 or repeated
    /// errors), and no fetch is running (a fetch stuck for over 3 min is treated as gone).
    func refresh(minGap: TimeInterval) async {
        let age = snapshot.map { Date().timeIntervalSince($0.fetchedAt) } ?? .infinity
        let stuck = isFetching && Date().timeIntervalSince(fetchStartedAt) > 180
        guard !isFetching || stuck, age >= minGap, Date() >= backoffUntil else { return }
        isFetching = true
        fetchStartedAt = Date()
        lastAttemptAt = Date()
        defer { isFetching = false }
        do {
            let raw = try await fetchUsage()
            let s = try UsageParser.snapshot(from: raw)
            snapshot = s
            errorStreak = 0
            needsSignIn = false
            signInNotified = false
            try? log.append(s)
            appendReadings(s)
            if Date().timeIntervalSince(lastRollup) > 86400 {
                lastRollup = Date()
                if log.rollup() > 0 { await reloadLog() }
            }
            trackChats()
        } catch UsageClient.FetchError.rateLimited(let ra) {
            backoffUntil = Date().addingTimeInterval(ra)
            return
        } catch {
            var s = snapshot ?? Snapshot(fetchedAt: .distantPast, limits: [], extra: nil, breakdown: [])
            s.error = error.localizedDescription
            s.errorAt = Date()
            snapshot = s
            // Back off on repeated errors: 2, 4, 8, then 15 min, instead of retrying every minute.
            errorStreak += 1
            backoffUntil = Date().addingTimeInterval(min(900, 120 * pow(2, Double(errorStreak - 1))))
        }
        now = Date()
        publish()
        alerts.check(snapshot, now: now)
    }

    /// Usage numbers, keeping Claude Code's login alive on the way:
    /// 1. if the login has under 4 min left (or ran out), run Claude Code's own `/usage` command so it
    ///    renews itself; 2. fetch; 3. if the login was refused anyway, renew and retry once;
    /// 4. last resort, read the numbers through an open claude.ai tab in Chrome.
    private func fetchUsage() async throws -> [String: Any] {
        _ = await renewLoginIfNeeded(refused: false)
        do {
            return try await UsageClient.fetch()
        } catch let e as UsageClient.FetchError where e.isLogin {
            if await renewLoginIfNeeded(refused: true), let raw = try? await UsageClient.fetch() { return raw }
            if chromeTracking {
                let tracker = self.tracker
                let org = await Task.detached(priority: .utility) { tracker.load().org }.value
                if let raw = try? await UsageClient.fetchViaChrome(org: org) { return raw }
            }
            throw needsSignIn ? UsageClient.FetchError.signInNeeded : e
        } catch UsageClient.FetchError.signInNeeded {
            markSignInNeeded()
            throw UsageClient.FetchError.signInNeeded
        }
    }

    /// Runs the renewal check when due (see `LoginRenewal.reason`). Returns true if the login is now
    /// good. Every attempt goes to login_renewals.log (times and outcome only, no secrets).
    private func renewLoginIfNeeded(refused: Bool) async -> Bool {
        let login = await Task.detached(priority: .utility) { try? UsageClient.readLogin() }.value
        guard let reason = LoginRenewal.reason(login: login, refused: refused, now: Date(), lastAttempt: lastRenewAttempt)
        else { return false }
        lastRenewAttempt = Date()
        let result = await Task.detached(priority: .utility) { () -> Result<Date?, Error> in
            Result { try UsageClient.renewLogin() }
        }.value
        let dir = Self.dataDir
        switch result {
        case .success(let exp):
            let renewed = exp.map { $0 > Date().addingTimeInterval(LoginRenewal.renewWithin) } ?? false
            LoginRenewal.appendLog(LoginRenewal.logLine(at: Date(), reason: reason, newExpiry: exp,
                                                        error: renewed ? nil : "still expiring after the check"), directory: dir)
            // Claude Code ran fine but couldn't renew: its own login has ended (signed out elsewhere,
            // password change). Only then does a person need to do anything.
            if !renewed, exp.map({ $0 <= Date() }) ?? false { markSignInNeeded() }
            return renewed
        case .failure(let err):
            LoginRenewal.appendLog(LoginRenewal.logLine(at: Date(), reason: reason, newExpiry: nil,
                                                        error: err.localizedDescription), directory: dir)
            if case UsageClient.FetchError.signInNeeded = err { markSignInNeeded() }
            return false
        }
    }

    private func markSignInNeeded() {
        needsSignIn = true
        guard !signInNotified else { return }
        signInNotified = true
        alerts.notify("UsageBarApp needs a one-time sign-in",
                      UsageClient.claudePath == nil
                        ? "Claude Code isn't installed on this Mac yet. Open the menu and click Install Claude Code and sign in."
                        : "Claude Code was signed out, so usage can't update. Open the menu and click Sign in.",
                      force: true)
    }

    private func reloadLog() async {
        let log = self.log
        let since = Date().addingTimeInterval(-Double(ReadingsLog.keepDays + 1) * 86400)
        let (r, d) = await Task.detached(priority: .utility) { (log.load(since: since), log.loadDaily()) }.value
        readings = r
        daily = d
        windows = History.windows(readings: r, daily: d, now: Date())
        if chats == nil {
            let tracker = self.tracker
            chats = await Task.detached(priority: .utility) { tracker.cached(readings: r) }.value
        }
    }

    /// Adds a new reading in memory (the log file is only re-read after a rollup).
    private func appendReadings(_ s: Snapshot) {
        readings.append(contentsOf: s.limits.map { Reading(ts: s.fetchedAt, key: $0.key, label: $0.label, percent: $0.percent, resetsAt: $0.resetsAt) })
        windows = History.windows(readings: readings, daily: daily, now: Date())
    }

    /// At most every 5 min, whatever the check interval: each pass reads the claude.ai tab.
    /// `force` skips the wait (after you click the orange chat-tracking note).
    private func trackChats(force: Bool = false) {
        guard force || Date().timeIntervalSince(lastChatPass) >= 290 else { return }
        lastChatPass = Date()
        let since = Date().addingTimeInterval(-ChatTracking.keepDays * 86400 - History.sessionLength)
        tracker.pass(readings: readings.filter { $0.ts >= since }, includeChrome: chromeTracking) { [weak self] r in
            self?.chats = r
            self?.checkHeavyChats()
        }
    }

    // MARK: fixing a paused chat tracker (the orange note in the menu)

    /// The pop-up the steps window shows (see `ChatFixView`).
    @Published var chatFixShown: ChatTrackingFix?
    /// A recheck run is going (every 10 s for 2 min, until the note clears).
    @Published private(set) var recheckingChats = false
    private var recheckTask: Task<Void, Never>?

    /// What clicking the current note would fix, or nil when chat tracking is fine (or off on purpose).
    var chatFix: ChatTrackingFix? { ChatTrackingFix.kind(for: chats?.status) }

    /// Reads the claude.ai tab now, then every 10 s for 2 min, stopping as soon as the note clears.
    func recheckChats() {
        recheckTask?.cancel()
        recheckingChats = true
        recheckTask = Task { [weak self] in
            let end = Date().addingTimeInterval(ChatTrackingFix.recheckFor)
            while let self, !Task.isCancelled, Date() < end {
                self.trackChats(force: true)   // skipped while a pass is still running
                try? await Task.sleep(for: .seconds(ChatTrackingFix.recheckEvery))
                if self.chatFix == nil { break }
            }
            if !Task.isCancelled { self?.recheckingChats = false }
        }
    }

    /// "Turn Off Chat Tracking" in the steps window: same as the Settings switch.
    func turnOffChatTracking() {
        recheckTask?.cancel()
        recheckingChats = false
        chromeTracking = false
        trackChats(force: true)
    }

    /// Chats active in the last day whose replies now cost 150k+ tokens and 3× their first ones.
    var heavyChats: [ChatInsights.Heavy] { ChatInsights.heavy(events: chats?.events ?? [], now: now) }
    var heavyIDs: Set<String> { Set(heavyChats.map(\.id)) }

    /// One notification per heavy chat a day, only for chats used in the last hour.
    private func checkHeavyChats() {
        guard heavyChatAlert else { return }
        let d = UserDefaults.standard
        var sent = (d.dictionary(forKey: "heavyNotified") as? [String: Double]) ?? [:]
        let nowT = Date().timeIntervalSince1970
        sent = sent.filter { nowT - $0.value < 86400 }
        for h in heavyChats where Date().timeIntervalSince(h.lastActive) < 3600 && sent[h.id] == nil {
            alerts.notify("“\(h.title)” is getting heavy",
                          String(format: "Each reply now costs about %@ tokens, %.0f× what it did at the start. A fresh chat (with a short summary) would use about %d%% less per reply.",
                                 Int(h.perReply).formatted(), h.growth, Int((h.saving * 100).rounded())))
            sent[h.id] = nowT
        }
        d.set(sent, forKey: "heavyNotified")
    }

    private func checkStatus() async {
        lastStatusCheck = Date()
        var req = URLRequest(url: ServiceStatus.url, timeoutInterval: 15)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200, let s = ServiceStatus.parse(data) else { return }
        status = s
        alerts.check(status: s, now: Date())
    }

    /// Shares the reading with the widgets (App Group) and the iPhone (Scriptable iCloud folder).
    private func publish() {
        guard let s = snapshot else { return }
        if let url = SnapshotStore.url { try? SnapshotStore.save(s, to: url) }
        // iCloud folders can block (eviction, the first-use privacy prompt), so never on the main thread.
        DispatchQueue.global(qos: .utility).async {
            guard FileManager.default.fileExists(atPath: Self.iphoneMirror.path),
                  (try? SnapshotStore.save(s, to: Self.iphoneMirror.appendingPathComponent("UsageBarApp/snapshot.json"))) != nil
            else { return }
            DispatchQueue.main.async { self.iphoneCopyAt = Date() }
        }
        publishHistory()
        // Widgets have a daily refresh budget: reload only when what they show changes.
        let key = s.limits.map { "\($0.key)\(Int($0.percent))" }.joined() + (s.extra.map { "e\(Int($0.percent))" } ?? "")
            + (s.lastError == nil ? "" : "err")
        if key != lastWidgetKey { lastWidgetKey = key; WidgetCenter.shared.reloadAllTimelines() }
        writeStatusline()
    }

    /// Today's timeline and the last 7 days for the iPhone's "Claude History" widget, at most every
    /// 10 minutes, built and written off the main thread.
    private func publishHistory() {
        // Not before the log has loaded (it loads in the background at launch).
        guard !readings.isEmpty, Date().timeIntervalSince(lastHistoryWrite) >= 590 else { return }
        lastHistoryWrite = Date()
        let readings = self.readings, windows = self.windows
        DispatchQueue.global(qos: .utility).async {
            guard FileManager.default.fileExists(atPath: Self.iphoneMirror.path) else { return }
            try? PhoneHistory.build(readings: readings, windows: windows)
                .save(to: Self.iphoneMirror.appendingPathComponent("UsageBarApp/history.json"))
        }
    }

    /// Claude Code's status line prints this file (see README); written every minute.
    private func writeStatusline() {
        let text = Statusline.text(snapshot, sessionPace: sessionPace, staleAfter: staleAfter, now: Date())
        try? FileManager.default.createDirectory(at: Self.dataDir, withIntermediateDirectories: true)
        try? (text + "\n").write(to: Self.statuslineURL, atomically: true, encoding: .utf8)
    }

    // MARK: derived

    var sessionPace: Forecast.Pace? {
        guard let s = snapshot?.session, !s.hasReset(at: now) else { return nil }
        return Forecast.pace(for: s, readings: readings, now: now)
    }

    func pace(for l: UsageLimit) -> Forecast.Pace? {
        guard !l.hasReset(at: now) else { return nil }
        return Forecast.pace(for: l, readings: readings, now: now)
    }


    struct ChatSummary {
        let tracked: Double
        let logged: Double
        let tokenEstimate: Double?
        let calibrationWindows: Int
        let top: [ChatTracking.Total]
        let othersCount: Int
        let othersPercent: Double
        let unattributed: Double
        let status: String?
        let projects: [String: String]
        var drift: Bool { tokenEstimate.map { abs($0 - logged) > 5 } ?? false }
    }

    /// The current weekly-limit week's per-chat totals (both limits). `limit` folds the rest into "others".
    func currentWeek(limit: Int? = nil) -> ChatWeeks.Week? {
        guard let w = snapshot?.weekly, let reset = w.resetsAt, reset > now, let c = chats else { return nil }
        var wk = ChatWeeks.week(reset: reset, readings: readings, sessionRows: c.rows, weeklyRows: c.weeklyRows,
                                events: c.events, limit: limit)
        wk.used = max(wk.used, w.percent)
        return wk
    }

    /// The current session's per-chat totals vs the logged %, with the independent token check.
    var chatSummary: ChatSummary? {
        guard let s = snapshot?.session, let reset = s.resetsAt, reset > now, let c = chats else { return nil }
        let tot = ChatTracking.totals(c.rows, window: reset)
        let list = tot.filter { $0.id != ChatTracking.unattributed }
        let cal = ChatTracking.tokensPerPercent(windows: windows, events: c.events, now: now)
        let est = cal.map { ChatTracking.windowTokens(c.events, reset: History.minute(reset)) / $0.rate }
        let top = Array(list.prefix(topChats)), rest = list.dropFirst(topChats)
        return ChatSummary(tracked: list.reduce(0) { $0 + $1.percent }, logged: s.percent, tokenEstimate: est,
                           calibrationWindows: cal?.windows ?? 0, top: top, othersCount: rest.count,
                           othersPercent: rest.reduce(0) { $0 + $1.percent },
                           unattributed: tot.filter { $0.id == ChatTracking.unattributed }.reduce(0) { $0 + $1.percent },
                           status: c.status, projects: c.projects)
    }
}
