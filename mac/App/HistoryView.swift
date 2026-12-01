import Charts
import SwiftUI
import UsageCore

/// How History draws its charts (one switch for all of them, remembered).
enum ChartStyle: String { case line, bars }

/// One colour language for all of History: blue = your usage, green = a session was running,
/// amber = capacity you didn't use (idle or left at reset), grey = not recorded.
enum HistoryPalette {
    static let usage = Color.accentColor
    static let running = UsageStyle.green
    static let missed = UsageStyle.amber
    static let none = Color.secondary
    static let cardFill = Color(nsColor: .controlBackgroundColor)
}

/// History window, ordered by what matters: summary tiles first, then today, sessions, days,
/// weeks and chats, each in its own card with a one-line "what to look for".
struct HistoryView: View {
    var body: some View {
        ScrollView {
            HistoryContent()
                .frame(maxWidth: 1040)
                .frame(maxWidth: .infinity)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .frame(minWidth: 780, minHeight: 620)
    }
}

struct HistoryContent: View {
    @EnvironmentObject var model: UsageModel
    @AppStorage("historyRange") private var range = 14
    @AppStorage("historyChartStyle") private var styleRaw = ChartStyle.line.rawValue
    @AppStorage("historyTab") private var tabRaw = HistoryTab.today.rawValue
    @StateObject private var layout = HistoryLayout()   // new each time History opens: cards start folded
    @State private var endTarget = false
    var styleOverride: ChartStyle? = nil   // design check renders only
    var tabOverride: HistoryTab? = nil     // design check renders only
    private var style: ChartStyle { styleOverride ?? ChartStyle(rawValue: styleRaw) ?? .line }
    private var tab: HistoryTab { tabOverride ?? HistoryTab(rawValue: tabRaw) ?? .today }

    var body: some View {
        let now = model.now
        let cutoff = now.addingTimeInterval(-Double(range) * 86400)
        let wins = model.windows.filter { $0.reset > cutoff }
        let days = History.days(readings: model.readings, daily: model.daily, now: now).filter { $0.date > cutoff }
        let weeks = History.weeks(readings: model.readings, daily: model.daily, now: now)
        let start = History.historyStart(readings: model.readings, daily: model.daily)

        VStack(alignment: .leading, spacing: 16) {
            header(start: start)
            OverviewTiles(wins: wins, days: days, range: range)
            tabBar
            ForEach(layout.cards(in: tab)) { id in
                card(id, wins: wins, days: days, weeks: weeks).environment(\.cardID, id)
            }
            endDropZone
        }
        .padding(24)
        .environmentObject(layout)
    }

    @ViewBuilder
    private func card(_ id: CardID, wins: [History.Window], days: [History.Day], weeks: [History.Week]) -> some View {
        switch id {
        case .day: DayTimelineCard(style: style)
        case .sessions: SessionsCard(all: model.windows, style: style)
        case .weeklyLimit: WeeksCard(weeks: weeks, style: style)
        case .days: DaysCard(days: days, style: style)
        case .weekCompare: WeekCompareCard()
        case .heatmap: HeatmapCard()
        case .models: ModelsCard(range: range, style: style)
        case .topChats: TopChatsCard()
        case .chatsBySession: ChatsBySessionCard(range: range)
        }
    }

    private var tabBar: some View {
        HStack(spacing: 14) {
            Picker("", selection: Binding(get: { tab }, set: { tabRaw = $0.rawValue })) {
                ForEach(HistoryTab.allCases) { t in Text(t.title).tag(t) }
            }
            .pickerStyle(.segmented).labelsHidden().frame(width: 420)
            Spacer()
            Text("Drag a title to reorder · right-click to move to another tab")
                .font(.caption).foregroundStyle(.secondary)
            let all = layout.allOpen(in: tab)
            Button(all ? "Fold all" : "Unfold all") { withAnimation(.easeOut(duration: 0.15)) { layout.setAll(!all, in: tab) } }
        }
        .padding(.top, 4)
    }

    /// Drop a card here to move it to the end of this tab.
    private var endDropZone: some View {
        RoundedRectangle(cornerRadius: 10)
            .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            .foregroundStyle(endTarget ? Color.accentColor : .clear)
            .overlay { if endTarget { Text("Move to the end of \(tab.title)").font(.caption).foregroundStyle(.secondary) } }
            .frame(height: 34)
            .contentShape(Rectangle())
            .dropDestination(for: String.self) { items, _ in
                guard let c = items.first.flatMap(CardID.init(rawValue:)) else { return false }
                withAnimation(.easeOut(duration: 0.2)) { layout.move(c, to: tab) }
                return true
            } isTargeted: { endTarget = $0 }
    }

    private func header(start: Date?) -> some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Usage history").font(.largeTitle.weight(.bold))
                Text("Since \(start?.formatted(.dateTime.month(.wide).day()) ?? "–") · times when the Mac was asleep aren't recorded")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Picker("", selection: $range) {
                Text("7 days").tag(7); Text("14 days").tag(14); Text("30 days").tag(30)
            }
            .pickerStyle(.segmented).labelsHidden().frame(width: 210)
            Picker("", selection: $styleRaw) {
                Image(systemName: "chart.xyaxis.line").help("Line charts").tag(ChartStyle.line.rawValue)
                Image(systemName: "chart.bar.fill").help("Bar charts").tag(ChartStyle.bars.rawValue)
            }
            .pickerStyle(.segmented).labelsHidden().frame(width: 84)
        }
    }
}

/// Design check: `UsageBarApp --render-history <path>` renders each History tab with the real data to
/// <path>-<tab>-light.png and <path>-<tab>-dark.png and quits. Read only: it never fetches or writes data.
@MainActor
enum RenderHistory {
    static var active = false   // the app then skips polling, so nothing is fetched or written
    static var folded = false   // --folded: show cards folded (their summary lines) instead of open
    static var showsOpen: Bool { active && !folded }

    static func run(path: String, style: ChartStyle?) {
        let model = UsageModel()
        Task { @MainActor in
            for _ in 0..<150 where model.readings.isEmpty || model.chats == nil { try? await Task.sleep(nanoseconds: 100_000_000) }
            for tab in HistoryTab.allCases {
            for (name, scheme) in [("light", ColorScheme.light), ("dark", ColorScheme.dark)] {
                NSApp.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
                let view = HistoryContent(styleOverride: style, tabOverride: tab).environmentObject(model)
                    .frame(width: 1040)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .environment(\.colorScheme, scheme)
                let r = ImageRenderer(content: view)
                r.scale = 1.5
                if let tiff = r.nsImage?.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                   let png = rep.representation(using: .png, properties: [:]) {
                    try? png.write(to: URL(fileURLWithPath: "\(path)-\(tab.rawValue)-\(name).png"))
                }
            }
            }
            exit(0)
        }
    }
}

// MARK: hover

/// Tracks the pointer over a chart as a date on the x axis (nil when the pointer leaves).
struct HoverX: ViewModifier {
    @Binding var date: Date?
    func body(content: Content) -> some View {
        content.chartOverlay { proxy in
            GeometryReader { g in
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let p):
                            guard let frame = proxy.plotFrame else { return }
                            date = proxy.value(atX: p.x - g[frame].origin.x, as: Date.self)
                        case .ended:
                            date = nil
                        }
                    }
            }
        }
    }
}

extension View {
    func hoverX(_ date: Binding<Date?>) -> some View { modifier(HoverX(date: date)) }
}

/// The small card that follows the pointer.
struct Tooltip: View {
    let title: String
    let lines: [(String, Color)]
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption.weight(.semibold))
            ForEach(Array(lines.enumerated()), id: \.offset) { _, l in
                HStack(spacing: 6) {
                    Circle().fill(l.1).frame(width: 7, height: 7)
                    Text(l.0).font(.caption).monospacedDigit()
                }
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.1)))
        .shadow(color: .black.opacity(0.15), radius: 4, y: 1)
    }
}

/// A vertical guide at the hovered point with the tooltip on top.
@ChartContentBuilder
func hoverMark(_ x: Date?, title: String, lines: [(String, Color)]) -> some ChartContent {
    if let x {
        RuleMark(x: .value("Hover", x))
            .foregroundStyle(Color.primary.opacity(0.3))
            .lineStyle(StrokeStyle(lineWidth: 1))
            .annotation(position: .top, alignment: .center, spacing: 0,
                        overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                Tooltip(title: title, lines: lines)
            }
    }
}

