import SwiftUI

/// History's tabs and which cards sit in each, in the user's order (saved), plus which cards are
/// unfolded (not saved: History opens folded every time, like the dropdown's chat lists).
enum HistoryTab: String, CaseIterable, Codable, Identifiable {
    case today, week, trends, chats
    var id: String { rawValue }
    var title: String {
        switch self {
        case .today: return "Today"
        case .week: return "This week"
        case .trends: return "Trends"
        case .chats: return "Chats"
        }
    }
}

enum CardID: String, CaseIterable, Codable, Identifiable {
    case day, sessions, weeklyLimit, days, weekCompare, heatmap, models, topChats, chatsBySession
    var id: String { rawValue }
    var title: String {
        switch self {
        case .day: return "Your day"
        case .sessions: return "5-hour sessions"
        case .weeklyLimit: return "Weekly limit"
        case .days: return "Days"
        case .weekCompare: return "This week vs last week"
        case .heatmap: return "When you work"
        case .models: return "Models by day"
        case .topChats: return "Top chats"
        case .chatsBySession: return "Chats by session"
        }
    }
    var defaultTab: HistoryTab {
        switch self {
        case .day, .sessions: return .today
        case .weeklyLimit, .days: return .week
        case .weekCompare, .heatmap, .models: return .trends
        case .topChats, .chatsBySession: return .chats
        }
    }
}

@MainActor
final class HistoryLayout: ObservableObject {
    static let key = "historyLayout"

    @Published private(set) var order: [HistoryTab: [CardID]]
    @Published var open: Set<CardID> = []
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let saved = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([String: [String]].self, from: $0) } ?? [:]
        order = Self.normalized(saved)
    }

    /// Saved order with unknown names dropped, duplicates removed, and any card not placed yet (a new
    /// card in a later version) added at the end of its default tab.
    static func normalized(_ saved: [String: [String]]) -> [HistoryTab: [CardID]] {
        var out: [HistoryTab: [CardID]] = [:]
        var seen = Set<CardID>()
        for tab in HistoryTab.allCases {
            out[tab] = (saved[tab.rawValue] ?? []).compactMap(CardID.init(rawValue:)).filter { seen.insert($0).inserted }
        }
        for c in CardID.allCases where !seen.contains(c) { out[c.defaultTab, default: []].append(c) }
        return out
    }

    static var defaultOrder: [HistoryTab: [CardID]] { normalized([:]) }

    func cards(in tab: HistoryTab) -> [CardID] { order[tab] ?? [] }
    func tab(of c: CardID) -> HistoryTab { HistoryTab.allCases.first { cards(in: $0).contains(c) } ?? c.defaultTab }
    var isCustom: Bool { order != Self.defaultOrder }

    private func save() {
        let plain = Dictionary(uniqueKeysWithValues: order.map { ($0.key.rawValue, $0.value.map(\.rawValue)) })
        defaults.set(try? JSONEncoder().encode(plain), forKey: Self.key)
    }

    private func remove(_ c: CardID) { for t in HistoryTab.allCases { order[t]?.removeAll { $0 == c } } }

    /// Drops `c` just before `target` (in the target's tab).
    func move(_ c: CardID, before target: CardID) {
        guard c != target else { return }
        let t = tab(of: target)
        remove(c)
        var list = order[t] ?? []
        list.insert(c, at: list.firstIndex(of: target) ?? list.count)
        order[t] = list
        save()
    }

    /// Moves `c` to the end of another tab.
    func move(_ c: CardID, to t: HistoryTab) {
        remove(c)
        order[t, default: []].append(c)
        save()
    }

    func move(_ c: CardID, by step: Int) {
        let t = tab(of: c)
        var list = order[t] ?? []
        guard let i = list.firstIndex(of: c) else { return }
        let j = min(max(0, i + step), list.count - 1)
        guard i != j else { return }
        list.swapAt(i, j)
        order[t] = list
        save()
    }

    func reset() {
        order = Self.defaultOrder
        defaults.removeObject(forKey: Self.key)
    }

    func toggle(_ c: CardID) { if open.contains(c) { open.remove(c) } else { open.insert(c) } }
    func allOpen(in t: HistoryTab) -> Bool { cards(in: t).allSatisfy { open.contains($0) } }
    func setAll(_ isOpen: Bool, in t: HistoryTab) {
        if isOpen { open.formUnion(cards(in: t)) } else { open.subtract(cards(in: t)) }
    }
}

private struct CardIDKey: EnvironmentKey { static let defaultValue: CardID? = nil }
extension EnvironmentValues {
    var cardID: CardID? {
        get { self[CardIDKey.self] }
        set { self[CardIDKey.self] = newValue }
    }
}
