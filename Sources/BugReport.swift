import SwiftUI
import AppKit

/// "Report a Bug": you describe what happened, Clipper saves a report to
/// ~/Library/Logs/Clipper/ and opens an email to the Clipper team with it attached,
/// ready for you to press Send. Nothing leaves your Mac until you do.
@MainActor
enum BugReport {
    static let address = "feedback@safetyfounders.guide"

    static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }

    static var systemSummary: String {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        var arch = "Intel"
        #if arch(arm64)
        arch = "Apple silicon"
        #endif
        let edition = TemplateLibrary.edition?.name ?? "standard"
        return "Clipper \(appVersion) (\(edition)) · macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion) · \(arch)"
    }

    /// The text of the report: what you wrote, the versions, and (if you chose it)
    /// the recent activity log, which records clicks and cursor moves but none of
    /// your writing.
    static func reportText(description: String, includeLog: Bool) -> String {
        var lines = ["What happened:", description.trimmingCharacters(in: .whitespacesAndNewlines), "",
                     systemSummary,
                     "Sent: \(ISO8601DateFormatter().string(from: Date()))"]
        if includeLog {
            lines.append("")
            lines.append(String(repeating: "-", count: 60))
            lines.append("Recent activity:")
            lines.append(contentsOf: DebugLog.shared.recentEntries())
        }
        return lines.joined(separator: "\n")
    }

    /// Saves the report to the log folder; returns where it went.
    static func save(_ text: String) -> URL? {
        let folder = DebugLog.reportFolder
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let url = folder.appendingPathComponent("bug-report-\(stamp).txt")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch { return nil }
    }

    /// Opens a new email in your mail app, addressed and filled in. Mail gets the
    /// saved report as an attachment; other mail apps get it in the message body.
    @MainActor
    static func compose(description: String, includeLog: Bool) -> URL? {
        DebugLog.shared.add("=== BUG REPORT SENT ===")
        let text = reportText(description: description, includeLog: includeLog)
        let saved = save(text)
        let firstLine = description.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let subject = "Clipper bug: " + (firstLine.count > 60 ? String(firstLine.prefix(60)) + "…" : firstLine)

        if let service = NSSharingService(named: .composeEmail) {
            service.recipients = [address]
            service.subject = subject
            var items: [Any] = [reportText(description: description, includeLog: false)]
            if includeLog, let saved { items.append(saved) }
            if service.canPerform(withItems: items) {
                service.perform(withItems: items)
                return saved
            }
        }
        // No Mail account: a mailto: link, which can't carry attachments, so the log
        // goes in the body (trimmed to what mail apps reliably accept).
        var body = text
        if body.count > 6000 { body = String(body.prefix(6000)) + "\n…(trimmed; the full report is in ~/Library/Logs/Clipper/)" }
        var c = URLComponents()
        c.scheme = "mailto"
        c.path = address
        c.queryItems = [URLQueryItem(name: "subject", value: subject), URLQueryItem(name: "body", value: body)]
        if let url = c.url { NSWorkspace.shared.open(url) }
        return saved
    }
}

/// The Report a Bug window.
struct BugReportView: View {
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var text = ""
    @State private var includeLog = true
    @State private var sentTo: URL?
    @State private var sent = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "ladybug").font(.system(size: 26)).foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Report a Bug").font(AppFont.ui(18, .heavy))
                    Text("Tell us what went wrong and we'll work on it.")
                        .font(AppFont.ui(12)).foregroundStyle(.secondary)
                }
            }
            if sent {
                sentView
            } else {
                form
            }
        }
        .padding(24)
        .frame(width: 520)
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("What happened? What did you expect instead? Steps to make it happen again help a lot.")
                .font(AppFont.ui(12))
                .fixedSize(horizontal: false, vertical: true)
            TextEditor(text: $text)
                .font(AppFont.ui(13))
                .focused($focused)
                .scrollContentBackground(.hidden)
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .textBackgroundColor)))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))
                .frame(height: 180)
                .onAppear { focused = true }
            Toggle(isOn: $includeLog) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Include recent activity log").font(AppFont.ui(12))
                    Text("Clicks, cursor moves and window names from this session. None of your writing.")
                        .font(AppFont.ui(11)).foregroundStyle(.secondary)
                }
            }
            Text("Opens an email to \(BugReport.address) in your mail app, ready to send. \(BugReport.systemSummary).")
                .font(AppFont.ui(11)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel") { dismissWindow(id: "bug-report") }.keyboardShortcut(.cancelAction)
                Button("Create Email…") {
                    sentTo = BugReport.compose(description: text, includeLog: includeLog)
                    sent = true
                }
                .keyboardShortcut(.defaultAction)
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private var sentView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Your email is ready. Press Send in your mail app to send it.", systemImage: "envelope")
                .font(AppFont.ui(13, .semibold))
            Text("If no email opened, send the saved report to \(BugReport.address) yourself.")
                .font(AppFont.ui(12)).foregroundStyle(.secondary)
            HStack {
                Button("Copy Address") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(BugReport.address, forType: .string)
                }
                if let sentTo {
                    Button("Show Report in Finder") { NSWorkspace.shared.activateFileViewerSelecting([sentTo]) }
                }
                Spacer()
                Button("Done") {
                    text = ""; sent = false
                    dismissWindow(id: "bug-report")
                }
                .keyboardShortcut(.defaultAction)
            }
        }
    }
}

/// Help › Report a Bug…
struct BugReportMenuItem: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("Report a Bug…") { openWindow(id: "bug-report") }
            .keyboardShortcut("b", modifiers: [.command, .shift])
    }
}