// MARK: building blocks

/// A titled card: title, one-line "what to look for", optional controls on the right.
struct Card<Content: View, Accessory: View>: View {
    let title: String
    let subtitle: String?
    let summary: String?
    let accessory: Accessory
    let content: Content

    init(_ title: String, subtitle: String? = nil, summary: String? = nil,
         @ViewBuilder accessory: () -> Accessory, @ViewBuilder content: () -> Content) {
        self.title = title; self.subtitle = subtitle; self.summary = summary
        self.accessory = accessory(); self.content = content()
    }

    /// Folded by default, like the dropdown's chat lists: History opens as a list of titles, each with
    /// a one-line summary. A click on the title unfolds it; dragging the title moves the card (drop it
    /// on another card to go before it); right-click for move up/down, move to another tab, reset.
    @EnvironmentObject private var layout: HistoryLayout
    @Environment(\.cardID) private var cardID
    @State private var localOpen = false
    @State private var dropTarget = false

    var body: some View {
        let isOpen = RenderHistory.showsOpen || (cardID.map { layout.open.contains($0) } ?? localOpen)
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                header(isOpen: isOpen)
                Spacer(minLength: 12)
                if isOpen { accessory }
            }
            if isOpen { content }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(HistoryPalette.cardFill))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(dropTarget ? Color.accentColor : Color.primary.opacity(0.07), lineWidth: dropTarget ? 2 : 1))
        .overlay(alignment: .top) {
            if dropTarget { Capsule().fill(Color.accentColor).frame(height: 4).offset(y: -10).padding(.horizontal, 8) }
        }
        .dropDestination(for: String.self) { items, _ in
            guard let id = cardID, let s = items.first, let c = CardID(rawValue: s) else { return false }
            withAnimation(.easeOut(duration: 0.2)) { layout.move(c, before: id) }
            return true
        } isTargeted: { dropTarget = $0 && cardID != nil }
    }

    @ViewBuilder
    private func header(isOpen: Bool) -> some View {
        let button = Button {
            withAnimation(.easeOut(duration: 0.15)) {
                if let id = cardID { layout.toggle(id) } else { localOpen.toggle() }
            }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "chevron.right")
                    .font(.callout.weight(.semibold)).foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isOpen ? 90 : 0))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.title3.weight(.semibold))
                    if isOpen, let s = subtitle {
                        Text(s).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    } else if !isOpen, let s = summary {
                        Text(s).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                    }
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(isOpen ? "Click to fold · drag to move · right-click for more" : "Click to unfold · drag to move · right-click for more")
        if let id = cardID {
            button
                .draggable(id.rawValue) {
                    Label(title, systemImage: "rectangle.stack").font(.headline)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 10).fill(HistoryPalette.cardFill))
                }
                .contextMenu {
                    let list = layout.cards(in: layout.tab(of: id))
                    Button("Move up") { withAnimation { layout.move(id, by: -1) } }.disabled(list.first == id)
                    Button("Move down") { withAnimation { layout.move(id, by: 1) } }.disabled(list.last == id)
                    Menu("Move to tab") {
                        ForEach(HistoryTab.allCases) { t in
                            Button(t.title) { withAnimation { layout.move(id, to: t) } }.disabled(layout.tab(of: id) == t)
                        }
                    }
                    Divider()
                    Button("Reset order") { withAnimation { layout.reset() } }.disabled(!layout.isCustom)
                }
        } else {
            button
        }
    }
}

extension Card where Accessory == EmptyView {
    init(_ title: String, subtitle: String? = nil, summary: String? = nil, @ViewBuilder content: () -> Content) {
        self.init(title, subtitle: subtitle, summary: summary, accessory: { EmptyView() }, content: content)
    }
}

/// A number with a small label under it (used for each card's takeaway row).
struct Stat: View {
    let value: String
    let label: String
    var color: Color = .primary
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).font(.system(.title3, design: .rounded).weight(.semibold)).monospacedDigit().foregroundStyle(color)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct StatRow: View {
    let stats: [Stat]
    var body: some View {
        HStack(alignment: .top, spacing: 28) {
            ForEach(Array(stats.enumerated()), id: \.offset) { _, s in s }
            Spacer(minLength: 0)
        }
        .padding(.top, 2)
    }
}

struct Legend: View {
    let items: [(String, Color)]
    var body: some View {
        HStack(spacing: 16) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, it in
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 2.5).fill(it.1).frame(width: 11, height: 11)
                    Text(it.0).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// A small horizontal fill bar (0–100%).
struct MiniBar: View {
    let percent: Double
    var color: Color = HistoryPalette.usage
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.18))
                Capsule().fill(color).frame(width: g.size.width * min(1, max(0, percent / 100)))
            }
        }
        .frame(height: 6)
    }
}

func average(_ xs: [Double]) -> Double? { xs.isEmpty ? nil : xs.reduce(0, +) / Double(xs.count) }
func pct(_ v: Double?) -> String { v.map { "\(Int($0.rounded()))%" } ?? "–" }
func hrs(_ v: Double?) -> String { v.map { String(format: $0 < 10 ? "%.1f h" : "%.0f h", $0) } ?? "–" }

// MARK: overview

/// Four tiles that answer "how am I doing?" before any chart.
struct OverviewTiles: View {
    @EnvironmentObject var model: UsageModel
    let wins: [History.Window]
    let days: [History.Day]
    let range: Int

    var body: some View {
        let now = model.now
        let done = wins.filter(\.done)
        let full = days.filter { $0.trackedHours >= 12 }   // partial days would understate idle time
        let idle = average(full.map(\.idleHours))
        let weekly = model.snapshot?.weekly
        HStack(spacing: 12) {
            Tile(label: "Weekly limit used",
                 value: weekly.map { pct($0.effectivePercent(at: now)) } ?? "–",
                 color: weekly.map { UsageStyle.color(for: $0.effectivePercent(at: now)) } ?? .primary,
                 caption: weekly.map { "Resets " + UsageStyle.resetText($0.resetsAt, now: now) } ?? "No reading yet")
            Tile(label: "Average session peak", value: pct(average(done.map(\.peak))), color: HistoryPalette.usage,
                 caption: "\(done.count) sessions in the last \(range) days")
            Tile(label: "Left unused per session", value: pct(average(done.compactMap(\.unused))), color: HistoryPalette.missed,
                 caption: String(format: "≈ %.1f full sessions' worth in all", done.compactMap(\.unused).reduce(0, +) / 100))
            Tile(label: "Idle per day", value: hrs(idle), color: HistoryPalette.missed,
                 caption: idle.map { String(format: "Room for ~%.1f more sessions a day", $0 / 5) } ?? "Not enough full days yet")
        }
    }

    struct Tile: View {
        let label: String
        let value: String
        let color: Color
        let caption: String
        var body: some View {
            VStack(alignment: .leading, spacing: 6) {
                Text(label.uppercased()).font(.caption2.weight(.semibold)).tracking(0.6).foregroundStyle(.secondary)
                Text(value).font(.system(size: 34, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(color)
                Text(caption).font(.caption).foregroundStyle(.secondary).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(HistoryPalette.cardFill))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.07)))
        }
    }
}

// MARK: your day

/// One day: the session % as a line (or 30-minute usage bars) over shading for when a session was
/// running, idle and not recorded, with what was left unused at each reset.
struct DayTimelineCard: View {
    @EnvironmentObject var model: UsageModel
    let style: ChartStyle
    @State private var dayOffset = 0
    @State private var picking = false
    @State private var hover: Date?

