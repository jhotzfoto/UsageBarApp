import Foundation

/// Top chats per weekly-limit week: each chat's estimated share of the weekly limit and of session use.
///
/// The weekly % is split the same way as the session % (`ChatTracking.attribute`): every rise goes to
/// the chats active since the previous rise, by estimated tokens. The weekly % moves in whole steps,
/// so these numbers are rougher than the session ones.
///
/// Chat activity is only kept for `ChatTracking.keepDays`, so each finished week is saved as a small
/// summary (titles and numbers only) in `chat_weeks.json`, to look back at past weeks.
public enum ChatWeeks {
    public static let weekLength: TimeInterval = 7 * 86400
    public static let weeklyKey = "weekly_all"
    public static let keepWeeks = 26
    public static let savedChats = 25

    public struct Chat: Codable, Hashable, Identifiable {
        public let id: String
        public var title: String
        public var source: String       // "chat" or "code"
        public var tokens: Double
        public var session: Double      // % points of 5-hour sessions
        public var weekly: Double       // % points of the weekly limit
    }

    public struct Week: Codable, Hashable {
        public let reset: Date
        public var used: Double                   // weekly % reached in the week
        public var chats: [Chat]                  // largest weekly share first
        public var othersCount = 0                // chats folded out of `chats`
        public var othersSession = 0.0
        public var othersWeekly = 0.0
        public var unattributedSession = 0.0      // use with no tracked chat activity
        public var unattributedWeekly = 0.0
        public var rebuilt: Bool?                 // rebuilt afterwards by the one-time backfill
        public var start: Date { reset.addingTimeInterval(-ChatWeeks.weekLength) }
    }

    /// Weekly readings -> attribution rows, one window per weekly reset.
    public static func attribute(readings: [Reading], events: [ChatTracking.Event]) -> [ChatTracking.Row] {
        ChatTracking.attribute(readings: readings, events: events, key: weeklyKey, length: weekLength)
    }

    /// One week's per-chat totals. `limit` keeps the top chats and folds the rest into "others".
    public static func week(reset: Date, readings: [Reading], sessionRows: [ChatTracking.Row],
                            weeklyRows: [ChatTracking.Row], events: [ChatTracking.Event], limit: Int? = nil) -> Week {
        let r = History.minute(reset), start = r.addingTimeInterval(-weekLength)
        let weekly = ChatTracking.totals(weeklyRows, window: r)
        let session = ChatTracking.totals(sessionRows.filter { $0.to > start && $0.to <= r })
        var tokens: [String: Double] = [:]
        for e in events where e.ts > start && e.ts <= r { tokens[e.id, default: 0] += e.tokens }

        var chats: [String: Chat] = [:]
        for t in session where t.id != ChatTracking.unattributed {
            chats[t.id] = Chat(id: t.id, title: t.title, source: t.source, tokens: tokens[t.id] ?? t.tokens, session: t.percent, weekly: 0)
        }
        for t in weekly where t.id != ChatTracking.unattributed {
            var c = chats[t.id] ?? Chat(id: t.id, title: t.title, source: t.source, tokens: tokens[t.id] ?? t.tokens, session: 0, weekly: 0)
            c.weekly = t.percent
            c.title = t.title
            chats[t.id] = c
        }
        let sorted = chats.values.sorted { ($0.weekly, $0.session, $0.id) > ($1.weekly, $1.session, $1.id) }
        let used = readings.filter { $0.key == weeklyKey && $0.resetsAt.map(History.minute) == r }.map(\.percent).max()
            ?? weekly.reduce(0) { $0 + $1.percent }
        var w = Week(reset: r, used: used, chats: sorted)
        w.unattributedSession = session.filter { $0.id == ChatTracking.unattributed }.reduce(0) { $0 + $1.percent }
        w.unattributedWeekly = weekly.filter { $0.id == ChatTracking.unattributed }.reduce(0) { $0 + $1.percent }
        if let n = limit, sorted.count > n {
            let rest = sorted.dropFirst(n)
            w.chats = Array(sorted.prefix(n))
            w.othersCount = rest.count
            w.othersSession = rest.reduce(0) { $0 + $1.session }
            w.othersWeekly = rest.reduce(0) { $0 + $1.weekly }
        }
        return w
    }

    /// Adds each finished week that isn't saved yet and whose chat activity is still fully kept, then
    /// keeps the newest `keepWeeks`. A week already saved is never changed.
    public static func archive(stored: [Week], readings: [Reading], sessionRows: [ChatTracking.Row],
                               weeklyRows: [ChatTracking.Row], events: [ChatTracking.Event], now: Date) -> [Week] {
        let have = Set(stored.map { History.minute($0.reset) })
        let covered = now.addingTimeInterval(-ChatTracking.keepDays * 86400)
        let finished = Set(readings.filter { $0.key == weeklyKey }.compactMap { $0.resetsAt.map(History.minute) })
            .filter { $0 <= now && $0.addingTimeInterval(-weekLength) >= covered && !have.contains($0) }
        var out = stored
        for r in finished {
            out.append(week(reset: r, readings: readings, sessionRows: sessionRows, weeklyRows: weeklyRows,
                            events: events, limit: savedChats))
        }
        return Array(out.sorted { $0.reset > $1.reset }.prefix(keepWeeks))
    }

    /// Every finished week the readings cover (the backfill): rebuilt from all readings and activity.
    public static func rebuild(readings: [Reading], events: [ChatTracking.Event], now: Date) -> [Week] {
        guard let first = readings.map(\.ts).min() else { return [] }
        let sRows = ChatTracking.attribute(readings: readings, events: events)
        let wRows = attribute(readings: readings, events: events)
        let resets = Set(readings.filter { $0.key == weeklyKey }.compactMap { $0.resetsAt.map(History.minute) })
            .filter { $0 <= now && $0 > first }
        return resets.sorted(by: >).map { r in
            var w = week(reset: r, readings: readings, sessionRows: sRows, weeklyRows: wRows, events: events, limit: savedChats)
            w.rebuilt = true
            return w
        }
    }

    /// Adds rebuilt weeks that aren't saved yet (a saved week is never changed).
    public static func merge(stored: [Week], adding: [Week]) -> [Week] {
        let have = Set(stored.map { History.minute($0.reset) })
        return Array((stored + adding.filter { !have.contains(History.minute($0.reset)) })
            .sorted { $0.reset > $1.reset }.prefix(keepWeeks))
    }

    public static func load(_ url: URL) -> [Week] {
        guard let d = try? Data(contentsOf: url) else { return [] }
        return (try? SnapshotStore.decoder.decode([Week].self, from: d)) ?? []
    }

    public static func save(_ weeks: [Week], to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try SnapshotStore.encoder.encode(weeks).write(to: url, options: .atomic)
    }
}
