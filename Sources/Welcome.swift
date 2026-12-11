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
    @State private var addingPack = false
    @State private var packLink = ""

    var body: some View {
        HStack(spacing: 0) {
            // Left: open or start blank
            VStack(alignment: .leading, spacing: 14) {
                Image(systemName: "text.badge.checkmark")
                    .font(.system(size: 40))
                    .foregroundStyle(Color.accentColor)
                Text("Applicata").font(AppFont.ui(26, .heavy))
                Text(TemplateLibrary.edition?.name ?? "Write applications with live character counts for every question.")
                    .font(AppFont.ui(13))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer().frame(height: 6)
                bigButton("Open Existing Application…", icon: "folder") {
                    NSDocumentController.shared.openDocument(nil)
                }
                bigButton("New Blank Application", icon: "doc") {
                    newDocument(MarkdownDocument())
                    dismissWindow(id: "welcome")
                }
                Button {
                    openWindow(id: "help")
                } label: {
                    Label("How Applicata works", systemImage: "questionmark.circle").font(AppFont.ui(12))
                }
                .buttonStyle(.link)
                if !recents.isEmpty {
                    Text("Recent").font(AppFont.ui(12, .bold)).foregroundStyle(.secondary).padding(.top, 8)
                    ForEach(recents, id: \.self) { url in
                        Button {
                            NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, _ in }
                        } label: {
                            Label(url.deletingPathExtension().lastPathComponent, systemImage: "doc.text")
                                .font(AppFont.ui(12))
                                .lineLimit(1)
                        }
                        .buttonStyle(.link)
                        .help(url.path)
                    }
                }
                Spacer()
            }
            .padding(28)
            .frame(width: 300)

            Divider()

            // Right: template library
            VStack(alignment: .leading, spacing: 10) {
                Text("Start from a template").font(AppFont.ui(16, .heavy))
                Text("Every question is ready with empty answers. Templates from packs update when the form changes.")
                    .font(AppFont.ui(12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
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
                        if !library.builtIns.isEmpty {
                            sectionHeader("Built-in")
                            ForEach(library.builtIns) { templateRow($0) }
                        }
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
            .padding(28)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .sheet(isPresented: $addingPack) { addPackSheet }
        .frame(width: 820, height: 540)
        // Close the welcome window as soon as any document window is in front
        // (opened here, from Finder, or restored from last time).
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { note in
            if let w = note.object as? NSWindow, NSDocumentController.shared.document(for: w) != nil {
                dismissWindow(id: "welcome")
            }
        }
        .onAppear {
            library.reload()
            Task { await library.checkForUpdates() }
            recents = Array(NSDocumentController.shared.recentDocumentURLs.prefix(5))
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                if !NSDocumentController.shared.documents.isEmpty { dismissWindow(id: "welcome") }
            }
        }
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
                if let home = pack.manifest.homepage, let url = URL(string: home) {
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
                            Text("Updated").font(AppFont.ui(10, .bold))
                                .padding(.horizontal, 6).padding(.vertical, 1)
                                .background(Capsule().fill(Color.green.opacity(0.2)))
                                .foregroundStyle(.green)
                        }
                    }
                    Text(details(t)).font(AppFont.ui(11)).foregroundStyle(.secondary)
                }
                Spacer()
                if let form = t.entry?.formURL, let url = URL(string: form) {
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
        var parts = ["\(t.questions) questions"]
        if t.groups > 0 { parts.append("\(t.groups) sections") }
        if let d = t.entry?.deadline { parts.append("Deadline: \(d)") }
        if let u = t.entry?.updated { parts.append("Form as of \(u)") }
        return parts.joined(separator: " · ")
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

    private func bigButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(AppFont.ui(13, .semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 6)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
    }
}

/// File › Welcome Window, to get back to the start screen.
struct WelcomeMenuItem: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("Welcome Window…") { openWindow(id: "welcome") }
            .keyboardShortcut("n", modifiers: [.command, .shift])
    }
}
