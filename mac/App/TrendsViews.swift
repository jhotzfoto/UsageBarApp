import SwiftUI
import UsageCore

// MARK: this week vs last week

/// This week so far against the same point last week, the chats that changed most, and the top
/// chats' share of the weekly limit across every saved week.
struct WeekCompareCard: View {
    @EnvironmentObject var model: UsageModel

    var body: some View {
        let now = model.now
        let weeks = History.weeks(readings: model.readings, daily: model.daily, now: now).sorted { $0.reset < $1.reset }
        let current = weeks.last { $0.reset > now }
        let previous = current.flatMap { c in weeks.last { $0.reset < c.reset } }
        let thisNow = model.snapshot?.weekly?.effectivePercent(at: now) ?? current?.trend.last?.1
        let elapsed = current.map { now.timeIntervalSince($0.start) }
        let lastSame = previous.flatMap { p in elapsed.flatMap { Trends.weekly(at: $0, in: p) } }
        let chatNow = model.currentWeek()
        let saved = model.chats?.weeks ?? []
        let movers = chatNow.flatMap { c in saved.first.map { Trends.movers(current: c, previous: $0) } } ?? []
        let trends = Trends.chatTrends(([chatNow].compactMap { $0 } + saved).prefix(6).map { $0 }, limit: 8)
        let columns = ([chatNow].compactMap { $0 } + saved).prefix(6).sorted { $0.reset < $1.reset }

        Card("This week vs last week",
             subtitle: "Where this week stands against the same point last week, and which chats used more or less of the weekly limit.",
             summary: summary(thisNow, lastSame)) {
            StatRow(stats: [
                Stat(value: pct(thisNow), label: "this week so far", color: thisNow.map { UsageStyle.color(for: $0) } ?? .primary),
                Stat(value: pct(lastSame), label: "last week at this point"),
                Stat(value: pct(previous?.weeklyPeak), label: "last week in total"),
                Stat(value: "\(current?.windows ?? 0) / \(previous?.windows ?? 0)", label: "sessions this week / last"),
            ])
            if !movers.isEmpty {
                Divider().padding(.vertical, 2)
                Text("Biggest changes in a chat's share of the weekly limit (this week so far vs all of last week)")
                    .font(.caption).foregroundStyle(.secondary)
                VStack(spacing: 0) {
                    ForEach(Array(movers.enumerated()), id: \.element.id) { i, m in
                        HStack(spacing: 12) {
                            ChatTitle(id: m.id, title: m.title, source: m.source)
                            Text(String(format: "%.1f%% → %.1f%%", m.before, m.now)).monospacedDigit().foregroundStyle(.secondary)
                                .frame(width: 130, alignment: .trailing)
                            Text(String(format: "%+.1f%%", m.change)).monospacedDigit().fontWeight(.semibold)
                                .foregroundStyle(m.change > 0 ? HistoryPalette.missed : HistoryPalette.running)
                                .frame(width: 64, alignment: .trailing)
                            SourcePill(source: m.source)
                        }
                        .font(.callout)
                        .padding(.vertical, 5).padding(.horizontal, 6)
                        .background(i % 2 == 1 ? Color.primary.opacity(0.03) : .clear, in: RoundedRectangle(cornerRadius: 6))
                    }
                }
            }
            if trends.count > 1 && columns.count > 1 {
                Divider().padding(.vertical, 2)
                Text("Top chats across weeks: share of each week's limit").font(.caption).foregroundStyle(.secondary)
                let top = max(0.1, trends.flatMap(\.perWeek).max() ?? 0.1)
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        Text("Chat").frame(maxWidth: .infinity, alignment: .leading)
                        ForEach(columns, id: \.reset) { w in
                            Text(w.reset > now ? "This wk" : w.start.formatted(.dateTime.month(.abbreviated).day()))
                                .frame(width: 62, alignment: .trailing)
                        }
                    }
                    .font(.caption2.weight(.semibold)).textCase(.uppercase).foregroundStyle(.secondary)
                    .padding(.horizontal, 6).padding(.bottom, 6)
                    ForEach(Array(trends.enumerated()), id: \.element.chat.id) { i, t in
                        HStack(spacing: 8) {
                            ChatTitle(id: t.chat.id, title: t.chat.title, source: t.chat.source)
                            ForEach(Array(t.perWeek.enumerated()), id: \.offset) { _, v in
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(v > 0 ? String(format: "%.1f%%", v) : "–").monospacedDigit()
                                    MiniBar(percent: v / top * 100)
                                }
                                .frame(width: 62)
                            }
                        }
                        .font(.callout)
                        .padding(.vertical, 5).padding(.horizontal, 6)
                        .background(i % 2 == 1 ? Color.primary.opacity(0.03) : .clear, in: RoundedRectangle(cornerRadius: 6))
                    }
                }
            }
        }
    }

    private func summary(_ now: Double?, _ last: Double?) -> String {
        guard let n = now else { return "No reading yet" }
        guard let l = last else { return "This week \(pct(n)) so far" }
        let d = n - l
        return "This week \(pct(n)) so far vs \(pct(l)) at this point last week"
            + (abs(d) >= 1 ? (d > 0 ? " · \(pct(d)) more" : " · \(pct(-d)) less") : " · about the same")
    }
}

