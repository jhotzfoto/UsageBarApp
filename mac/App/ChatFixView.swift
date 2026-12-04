import AppKit
import SwiftUI
import UsageCore

/// Opens Chrome, claude.ai in Chrome, and the pages the steps window points to.
enum ChromeOpener {
    static var chromeURL: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome") }

    /// claude.ai in Chrome (starts Chrome if needed); in the default browser if Chrome isn't installed.
    static func openClaude() {
        let url = URL(string: ChatTrackingFix.claudeURL)!
        guard let chrome = chromeURL else { NSWorkspace.shared.open(url); return }
        NSWorkspace.shared.open([url], withApplicationAt: chrome, configuration: NSWorkspace.OpenConfiguration())
    }

    /// Brings Chrome to the front (starts it if needed).
    static func openChrome() {
        guard let chrome = chromeURL else { return }
        NSWorkspace.shared.openApplication(at: chrome, configuration: NSWorkspace.OpenConfiguration())
    }

    /// The main button of a fix's steps window.
    static func perform(_ fix: ChatTrackingFix) {
        switch fix {
        case .chromeSetting: openChrome()
        case .automation: NSWorkspace.shared.open(URL(string: ChatTrackingFix.automationSettingsURL)!)
        case .getChrome: NSWorkspace.shared.open(URL(string: ChatTrackingFix.getChromeURL)!)
        case .openClaude: openClaude()
        case .retry: break
        }
    }
}

/// The small floating window with the numbered steps for fixing a paused chat tracker. It stays on top
/// while you follow the steps in Chrome or System Settings, rechecks every 10 seconds, and shows a tick
/// once chats are being read again.
struct ChatFixView: View {
    @EnvironmentObject var model: UsageModel
    @Environment(\.dismissWindow) private var dismissWindow
    /// Screenshot mode only (`--render-chatfix`): show this fix, or the tick when `.retry`.
    var preview: ChatTrackingFix? = nil

    /// The fix to show: the current problem if it has steps (one fix can uncover the next), else the
    /// one that was clicked.
    private var fix: ChatTrackingFix {
        if let preview { return preview }
        if let now = model.chatFix, now.popup != nil { return now }
        return model.chatFixShown ?? .chromeSetting
    }

    private var fixed: Bool {
        if let preview { return preview == .retry }
        return model.chats != nil && model.chatFix == nil && model.chromeTracking
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if fixed { done } else if let p = fix.popup { steps(p) }
        }
        .padding(22)
        .frame(width: 440, alignment: .leading)
    }

    private var done: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Chat tracking works again", systemImage: "checkmark.circle.fill")
                .font(.title3.weight(.semibold))
                .foregroundStyle(UsageStyle.green)
            Text("Top chats will fill in over the next few minutes. You can close this window.")
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Done") { dismissWindow(id: "chatfix") }.keyboardShortcut(.defaultAction)
            }
        }
    }

    private func steps(_ p: ChatTrackingFix.Popup) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(p.title).font(.title3.weight(.semibold))
            Text(p.intro).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(p.steps.enumerated()), id: \.offset) { i, step in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text("\(i + 1)")
                            .font(.callout.weight(.bold).monospacedDigit())
                            .frame(width: 22, height: 22)
                            .background(Circle().fill(Color.accentColor.opacity(0.18)))
                        Text(step).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            checking
            HStack {
                Button("Turn Off Chat Tracking") {
                    model.turnOffChatTracking()
                    dismissWindow(id: "chatfix")
                }
                .help("Stops reading claude.ai in Chrome. Turn it back on any time in Settings.")
                Spacer()
                Button("Cancel") { dismissWindow(id: "chatfix") }.keyboardShortcut(.cancelAction)
                Button(p.action) {
                    ChromeOpener.perform(fix)
                    model.recheckChats()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
    }

    /// The live "is it fixed yet" line.
    @ViewBuilder private var checking: some View {
        if model.recheckingChats {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Checking every 10 seconds. A tick shows here when it works.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        } else {
            HStack(spacing: 8) {
                Text("Not working yet.").font(.callout).foregroundStyle(.secondary)
                Button("Check Again") { model.recheckChats() }.controlSize(.small)
            }
        }
        // A different problem showed up that needs no steps (for example claude.ai isn't open).
        if preview == nil, let now = model.chatFix, now.popup == nil, let st = model.chats?.status {
            Button { ChromeOpener.perform(now); model.recheckChats() } label: {
                Text(st).font(.callout).foregroundStyle(UsageStyle.amber).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .buttonStyle(.plain)
            .help(now.hint)
        }
    }
}

/// The orange chat-tracking note in the menu. When there's something to fix, the note itself is the
/// button: it wraps instead of being cut off and shows a pointing hand.
struct ChatStatusNote: View {
    let text: String
    let checking: Bool
    let onFix: (ChatTrackingFix) -> Void

    var body: some View {
        if let fix = ChatTrackingFix.kind(for: text) {
            Button { onFix(fix) } label: {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(text).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    if checking { ProgressView().controlSize(.mini) } else { Image(systemName: "chevron.right.circle") }
                }
                .font(.caption)
                .foregroundStyle(UsageStyle.amber)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(fix.hint)
            .onHover { inside in if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() } }
        } else {
            Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// `UsageBarApp --render-chatfix <path>`: writes PNGs of each steps window, the tick, and the menu notes
/// (for checking the wording; nothing is fetched or written).
enum RenderChatFix {
    @MainActor static func run(path: String) {
        let model = UsageModel()
        NSApp.appearance = NSAppearance(named: .aqua)
        func save<V: View>(_ v: V, _ name: String) {
            let r = ImageRenderer(content: v.background(Color(nsColor: .windowBackgroundColor)).environment(\.colorScheme, .light))
            r.scale = 1.5
            if let tiff = r.nsImage?.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
               let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: "\(path)-\(name).png"))
            }
        }
        for f in [ChatTrackingFix.chromeSetting, .automation, .getChrome, .retry] {
            save(ChatFixView(preview: f).environmentObject(model), f == .retry ? "done" : f.rawValue)
        }
        let notes = VStack(alignment: .leading, spacing: 8) {
            ForEach([ChatTracking.pausedNoTab, ChatTracking.pausedJSOff, ChatTracking.pausedAutomation,
                     ChatTracking.pausedNoChrome, "Chat tracking paused: claude.ai didn't answer in time",
                     ChatTracking.trackingOff], id: \.self) { ChatStatusNote(text: $0, checking: false, onFix: { _ in }) }
        }.padding(14).frame(width: 340, alignment: .leading)
        save(notes, "notes")
        exit(0)
    }
}