    var body: some View {
        let cal = Calendar.current
        let now = model.now
        let day = cal.date(byAdding: .day, value: -dayOffset, to: cal.startOfDay(for: now))!
        let tl = History.timeline(day: day, slotMinutes: 30, readings: model.readings, windows: model.windows, now: now)
        let line = History.sessionLine(day: day, readings: model.readings, now: now)
        let barTop = max(10, (tl.slots.map(\.used).max() ?? 0) * 1.15)
        let top: Double = style == .line ? 100 : barTop
        let first = History.historyStart(readings: model.readings, daily: model.daily).map { cal.startOfDay(for: $0) }
        let isToday = dayOffset == 0

        Card(isToday ? "Your day" : "Your day: \(day.formatted(.dateTime.weekday(.wide)))",
             subtitle: style == .line
                ? "Your session % through the day. It climbs as you use Claude and drops at each reset."
                : "Session % used in each half hour.",
             summary: "\(pct(tl.used)) used \(isToday ? "so far" : "") · \(hrs(tl.idleHours)) idle · \(pct(tl.unusedAtReset)) left at resets") {
            HStack(spacing: 6) {
                Button { dayOffset += 1 } label: { Image(systemName: "chevron.left") }
                    .disabled(first.map { day <= $0 } ?? true)
                Button { picking = true } label: {
                    Label(isToday ? "Today" : day.formatted(.dateTime.month(.abbreviated).day()), systemImage: "calendar")
                        .monospacedDigit().frame(minWidth: 86)
                }
                .popover(isPresented: $picking, arrowEdge: .bottom) {
                    let today = cal.startOfDay(for: now)
                    DatePicker("", selection: Binding(
                        get: { day },
                        set: { d in
                            dayOffset = max(0, cal.dateComponents([.day], from: cal.startOfDay(for: d), to: today).day ?? 0)
                            picking = false
                        }), in: (first ?? today)...today, displayedComponents: .date)
                        .datePickerStyle(.graphical).labelsHidden().padding(12)
                }
                Button { dayOffset -= 1 } label: { Image(systemName: "chevron.right") }
                    .disabled(isToday)
                if !isToday { Button("Today") { dayOffset = 0 } }
            }
            .controlSize(.regular)
        } content: {
            dayChart(tl: tl, line: line, top: top, isToday: isToday, now: now)
            Legend(items: [(style == .line ? "Session %" : "Used per half hour", HistoryPalette.usage),
                           ("Session running", Self.shade(.active)), ("Idle (missed)", Self.shade(.idle)),
                           ("Not recorded", Self.shade(.noData))])
            Divider().padding(.vertical, 2)
            StatRow(stats: [
                Stat(value: pct(tl.used), label: isToday ? "used so far" : "used", color: HistoryPalette.usage),
                Stat(value: pct(tl.unusedAtReset), label: "left at resets", color: HistoryPalette.missed),
                Stat(value: hrs(tl.idleHours), label: "idle", color: HistoryPalette.missed),
                Stat(value: String(format: "%.1f", tl.idleSessions), label: "more sessions would fit"),
                Stat(value: hrs(tl.noDataHours), label: "not recorded", color: .secondary),
            ])
        }
    }

    private func dayChart(tl: History.DayTimeline, line: [History.LinePoint], top: Double, isToday: Bool, now: Date) -> some View {
        let resets = tl.windows.filter { $0.done && $0.reset > tl.day && $0.reset <= tl.day.addingTimeInterval(86400) }
        let yTicks: AxisMarkValues = style == .line ? .automatic(desiredCount: 5) : .automatic(desiredCount: 4)
        return Chart {
            shading(tl.slots, top: top)
            if style == .line { lineMarks(line, isToday: isToday) } else { barMarks(tl.slots) }
            resetMarks(resets)
            if isToday { RuleMark(x: .value("Now", now)).foregroundStyle(UsageStyle.red.opacity(0.6)) }
            dayHover(tl: tl, line: line, now: now)
        }
        .hoverX($hover)
        .chartXScale(domain: tl.day...tl.day.addingTimeInterval(86400))
        .chartXAxis {
            AxisMarks(values: .stride(by: .hour, count: 3)) { _ in
                AxisGridLine(); AxisValueLabel(format: .dateTime.hour())
            }
        }
        .chartYScale(domain: 0...top)
        .chartYAxis {
            AxisMarks(values: yTicks) { v in
                AxisGridLine(); AxisValueLabel { Text("\(v.as(Double.self).map { Int($0) } ?? 0)%") }
            }
        }
        .padding(.top, 14)
        .frame(height: 230)
    }

    /// What was going on at the hovered time: session %, whether a session was running, its reset.
    private func dayHover(tl: History.DayTimeline, line: [History.LinePoint], now: Date) -> some ChartContent {
        let h = hover.flatMap { $0 >= tl.day && $0 <= min(now, tl.day.addingTimeInterval(86400)) ? $0 : nil }
        let slot = h.flatMap { t in tl.slots.first { $0.start <= t && t < $0.end } }
        let win = h.flatMap { t in tl.windows.first { $0.start <= t && t < $0.reset } }
        var lines: [(String, Color)] = []
        if let slot {
            if slot.state == .noData {
                lines.append(("Not recorded (Mac asleep)", HistoryPalette.none))
            } else {
                if style == .line, let t = h, let p = line.last(where: { $0.ts <= t }), slot.state != .idle {
                    lines.append(("Session \(Int(p.percent))%", HistoryPalette.usage))
                }
                if slot.used > 0 { lines.append((String(format: "%.0f%% used this half hour", slot.used), HistoryPalette.usage)) }
                lines.append(slot.state == .active ? ("Session running", HistoryPalette.running) : ("Idle: no session", HistoryPalette.missed))
                if let w = win { lines.append(("Session resets \(w.reset.formatted(date: .omitted, time: .shortened))", .secondary)) }
            }
        }
        return hoverMark(h, title: h?.formatted(date: .omitted, time: .shortened) ?? "", lines: lines)
    }

    @ChartContentBuilder
    private func shading(_ slots: [History.Slot], top: Double) -> some ChartContent {
        ForEach(slots.filter { $0.state != .future }) { s in
            RectangleMark(xStart: .value("From", s.start), xEnd: .value("To", s.end),
                          yStart: .value("Base", 0), yEnd: .value("Top", top))
                .foregroundStyle(Self.shade(s.state))
        }
    }

    @ChartContentBuilder
    private func lineMarks(_ line: [History.LinePoint], isToday: Bool) -> some ChartContent {
        ForEach(line) { p in
            LineMark(x: .value("Time", p.ts), y: .value("Session %", p.percent), series: .value("Segment", p.segment))
                .foregroundStyle(HistoryPalette.usage)
                .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
        }
        if isToday, let last = line.last {
            PointMark(x: .value("Time", last.ts), y: .value("Session %", last.percent))
                .foregroundStyle(HistoryPalette.usage).symbolSize(36)
                .annotation(position: .top, spacing: 4) { Text("\(Int(last.percent))%").font(.caption.bold()) }
        }
    }

    @ChartContentBuilder
    private func barMarks(_ slots: [History.Slot]) -> some ChartContent {
        ForEach(slots.filter { $0.used > 0 }) { s in
            RectangleMark(xStart: .value("From", s.start.addingTimeInterval(90)), xEnd: .value("To", s.end.addingTimeInterval(-90)),
                          yStart: .value("Base", 0), yEnd: .value("Used", s.used))
                .foregroundStyle(HistoryPalette.usage)
                .cornerRadius(2)
        }
    }

    @ChartContentBuilder
    private func resetMarks(_ resets: [History.Window]) -> some ChartContent {
        ForEach(resets) { w in
            RuleMark(x: .value("Reset", w.reset))
                .foregroundStyle(Color.secondary.opacity(0.55))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                .annotation(position: .top, spacing: 2, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                    Text("\(Int(w.unused ?? 0))% unused").font(.caption2.weight(.medium))
                        .foregroundStyle((w.unused ?? 0) >= 20 ? HistoryPalette.missed : .secondary)
                }
        }
    }

    static func shade(_ s: History.SlotState) -> Color {
        switch s {
        case .active: return HistoryPalette.running.opacity(0.14)
        case .idle: return HistoryPalette.missed.opacity(0.24)
        case .noData: return HistoryPalette.none.opacity(0.09)
        case .future: return .clear
        }
    }
}

// MARK: sessions

/// How far back the 5-hour sessions chart looks, like a stock chart's 1D / 1W / 1M buttons.
enum SessionSpan: String, CaseIterable, Identifiable {
    case d1 = "1D", d2 = "2D", d3 = "3D", w1 = "1W", w2 = "2W", m1 = "1M", all = "All"
    var id: String { rawValue }
    var seconds: TimeInterval? {
        switch self {
        case .d1: return 86400
        case .d2: return 2 * 86400
        case .d3: return 3 * 86400
        case .w1: return 7 * 86400
        case .w2: return 14 * 86400
        case .m1: return 30 * 86400
        case .all: return nil
        }
    }
    var label: String {
        switch self {
        case .d1: return "last day"
        case .d2: return "last 2 days"
        case .d3: return "last 3 days"
        case .w1: return "last week"
        case .w2: return "last 2 weeks"
        case .m1: return "last month"
        case .all: return "all history"
        }
    }
}