// MARK: when you work

/// Hour × weekday grid of the average session % used, from the detailed readings (last 30 days).
struct HeatmapCard: View {
    @EnvironmentObject var model: UsageModel

    var body: some View {
        let hm = Trends.heatmap(readings: model.readings)
        let top = max(0.5, hm.max)
        Card("When you work",
             subtitle: "Average session % used in each hour of the week, over the last 30 days. Darker means heavier use; empty means you rarely work then.",
             summary: summary(hm)) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 3) {
                    Spacer().frame(width: 58)
                    GeometryReader { g in
                        ForEach([0, 3, 6, 9, 12, 15, 18, 21], id: \.self) { h in
                            Text(h == 0 ? "12a" : h == 12 ? "12p" : "\(h % 12)\(h < 12 ? "a" : "p")")
                                .font(.caption2).foregroundStyle(.secondary)
                                .position(x: g.size.width * CGFloat(h) / 24 + 10, y: 6)
                        }
                    }
                    .frame(height: 12)
                }
                ForEach(0..<7, id: \.self) { r in
                    HStack(spacing: 3) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(Trends.Heatmap.rowNames[r]).font(.callout.weight(.semibold))
                            Text("\(hm.days[r]) days").font(.caption2).foregroundStyle(.secondary)
                        }
                        .frame(width: 58, alignment: .leading)
                        ForEach(0..<24, id: \.self) { h in
                            let v = hm.cells[r][h]
                            RoundedRectangle(cornerRadius: 3)
                                .fill(v <= 0.05 ? Color.secondary.opacity(0.08) : HistoryPalette.usage.opacity(0.15 + 0.85 * min(1, v / top)))
                                .frame(height: 22)
                                .help("\(Trends.Heatmap.rowNames[r]) \(hourText(h)): \(String(format: "%.1f", v))% of a session on average")
                        }
                    }
                }
            }
            Legend(items: [("Light use", HistoryPalette.usage.opacity(0.25)), ("Heavy use", HistoryPalette.usage)])
        }
    }

    private func hourText(_ h: Int) -> String { h == 0 ? "12 AM" : h == 12 ? "12 PM" : "\(h % 12) \(h < 12 ? "AM" : "PM")" }

    private func summary(_ hm: Trends.Heatmap) -> String {
        guard let p = hm.peak else { return "Not enough readings yet" }
        let quiet = hm.cells.map { $0.reduce(0, +) }.enumerated().min { $0.element < $1.element }?.offset
        return "Busiest: \(Trends.Heatmap.rowNames[p.row]) around \(hourText(p.hour))"
            + (quiet.map { " · quietest day: \(Trends.Heatmap.rowNames[$0])" } ?? "")
    }
}
