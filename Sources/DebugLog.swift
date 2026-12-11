import AppKit

/// A rolling in-memory log of clicks, cursor moves and editor updates.
/// Nothing is written to disk until you press "Report Cursor Bug", which saves
/// the recent history to ~/Library/Logs/Applicata/.
final class DebugLog {
    static let shared = DebugLog()

    private var entries: [String] = []
    private let maxEntries = 800
    private let clock: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    /// The editor that last had focus, so a report can describe its state.
    weak var activeTextView: NSTextView?

    func add(_ message: String) {
        entries.append("\(clock.string(from: Date()))  \(message)")
        if entries.count > maxEntries { entries.removeFirst(entries.count - maxEntries) }
    }

    /// A few app frames from the current call stack, to see what moved the cursor.
    static func shortStack() -> String {
        Thread.callStackSymbols.dropFirst(2)
            .filter { $0.contains("Applicata") }
            .prefix(6)
            .map { line -> String in
                let parts = line.split(separator: " ", omittingEmptySubsequences: true)
                return parts.count > 3 ? parts[3...].joined(separator: " ") : line
            }
            .joined(separator: " <- ")
    }

    static var reportFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/Applicata", isDirectory: true)
    }

    func writeReport() -> URL? {
        var lines: [String] = []
        let stamp = ISO8601DateFormatter().string(from: Date())
        lines.append("Applicata cursor bug report: \(stamp)")
        if let tv = activeTextView {
            let ns = tv.string as NSString
            let sel = tv.selectedRange()
            lines.append("Editor: length=\(ns.length) selection=\(NSStringFromRange(sel)) firstResponder=\(tv.window?.firstResponder === tv) windowKey=\(tv.window?.isKeyWindow ?? false)")
            lines.append("Window: \(tv.window?.title ?? "-")")
            if sel.location <= ns.length {
                let line = ns.lineRange(for: NSRange(location: sel.location, length: 0))
                lines.append("Cursor line: \(ns.substring(with: line).trimmingCharacters(in: .newlines))")
            }
        }
        lines.append("Mismatches in this log: \(entries.filter { $0.contains("⚠️") }.count)")
        lines.append(String(repeating: "-", count: 60))
        lines.append(contentsOf: entries)

        let folder = Self.reportFolder
        let safeStamp = stamp.replacingOccurrences(of: ":", with: "-")
        let url = folder.appendingPathComponent("cursor-bug-\(safeStamp).log")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }

    /// Saves a report and tells the user where it went.
    @MainActor
    static func reportBug() {
        shared.add("=== REPORT BUTTON PRESSED ===")
        let alert = NSAlert()
        if let url = shared.writeReport() {
            alert.messageText = "Bug report saved"
            alert.informativeText = "Saved to \(url.path). Tell Claude it happened and it will read the report."
            alert.addButton(withTitle: "OK")
            alert.addButton(withTitle: "Show in Finder")
            if alert.runModal() == .alertSecondButtonReturn {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
        } else {
            alert.messageText = "Couldn't save the bug report"
            alert.runModal()
        }
    }

    /// Logs every left click in the app with the view it landed on, so clicks
    /// that never reach the editor show up too.
    static func installClickMonitor() {
        NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown]) { event in
            if let window = event.window, let content = window.contentView {
                let p = content.convert(event.locationInWindow, from: nil)
                let hit = content.hitTest(p)
                let name = hit.map { String(describing: type(of: $0)) } ?? "nil"
                shared.add("mouseDown window=\"\(window.title)\" at=(\(Int(event.locationInWindow.x)),\(Int(event.locationInWindow.y))) clicks=\(event.clickCount) hit=\(name)")
            }
            return event
        }
    }
}