struct SessionsCard: View {
    @EnvironmentObject var model: UsageModel
    let all: [History.Window]
    let style: ChartStyle
    @State private var hover: Date?
    @AppStorage("sessionsSpan") private var spanRaw = SessionSpan.w1.rawValue
    private var span: SessionSpan { SessionSpan(rawValue: spanRaw) ?? .w1 }

    /// Sessions that ended (or are running) inside the chosen span.
    private var wins: [History.Window] {
        guard let s = span.seconds else { return all }
        let from = model.now.addingTimeInterval(-s)
        return all.filter { $0.reset > from }
    }

    private var domain: ClosedRange<Date> {
        let now = model.now
        let start = span.seconds.map { now.addingTimeInterval(-$0) } ?? (all.map(\.start).min() ?? now.addingTimeInterval(-86400))
        let end = max(now, wins.map(\.reset).max() ?? now).addingTimeInterval((span.seconds ?? 30 * 86400) / 40)
        return start...end
    }

    /// Hour ticks for a few days, day ticks beyond.
    private var xAxis: some AxisContent {
        let s = span.seconds ?? .infinity
        let unit: Calendar.Component = s <= 3 * 86400 ? .hour : .day
        let count = s <= 86400 ? 3 : s <= 3 * 86400 ? 12 : s <= 7 * 86400 ? 1 : s <= 14 * 86400 ? 2 : 5
        return AxisMarks(values: .stride(by: unit, count: count)) { _ in
            AxisGridLine()
            if s <= 86400 {
                AxisValueLabel(format: .dateTime.hour())
            } else if s <= 3 * 86400 {
                AxisValueLabel(format: .dateTime.weekday(.abbreviated).hour())
            } else {
                AxisValueLabel(format: .dateTime.month(.abbreviated).day())
            }
        }
    }

    /// The session nearest the pointer: when it ran, its peak and what was left.
    private func sessionHover() -> some ChartContent {
        let w = hover.flatMap { t in wins.min { abs($0.reset.timeIntervalSince(t)) < abs($1.reset.timeIntervalSince(t)) } }
        var lines: [(String, Color)] = []
        if let w {
            lines.append(("Peak \(Int(w.peak))%", HistoryPalette.usage))
            if let u = w.unused { lines.append(("\(Int(u))% left unused", HistoryPalette.missed)) }
            else { lines.append(("Still running", HistoryPalette.running)) }
        }
        let title = w.map {
            "\($0.start.formatted(.dateTime.weekday(.abbreviated).hour().minute())) – \($0.reset.formatted(date: .omitted, time: .shortened))"
        } ?? ""
        return hoverMark(w?.reset, title: title, lines: lines)
    }

    var body: some View {
        let wins = self.wins
        let done = wins.filter(\.done)
        let avgPeak = average(done.map(\.peak))
        let barWidth: CGFloat = span == .d1 ? 22 : span == .d2 || span == .d3 ? 14 : 9
        Card("5-hour sessions",
             subtitle: "How full each session got before it reset. The amber gap above the line is capacity you didn't use.",
             summary: "\(span.rawValue): \(done.count) sessions · average peak \(pct(avgPeak)) · \(pct(average(done.compactMap(\.unused)))) left unused on average",
             accessory: {
                 Picker("", selection: $spanRaw) {
                     ForEach(SessionSpan.allCases) { Text($0.rawValue).tag($0.rawValue) }
                 }
                 .pickerStyle(.segmented).labelsHidden().frame(width: 300)
                 .help("How far back to show")
             }) {
            if wins.isEmpty { Text("No sessions yet").foregroundStyle(.secondary) } else {
                Chart {
                    if style == .line {
                        ForEach(done) { w in
                            AreaMark(x: .value("Reset", w.reset), yStart: .value("Peak", w.peak), yEnd: .value("Full", 100))
                                .foregroundStyle(HistoryPalette.missed.opacity(0.10))
                        }
                        ForEach(wins) { w in
                            LineMark(x: .value("Reset", w.reset), y: .value("Peak", w.peak))
                                .foregroundStyle(HistoryPalette.usage)
                                .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                            PointMark(x: .value("Reset", w.reset), y: .value("Peak", w.peak))
                                .foregroundStyle(w.done ? HistoryPalette.usage : HistoryPalette.usage.opacity(0.4))
                                .symbolSize(28)
                        }
                    } else {
                        if (span.seconds ?? .infinity) <= 3 * 86400 {
                            // Short spans: each session as a block across its real 5 hours.
                            ForEach(wins) { w in
                                let end = w.done ? w.reset : min(w.reset, model.now)
                                RectangleMark(xStart: .value("Start", w.start.addingTimeInterval(300)), xEnd: .value("End", end.addingTimeInterval(-300)),
                                              yStart: .value("Base", 0), yEnd: .value("Peak", w.peak))
                                    .foregroundStyle(HistoryPalette.usage).cornerRadius(2)
                                if let u = w.unused {
                                    RectangleMark(xStart: .value("Start", w.start.addingTimeInterval(300)), xEnd: .value("End", w.reset.addingTimeInterval(-300)),
                                                  yStart: .value("Peak", w.peak), yEnd: .value("Full", w.peak + u))
                                        .foregroundStyle(HistoryPalette.missed.opacity(0.35)).cornerRadius(2)
                                }
                            }
                        } else {
                        ForEach(wins) { w in
                            BarMark(x: .value("Reset", w.reset), y: .value("Peak", w.peak), width: .fixed(barWidth))
                                .foregroundStyle(HistoryPalette.usage).cornerRadius(2)
                            if let u = w.unused {
                                BarMark(x: .value("Reset", w.reset), y: .value("Unused", u), width: .fixed(barWidth))
                                    .foregroundStyle(HistoryPalette.missed.opacity(0.35)).cornerRadius(2)
                            }
                        }
                        }
                    }
                    if let a = avgPeak {
                        RuleMark(y: .value("Average", a))
                            .foregroundStyle(Color.secondary.opacity(0.7))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                            .annotation(position: .top, alignment: .leading, spacing: 2) {
                                Text("average \(Int(a.rounded()))%").font(.caption2.weight(.medium)).foregroundStyle(.secondary)
                            }
                    }
                    sessionHover()
                }
                .hoverX($hover)
                .chartXScale(domain: domain)
                .chartXAxis { xAxis }
                .chartYScale(domain: 0...100)
                .chartYAxis { AxisMarks(values: [0, 50, 100]) { v in AxisGridLine(); AxisValueLabel { Text("\(v.as(Int.self) ?? 0)%") } } }
                .frame(height: 190)
                Legend(items: [("Session peak", HistoryPalette.usage), ("Left unused", HistoryPalette.missed.opacity(0.35))])
                Divider().padding(.vertical, 2)
                StatRow(stats: [
                    Stat(value: "\(done.count)", label: "sessions, \(span.label)"),
                    Stat(value: pct(avgPeak), label: "average peak", color: HistoryPalette.usage),
                    Stat(value: pct(done.map(\.peak).max()), label: "fullest"),
                    Stat(value: pct(average(done.compactMap(\.unused))), label: "left unused, average", color: HistoryPalette.missed),
                ])
            }
        }
    }
}

// MARK: days

struct DaysCard: View {
    @EnvironmentObject var model: UsageModel
    let days: [History.Day]
    let style: ChartStyle
    @State private var hover: Date?
    @State private var earlierOpen = false

    /// Start of the current weekly-limit week (a day counts as this week if any of it is).
    private var weekStart: Date {
        model.snapshot?.weekly?.resetsAt.map { $0.addingTimeInterval(-7 * 86400) } ?? model.now.addingTimeInterval(-7 * 86400)
    }

