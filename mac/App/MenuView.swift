import SwiftUI
import UsageCore

/// The dropdown: limits (with pace), extra usage, planning, Anthropic's split by product, top chats
/// (estimated), Claude status, and actions. History opens right here as a large panel under the
/// menu bar (Back returns; "Open in window" keeps it open as its own window).
struct MenuView: View {
    @EnvironmentObject var model: UsageModel
    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var openWindow
    @ObservedObject private var updater = Updater.shared
    @State private var showHistory = false
    @State private var sessionChatsOpen = false   // both chat lists start folded, so the menu opens clean
    @State private var weekChatsOpen = false

    var body: some View {
        Group {
            if showHistory { historyPanel } else { summary }
        }
        .onDisappear {   // the menu opens on the summary, chat lists folded, next time
            showHistory = false
            sessionChatsOpen = false
            weekChatsOpen = false
        }
    }

    /// Clicking the orange chat-tracking note: open claude.ai, try again, or show the steps window.
    private func fixChatTracking(_ fix: ChatTrackingFix) {
        if fix.popup != nil {
            model.chatFixShown = fix
            NSApp.activate(ignoringOtherApps: true)
            openWindow(id: "chatfix")
        } else {
            ChromeOpener.perform(fix)
        }
        model.recheckChats()
    }

    private var historyPanel: some View {
        let height = min(860, (NSScreen.main?.visibleFrame.height ?? 900) - 60)
        return VStack(spacing: 0) {
            HStack {
                Button { showHistory = false } label: { Label("Back", systemImage: "chevron.left") }
                Spacer()
                Button {
                    showHistory = false
                    NSApp.activate(ignoringOtherApps: true)
                    openWindow(id: "history")
                } label: { Label("Open in window", systemImage: "macwindow") }
            }
            .buttonStyle(.borderless)
            .font(.callout)
            .padding(.horizontal, 16).padding(.vertical, 10)
            Divider()
            ScrollView { HistoryContent() }
                .background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(width: 940, height: height)
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let reason = model.staleReason {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Stale since \(model.snapshot.map { $0.fetchedAt == .distantPast ? "never" : $0.fetchedAt.formatted(date: .omitted, time: .shortened) } ?? "never")",
                          systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(UsageStyle.red).font(.callout.weight(.semibold))
                    Text(reason).font(.caption).foregroundStyle(.secondary)
                    if model.needsSignIn {
                        Button(UsageClient.claudePath == nil ? "Install Claude Code and sign in" : "Sign in") { UsageClient.openSignIn() }
                            .controlSize(.small).padding(.top, 2)
                    }
                }
                Divider()
            }
            if let st = model.status, !st.isOperational {
                Button { NSWorkspace.shared.open(URL(string: "https://status.anthropic.com")!) } label: {
                    Label(st.incidents.first?.name ?? st.description, systemImage: "bolt.horizontal.circle.fill")
                        .foregroundStyle(UsageStyle.amber).font(.callout)
                }
                .buttonStyle(.plain)
                Divider()
            }

            if let snap = model.snapshot, !snap.limits.isEmpty {
                ForEach(snap.limits) { l in
                    LimitRow(limit: l, now: model.now, dimmed: model.staleReason != nil, pace: model.pace(for: l))
                }
                if let ex = snap.extra { ExtraRow(extra: ex, sessionFull: (snap.session?.effectivePercent(at: model.now) ?? 0) >= 100) }
                let week = model.currentWeek(limit: model.topChats)
                if model.chatSummary != nil || week != nil { Divider() }
                if let c = model.chatSummary {
                    Foldable(title: "Top chats this session (est.)", open: $sessionChatsOpen) { TopChats(summary: c, heavy: model.heavyIDs, checking: model.recheckingChats, onFix: fixChatTracking) }
                }
                if let w = week {
                    Foldable(title: "Top chats this week (est.)", open: $weekChatsOpen) {
                        WeekTopChats(week: w, projects: model.chats?.projects ?? [:], topCount: model.topChats, heavy: model.heavyIDs)
                    }
                }
                Divider()
                VStack(alignment: .leading, spacing: 3) {
                    Text("Planning").font(.caption).foregroundStyle(.secondary)
                    Text(Forecast.nextSessionText(session: snap.session, windows: model.windows, now: model.now)).font(.callout)
                    if let w = snap.weekly, let plan = Forecast.weeklyPlan(w, now: model.now) { Text("Weekly: " + plan).font(.callout) }
                    if !snap.breakdown.isEmpty {
                        Text("This week by product: " + snap.breakdown.map { "\($0.name) \(Int($0.percent))%" }.joined(separator: " · "))
                            .font(.callout)
                    }
                }
            } else if !model.isFetching {
                Text("No reading yet").foregroundStyle(.secondary)
            }

            Divider()
            if updater.updateAvailable, let v = updater.latest {
                HStack {
                    Label("Update available: \(v)", systemImage: "arrow.down.circle.fill")
                        .font(.callout).foregroundStyle(Color.accentColor)
                    Spacer()
                    Button("Update") { updater.runUpdate() }.disabled(!updater.canInstall)
                        .help(Updater.isProjectMac ? "Opens Terminal and installs \(v) from the project folder in iCloud Drive"
                                                       : "Opens the download page for \(v) on GitHub")
                }
                Divider()
            }
            HStack {
                if let s = model.snapshot, s.fetchedAt != .distantPast {
                    Text("Updated \(s.fetchedAt.formatted(date: .omitted, time: .shortened))")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if model.isFetching { ProgressView().controlSize(.small) }
                Spacer()
                Button("Refresh") { Task { await model.refresh(minGap: 0) } }
                    .disabled(model.isFetching)
            }
            HStack {
                Button("History") { showHistory = true }
                Button("claude.ai usage") { NSWorkspace.shared.open(URL(string: "https://claude.ai/settings/usage")!) }
                Spacer()
                Button("About") { NSApp.activate(ignoringOtherApps: true); openWindow(id: "about") }
                Button("Settings…") { NSApp.activate(ignoringOtherApps: true); openSettings() }
                Button("Quit") { NSApp.terminate(nil) }
            }
            .buttonStyle(.borderless)
            .font(.callout)
        }
        .padding(14)
        .frame(width: 380)
        .task { await model.refresh(minGap: UsageModel.clickFetchGap) }
    }
}

