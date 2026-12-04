import AppKit
import Foundation
import UsageCore

/// Runs one chat-tracking pass after each usage reading, off the main thread:
/// claude.ai (Chrome tab, via osascript) + Claude Code transcripts, then attribution.
/// Never opens, focuses or navigates Chrome; only runs when Chrome is already open.
final class ChatTracker {
    struct Result {
        let rows: [ChatTracking.Row]
        let events: [ChatTracking.Event]
        let status: String?
        let projects: [String: String]
        let checkedAt: Date
        var modelRows: [ModelUsage.Row] = []   // tokens per day and model, long-term
        var weeklyRows: [ChatTracking.Row] = []  // weekly % split by chat
        var weeks: [ChatWeeks.Week] = []         // saved finished weeks, newest first
        var backfill: String?                    // progress of the one-time rebuild of past weeks
        var chatProjects: [String: String] = [:] // claude.ai chat id -> project name
        var otherMacs: [RemoteMacs.Mac] = []     // Claude Code activity shared by the helper on other Macs
    }

    /// Where the helper on the other Macs writes (inside the project folder in iCloud Drive).
    static let otherMacsDir = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs/01_ClaudeCoWork/Workspace/03_Projects/UsageBarApp/sync/macs")

    private func otherMacs() -> [RemoteMacs.Mac] {
        RemoteMacs.load(dir: Self.otherMacsDir, excluding: Host.current().localizedName)
    }

    private let storeURL: URL
    private var modelURL: URL { storeURL.deletingLastPathComponent().appendingPathComponent("model_daily.csv") }
    private var weeksURL: URL { storeURL.deletingLastPathComponent().appendingPathComponent("chat_weeks.json") }

    /// Saved past weeks, with any newly finished week added (and written) while its activity is still kept.
    private func weeks(readings: [Reading], rows: [ChatTracking.Row], weeklyRows: [ChatTracking.Row],
                       events: [ChatTracking.Event], now: Date) -> [ChatWeeks.Week] {
        let stored = ChatWeeks.load(weeksURL)
        let out = ChatWeeks.archive(stored: stored, readings: readings, sessionRows: rows, weeklyRows: weeklyRows,
                                    events: events, now: now)
        if out != stored { try? ChatWeeks.save(out, to: weeksURL) }
        return out
    }

    /// The long-term per-model summary with the days the tracker still holds recomputed.
    private func modelRows(_ ev: [ChatTracking.Event], now: Date) -> [ModelUsage.Row] {
        ModelUsage.merge(stored: ModelUsage.load(modelURL), fresh: ModelUsage.rows(events: ev),
                         coveredFrom: ModelUsage.coveredFrom(now: now))
    }
    private let codeRoot = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")
    private let queue = DispatchQueue(label: "chattracker", qos: .utility)
    private var running = false

    init(directory: URL) { storeURL = directory.appendingPathComponent("chats.json") }

    // MARK: one-time backfill of past weeks (see ChatBackfill)

    private var backfillDir: URL { storeURL.deletingLastPathComponent().appendingPathComponent("backfill") }
    private var backfillStateURL: URL { backfillDir.appendingPathComponent("state.json") }
    private var backfillStoreURL: URL { backfillDir.appendingPathComponent("chats.json") }

