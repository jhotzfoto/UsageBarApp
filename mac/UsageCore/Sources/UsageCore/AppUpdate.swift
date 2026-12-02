import Foundation

/// Updating from the project folder in iCloud Drive: every Mac builds the same code, so the latest
/// version is whatever `mac/project.yml` says there, and `scripts/install-mac.sh` builds and installs it.
public enum AppUpdate {
    /// `MARKETING_VERSION: "0.14.2"` in project.yml, or nil if it isn't there.
    public static func version(inProjectYML text: String) -> String? {
        for line in text.split(separator: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            guard t.hasPrefix("MARKETING_VERSION:") else { continue }
            let v = t.dropFirst("MARKETING_VERSION:".count).trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
            return v.isEmpty ? nil : v
        }
        return nil
    }

    /// Compares dotted version numbers ("0.14.10" is newer than "0.14.9").
    public static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }

    /// A Terminal script (`.command`) that runs the installer and keeps the window open to show the result.
    public static func commandScript(installer: String) -> String {
        let q = "'" + installer.replacingOccurrences(of: "'", with: "'\\''") + "'"
        return """
        #!/bin/zsh
        echo "Updating UsageBarApp from the project folder in iCloud Drive…"
        echo
        if zsh \(q); then
          echo
          echo "Done: the new version is open. You can close this window."
        else
          echo
          echo "The update didn't finish (see above). Nothing was replaced if the build failed."
        fi
        """
    }
}