struct Bar: View {
    let percent: Double
    let color: Color
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.2))
                Capsule().fill(color).frame(width: g.size.width * min(1, max(0, percent / 100)))
            }
        }
        .frame(height: 6)
    }
}

struct LimitRow: View {
    let limit: UsageLimit
    let now: Date
    let dimmed: Bool
    let pace: Forecast.Pace?

    var body: some View {
        let pct = limit.effectivePercent(at: now)
        let color = dimmed ? UsageStyle.dim : UsageStyle.color(for: pct)
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(limit.label)
                Spacer()
                Text("\(Int(pct))%").monospacedDigit().foregroundStyle(color).fontWeight(.semibold)
            }
            Bar(percent: pct, color: color)
            Text(limit.hasReset(at: now) ? "Reset; waiting for next update" : "Resets \(UsageStyle.resetText(limit.resetsAt, now: now))")
                .font(.caption).foregroundStyle(.secondary)
            if let p = pace, limit.key == "session" || limit.key == "weekly_all" {
                Text(Forecast.paceText(p, limit: limit, now: now))
                    .font(.caption).foregroundStyle(p.hitsLimitAt != nil && limit.percent < 100 ? UsageStyle.amber : .secondary)
            }
        }
    }
}

struct ExtraRow: View {
    let extra: ExtraUsage
    let sessionFull: Bool

    var body: some View {
        let color = UsageStyle.color(for: extra.percent)
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("Extra usage · monthly")
                Spacer()
                Text("\(Int(extra.percent))%").monospacedDigit().foregroundStyle(color).fontWeight(.semibold)
            }
            Bar(percent: extra.percent, color: color)
            Text(String(format: "$%.2f of $%.2f %@ used", extra.used, extra.limit, extra.currency)
                 + (extra.reached ? " · limit reached" : (sessionFull ? " · session full, using budget" : "")))
                .font(.caption).foregroundStyle(extra.reached ? UsageStyle.red : .secondary)
        }
    }
}