    /// The day under the pointer: hours running, idle, sessions and average peak.
    private func dayHover() -> some ChartContent {
        let d = hover.flatMap { t in days.min { abs($0.date.addingTimeInterval(43200).timeIntervalSince(t)) < abs($1.date.addingTimeInterval(43200).timeIntervalSince(t)) } }
        var lines: [(String, Color)] = []
        if let d {
            lines.append((hrs(max(0, d.trackedHours - d.idleHours)) + " session running", HistoryPalette.running))
            lines.append((hrs(d.idleHours) + " idle", HistoryPalette.missed))
            lines.append(("\(d.windows) sessions, average peak \(pct(d.avgPeak))", HistoryPalette.usage))
            if d.trackedHours < 23.5 { lines.append((hrs(24 - d.trackedHours) + " not recorded", HistoryPalette.none)) }
        }
        return hoverMark(d.map { $0.date.addingTimeInterval(43200) },
                         title: d?.date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()) ?? "", lines: lines)
    }

    var body: some View {
        Card("Days", subtitle: "Hours with a session running versus idle hours you could have used. Each row shows the day hour by hour.",
             summary: days.last.map { "Today: \($0.windows) sessions, \(hrs($0.idleHours)) idle · this week: \(hrs(days.filter { $0.date.addingTimeInterval(86400) > weekStart }.reduce(0) { $0 + $1.idleHours })) idle" } ?? "No days yet") {
            if days.isEmpty { Text("No days yet").foregroundStyle(.secondary) } else {
                Chart {
                    ForEach(days) { d in
                        let active = max(0, d.trackedHours - d.idleHours)
                        if style == .line {
                            LineMark(x: .value("Day", d.date, unit: .day), y: .value("Hours", active), series: .value("Kind", "running"))
                                .foregroundStyle(HistoryPalette.running)
                                .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                            PointMark(x: .value("Day", d.date, unit: .day), y: .value("Hours", active))
                                .foregroundStyle(HistoryPalette.running).symbolSize(24)
                            LineMark(x: .value("Day", d.date, unit: .day), y: .value("Hours", d.idleHours), series: .value("Kind", "idle"))
                                .foregroundStyle(HistoryPalette.missed)
                                .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                            PointMark(x: .value("Day", d.date, unit: .day), y: .value("Hours", d.idleHours))
                                .foregroundStyle(HistoryPalette.missed).symbolSize(24)
                        } else {
                            BarMark(x: .value("Day", d.date, unit: .day), y: .value("Hours", active))
                                .foregroundStyle(HistoryPalette.running).cornerRadius(2)
                            BarMark(x: .value("Day", d.date, unit: .day), y: .value("Hours", d.idleHours))
                                .foregroundStyle(HistoryPalette.missed.opacity(0.6)).cornerRadius(2)
                        }
                    }
                    dayHover()
                }
                .hoverX($hover)
                .chartYAxis { AxisMarks(values: [0, 6, 12, 18, 24]) { v in AxisGridLine(); AxisValueLabel { Text("\(v.as(Int.self) ?? 0) h") } } }
                .chartYScale(domain: 0...24)
                .frame(height: 170)
                Legend(items: [("Session running", HistoryPalette.running), ("Idle (missed)", HistoryPalette.missed)])
                Divider().padding(.vertical, 4)
                let newest = Array(days.reversed())
                let thisWeek = newest.filter { $0.date.addingTimeInterval(86400) > weekStart }
                let earlier = newest.filter { $0.date.addingTimeInterval(86400) <= weekStart }
                Text("This weekly-limit week, since \(weekStart.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour()))")
                    .font(.caption).foregroundStyle(.secondary)
                DayList(days: thisWeek)
                if !earlier.isEmpty {
                    Foldable(title: "Earlier days (\(earlier.count))",
                             open: RenderHistory.showsOpen ? .constant(true) : $earlierOpen, indent: 0) {
                        DayList(days: earlier, showHeader: false)
                    }
                    .padding(.top, 4)
                }
            }
        }
    }
}

/// One row per day: date, a 24-hour strip (blue = used, green = session running, amber = idle,
/// grey = not recorded) and the day's numbers in aligned columns.
struct DayList: View {
    @EnvironmentObject var model: UsageModel
    let days: [History.Day]
    var showHeader = true

    private let dateW: CGFloat = 64, colW: CGFloat = 74, peakW: CGFloat = 110

    var body: some View {
        VStack(spacing: 0) {
            if showHeader { header }
            ForEach(Array(days.enumerated()), id: \.element.id) { i, d in
                row(d)
                    .padding(.vertical, 7)
                    .background(i % 2 == 1 ? Color.primary.opacity(0.03) : .clear, in: RoundedRectangle(cornerRadius: 6))
            }
        }
    }

    private var header: some View {
            HStack(spacing: 14) {
                Spacer().frame(width: dateW)
                GeometryReader { g in
                    ForEach([0, 6, 12, 18], id: \.self) { h in
                        Text(h == 0 ? "12a" : h == 12 ? "12p" : "\(h % 12)\(h < 12 ? "a" : "p")")
                            .font(.caption2).foregroundStyle(.secondary)
                            .position(x: g.size.width * CGFloat(h) / 24 + 9, y: 6)
                    }
                }
                .frame(height: 12)
                head("Sessions", colW); head("Avg peak", peakW); head("Idle", colW); head("Weekly", colW)
            }
            .padding(.bottom, 6)
    }

    private func head(_ s: String, _ w: CGFloat) -> some View {
        Text(s).font(.caption).foregroundStyle(.secondary).frame(width: w, alignment: .leading)
    }

    private func row(_ d: History.Day) -> some View {
        let cal = Calendar.current
        // Only that day's readings (plus a little before, for the first rise of the day).
        let from = d.date.addingTimeInterval(-6 * 3600), to = d.date.addingTimeInterval(86400)
        let rs = model.readings.filter { $0.ts >= from && $0.ts < to }
        let tl = History.timeline(day: d.date, slotMinutes: 60, readings: rs, windows: model.windows, now: model.now)
        let isToday = cal.isDateInToday(d.date)
        return HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                Text(isToday ? "Today" : d.date.formatted(.dateTime.weekday(.abbreviated)))
                    .font(.callout.weight(.semibold))
                Text(d.date.formatted(.dateTime.month(.abbreviated).day())).font(.caption).foregroundStyle(.secondary)
            }
            .frame(width: dateW, alignment: .leading)
            DayStrip(slots: tl.slots).frame(height: 18)
            Text("\(d.windows)").monospacedDigit().frame(width: colW, alignment: .leading)
            HStack(spacing: 6) {
                MiniBar(percent: d.avgPeak ?? 0).frame(width: 52)
                Text(pct(d.avgPeak)).monospacedDigit()
            }
            .frame(width: peakW, alignment: .leading)
            Text(hrs(d.idleHours)).monospacedDigit()
                .foregroundStyle(d.idleHours >= 5 ? HistoryPalette.missed : .primary)
                .frame(width: colW, alignment: .leading)
            Text(pct(d.weeklyEnd)).monospacedDigit().foregroundStyle(.secondary).frame(width: colW, alignment: .leading)
        }
        .font(.callout)
    }
}

/// 24 (or 48) small cells for one day. Hours where usage rose are blue, deeper the more was used.
struct DayStrip: View {
    let slots: [History.Slot]
    var body: some View {
        HStack(spacing: 1.5) {
            ForEach(slots) { s in
                RoundedRectangle(cornerRadius: 2.5).fill(color(s))
            }
        }
    }

    private func color(_ s: History.Slot) -> Color {
        switch s.state {
        case .active: return s.used > 0 ? HistoryPalette.usage.opacity(0.45 + min(1, s.used / 25) * 0.55) : HistoryPalette.running.opacity(0.45)
        case .idle: return HistoryPalette.missed.opacity(0.55)
        case .noData: return HistoryPalette.none.opacity(0.14)
        case .future: return HistoryPalette.none.opacity(0.05)
        }
    }
}

// MARK: models

func tokens(_ n: Double) -> String {
    n >= 1e9 ? String(format: "%.1fB", n / 1e9) : n >= 1e6 ? String(format: "%.1fM", n / 1e6)
        : n >= 1e3 ? String(format: "%.0fK", n / 1e3) : String(Int(n))
}

/// Tokens per model per day (line per model, or stacked bars), a row per day with the model split,
/// and the official weekly limit % used that day (all models, and per-model limits such as Fable).
struct ModelsCard: View {
    @EnvironmentObject var model: UsageModel
    let range: Int
    let style: ChartStyle
    @State private var hover: Date?

    static let palette: [Color] = [HistoryPalette.usage, .purple, .teal, .pink, .indigo, .brown, .mint]

