import AppKit
import ServiceManagement
import SwiftUI
import UsageCore

@main
struct UsageBarAppMain: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate   // one copy at a time
    @StateObject private var model = UsageModel()

    init() {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--render-history"), i + 1 < args.count {
            RenderHistory.active = true
            RenderHistory.folded = args.contains("--folded")
            RenderHistory.run(path: args[i + 1], style: args.contains("--bars") ? .bars : (args.contains("--line") ? .line : nil))
            return
        }
        if let i = args.firstIndex(of: "--render-chatfix"), i + 1 < args.count {
            RenderHistory.active = true   // no polling
            let path = args[i + 1]
            Task { @MainActor in RenderChatFix.run(path: path) }
            return
        }
        MenuBarPosition.restore()   // before the menu bar item is created
    }

    var body: some Scene {
        MenuBarExtra {
            MenuView()
                .environmentObject(model)
                .environmentObject(model.alerts)
        } label: {
            MenuBarLabel(model: model)
        }
        .menuBarExtraStyle(.window)

        Window("Claude usage history", id: "history") {
            HistoryView()
                .environmentObject(model)
        }
        .defaultSize(width: 820, height: 760)

        // Steps for fixing paused chat tracking; floats so it stays visible over Chrome and Settings.
        Window("Fix chat tracking", id: "chatfix") {
            ChatFixView()
                .environmentObject(model)
        }
        .windowResizability(.contentSize)
        .windowLevel(.floating)
        .restorationBehavior(.disabled)

        Window("About UsageBarApp", id: "about") {
            AboutView()
        }
        .windowResizability(.contentSize)

        Settings {
            SettingsView()
                .environmentObject(model)
                .environmentObject(model.alerts)
        }
    }
}

/// Colored menu bar text ("S 64% 2h14m · W 33% · E 94%"). Menu bar text is normally drawn as a
/// monochrome template, so it's rendered to a non-template image to keep the exact colors.
struct MenuBarLabel: View {
    @ObservedObject var model: UsageModel

    var body: some View {
        Image(nsImage: render())
            .onAppear { if !RenderHistory.active { model.start() } }
    }

    private func render() -> NSImage {
        let now = model.now
        // (label, text, percent) for each part the user left switched on.
        var parts: [(label: String, text: String, pct: Double)] = []
        if model.mbSession, let s = model.snapshot?.session {
            let p = s.effectivePercent(at: now)
            var t = "S \(Int(p))%"
            if model.mbCountdown, let r = s.resetsAt, r > now, s.percent > 0 { t += " " + UsageStyle.shortCountdown(r.timeIntervalSince(now)) }
            parts.append(("S", t, p))
        }
        if model.mbWeekly, let w = model.snapshot?.weekly,
           model.showsWeekly(w, now: now) {
            let p = w.effectivePercent(at: now)
            parts.append(("W", "W \(Int(p))%", p))
        }
        if model.mbExtra, let ex = model.snapshot?.extra, ex.used > 0 || ex.reached { parts.append(("E", "E \(Int(ex.percent))%", ex.percent)) }
        let highest = parts.map(\.pct).max() ?? 0
        // Nothing to show because of the user's own choices is not the same as having no reading.
        let noData = model.snapshot == nil
        let dimmed = model.staleReason != nil || noData
        func color(_ pct: Double) -> Color { dimmed ? UsageStyle.dim : UsageStyle.color(for: pct) }
        let mono = !model.mbColored

        let content = HStack(spacing: 3) {
            if model.menuBarIcon || parts.isEmpty && !noData { Image(systemName: "gauge.with.dots.needle.67percent") }
            if parts.isEmpty {
                if noData { Text("Claude ?") }
            } else if model.mbStyle == "compact" {
                Text("\(Int(highest))%")
            } else if model.mbStyle == "bars" {
                HStack(spacing: 6) {
                    ForEach(parts.indices, id: \.self) { i in
                        HStack(spacing: 2) {
                            Text(parts[i].label)
                            ZStack(alignment: .leading) {
                                Capsule().fill(.secondary.opacity(0.35)).frame(width: 22, height: 5)
                                Capsule().fill(mono ? Color.primary : color(parts[i].pct))
                                    .frame(width: 22 * min(max(parts[i].pct, 0), 100) / 100, height: 5)
                            }
                        }
                    }
                }
            } else {
                Text(parts.map(\.text).joined(separator: " · "))
            }
        }
        .font(.system(size: 13, weight: .medium).monospacedDigit())
        .foregroundStyle(mono ? Color.black : color(highest))
        .padding(.horizontal, 1)

        let renderer = ImageRenderer(content: content)
        renderer.scale = NSScreen.main?.backingScaleFactor ?? 2
        let img = renderer.nsImage ?? NSImage()
        // Monochrome: a template image, so macOS draws it white or black to match the menu bar.
        img.isTemplate = mono
        return img
    }
}

/// Keeps the menu bar item where you put it. macOS saves its position in this app's settings; a
/// reset (or a menu bar manager such as Ice treating it as new after an update) can drop it into a
/// hidden section. The app backs the position up every minute while it's visible, and at launch
/// puts back a missing position and turns the item back on if it was removed.
enum MenuBarPosition {
    static let positionKey = "NSStatusItem Preferred Position Item-0"
    static let visibleKey = "NSStatusItem Visible Item-0"
    static let backupKey = "menuBarPositionBackup"

    static func restore() {
        let d = UserDefaults.standard
        if d.object(forKey: positionKey) == nil, let saved = d.object(forKey: backupKey) as? Double {
            d.set(saved, forKey: positionKey)
        }
        if d.object(forKey: visibleKey) as? Bool == false { d.set(true, forKey: visibleKey) }
    }

    static func save() {
        let d = UserDefaults.standard
        if let p = d.object(forKey: positionKey) as? Double, d.object(forKey: visibleKey) as? Bool != false {
            d.set(p, forKey: backupKey)
        }
    }
}

/// Launch at login through the system's Login Items (user-controlled toggle, off by default).
enum LaunchAtLogin {
    static var isOn: Bool { SMAppService.mainApp.status == .enabled }
    /// Returns why it didn't work, if it didn't (shown in Settings instead of failing silently).
    static func set(_ on: Bool) -> String? {
        do {
            try on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
        } catch {
            return error.localizedDescription
        }
        if on && SMAppService.mainApp.status == .requiresApproval {
            return "Allow UsageBarApp in System Settings > General > Login Items."
        }
        return nil
    }
}
