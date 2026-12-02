import AppKit
import Foundation
import SwiftUI
import UsageCore

/// Checks for a newer version every 30 minutes.
/// - Josh's Macs (the project folder is in iCloud Drive): "latest" is what mac/project.yml says there, and
///   Update runs the installer in Terminal.
/// - Anyone else's Mac (installed from the .dmg): "latest" is the newest GitHub Release, and Update opens
///   its download page.
@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()
    static let root = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs/01_ClaudeCoWork/Workspace/03_Projects/UsageBarApp")
    static var installer: URL { root.appendingPathComponent("scripts/update-mac.sh") }
    /// One of Josh's Macs: the project folder is here. Otherwise updates come from GitHub Releases.
    static var isProjectMac: Bool { FileManager.default.fileExists(atPath: root.path) }
    /// This Mac can build from source (Xcode and xcodegen); otherwise updates use the ready-built copy.
    static var canBuild: Bool {
        let fm = FileManager.default
        return fm.fileExists(atPath: "/Applications/Xcode.app")
            && (fm.fileExists(atPath: "/opt/homebrew/bin/xcodegen") || fm.fileExists(atPath: "/usr/local/bin/xcodegen"))
    }

    @Published private(set) var latest: String?
    @Published private(set) var checkedAt: Date?
    private var timer: Timer?

    var installed: String { AboutView.version }
    var updateAvailable: Bool { latest.map { AppUpdate.isNewer($0, than: installed) } ?? false }
    var canInstall: Bool { !Self.isProjectMac || FileManager.default.fileExists(atPath: Self.installer.path) }

    private init() {
        check()
        timer = Timer.scheduledTimer(withTimeInterval: 1800, repeats: true) { _ in Task { @MainActor in Updater.shared.check() } }
    }

    func check() {
        guard Self.isProjectMac else { return checkGitHub() }
        let yml = Self.root.appendingPathComponent("mac/project.yml")
        let built = Self.root.appendingPathComponent("dist/version.txt")
        let canBuild = Self.canBuild
        Task.detached(priority: .utility) {
            // A Mac that builds compares with the source; one without Xcode with the ready-built copy.
            let v = canBuild
                ? (try? String(contentsOf: yml, encoding: .utf8)).flatMap(AppUpdate.version(inProjectYML:))
                : (try? String(contentsOf: built, encoding: .utf8)).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
            await MainActor.run {
                self.latest = v
                self.checkedAt = Date()
            }
        }
    }

    /// The newest GitHub Release (one small request every 30 minutes; GitHub allows 60 an hour).
    private func checkGitHub() {
        var req = URLRequest(url: AppUpdate.latestReleaseAPI, timeoutInterval: 20)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("UsageBarApp/\(installed)", forHTTPHeaderField: "User-Agent")
        Task.detached(priority: .utility) {
            let data = try? await URLSession.shared.data(for: req).0
            let v = data.flatMap(AppUpdate.version(inReleaseJSON:))
            await MainActor.run {
                if v != nil { self.latest = v }   // keep the last answer if GitHub can't be reached
                self.checkedAt = Date()
            }
        }
    }

    /// Writes a small Terminal script next to the app's data and opens it: Terminal builds and installs
    /// the latest version, which quits and reopens this app.
    func runUpdate() {
        guard Self.isProjectMac else {
            NSWorkspace.shared.open(AppUpdate.downloadPage)
            return
        }
        let url = UsageModel.dataDir.appendingPathComponent("Update UsageBarApp.command")
        do {
            try FileManager.default.createDirectory(at: UsageModel.dataDir, withIntermediateDirectories: true)
            try AppUpdate.commandScript(installer: Self.installer.path).write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
            NSWorkspace.shared.open(url)
        } catch {
            NSSound.beep()
        }
    }
}

/// "Update to 0.14.2" / "Reinstall 0.14.1", with the check's result underneath.
struct UpdateRow: View {
    @ObservedObject var updater = Updater.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                if updater.updateAvailable, let v = updater.latest {
                    Label("Version \(v) is available (you have \(updater.installed))", systemImage: "arrow.down.circle.fill")
                        .foregroundStyle(Color.accentColor)
                } else {
                    Label("Up to date (\(updater.installed))", systemImage: "checkmark.circle")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Check") { updater.check() }
                Button(updater.updateAvailable ? "Update now" : (Updater.isProjectMac ? "Reinstall" : "Download page")) { updater.runUpdate() }
                    .disabled(!updater.canInstall)
            }
            Text(!Updater.isProjectMac
                 ? "Update opens the download page on GitHub. Open the new .dmg and drag UsageBarApp onto Applications, then choose Replace. Your settings and history stay."
                 : updater.canInstall
                 ? (Updater.canBuild
                    ? "Opens Terminal and builds the latest code from the project folder in iCloud Drive. The app quits and reopens; your settings and history stay."
                    : "Opens Terminal and installs the ready-built copy from the project folder in iCloud Drive (no Xcode needed). The app quits and reopens; your settings and history stay.")
                 : "The project folder isn't on this Mac yet (iCloud Drive › 01_ClaudeCoWork › Workspace › 03_Projects › UsageBarApp).")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}
