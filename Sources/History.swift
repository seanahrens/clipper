import AppKit

/// Save history: timestamped copies of each document, kept in
/// ~/Library/Application Support/Applicata/History/<file name> (<id>)/.
/// It lives apart from the document, so a bad save, a deleted file or a
/// wiped project folder can't take the history with it. Nothing is ever
/// deleted automatically; each copy is a plain .md file you can open.
enum History {
    /// ~/Library/Application Support/Applicata. Test builds (another bundle id) get their
    /// own folder, so testing never touches the real library or history.
    static var supportFolder: URL {
        let id = Bundle.main.bundleIdentifier ?? "unbundled"
        let name = id == "local.applicata" ? "Applicata" : "Applicata (\(id))"
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/\(name)", isDirectory: true)
    }

    static var root: URL { supportFolder.appendingPathComponent("History", isDirectory: true) }

    /// Posted after a new copy is saved, so the History panel can refresh.
    static let didChange = Notification.Name("ApplicataHistoryChanged")

    /// Minimum time between routine snapshots of the same document.
    static let interval: TimeInterval = 60

    private static var lastText: [String: String] = [:]
    private static var lastTime: [String: Date] = [:]

    /// Stable short id for a file path (Swift's hashValue changes every launch).
    private static func id(for path: String) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in path.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
        return String(hash, radix: 36).prefix(6).description
    }

    static func folder(for url: URL) -> URL {
        let name = url.deletingPathExtension().lastPathComponent
        return root.appendingPathComponent("\(name) (\(id(for: url.standardizedFileURL.path)))", isDirectory: true)
    }

    /// Saves a copy of `text` unless it matches the latest copy, or (unless `force`)
    /// the last copy was taken less than a minute ago.
    static func snapshot(_ text: String, for url: URL?, force: Bool = false) {
        guard let url, url.isFileURL else { return }
        let dir = folder(for: url)
        let key = dir.path
        if lastText[key] == nil { lastText[key] = latestSnapshot(in: dir) }
        if lastText[key] == text { return }
        if !force, let t = lastTime[key], Date().timeIntervalSince(t) < interval { return }

        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let file = dir.appendingPathComponent("\(f.string(from: Date())).md")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try text.write(to: file, atomically: true, encoding: .utf8)
            lastText[key] = text
            lastTime[key] = Date()
            NotificationCenter.default.post(name: didChange, object: nil)
            DebugLog.shared.add("history snapshot \(file.lastPathComponent) length=\((text as NSString).length)")
        } catch {
            DebugLog.shared.add("history snapshot failed: \(error.localizedDescription)")
        }
    }

    /// Takes a copy of a document as it is on disk, e.g. when it's opened.
    static func snapshotFile(at url: URL?) {
        guard let url, let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        snapshot(text, for: url, force: true)
    }

    private static func latestSnapshot(in dir: URL) -> String? {
        guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return nil }
        guard let newest = files.filter({ $0.pathExtension == "md" })
            .max(by: { $0.lastPathComponent < $1.lastPathComponent }) else { return nil }
        return try? String(contentsOf: newest, encoding: .utf8)
    }

    /// Opens the history folder for the front document (or all history) in Finder.
    @MainActor
    static func show() {
        let doc = NSApp.keyWindow.flatMap { NSDocumentController.shared.document(for: $0) }
        var dir = root
        if let url = doc?.fileURL {
            let docDir = folder(for: url)
            if FileManager.default.fileExists(atPath: docDir.path) { dir = docDir }
        }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(dir)
    }
}
