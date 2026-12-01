import Foundation

/// Heavy chats (each reply re-reads a big context) and project names for grouping.
public enum ChatInsights {
    /// A chat is heavy when its recent replies cost at least this many tokens each...
    public static let heavyTokens: Double = 150_000
    /// ...and at least this many times what its first replies cost: it grew, so a fresh chat would help.
    public static let heavyGrowth: Double = 3

    public struct Heavy: Identifiable, Hashable {
        public let id: String
        public let title: String
        public let source: String
        public let perReply: Double      // average tokens per reply, latest replies
        public let early: Double         // average tokens per reply, first replies we have
        public let replies: Int          // replies in the window
        public let lastActive: Date
        public var growth: Double { perReply / max(1, early) }
        /// Share of each reply's tokens a fresh chat would save (it would cost about what this one did early on).
        public var saving: Double { max(0, 1 - early / perReply) }
    }

    /// Chats active in the last `within` whose latest replies cost `threshold`+ tokens and `growth`× their
    /// first ones (compared over the same number of replies, up to 5, from the activity still kept),
    /// heaviest first.
    public static func heavy(events: [ChatTracking.Event], now: Date, within: TimeInterval = 86400,
                             threshold: Double = heavyTokens, growth: Double = heavyGrowth) -> [Heavy] {
        let since = now.addingTimeInterval(-within)
        let active = Set(events.filter { $0.ts > since && $0.ts <= now }.map(\.id))
        let byChat = Dictionary(grouping: events.filter { active.contains($0.id) && $0.ts <= now }, by: \.id)
        return byChat.compactMap { id, ev -> Heavy? in
            let sorted = ev.sorted { $0.ts < $1.ts }
            let k = min(5, sorted.count / 2)
            guard k >= 2, let end = sorted.last else { return nil }
            let early = sorted.prefix(k).reduce(0) { $0 + $1.tokens } / Double(k)
            let late = sorted.suffix(k).reduce(0) { $0 + $1.tokens } / Double(k)
            guard late >= threshold, late >= growth * early else { return nil }
            return Heavy(id: id, title: end.title, source: end.source, perReply: late, early: early,
                         replies: sorted.filter { $0.ts > since }.count, lastActive: end.ts)
        }
        .sorted { ($0.perReply, $0.id) > ($1.perReply, $1.id) }
    }

    /// The group a chat belongs to: the Claude Code project folder, or the claude.ai project.
    public static func project(id: String, source: String, codeFolders: [String: String], chatProjects: [String: String]) -> String {
        if source == "code" {
            return codeFolders[id].map { URL(fileURLWithPath: $0).lastPathComponent } ?? "Claude Code (unknown folder)"
        }
        return chatProjects[id].flatMap { $0.isEmpty ? nil : $0 } ?? "No project"
    }
}
