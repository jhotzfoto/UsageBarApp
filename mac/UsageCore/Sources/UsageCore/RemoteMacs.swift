import Foundation

/// Claude Code activity from your other Macs, shared through iCloud Drive by `helper/install-helper.sh`
/// (one `<Mac name>.json` per Mac: titles, project folders, message times, token counts, models).
public enum RemoteMacs {
    public struct Mac: Codable, Equatable {
        public let device: String
        public let updated: Double                          // unix time of the helper's last run
        public let sessions: [String: ChatTracking.CodeSession]
        public var updatedAt: Date { Date(timeIntervalSince1970: updated) }
    }

    /// Every shared file in `dir`, except this Mac's own (if the helper runs here too).
    public static func load(dir: URL, excluding device: String?) -> [Mac] {
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }.compactMap { f in
            guard let d = try? Data(contentsOf: f), let m = try? JSONDecoder().decode(Mac.self, from: d) else { return nil }
            return m.device == device ? nil : m
        }
        .sorted { $0.device < $1.device }
    }

    /// The store with the other Macs' Claude Code sessions added (titles marked with the Mac's name).
    /// A session this Mac already has is kept as it is.
    public static func merged(_ st: ChatTracking.Store, with macs: [Mac]) -> ChatTracking.Store {
        var out = st
        for m in macs {
            for (sid, s) in m.sessions where out.code[sid] == nil {
                var c = s
                let base = s.title ?? s.project.map { URL(fileURLWithPath: $0).lastPathComponent } ?? String(sid.prefix(8))
                c.title = "\(base) · \(m.device)"
                out.code[sid] = c
            }
        }
        return out
    }
}