    private func loadJSON<T: Decodable>(_ t: T.Type, _ url: URL) -> T? {
        guard let d = try? Data(contentsOf: url) else { return nil }
        return try? SnapshotStore.decoder.decode(t, from: d)
    }
    private func saveJSON<T: Encodable>(_ v: T, _ url: URL) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? SnapshotStore.encoder.encode(v).write(to: url, options: .atomic)
    }

    private func backfillText(_ st: ChatTracking.Store, _ state: ChatBackfill.State) -> String {
        state.listed
            ? "Rebuilding past weeks: \(ChatBackfill.remaining(st, state)) claude.ai chats left to read (needs claude.ai open in Chrome)."
            : "Rebuilding past weeks: waiting to read your claude.ai chat list (needs claude.ai open in Chrome)."
    }

    /// One backfill step per pass, until done. Returns its progress line, or nil when finished.
    private func backfillStep(current: ChatTracking.Store, readings: [Reading], includeChrome: Bool, now: Date) -> String? {
        var state: ChatBackfill.State
        if let s = loadJSON(ChatBackfill.State.self, backfillStateURL) {
            if s.done != nil { return nil }
            state = s
        } else {
            // First run: keep a copy of the detailed readings (the log rolls days older than 30 into one line).
            let copy = backfillDir.appendingPathComponent("usage_log.csv")
            if !FileManager.default.fileExists(atPath: copy.path) {
                try? FileManager.default.createDirectory(at: backfillDir, withIntermediateDirectories: true)
                try? FileManager.default.copyItem(at: storeURL.deletingLastPathComponent().appendingPathComponent("usage_log.csv"), to: copy)
            }
            let r = ReadingsLog(directory: backfillDir).load()
            guard let reset = r.first(where: { $0.key == ChatWeeks.weeklyKey && $0.resetsAt != nil })?.resetsAt else {
                var none = ChatBackfill.State(from: now, started: now); none.done = now
                saveJSON(none, backfillStateURL)
                return nil
            }
            state = ChatBackfill.State(from: reset.addingTimeInterval(-ChatWeeks.weekLength), started: now)
        }
        var bst = loadJSON(ChatTracking.Store.self, backfillStoreURL) ?? ChatTracking.Store()
        let chromeRunning = NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == "com.google.Chrome" }
        if includeChrome && chromeRunning {
            let began = Date()
            while Date().timeIntervalSince(began) < ChatBackfill.passBudget {
                let want = ChatBackfill.want(bst, state)
                if state.listed && want.isEmpty { break }
                let sent = Array(want.prefix(ChatBackfill.detailsPerJob))
                let args = ChatTracking.pageArguments(bst, now: now, since: state.from, want: sent, max: ChatBackfill.detailsPerJob,
                                                      limit: ChatBackfill.listPageSize, pages: state.listed ? 1 : ChatBackfill.listPages)
                guard let out = try? Shell.run("/usr/bin/osascript", ChatTracking.osascriptArguments(args), timeout: 25) else { break }
                if out == "TIMEOUT" || out == "GONE" {
                    ChatBackfill.noteTimeout(sent: sent, state: &state, store: &bst)
                    continue
                }
                if ChatTracking.apply(pageOutput: out, to: &bst, now: now, since: state.from) != nil { break }
                state.listed = true
                saveJSON(bst, backfillStoreURL)      // keep progress if the app quits mid-pass
                saveJSON(state, backfillStateURL)
                Thread.sleep(forTimeInterval: ChatBackfill.pauseBetweenJobs)
            }
            saveJSON(bst, backfillStoreURL)
        }
        guard !includeChrome || ChatBackfill.finished(bst, state, now: now) else {
            saveJSON(state, backfillStateURL)
            return backfillText(bst, state)
        }
        // Finish: all readings, every transcript still on disk, all chats read; rebuild and save the weeks.
        let all = ChatBackfill.mergeReadings(ReadingsLog(directory: backfillDir).load(), readings)
        var code = ChatTracking.Store()
        ChatTracking.updateCode(&code, root: codeRoot, now: now, since: state.from)
        let ev = ChatTracking.events(ChatBackfill.combined(backfill: bst, current: current, code: code))
        let rebuilt = ChatWeeks.rebuild(readings: all, events: ev, now: now)
        try? ChatWeeks.save(ChatWeeks.merge(stored: ChatWeeks.load(weeksURL), adding: rebuilt), to: weeksURL)
        state.done = now
        state.weeks = rebuilt.count
        saveJSON(state, backfillStateURL)
        return nil
    }

    private func backfillStatus() -> String? {
        guard let state = loadJSON(ChatBackfill.State.self, backfillStateURL), state.done == nil else { return nil }
        return backfillText(loadJSON(ChatTracking.Store.self, backfillStoreURL) ?? ChatTracking.Store(), state)
    }

    func load() -> ChatTracking.Store {
        guard let d = try? Data(contentsOf: storeURL) else { return ChatTracking.Store() }
        return (try? SnapshotStore.decoder.decode(ChatTracking.Store.self, from: d)) ?? ChatTracking.Store()
    }

    private func save(_ st: ChatTracking.Store) {
        try? FileManager.default.createDirectory(at: storeURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? SnapshotStore.encoder.encode(st).write(to: storeURL, options: .atomic)
    }

    /// Recomputes from what's stored, without reading Chrome or transcripts (used at launch).
    func cached(readings: [Reading]) -> Result {
        let st = load()
        let macs = otherMacs()
        let merged = RemoteMacs.merged(st, with: macs)
        let ev = ChatTracking.events(merged)
        let rows = ChatTracking.attribute(readings: readings, events: ev)
        let wRows = ChatWeeks.attribute(readings: readings, events: ev)
        return Result(rows: rows, events: ev, status: st.status,
                      projects: merged.code.compactMapValues(\.project), checkedAt: st.checkedAt ?? .distantPast,
                      modelRows: modelRows(ev, now: Date()), weeklyRows: wRows,
                      weeks: weeks(readings: readings, rows: rows, weeklyRows: wRows, events: ev, now: Date()),
                      backfill: backfillStatus(), chatProjects: st.chats.compactMapValues(\.project), otherMacs: macs)
    }

    func pass(readings: [Reading], includeChrome: Bool, completion: @escaping (Result) -> Void) {
        guard !running else { return }
        running = true
        queue.async {
            let now = Date()
            var st = self.load()
            var status: String? = nil
            if includeChrome {
                status = self.readChrome(&st, now: now)
            } else {
                status = ChatTracking.trackingOff
            }
            ChatTracking.updateCode(&st, root: self.codeRoot, now: now)
            ChatTracking.prune(&st, now: now)
            st.status = status
            st.checkedAt = now
            self.save(st)
            let backfill = self.backfillStep(current: st, readings: readings, includeChrome: includeChrome, now: now)
            let macs = self.otherMacs()
            let merged = RemoteMacs.merged(st, with: macs)
            let ev = ChatTracking.events(merged)
            let rows = ChatTracking.attribute(readings: readings, events: ev)
            let models = self.modelRows(ev, now: now)
            try? ModelUsage.save(models, to: self.modelURL)
            let wRows = ChatWeeks.attribute(readings: readings, events: ev)
            let result = Result(rows: rows, events: ev, status: status, projects: merged.code.compactMapValues(\.project),
                                checkedAt: now, modelRows: models, weeklyRows: wRows,
                                weeks: self.weeks(readings: readings, rows: rows, weeklyRows: wRows, events: ev, now: now),
                                backfill: backfill, chatProjects: st.chats.compactMapValues(\.project), otherMacs: macs)
            DispatchQueue.main.async {
                self.running = false
                completion(result)
            }
        }
    }

    private func readChrome(_ st: inout ChatTracking.Store, now: Date) -> String? {
        let chromeRunning = NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == "com.google.Chrome" }
        guard chromeRunning else {
            let installed = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome") != nil
            return installed ? ChatTracking.pausedNoTab : ChatTracking.pausedNoChrome
        }
        do {
            let out = try Shell.run("/usr/bin/osascript", ChatTracking.osascriptArguments(ChatTracking.pageArguments(st, now: now)), timeout: 25)
            return ChatTracking.apply(pageOutput: out, to: &st, now: now)
        } catch let e as Shell.ShellError {
            if e.stderr.contains("JavaScript") && e.stderr.contains("Apple Events") { return ChatTracking.pausedJSOff }
            if e.stderr.contains("-1743") || e.stderr.lowercased().contains("not allowed") {
                return ChatTracking.pausedAutomation
            }
            if case .timedOut = e {
                return "Chat tracking paused: Chrome didn't answer in time. If macOS asked to let UsageBarApp control Chrome, click OK."
            }
            return "Chat tracking paused: Chrome didn't answer (\(e.stderr.suffix(80)))"
        } catch {
            return "Chat tracking paused: \(error.localizedDescription)"
        }
    }
}