    var body: some View {
        let cal = Calendar.current
        let cutoff = cal.startOfDay(for: model.now.addingTimeInterval(-Double(range - 1) * 86400))
        let days = ModelUsage.days(model.chats?.modelRows ?? []).filter { $0.date >= cutoff }
        let gains = ModelUsage.limitGains(readings: model.readings)
        let names = Self.order(days)
        Card("Models by day",
             subtitle: "Which models you used each day, by tokens (Claude Code exact; claude.ai chats estimated, by each chat's model). Right: how much of each weekly limit Anthropic tracks you used that day.",
             summary: days.last.map { d in "Latest day: \(tokens(d.total)) tokens · " + d.models.prefix(2).map { "\($0.name) \(Int(($0.tokens / max(1, d.total) * 100).rounded()))%" }.joined(separator: " · ") } ?? "No model data yet") {
            if days.isEmpty {
                Text("No model data yet. It fills in as chat tracking runs.").foregroundStyle(.secondary)
            } else {
                chart(days, names: names, gains: gains)
                Divider().padding(.vertical, 4)
                VStack(spacing: 0) {
                    ForEach(Array(days.reversed().enumerated()), id: \.element.id) { i, d in
                        row(d, names: names, gains: gains[d.date] ?? [:])
                            .padding(.vertical, 7)
                            .background(i % 2 == 1 ? Color.primary.opacity(0.03) : .clear, in: RoundedRectangle(cornerRadius: 6))
                    }
                }
            }
        }
    }

    /// Models by total use in the range (so colours stay put), "Unknown" last.
    static func order(_ days: [ModelUsage.Day]) -> [String] {
        var totals: [String: Double] = [:]
        for d in days { for m in d.models { totals[m.name, default: 0] += m.tokens } }
        return totals.sorted { ($0.key == "Unknown" ? 0 : 1, $0.value) > ($1.key == "Unknown" ? 0 : 1, $1.value) }.map(\.key)
    }

    static func color(_ name: String, in names: [String]) -> Color {
        if name == "Unknown" { return .gray }
        return palette[(names.firstIndex(of: name) ?? 0) % palette.count]
    }

    private func chart(_ days: [ModelUsage.Day], names: [String], gains: [Date: [String: Double]]) -> some View {
        Chart {
            ForEach(days) { d in
                ForEach(names, id: \.self) { n in
                    let t = (d.models.first { $0.name == n }?.tokens ?? 0) / 1e6
                    if style == .line {
                        LineMark(x: .value("Day", d.date, unit: .day), y: .value("Tokens (M)", t), series: .value("Model", n))
                            .foregroundStyle(by: .value("Model", n))
                            .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                        PointMark(x: .value("Day", d.date, unit: .day), y: .value("Tokens (M)", t))
                            .foregroundStyle(by: .value("Model", n)).symbolSize(22)
                    } else if t > 0 {
                        BarMark(x: .value("Day", d.date, unit: .day), y: .value("Tokens (M)", t))
                            .foregroundStyle(by: .value("Model", n)).cornerRadius(2)
                    }
                }
            }
            modelHover(days, names: names, gains: gains)
        }
        .chartForegroundStyleScale(domain: names, range: names.map { Self.color($0, in: names) })
        .chartYAxis { AxisMarks { v in AxisGridLine(); AxisValueLabel { Text("\(v.as(Double.self).map { String(format: "%g", $0) } ?? "")M") } } }
        .chartLegend(position: .bottom, alignment: .leading)
        .hoverX($hover)
        .frame(height: 200)
    }

    private func modelHover(_ days: [ModelUsage.Day], names: [String], gains: [Date: [String: Double]]) -> some ChartContent {
        let d = hover.flatMap { t in days.min { abs($0.date.addingTimeInterval(43200).timeIntervalSince(t)) < abs($1.date.addingTimeInterval(43200).timeIntervalSince(t)) } }
        var lines: [(String, Color)] = []
        if let d {
            for m in d.models {
                lines.append(("\(m.name): \(tokens(m.tokens)) (\(Int((m.tokens / max(1, d.total) * 100).rounded()))%)", Self.color(m.name, in: names)))
            }
            for (k, v) in (gains[d.date] ?? [:]).sorted(by: { $0.key < $1.key }) {
                lines.append(("\(k) weekly limit +\(Int(v.rounded()))%", .secondary))
            }
        }
        return hoverMark(d.map { $0.date.addingTimeInterval(43200) },
                         title: d?.date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()) ?? "", lines: lines)
    }

    private func row(_ d: ModelUsage.Day, names: [String], gains: [String: Double]) -> some View {
        let isToday = Calendar.current.isDateInToday(d.date)
        return HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                Text(isToday ? "Today" : d.date.formatted(.dateTime.weekday(.abbreviated))).font(.callout.weight(.semibold))
                Text(d.date.formatted(.dateTime.month(.abbreviated).day())).font(.caption).foregroundStyle(.secondary)
            }
            .frame(width: 64, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                GeometryReader { g in
                    HStack(spacing: 1.5) {
                        ForEach(d.models, id: \.name) { m in
                            RoundedRectangle(cornerRadius: 2.5).fill(Self.color(m.name, in: names))
                                .frame(width: max(2, g.size.width * m.tokens / max(1, d.total) - 1.5))
                        }
                    }
                }
                .frame(height: 10)
                Text(d.models.prefix(3).map { "\($0.name) \(Int(($0.tokens / max(1, d.total) * 100).rounded()))%" }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Text(tokens(d.total) + " tokens").monospacedDigit().frame(width: 100, alignment: .leading)
            Text(gains.isEmpty ? "–" : gains.sorted { $0.key < $1.key }.map { "\($0.key) +\(Int($0.value.rounded()))%" }.joined(separator: " · "))
                .font(.caption).foregroundStyle(.secondary).frame(width: 190, alignment: .leading)
        }
        .font(.callout)
    }
}

// MARK: weeks

struct WeeksCard: View {
    @EnvironmentObject var model: UsageModel
    let weeks: [History.Week]
    let style: ChartStyle
    @State private var hover: Date?

