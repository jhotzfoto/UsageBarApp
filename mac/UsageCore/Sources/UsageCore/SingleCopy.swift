import Foundation

/// Only one UsageBarApp should run at a time. Two copies (say one in ~/Applications and one in
/// /Applications) would both show in the menu bar and both write the same history files.
/// The history itself lives in ~/Library, not inside the app, so whichever copy runs sees all of it.
public enum SingleCopy {
    /// Where the app is meant to live: ~/Applications on Josh's Macs (the install scripts put it
    /// there), /Applications on anyone else's (the .dmg's drag-to-Applications).
    public static func expectedFolder(home: String, projectMac: Bool) -> String {
        projectMac ? (home as NSString).appendingPathComponent("Applications") : "/Applications"
    }

    /// Which of two copies to keep: the one in the expected folder; if neither or both are, the one
    /// already running (so a stray launch never stops the copy that was working).
    public static func keepRunningCopy(running: String, launching: String, home: String, projectMac: Bool) -> Bool {
        let folder = expectedFolder(home: home, projectMac: projectMac)
        let r = inFolder(running, folder), l = inFolder(launching, folder)
        return r || !l
    }

    /// Another copy counts only if it is a different app on disk: the install scripts stop the old
    /// process and open the new one at the same path, and that must never trip the guard.
    public static func isOtherCopy(_ other: String, mine: String) -> Bool {
        normalize(other) != normalize(mine)
    }

    /// "~/Applications/UsageBarApp.app" for paths in the home folder, for the message.
    public static func display(_ path: String, home: String) -> String {
        let p = normalize(path), h = normalize(home)
        return p.hasPrefix(h + "/") ? "~" + p.dropFirst(h.count) : p
    }

    static func inFolder(_ app: String, _ folder: String) -> Bool {
        (normalize(app) as NSString).deletingLastPathComponent == normalize(folder)
    }

    static func normalize(_ path: String) -> String {
        var p = (path as NSString).standardizingPath
        while p.count > 1 && p.hasSuffix("/") { p.removeLast() }
        return p
    }
}
