import Foundation

/// What clicking the orange "Chat tracking paused" note does, for each reason it can be paused.
/// The app never changes Chrome's or macOS's settings itself: it opens the right place and shows the
/// steps, then rechecks until the note clears.
public enum ChatTrackingFix: String, Equatable, CaseIterable {
    /// Chrome is closed or has no claude.ai tab: the click opens claude.ai in Chrome (no pop-up).
    case openClaude
    /// Chrome > View > Developer > Allow JavaScript from Apple Events is off.
    case chromeSetting
    /// macOS hasn't let UsageBarApp control Chrome (Privacy & Security > Automation).
    case automation
    /// Google Chrome isn't on this Mac.
    case getChrome
    /// claude.ai or Chrome didn't answer, or answered with an error: the click tries again now.
    case retry

    /// The fix for a chat-tracking status line, or nil when there's nothing to fix (no status, or
    /// tracking was turned off in Settings on purpose).
    public static func kind(for status: String?) -> ChatTrackingFix? {
        guard let s = status, !s.isEmpty else { return nil }
        switch s {
        case ChatTracking.pausedNoTab: return .openClaude
        case ChatTracking.pausedJSOff: return .chromeSetting
        case ChatTracking.pausedAutomation: return .automation
        case ChatTracking.pausedNoChrome: return .getChrome
        case ChatTracking.trackingOff: return nil
        default: return s.hasPrefix("Chat tracking paused") ? .retry : nil
        }
    }

    /// A step-by-step pop-up, for the fixes that need you to do something outside UsageBarApp.
    public struct Popup: Equatable {
        public let title: String
        public let intro: String
        public let steps: [String]
        /// The main button (opens the place where the step happens).
        public let action: String
    }

    public var popup: Popup? {
        switch self {
        case .chromeSetting:
            return Popup(
                title: "Turn on one Chrome setting (once)",
                intro: "Top chats reads your claude.ai chat list from Chrome. Chrome needs one setting turned on to allow that.",
                steps: ["Click Open Chrome below.",
                        "In the menu bar at the top of the screen, click View, then Developer.",
                        "Click Allow JavaScript from Apple Events, so it has a tick next to it."],
                action: "Open Chrome")
        case .automation:
            return Popup(
                title: "Let UsageBarApp read Chrome",
                intro: "macOS is blocking UsageBarApp from reading your claude.ai tab in Chrome.",
                steps: ["Click Open Settings below.",
                        "Find UsageBarApp in the list.",
                        "Turn on Google Chrome under it."],
                action: "Open Settings")
        case .getChrome:
            return Popup(
                title: "Top chats needs Google Chrome",
                intro: "UsageBarApp reads your claude.ai chats from a claude.ai tab in Google Chrome, which isn't on this Mac.",
                steps: ["Click Get Chrome below and install it.",
                        "Open claude.ai in Chrome and sign in.",
                        "Come back here. Top chats starts on its own."],
                action: "Get Chrome")
        case .openClaude, .retry:
            return nil
        }
    }

    /// Hover text on the orange note.
    public var hint: String {
        switch self {
        case .openClaude: return "Click to open claude.ai in Chrome"
        case .chromeSetting, .automation, .getChrome: return "Click for the steps to fix this"
        case .retry: return "Click to try again now"
        }
    }

    /// After a click, check again this often, for this long (or until the note clears).
    public static let recheckEvery: TimeInterval = 10
    public static let recheckFor: TimeInterval = 120

    /// Deep link to System Settings > Privacy & Security > Automation.
    public static let automationSettingsURL = "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation"
    public static let getChromeURL = "https://www.google.com/chrome/"
    public static let claudeURL = "https://claude.ai/"
}