    /// The reading nearest the pointer: the weekly % on that day and which week it belongs to.
    private func weekHover() -> some ChartContent {
        let points = weeks.flatMap { w in w.trend.map { (week: w, ts: $0.0, value: $0.1) } }
        let p = hover.flatMap { t in points.min { abs($0.ts.timeIntervalSince(t)) < abs($1.ts.timeIntervalSince(t)) } }
        var lines: [(String, Color)] = []
        if let p {
            lines.append(("Weekly limit \(Int(p.value))% used", UsageStyle.color(for: p.value)))
            lines.append(("Week of \(p.week.start.formatted(.dateTime.month(.abbreviated).day())), resets \(p.week.reset.formatted(.dateTime.weekday(.abbreviated).hour()))", .secondary))
        }
        return hoverMark(p?.ts, title: p?.ts.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute()) ?? "", lines: lines)
    }

    var body: some View {
        let now = model.now
        let w = model.snapshot?.weekly
        let used = w?.effectivePercent(at: now)
        let pace = w.flatMap { model.pace(for: $0) }
        let budget = w.flatMap { Trends.dailyBudget(percent: $0.effectivePercent(at: now), resetsAt: $0.resetsAt, now: now) }
        let paceText = pace.map { p in
            p.hitsLimitAt.map { "100% \($0.formatted(.dateTime.weekday(.abbreviated).hour().minute()))" }
                ?? "~\(Int(min(100, p.projectedAtReset).rounded()))% at reset"
        }
        Card("Weekly limit", subtitle: "How your weekly limit filled up, one line per week. Steeper means a heavier week.",
             summary: [used.map { "\(pct($0)) used" }, paceText.map { "at this pace " + $0 },
                       budget.map { "\(Int($0.perDay.rounded()))% a day to spare" }].compactMap { $0 }.joined(separator: " · ")) {
            if let used {
                StatRow(stats: [
                    Stat(value: pct(used), label: "used so far", color: UsageStyle.color(for: used)),
                    Stat(value: paceText ?? "–", label: pace.map { "at this pace (\($0.basis))" } ?? "at this pace",
                         color: (pace?.hitsLimitAt != nil) ? UsageStyle.red : .primary),
                    Stat(value: budget.map { "\(Int($0.perDay.rounded()))% a day" } ?? "–",
                         label: budget.map { String(format: "to last the %.1f days until reset", $0.days) } ?? "until reset",
                         color: HistoryPalette.running),
                ])
                Divider().padding(.vertical, 2)
            }
            if weeks.isEmpty { Text("No weeks yet").foregroundStyle(.secondary) } else {
                Chart {
                    ForEach(weeks) { w in
                        ForEach(Array(w.trend.enumerated()), id: \.offset) { _, p in
                            if style == .line {
                                LineMark(x: .value("Day", p.0), y: .value("Weekly %", p.1), series: .value("Week", w.reset))
                                    .foregroundStyle(by: .value("Week", w.start.formatted(.dateTime.month(.abbreviated).day())))
                                    .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                                PointMark(x: .value("Day", p.0), y: .value("Weekly %", p.1))
                                    .foregroundStyle(by: .value("Week", w.start.formatted(.dateTime.month(.abbreviated).day())))
                                    .symbolSize(22)
                            } else {
                                BarMark(x: .value("Day", p.0, unit: .day), y: .value("Weekly %", p.1))
                                    .foregroundStyle(by: .value("Week", w.start.formatted(.dateTime.month(.abbreviated).day())))
                                    .cornerRadius(2)
                            }
                        }
                    }
                    weekHover()
                }
                .hoverX($hover)
                .chartYScale(domain: 0...100)
                .chartYAxis { AxisMarks(values: [0, 50, 100]) { v in AxisGridLine(); AxisValueLabel { Text("\(v.as(Int.self) ?? 0)%") } } }
                .chartLegend(position: .bottom, alignment: .leading)
                .chartXScale(range: .plotDimension(startPadding: 4, endPadding: 24))
                .frame(height: 170)
                Divider().padding(.vertical, 4)
                VStack(spacing: 10) {
                    ForEach(weeks.reversed()) { w in
                        HStack(spacing: 14) {
                            VStack(alignment: .leading, spacing: 0) {
                                Text("Week of \(w.start.formatted(.dateTime.month(.abbreviated).day()))").font(.callout.weight(.semibold))
                                Text("resets \(w.reset.formatted(.dateTime.weekday(.abbreviated).hour()))").font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(width: 130, alignment: .leading)
                            MiniBar(percent: w.weeklyPeak, color: UsageStyle.color(for: w.weeklyPeak))
                            Text(pct(w.weeklyPeak)).monospacedDigit().frame(width: 44, alignment: .trailing)
                            Text("\(w.windows) sessions").foregroundStyle(.secondary).frame(width: 90, alignment: .leading)
                            Text("avg peak \(pct(w.avgPeak))").foregroundStyle(.secondary).frame(width: 110, alignment: .leading)
                            Text("\(hrs(w.idleHours)) idle").foregroundStyle(HistoryPalette.missed).frame(width: 80, alignment: .leading)
                        }
                        .font(.callout)
                    }
                }
            }
        }
    }
}

// MARK: chats

struct TopChatsCard: View {
    @EnvironmentObject var model: UsageModel
    @State private var weekIndex = 0   // 0 = newest (the current week when there is one)
    @State private var filter = ChatFilter()
    @AppStorage("topChatsGrouped") private var grouped = false

    var body: some View {
        let current = model.currentWeek()
        let weeks = [current].compactMap { $0 } + (model.chats?.weeks ?? [])
        let i = min(weekIndex, max(0, weeks.count - 1))
        let isCurrent = current != nil && i == 0
        Card(isCurrent || weeks.isEmpty ? "Top chats this week" : "Top chats by week",
             subtitle: "Estimated use per chat, against both limits. Each rise in session % and in weekly % is split among the chats active at the time, by estimated tokens.",
             summary: summary(weeks.first),
             accessory: {
                 if !weeks.isEmpty {
                     WeekPicker(label: weekLabel(weeks[i], current: isCurrent),
                                older: i < weeks.count - 1 ? { weekIndex = i + 1 } : nil,
                                newer: i > 0 ? { weekIndex = i - 1 } : nil)
                 }
             }) {
            if let b = model.chats?.backfill {
                Label(b, systemImage: "clock.arrow.circlepath").font(.caption).foregroundStyle(.secondary)
            }
            let heavy = model.heavyChats
            if isCurrent && !heavy.isEmpty { HeavyChats(list: heavy) }
            HStack(spacing: 12) {
                TextField("Search chats or projects", text: $filter.text)
                    .textFieldStyle(.roundedBorder).frame(width: 240)
                Picker("", selection: $filter.source) {
                    Text("All").tag("all"); Text("Chat").tag("chat"); Text("Code").tag("code")
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 170)
                Toggle("Group by project", isOn: $grouped)
                Spacer()
            }
            if weeks.isEmpty || weeks[i].chats.isEmpty { Text("No tracked chats yet").foregroundStyle(.secondary) }
            if !weeks.isEmpty {
                WeekChats(week: weeks[i], current: isCurrent, hasPast: weeks.count > 1,
                          filter: ChatFilter(text: filter.text, source: filter.source, grouped: grouped))
            }
        }
    }

    private func summary(_ w: ChatWeeks.Week?) -> String {
        guard let w, let top = w.chats.first else { return "No tracked chats yet" }
        let heavy = model.heavyChats.count
        return "#1 \(top.title) · \(String(format: "%.1f%%", top.weekly)) of the week · \(w.chats.count + w.othersCount) chats"
            + (heavy > 0 ? " · ⚠︎ \(heavy) heavy" : "")
    }
}

struct ChatsBySessionCard: View {
    @EnvironmentObject var model: UsageModel
    let range: Int
    @State private var showAll = false

    var body: some View {
        let rows = model.chats?.rows ?? []
        let windows = Set(rows.map(\.window)).sorted(by: >)
        let shown = showAll ? Array(windows.prefix(range * 3)) : Array(windows.prefix(8))
        Card("Chats by session", subtitle: "Open a session to see which chats used it.",
             summary: windows.isEmpty ? "No sessions with tracked chats yet" : "\(windows.count) sessions with tracked chats in the last 8 days") {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(shown, id: \.self) { w in
                    let tot = ChatTracking.totals(rows, window: w)
                    DisclosureGroup {
                        ChatTable(totals: tot).padding(.top, 6)
                    } label: {
                        HStack {
                            Text("\(w.addingTimeInterval(-History.sessionLength).formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute())) – \(w.formatted(date: .omitted, time: .shortened))")
                            Spacer()
                            Text(String(format: "%.0f%% attributed", tot.reduce(0) { $0 + $1.percent }))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                if windows.count > 8 {
                    Button(showAll ? "Show fewer" : "Show all \(min(windows.count, range * 3)) sessions") { showAll.toggle() }
                        .buttonStyle(.link).padding(.top, 4)
                }
            }
        }
    }
}

private func weekLabel(_ w: ChatWeeks.Week, current: Bool) -> String {
    let f = Date.FormatStyle.dateTime.month(.abbreviated).day()
    let range = "\(w.start.formatted(f)) – \(w.reset.formatted(f))"
    return current ? "This week · " + range : range
}

/// ‹ week › stepper; a nil action disables that side.
struct WeekPicker: View {
    let label: String
    let older: (() -> Void)?
    let newer: (() -> Void)?
    var body: some View {
        HStack(spacing: 4) {
            Button { older?() } label: { Image(systemName: "chevron.left").frame(width: 22, height: 22) }
                .disabled(older == nil).help("Earlier week")
            Text(label).font(.callout.weight(.semibold)).monospacedDigit().frame(minWidth: 170)
            Button { newer?() } label: { Image(systemName: "chevron.right").frame(width: 22, height: 22) }
                .disabled(newer == nil).help("Later week")
        }
        .buttonStyle(.borderless)
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.12)))
    }
}

/// One week's table (Chat · Tokens · Session · Weekly limit · Type) and its totals line.
/// What the top chats table shows: a search (title or project), Chat/Code only, grouped by project.
struct ChatFilter: Equatable {
    var text = ""
    var source = "all"     // "all", "chat" or "code"
    var grouped = false
    var isActive: Bool { !text.trimmingCharacters(in: .whitespaces).isEmpty || source != "all" }
}

/// One week's table (Chat · Tokens · Session · Weekly limit · Type) and its totals line.
struct WeekChats: View {
    @EnvironmentObject var model: UsageModel
    let week: ChatWeeks.Week
    let current: Bool
    let hasPast: Bool
    var filter = ChatFilter()