/// A section header that folds its content away: click the title or the chevron.
struct Foldable<Content: View>: View {
    let title: String
    @Binding var open: Bool
    var indent: CGFloat = 2
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button { open.toggle() } label: {
                HStack(spacing: 5) {
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .rotationEffect(.degrees(open ? 90 : 0))
                    Text(title).font(.caption)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.secondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open { content().padding(.leading, indent) }
        }
    }
}

/// Same layout as UsageBar 1.4.2: tracked vs logged with the token check, top chats, top-N total,
/// others and unattributed. The title lives on the `Foldable` around it.
struct TopChats: View {
    let summary: UsageModel.ChatSummary
    var heavy: Set<String> = []
    var checking = false
    var onFix: (ChatTrackingFix) -> Void = { _ in }

    /// Paused with nothing tracked: only the note shows (the empty lines would just be noise).
    private var pausedEmpty: Bool { summary.status != nil && summary.top.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let st = summary.status { ChatStatusNote(text: st, checking: checking, onFix: onFix) }
            if !pausedEmpty {
                Text(String(format: "Chats: %.2f%% tracked vs %d%% logged · token estimate: ", summary.tracked, Int(summary.logged))
                     + (summary.tokenEstimate.map { "\(Int($0.rounded()))%" } ?? "n/a"))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(summary.drift ? UsageStyle.amber : .secondary)
            }
            if summary.top.isEmpty && !pausedEmpty { Text("No tracked activity yet").font(.caption).foregroundStyle(.secondary) }
            ForEach(summary.top) { t in
                ChatLine(percent: t.percent, title: t.title, source: t.source, id: t.id, projects: summary.projects, heavy: heavy.contains(t.id))
            }
            if !summary.top.isEmpty {
                Text(String(format: "Top %d total: %.1f%%", summary.top.count, summary.top.reduce(0) { $0 + $1.percent }))
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            if summary.othersCount > 0 {
                Text(String(format: "%d others: %.1f%%", summary.othersCount, summary.othersPercent))
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            if summary.unattributed > 0 && !pausedEmpty {
                Text(String(format: "Unattributed: %.1f%%", summary.unattributed)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
    }
}

/// This weekly-limit week: each chat's estimated share of the weekly %, top N, others, unattributed.
struct WeekTopChats: View {
    let week: ChatWeeks.Week
    let projects: [String: String]
    let topCount: Int
    var heavy: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("\(Int(week.used.rounded()))% of weekly limit used · resets \(week.reset.formatted(.dateTime.weekday(.abbreviated).hour().minute()))")
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            if week.chats.isEmpty { Text("No tracked activity yet").font(.caption).foregroundStyle(.secondary) }
            ForEach(week.chats) { c in
                ChatLine(percent: c.weekly, title: c.title, source: c.source, id: c.id, projects: projects, heavy: heavy.contains(c.id))
            }
            if !week.chats.isEmpty {
                Text(String(format: "Top %d total: %.1f%%", week.chats.count, week.chats.reduce(0) { $0 + $1.weekly }))
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            if week.othersCount > 0 {
                Text(String(format: "%d others: %.1f%%", week.othersCount, week.othersWeekly))
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            if week.unattributedWeekly > 0 {
                Text(String(format: "Unattributed: %.1f%%", week.unattributedWeekly)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
    }
}

/// One clickable chat line: opens the claude.ai chat, or the Claude Code project folder.
struct ChatLine: View {
    let percent: Double
    let title: String
    let source: String
    let id: String
    let projects: [String: String]
    var heavy = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 6) {
                Text(String(format: "%5.1f%%", percent)).monospacedDigit().frame(width: 52, alignment: .trailing)
                if heavy {
                    Image(systemName: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(UsageStyle.amber)
                        .help("Heavy chat: its replies now cost several times what they did at the start. A fresh chat would use much less.")
                }
                Text(title + (source == "code" ? " (code)" : "")).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
            }
            .font(.callout)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func open() {
        if source == "code" {
            if let p = projects[id] { NSWorkspace.shared.open(URL(fileURLWithPath: p)) }
        } else {
            NSWorkspace.shared.open(URL(string: "https://claude.ai/chat/\(id)")!)
        }
    }
}
