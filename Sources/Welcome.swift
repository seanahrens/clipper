import SwiftUI
import AppKit

struct WelcomeView: View {
    @Environment(\.newDocument) private var newDocument
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.openWindow) private var openWindow
    // Loaded on appear: touching NSDocumentController while scenes are being built
    // creates it before SwiftUI installs its own subclass, which crashes at launch.
    @StateObject private var library = TemplateLibrary.shared
    @State private var recents: [URL] = []
    /// The last tab you chose, kept across launches and reopenings.
    @State private var addingPack = false
    @State private var packLink = ""
    /// Document windows already open when this window appeared. Only a document
    /// that comes to the front *after* that (opened from here, from Finder, or
    /// restored at launch) closes the welcome window; the one you were writing in
    /// when you chose New from Template doesn't.
    @State private var documentsAtAppear: Set<ObjectIdentifier> = []
    /// When the app finished launching. The welcome window opens by itself at launch,
    /// and only then should documents restored from last time close it.
    static var launchedAt = Date()


    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            // Two columns: pick up where you left off, or start something new.
            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 10) {
                    columnTitle("Open")
                    openTab
                }
                .frame(width: 300)
                Divider()
                VStack(alignment: .leading, spacing: 10) {
                    columnTitle("New")
                    templatesTab
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(28)
        .sheet(isPresented: $addingPack) { addPackSheet }
        .frame(width: 880, height: 600)
        // Close the welcome window as soon as any document window is in front
        // (opened here, from Finder, or restored from last time).
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { note in
            if let w = note.object as? NSWindow, NSDocumentController.shared.document(for: w) != nil,
               !documentsAtAppear.contains(ObjectIdentifier(w)) {
                dismissWindow(id: "welcome")
            }
        }
        .onAppear {
            library.reload()
            Task { await library.checkForUpdates() }
            recents = NSDocumentController.shared.recentDocumentURLs
                .filter { FileManager.default.fileExists(atPath: $0.path) }
                .prefix(10).map { $0 }
            documentsAtAppear = Set(NSApp.windows
                .filter { $0.isVisible && NSDocumentController.shared.document(for: $0) != nil }
                .map(ObjectIdentifier.init))
            // Only right after launch: opened later (File › New from Template, or a
            // first open after launching Clipper by opening a file), it stays.
            if Date().timeIntervalSince(Self.launchedAt) < 3 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    if !NSDocumentController.shared.documents.isEmpty { dismissWindow(id: "welcome") }
                }
            }
        }
    }

    /// The paperclip sailboat on its own, without the app icon's blue tile.
    static let glyph: NSImage = Bundle.main.url(forResource: "glyph", withExtension: "svg")
        .flatMap(NSImage.init(contentsOf:)) ?? NSApp.applicationIconImage

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(nsImage: Self.glyph)
                .resizable().scaledToFit().frame(width: 46, height: 50)
            VStack(alignment: .leading, spacing: 2) {
                Text("Clipper").font(AppFont.ui(24, .heavy))
                Text(TemplateLibrary.edition?.name ?? "Write applications with live character counts for every question.")
                    .font(AppFont.ui(12))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button { openWindow(id: "bug-report") } label: {
                Label("Report a Bug", systemImage: "ladybug").font(AppFont.ui(12))
            }
            .buttonStyle(.link)
            Button { openWindow(id: "help") } label: {
                Label("How Clipper works", systemImage: "questionmark.circle").font(AppFont.ui(12))
            }
            .buttonStyle(.link)
        }
    }

    // MARK: Open (recent applications, or choose a file)

    private var recentList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(recents, id: \.self) { url in
                    Button { open(url) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "doc.text")
                                .font(.system(size: 22))
                                .foregroundStyle(Color.accentColor)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(url.deletingPathExtension().lastPathComponent)
                                    .font(AppFont.ui(13, .bold)).lineLimit(1)
                                Text(recentDetails(url)).font(AppFont.ui(11)).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                        }
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(url.path)
                    .contextMenu {
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    }
                }
            }
        }
    }

    private func recentDetails(_ url: URL) -> String {
        let folder = (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
        guard let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        else { return folder }
        return "Edited \(date.formatted(.relative(presentation: .named))) · \(folder)"
    }

    private func open(_ url: URL) {
        NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, _ in }
    }

    // MARK: Templates

    private var templatesTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Every question is ready with empty answers. Templates from packs update when the form changes.")
                .font(AppFont.ui(12))
                .foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(library.packs) { pack in
                        packHeader(pack)
                        ForEach(library.templates(in: pack)) { templateRow($0) }
                    }
                    if !library.userTemplates.isEmpty {
                        sectionHeader("My Templates")
                        ForEach(library.userTemplates) { t in
                            templateRow(t).contextMenu {
                                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([t.url]) }
                                Button("Move to Trash", role: .destructive) { library.removeUserTemplate(t) }
                            }
                        }
                    }
                    Color.clear.frame(height: 14)
                    ForEach(library.builtIns) { templateRow($0) }
                }
            }
            HStack {
                Button { packLink = ""; addingPack = true } label: {
                    Label("Add Template Pack…", systemImage: "plus")
                }
                Spacer()
                if library.checking {
                    ProgressView().controlSize(.small)
                    Text("Checking for updates…").font(AppFont.ui(11)).foregroundStyle(.secondary)
                } else if !library.packs.isEmpty {
                    Button("Check for Updates") { Task { await library.checkForUpdates(force: true) } }
                        .buttonStyle(.link)
                        .font(AppFont.ui(11))
                }
            }
        }
    }

    // MARK: Open

    private func columnTitle(_ s: String) -> some View {
        Text(s).font(AppFont.ui(17, .heavy))
    }

    @ViewBuilder
    private var openTab: some View {
        if recents.isEmpty {
            openEmpty
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Text("Recent applications").font(AppFont.ui(12)).foregroundStyle(.secondary)
                recentList
                HStack {
                    Button {
                        NSDocumentController.shared.openDocument(nil)
                    } label: {
                        Label("Choose a File…", systemImage: "folder")
                    }
                    Spacer()
                }
            }
        }
    }

    private var openEmpty: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "folder").font(.system(size: 44)).foregroundStyle(Color.accentColor)
            Text("Open an application you've already started").font(AppFont.ui(14, .bold))
                .multilineTextAlignment(.center)
            Text("Clipper opens Markdown (.md) and plain text files. You can also drag a file onto Clipper's icon in the Dock.")
                .font(AppFont.ui(12)).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 280)
            Button {
                NSDocumentController.shared.openDocument(nil)
            } label: {
                Text("Choose a File…").font(AppFont.ui(13, .semibold)).padding(.horizontal, 12).padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title).font(AppFont.ui(12, .bold)).foregroundStyle(.secondary).padding(.top, 6)
    }

    private func packHeader(_ pack: InstalledPack) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(pack.manifest.name).font(AppFont.ui(12, .bold)).foregroundStyle(.secondary)
                if let err = pack.state.lastError {
                    Text("Couldn't check for updates: \(err)")
                        .font(AppFont.ui(10)).foregroundStyle(.orange).lineLimit(2)
                } else if let t = pack.state.lastChecked {
                    Text("Up to date · checked \(t.formatted(.relative(presentation: .named)))")
                        .font(AppFont.ui(10)).foregroundStyle(.tertiary)
                }
            }
            Spacer()
            Menu {
                if let url = TemplateLibrary.webURL(pack.manifest.homepage) {
                    Button("Visit Pack Page") { NSWorkspace.shared.open(url) }
                }
                Button("Check for Updates") { Task { await library.checkForUpdates(force: true) } }
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([pack.folder]) }
                Divider()
                Button("Remove Pack", role: .destructive) { library.remove(pack) }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .padding(.top, 6)
    }

    private func templateRow(_ t: TemplateItem) -> some View {
        Button {
            newDocument(MarkdownDocument(text: t.newDocumentText))
            dismissWindow(id: "welcome")
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "list.bullet.rectangle.portrait")
                    .font(.system(size: 22))
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(t.name).font(AppFont.ui(13, .bold)).multilineTextAlignment(.leading)
                        if library.isFresh(t) {
                            Text(library.isNew(t) ? "New" : "Updated").font(AppFont.ui(10, .bold))
                                .padding(.horizontal, 6).padding(.vertical, 1)
                                .background(Capsule().fill(Color.green.opacity(0.2)))
                                .foregroundStyle(.green)
                        }
                    }
                    Text(details(t)).font(AppFont.ui(11)).foregroundStyle(.secondary)
                    if let g = t.generated { age(g) }
                }
                Spacer()
                if let url = TemplateLibrary.webURL(t.entry?.formURL) {
                    Button { NSWorkspace.shared.open(url) } label: { Image(systemName: "arrow.up.forward.square") }
                        .buttonStyle(.borderless)
                        .help("Open the official form")
                }
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(t.entry?.note ?? "")
    }

    private func details(_ t: TemplateItem) -> String {
        var parts = ["\(t.questions) question\(t.questions == 1 ? "" : "s")"]
        if t.groups > 0 { parts.append("\(t.groups) section\(t.groups == 1 ? "" : "s")") }
        return parts.joined(separator: " · ")
    }

    /// How old the template's questions are. Forms change, so older copies are flagged.
    private func age(_ generated: Date) -> some View {
        let days = Calendar.current.dateComponents([.day], from: generated, to: Date()).day ?? 0
        let when = days < 1 ? "today" : RelativeDateTimeFormatter().localizedString(for: generated, relativeTo: Date())
        let stale = days > 90
        return Label(stale ? "Copied from the form \(when): check it against the real form" : "Copied from the form \(when)",
                     systemImage: stale ? "exclamationmark.triangle.fill" : "clock")
            .font(AppFont.ui(11))
            .foregroundStyle(stale ? AnyShapeStyle(Color.orange) : AnyShapeStyle(.secondary))
            .help(generated.formatted(date: .long, time: .omitted))
    }

    private var addPackSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add a template pack").font(AppFont.ui(16, .heavy))
            Text("Paste the pack's link: an https address or github.com/owner/repo/folder.")
                .font(AppFont.ui(12)).foregroundStyle(.secondary)
            TextField("github.com/owner/repo/packs/name", text: $packLink)
                .textFieldStyle(.roundedBorder)
                .frame(width: 420)
            HStack {
                Spacer()
                Button("Cancel") { addingPack = false }.keyboardShortcut(.cancelAction)
                Button("Add") {
                    addingPack = false
                    let link = packLink
                    Task { await library.addPack(fromLink: link) }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(packLink.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(24)
    }
}

/// File › New from Template…, which opens the start window (open a recent file, or start from a template).
struct WelcomeMenuItem: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("New from Template…") { openWindow(id: "welcome") }
            .keyboardShortcut("n", modifiers: [.command, .shift])
    }
}
