import Foundation

/// Week-over-week comparisons, the when-you-work heatmap, and the weekly budget.
public enum Trends {

    // MARK: heatmap

    public struct Heatmap: Equatable {
        /// cells[row][hour]: average session % used in that hour, rows Monday ... Sunday.
        public let cells: [[Double]]
        /// How many recorded days each row averages over.
        public let days: [Int]
        public var max: Double { cells.flatMap { $0 }.max() ?? 0 }
        /// The busiest weekday row and hour.
        public var peak: (row: Int, hour: Int)? {
            var best: (Int, Int, Double)?
            for (r, row) in cells.enumerated() { for (h, v) in row.enumerated() where v > (best?.2 ?? 0) { best = (r, h, v) } }
            return best.map { ($0.0, $0.1) }
        }
        public static let rowNames = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
    }

    /// Every rise in session % is credited to the local hour of the reading that showed it (the first
    /// reading of a session counts from 0). Each cell is averaged over the days recorded on that weekday.
    public static func heatmap(readings: [Reading], calendar: Calendar = .current) -> Heatmap {
        var sum = Array(repeating: Array(repeating: 0.0, count: 24), count: 7)
        var dayset = Array(repeating: Set<Date>(), count: 7)
        let s = readings.filter { $0.key == "session" }.sorted { $0.ts < $1.ts }
        var prevReset: Date?, prev = 0.0
        for r in s {
            let reset = r.resetsAt.map(History.minute)
            if reset != prevReset { prev = 0; prevReset = reset }
            let row = (calendar.component(.weekday, from: r.ts) + 5) % 7     // Sunday 1 -> 6, Monday 2 -> 0
            dayset[row].insert(calendar.startOfDay(for: r.ts))
            if r.percent > prev { sum[row][calendar.component(.hour, from: r.ts)] += r.percent - prev }
            prev = r.percent
        }
        let days = dayset.map(\.count)
        let cells = sum.enumerated().map { i, row in row.map { days[i] > 0 ? $0 / Double(days[i]) : 0 } }
        return Heatmap(cells: cells, days: days)
    }

    // MARK: this week vs last week

    /// The weekly % a week had reached `elapsed` seconds after it started (latest reading at or before).
    public static func weekly(at elapsed: TimeInterval, in w: History.Week) -> Double? {
        let t = w.start.addingTimeInterval(elapsed)
        return w.trend.last { $0.0 <= t }?.1
    }

    public struct Mover: Identifiable, Hashable {
        public let id: String
        public let title: String
        public let source: String
        public let now: Double       // weekly % this week
        public let before: Double    // weekly % last week
        public var change: Double { now - before }
    }

    /// Chats whose share of the weekly limit changed most between two weeks, biggest change first.
    public static func movers(current: ChatWeeks.Week, previous: ChatWeeks.Week, limit: Int = 6) -> [Mover] {
        var m: [String: Mover] = [:]
        for c in previous.chats { m[c.id] = Mover(id: c.id, title: c.title, source: c.source, now: 0, before: c.weekly) }
        for c in current.chats {
            m[c.id] = Mover(id: c.id, title: c.title, source: c.source, now: c.weekly, before: m[c.id]?.before ?? 0)
        }
        return Array(m.values.filter { abs($0.change) >= 0.05 }
            .sorted { (abs($0.change), $0.id) > (abs($1.change), $1.id) }.prefix(limit))
    }

    /// Each chat's weekly % per week (oldest first): every week's top `perWeekTop` chats (so each week
    /// shows up), then the most used overall, up to `limit`, ordered by total use.
    public static func chatTrends(_ weeks: [ChatWeeks.Week], limit: Int = 8, perWeekTop: Int = 2) -> [(chat: ChatWeeks.Chat, perWeek: [Double])] {
        let ordered = weeks.sorted { $0.reset < $1.reset }
        var total: [String: Double] = [:], latest: [String: ChatWeeks.Chat] = [:]
        for w in ordered { for c in w.chats { total[c.id, default: 0] += c.weekly; latest[c.id] = c } }
        var pick: [String] = []
        for w in ordered.reversed() {
            for c in w.chats.sorted(by: { $0.weekly > $1.weekly }).prefix(perWeekTop) where !pick.contains(c.id) { pick.append(c.id) }
        }
        for (id, _) in total.sorted(by: { ($0.value, $0.key) > ($1.value, $1.key) }) where !pick.contains(id) { pick.append(id) }
        let top = Array(pick.prefix(limit)).sorted { (total[$0] ?? 0, $0) > (total[$1] ?? 0, $1) }
        return top.compactMap { id in
            latest[id].map { c in (c, ordered.map { w in w.chats.first { $0.id == id }?.weekly ?? 0 }) }
        }
    }

    // MARK: weekly budget

    /// What's left of the weekly limit per day until it resets (nil once reset or full).
    public static func dailyBudget(percent: Double, resetsAt: Date?, now: Date) -> (perDay: Double, days: Double)? {
        guard let r = resetsAt, r > now, percent < 100 else { return nil }
        let days = r.timeIntervalSince(now) / 86400
        return ((100 - percent) / max(days, 0.25), days)
    }
}
