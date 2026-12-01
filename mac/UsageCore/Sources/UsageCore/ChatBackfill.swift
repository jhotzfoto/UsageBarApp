import Foundation

/// One-time rebuild of past weeks (0.12.1). Chat activity is normally kept for 8 days, so weeks that
/// ended before 0.12.0 had nothing saved. The backfill:
/// - reads every claude.ai chat updated since `from` again (full message times, a few per pass, from the
///   open claude.ai tab, like normal tracking; batch after batch for up to 4 minutes per pass), into its own store;
/// - reads all Claude Code transcripts still on disk (Claude Code deletes them after ~30 days);
/// - uses a copy of the detailed readings taken before they were rolled up;
/// then rebuilds each finished week (`ChatWeeks.rebuild`) and adds it to the saved weeks.
public enum ChatBackfill {
    public static let detailsPerJob = 8
    /// Each pass reads batch after batch until done, an error, or this much time (passes come every 5 min).
    public static let passBudget: TimeInterval = 240
    public static let pauseBetweenJobs: TimeInterval = 0.5
    public static let listPageSize = 50
    public static let listPages = 12
    public static let maxAttempts = 3
    public static let giveUpAfter: TimeInterval = 2 * 86400

    public struct State: Codable, Equatable {
        public var from: Date
        public var started: Date
        public var listed = false                    // the chat list has been read once
        public var attempts: [String: Int] = [:]     // timed-out reads per chat
        public var done: Date?
        public var weeks = 0
        public init(from: Date, started: Date) { self.from = from; self.started = started }
    }

    /// Chats still to read, oldest change first, without the ones given up on.
    public static func want(_ st: ChatTracking.Store, _ state: State) -> [String] {
        st.chats.filter { $0.value.stale && (state.attempts[$0.key] ?? 0) < maxAttempts }
            .sorted { ($0.value.updatedAt, $0.key) < ($1.value.updatedAt, $1.key) }
            .map(\.key)
    }

    /// A read that timed out: count it against the chats it asked for; give up on a chat after
    /// `maxAttempts` (it then counts as read, with no activity).
    public static func noteTimeout(sent: [String], state: inout State, store st: inout ChatTracking.Store) {
        for id in sent {
            state.attempts[id, default: 0] += 1
            if state.attempts[id]! >= maxAttempts { st.chats[id]?.stale = false }
        }
    }

    public static func remaining(_ st: ChatTracking.Store, _ state: State) -> Int { want(st, state).count }

    public static func finished(_ st: ChatTracking.Store, _ state: State, now: Date) -> Bool {
        (state.listed && remaining(st, state) == 0) || now.timeIntervalSince(state.started) > giveUpAfter
    }

    /// claude.ai chats from the backfill and from normal tracking (each message once), plus Claude Code
    /// sessions from a full transcript read.
    public static func combined(backfill b: ChatTracking.Store, current c: ChatTracking.Store, code: ChatTracking.Store) -> ChatTracking.Store {
        var out = ChatTracking.Store()
        out.chats = b.chats
        for (id, info) in c.chats {
            var m = out.chats[id] ?? info
            var seen = Set(m.events.map { $0[0] })
            for e in info.events where !seen.contains(e[0]) { m.events.append(e); seen.insert(e[0]) }
            m.events.sort { $0[0] < $1[0] }
            if !info.title.isEmpty { m.title = info.title }
            out.chats[id] = m
        }
        out.code = code.code
        for (id, s) in c.code where out.code[id] == nil { out.code[id] = s }
        return out
    }

    /// Readings from both sources, each (time, limit) once, oldest first.
    public static func mergeReadings(_ a: [Reading], _ b: [Reading]) -> [Reading] {
        var seen = Set<String>(), out: [Reading] = []
        for r in (a + b) {
            let k = "\(r.ts.timeIntervalSince1970)|\(r.key)"
            if seen.insert(k).inserted { out.append(r) }
        }
        return out.sorted { $0.ts < $1.ts }
    }
}
