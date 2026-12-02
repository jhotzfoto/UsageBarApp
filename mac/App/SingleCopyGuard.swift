import AppKit
import UsageCore

/// At launch, makes sure only one UsageBarApp runs. If another copy of the app (a different .app on
/// disk, for example one in /Applications and one in ~/Applications) is already running, it says so
/// and keeps one: the copy in the usual place (see SingleCopy). History is shared, so nothing is lost.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !RenderHistory.active else { return }
        SingleCopyGuard.check()
    }
}

@MainActor
enum SingleCopyGuard {
    static func check() {
        let me = Bundle.main.bundleURL.path
        let myPID = ProcessInfo.processInfo.processIdentifier
        guard let id = Bundle.main.bundleIdentifier,
              let other = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: {
                  $0.processIdentifier != myPID && !$0.isTerminated
                      && SingleCopy.isOtherCopy($0.bundleURL?.path ?? "", mine: me)
              }),
              let otherPath = other.bundleURL?.path
        else { return }

        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let keepOther = SingleCopy.keepRunningCopy(running: otherPath, launching: me, home: home,
                                                   projectMac: Updater.isProjectMac)
        let there = SingleCopy.display(otherPath, home: home), here = SingleCopy.display(me, home: home)
        let alert = NSAlert()
        alert.messageText = "UsageBarApp is already running"
        let safe = "Your history is safe either way: it's kept in your Library folder, and every copy uses the same one."
        if keepOther {
            alert.informativeText = "The copy in \(there) is already running, so this copy (\(here)) will close.\n\n\(safe)"
            alert.addButton(withTitle: "OK")
            alert.addButton(withTitle: "Use This Copy Instead")
        } else {
            alert.informativeText = "Another copy is running from \(there). This copy (\(here)) is in the usual place, so it will take over and the other one will quit.\n\n\(safe)"
            alert.addButton(withTitle: "Use This Copy")
            alert.addButton(withTitle: "Keep the Other One")
        }
        NSApp.activate()
        let first = alert.runModal() == .alertFirstButtonReturn
        if first == keepOther {
            NSApp.terminate(nil)
        } else {
            quit(other)
        }
    }

    /// Asks the other copy to quit, and forces it after a few seconds if it hasn't.
    private static func quit(_ app: NSRunningApplication) {
        app.terminate()
        let deadline = Date().addingTimeInterval(5)
        while !app.isTerminated && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        if !app.isTerminated { app.forceTerminate() }
    }
}
