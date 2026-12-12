import AppKit

/// A rolling in-memory log of clicks, cursor moves and editor updates.
/// Nothing is written to disk until you send a bug report (Help › Report a Bug…),
/// which can include it; reports are saved to ~/Library/Logs/Clipper/.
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
            .filter { $0.contains("Clipper") }
            .prefix(6)
            .map { line -> String in
                let parts = line.split(separator: " ", omittingEmptySubsequences: true)
                return parts.count > 3 ? parts[3...].joined(separator: " ") : line
            }
            .joined(separator: " <- ")
    }

    static var reportFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/Clipper", isDirectory: true)
    }

    /// The rolling log, oldest first, for a bug report.
    func recentEntries() -> [String] { entries }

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
