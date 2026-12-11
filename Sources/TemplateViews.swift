import SwiftUI
import AppKit

struct DocumentTextKey: FocusedValueKey { typealias Value = Binding<String> }
extension FocusedValues {
    var documentText: Binding<String>? {
        get { self[DocumentTextKey.self] }
        set { self[DocumentTextKey.self] = newValue }
    }
}

/// Shown above the editor when the form this document came from has changed.
struct TemplateUpdateBanner: View {
    let item: TemplateItem
    let onShow: () -> Void
    let onReviewed: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                .font(.system(size: 20))
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 1) {
                Text("The “\(item.name)” form has been updated").font(AppFont.ui(13, .bold))
                Text(item.entry?.note ?? "Some questions or limits may have changed since you started.")
                    .font(AppFont.ui(11)).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            Button("See What Changed", action: onShow).buttonStyle(.borderedProminent)
            Button("Dismiss", action: onReviewed)
                .help("Mark this version as reviewed")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }
}

struct TemplateChangesSheet: View {
    let document: String
    let item: TemplateItem
    let onReviewed: () -> Void
    let onClose: () -> Void
    @Environment(\.newDocument) private var newDocument

    var body: some View {
        let diff = TemplateDiff(document: document, template: item.text)
        VStack(alignment: .leading, spacing: 14) {
            Text("What changed in “\(item.name)”").font(AppFont.ui(18, .heavy))
            if let note = item.entry?.note {
                Text(note).font(AppFont.ui(13)).fixedSize(horizontal: false, vertical: true)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if diff.isEmpty {
                        Text("Your questions and limits already match the new version. Help text or wording elsewhere may have changed; open the new version to compare.")
                            .font(AppFont.ui(13)).foregroundStyle(.secondary)
                    }
                    group("New questions to answer", diff.added, icon: "plus.circle.fill", color: .green)
                    group("Questions no longer on the form", diff.removed, icon: "minus.circle.fill", color: .red)
                    if !diff.limits.isEmpty {
                        Text("Changed limits").font(AppFont.ui(13, .bold))
                        ForEach(diff.limits, id: \.title) { c in
                            HStack(alignment: .firstTextBaseline) {
                                Image(systemName: "ruler").foregroundStyle(.orange)
                                Text(c.title).font(AppFont.ui(13))
                                Spacer()
                                Text("\(c.old) → \(c.new)").font(AppFont.ui(12).monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Button("Open New Version as New Document") {
                    newDocument(MarkdownDocument(text: item.newDocumentText))
                }
                .help("Start a fresh copy of the updated form to copy your answers into")
                Spacer()
                Button("Close", action: onClose).keyboardShortcut(.cancelAction)
                Button("Mark as Reviewed", action: onReviewed).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 560, height: 460)
    }

    @ViewBuilder
    private func group(_ title: String, _ items: [String], icon: String, color: Color) -> some View {
        if !items.isEmpty {
            Text(title).font(AppFont.ui(13, .bold))
            ForEach(items, id: \.self) { t in
                Label { Text(t).font(AppFont.ui(13)) } icon: { Image(systemName: icon).foregroundStyle(color) }
            }
        }
    }
}

/// File › Save as Template…: keeps the current document's questions for reuse.
struct SaveAsTemplateMenuItem: View {
    @FocusedValue(\.documentText) private var text

    var body: some View {
        Button("Save as Template…") { if let t = text?.wrappedValue { Self.save(t) } }
            .disabled(text == nil)
    }

    @MainActor
    static func save(_ text: String) {
        let a = NSAlert()
        a.messageText = "Save as Template"
        a.informativeText = "The template appears under My Templates in the welcome window."
        let name = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        name.placeholderString = "Template name"
        name.stringValue = Parser.parse(text, mode: 0).headings.first?.title ?? ""
        let strip = NSButton(checkboxWithTitle: "Leave my answers out", target: nil, action: nil)
        strip.state = .on
        let stack = NSStackView(views: [name, strip])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.frame = NSRect(x: 0, y: 0, width: 300, height: 52)
        a.accessoryView = stack
        a.addButton(withTitle: "Save")
        a.addButton(withTitle: "Cancel")
        a.window.initialFirstResponder = name
        guard a.runModal() == .alertFirstButtonReturn else { return }
        let body = strip.state == .on ? TemplateLibrary.stripAnswers(text) : text
        do {
            _ = try TemplateLibrary.shared.saveUserTemplate(name: name.stringValue, text: body)
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}