    private func projectOf(_ c: ChatWeeks.Chat) -> String {
        ChatInsights.project(id: c.id, source: c.source, codeFolders: model.chats?.projects ?? [:],
                             chatProjects: model.chats?.chatProjects ?? [:])
    }

    var body: some View {
        let q = filter.text.trimmingCharacters(in: .whitespaces).lowercased()
        let matches = week.chats.filter { c in
            (filter.source == "all" || c.source == filter.source)
                && (q.isEmpty || c.title.lowercased().contains(q) || projectOf(c).lowercased().contains(q))
        }
        let shown = Array(matches.prefix(filter.isActive ? 60 : 15))
        let rest = week.chats.dropFirst(15)
        let top = max(0.1, shown.map(\.weekly).max() ?? 0.1)
        let heavy = current ? model.heavyIDs : []
        VStack(alignment: .leading, spacing: 12) {
            if !shown.isEmpty {
                VStack(spacing: 0) {
                    HStack(spacing: 12) {
                        Text("Chat").frame(maxWidth: .infinity, alignment: .leading)
                        Text("Tokens").frame(width: 96, alignment: .trailing)
                        Text("Session").frame(width: 64, alignment: .trailing)
                        Text("Weekly limit").frame(width: 144, alignment: .trailing)
                        Text("Type").frame(width: 56)
                    }
                    .font(.caption2.weight(.semibold)).textCase(.uppercase).tracking(0.5).foregroundStyle(.secondary)
                    .padding(.horizontal, 6).padding(.bottom, 6)
                    if filter.grouped {
                        let groups = Dictionary(grouping: shown, by: projectOf)
                            .sorted { ($0.value.reduce(0) { $0 + $1.weekly }, $0.key) > ($1.value.reduce(0) { $0 + $1.weekly }, $1.key) }
                        ForEach(groups, id: \.key) { g in
                            HStack(spacing: 12) {
                                Label(g.key, systemImage: "folder").font(.callout.weight(.semibold))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text("\(g.value.count) chats").font(.caption).foregroundStyle(.secondary).frame(width: 96, alignment: .trailing)
                                Text(String(format: "%.1f%%", g.value.reduce(0) { $0 + $1.session })).monospacedDigit().foregroundStyle(.secondary)
                                    .frame(width: 64, alignment: .trailing)
                                Text(String(format: "%.1f%%", g.value.reduce(0) { $0 + $1.weekly })).monospacedDigit().fontWeight(.semibold)
                                    .frame(width: 144, alignment: .trailing)
                                Spacer().frame(width: 56)
                            }
                            .padding(.horizontal, 6).padding(.top, 10).padding(.bottom, 4)
                            rows(g.value, top: top, heavy: heavy)
                        }
                    } else {
                        rows(shown, top: top, heavy: heavy)
                    }
                }
            } else if filter.isActive {
                Text("No chats match").foregroundStyle(.secondary)
            }
            if filter.isActive {
                Text(String(format: "%d of %d saved chats match · %.1f%% of the weekly limit · %.1f%% of session use",
                            matches.count, week.chats.count, matches.reduce(0) { $0 + $1.weekly }, matches.reduce(0) { $0 + $1.session }))
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                let shownSum = shown.reduce(0) { $0 + $1.weekly }
                let others = rest.reduce(0) { $0 + $1.weekly } + week.othersWeekly
                Text(String(format: "%@: %d%% of the weekly limit · these %d chats %.1f%% · other chats %.1f%% · no tracked chat %.1f%% (about %.1f sessions' worth: other devices, or while the Mac was asleep).",
                            current ? "This week so far" : "That week", Int(week.used.rounded()), shown.count, shownSum, others,
                            week.unattributedWeekly, week.unattributedSession / 100))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Text("The weekly % moves in whole steps, so its column is rougher than the session one. "
                 + (current ? (hasPast ? "Use ‹ to see past weeks." : "Past weeks appear here after each weekly reset.")
                    : (week.rebuilt == true
                       ? "Rebuilt afterwards from saved readings, the Claude Code logs still on the Mac, and your claude.ai chats read again."
                       : "Saved at that week's reset.")))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func rows(_ list: [ChatWeeks.Chat], top: Double, heavy: Set<String>) -> some View {
        ForEach(Array(list.enumerated()), id: \.element.id) { n, c in
            HStack(spacing: 12) {
                HStack(spacing: 6) {
                    if heavy.contains(c.id) {
                        Image(systemName: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(UsageStyle.amber)
                            .help("Heavy chat: its replies now cost several times what they did at the start. See Heavy chats above.")
                    }
                    ChatTitle(id: c.id, title: c.title, source: c.source)
                }
                Text(Int(c.tokens).formatted() + " tok").font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    .frame(width: 96, alignment: .trailing)
                Text(String(format: "%.1f%%", c.session)).monospacedDigit().foregroundStyle(.secondary)
                    .frame(width: 64, alignment: .trailing)
                HStack(spacing: 10) {
                    MiniBar(percent: c.weekly / top * 100)
                    Text(String(format: "%.1f%%", c.weekly)).monospacedDigit().fontWeight(.semibold).frame(width: 46, alignment: .trailing)
                }
                .frame(width: 144)
                SourcePill(source: c.source)
            }
            .font(.callout)
            .padding(.vertical, 5).padding(.horizontal, 6)
            .background(n % 2 == 1 ? Color.primary.opacity(0.03) : .clear, in: RoundedRectangle(cornerRadius: 6))
        }
    }
}

/// Chats active in the last day whose every reply re-reads a huge context, and what a fresh chat saves.
struct HeavyChats: View {
    let list: [ChatInsights.Heavy]
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Heavy chats in the last day", systemImage: "exclamationmark.triangle.fill")
                .font(.callout.weight(.semibold)).foregroundStyle(UsageStyle.amber)
            Text("These chats have grown: each reply now re-reads a much bigger conversation than when they started. A fresh chat with a short summary of where you are would cost about what these did at the start.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ForEach(list.prefix(5)) { h in
                HStack(spacing: 12) {
                    ChatTitle(id: h.id, title: h.title, source: h.source)
                    Text("~\(tokens(h.perReply)) tokens a reply · \(String(format: "%.0f", h.growth))× its start").monospacedDigit().foregroundStyle(.secondary).frame(width: 250, alignment: .trailing)
                    Text("fresh chat: \(Int((h.saving * 100).rounded()))% less").monospacedDigit().fontWeight(.semibold)
                        .foregroundStyle(HistoryPalette.running).frame(width: 150, alignment: .trailing)
                    SourcePill(source: h.source)
                }
                .font(.callout)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(UsageStyle.amber.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(UsageStyle.amber.opacity(0.35)))
    }
}

/// Chat title: a link to the claude.ai chat, plain text for Claude Code.
struct ChatTitle: View {
    let id: String
    let title: String
    let source: String
    var body: some View {
        Group {
            if source == "chat", let u = URL(string: "https://claude.ai/chat/\(id)") {
                Link(title, destination: u)
            } else {
                Text(title)
            }
        }
        .lineLimit(1).truncationMode(.tail)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SourcePill: View {
    let source: String
    var body: some View {
        Text(source == "chat" ? "Chat" : (source == "code" ? "Code" : "–"))
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(Capsule().fill(Color.secondary.opacity(0.14)))
            .frame(width: 56)
    }
}

struct ChatTable: View {
    let totals: [ChatTracking.Total]
    var body: some View {
        let top = max(1, totals.map(\.percent).max() ?? 1)
        VStack(spacing: 0) {
            ForEach(Array(totals.enumerated()), id: \.element.id) { i, t in
                HStack(spacing: 12) {
                    ChatTitle(id: t.id, title: t.title, source: t.source)
                    Text(Int(t.tokens).formatted() + " tok").font(.caption).monospacedDigit().foregroundStyle(.secondary)
                        .frame(width: 96, alignment: .trailing)
                    MiniBar(percent: t.percent / top * 100).frame(width: 80)
                    Text(String(format: "%.1f%%", t.percent)).monospacedDigit().frame(width: 52, alignment: .trailing)
                    SourcePill(source: t.source)
                }
                .font(.callout)
                .padding(.vertical, 5).padding(.horizontal, 6)
                .background(i % 2 == 1 ? Color.primary.opacity(0.03) : .clear, in: RoundedRectangle(cornerRadius: 6))
            }
        }
    }
}
