import SwiftUI
import AppKit

/// What the right-hand panel shows.
enum PanelMode: String { case sections, history }

struct PanelModeKey: FocusedValueKey { typealias Value = Binding<PanelMode> }
extension FocusedValues {
    var panelMode: Binding<PanelMode>? {
        get { self[PanelModeKey.self] }
        set { self[PanelModeKey.self] = newValue }
    }
}

/// One saved copy in the history folder.
struct Snapshot: Identifiable, Hashable {
    let url: URL
    let date: Date
    var id: URL { url }
}

/// Lists the saved copies of one document and keeps the list current.
final class HistoryStore: ObservableObject {
    @Published private(set) var snapshots: [Snapshot] = []
    private var lengths: [URL: Int] = [:]   // copies never change, so lengths can be cached
    private var observer: NSObjectProtocol?

    var documentURL: URL? {
        didSet { if documentURL != oldValue { reload() } }
    }

    init() {
        observer = NotificationCenter.default.addObserver(
            forName: History.didChange, object: nil, queue: .main
        ) { [weak self] _ in self?.reload() }
    }

    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

    private static let nameFormat: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return f
    }()

    func reload() {
        guard let url = documentURL else { snapshots = []; return }
        let dir = History.folder(for: url)
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        snapshots = files
            .filter { $0.pathExtension == "md" }
            .compactMap { f in
                Self.nameFormat.date(from: f.deletingPathExtension().lastPathComponent).map { Snapshot(url: f, date: $0) }
            }
            .sorted { $0.date > $1.date }
    }

    func text(of s: Snapshot) -> String {
        (try? String(contentsOf: s.url, encoding: .utf8)) ?? ""
    }

    func length(of s: Snapshot) -> Int {
        if let n = lengths[s.url] { return n }
        let n = text(of: s).count
        lengths[s.url] = n
        return n
    }

    /// Characters added or removed compared with the copy before it.
    func delta(at index: Int) -> Int? {
        guard index + 1 < snapshots.count else { return nil }
        return length(of: snapshots[index]) - length(of: snapshots[index + 1])
    }
}

// MARK: - Panel

struct HistoryPanel: View {
    @ObservedObject var store: HistoryStore
    @Binding var preview: Snapshot?
    let currentLength: Int
    let hasFile: Bool

    var body: some View {
        VStack(spacing: 0) {
            if !hasFile {
                ContentUnavailableView(
                    "Not saved yet",
                    systemImage: "clock.arrow.circlepath",
                    description: Text("Save this document once (⌘S) and its history will start here."))
            } else {
                List {
                    Button { preview = nil } label: {
                        HStack(alignment: .firstTextBaseline) {
                            Image(systemName: "pencil.circle.fill").foregroundStyle(Color.accentColor)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Current version").font(AppFont.ui(13, .bold))
                                Text("\(currentLength.formatted()) characters")
                                    .font(AppFont.ui(11)).foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(preview == nil ? RoundedRectangle(cornerRadius: 6).fill(Color.accentColor.opacity(0.12)) : nil)

                    ForEach(days, id: \.self) { day in
                        SwiftUI.Section {
                            ForEach(store.snapshots.indices.filter { Calendar.current.startOfDay(for: store.snapshots[$0].date) == day }, id: \.self) { i in
                                row(i)
                            }
                        } header: {
                            Text(dayLabel(day)).font(AppFont.ui(13, .heavy)).foregroundStyle(.primary)
                        }
                    }
                }
                .listStyle(.sidebar)
                .scrollContentBackground(.hidden)
            }
            Divider()
            HStack {
                Text("\(store.snapshots.count) saved version\(store.snapshots.count == 1 ? "" : "s") · kept forever")
                Spacer()
                Button("Show in Finder") { History.show() }
                    .buttonStyle(.link)
                    .disabled(!hasFile)
            }
            .font(AppFont.ui(11))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    private var days: [Date] {
        var seen: [Date] = []
        for s in store.snapshots {
            let d = Calendar.current.startOfDay(for: s.date)
            if seen.last != d { seen.append(d) }
        }
        return seen
    }

    private func dayLabel(_ day: Date) -> String {
        if Calendar.current.isDateInToday(day) { return "Today" }
        if Calendar.current.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(date: .abbreviated, time: .omitted)
    }

    private func row(_ i: Int) -> some View {
        let s = store.snapshots[i]
        let selected = preview == s
        return Button { preview = s } label: {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: "clock")
                    .foregroundStyle(selected ? Color.accentColor : .secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.date.formatted(date: .omitted, time: .standard))
                        .font(AppFont.ui(12, selected ? .bold : .regular).monospacedDigit())
                    Text(s.date.formatted(.relative(presentation: .named)))
                        .font(AppFont.ui(11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if let d = store.delta(at: i), d != 0 {
                    Text(d > 0 ? "+\(d.formatted()) C" : "−\((-d).formatted()) C")
                        .font(AppFont.ui(11).monospacedDigit())
                        .foregroundStyle(d > 0 ? .green : .red)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(selected ? RoundedRectangle(cornerRadius: 6).fill(Color.accentColor.opacity(0.12)) : nil)
    }
}

// MARK: - Read-only preview of an old version, shown over the editor

struct VersionPreview: View {
    let snapshot: Snapshot
    let text: String
    let onRestore: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "clock.arrow.circlepath")
                VStack(alignment: .leading, spacing: 1) {
                    Text("Viewing a saved version").font(AppFont.ui(13, .bold))
                    Text(snapshot.date.formatted(date: .abbreviated, time: .standard) + " · read-only")
                        .font(AppFont.ui(11)).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Back to Current", action: onClose)
                Button("Restore This Version", action: onRestore)
                    .buttonStyle(.borderedProminent)
                    .help("Replaces the current text with this version. Your current text is saved to history first, and ⌘Z undoes it.")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.bar)
            Divider()
            ScrollView {
                Text(text)
                    .font(AppFont.ui(15))
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, EditorView.inset.width + 5)
                    .padding(.vertical, EditorView.inset.height)
            }
            .background(Color(nsColor: .textBackgroundColor))
        }
    }
}

struct HistoryCommands: Commands {
    @FocusedValue(\.panelMode) private var mode

    var body: some Commands {
        CommandGroup(after: .saveItem) {
            Button("Save History") { mode?.wrappedValue = .history }
                .keyboardShortcut("h", modifiers: [.command, .option])
                .disabled(mode == nil)
            Button("Show Save History in Finder") { History.show() }
        }
    }
}
