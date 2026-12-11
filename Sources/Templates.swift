import Foundation
import AppKit

// MARK: - Pack format
//
// A template pack is a folder, hosted anywhere over https (usually GitHub), holding:
//   pack.json    the manifest below
//   <file>.md    one file per template, named in the manifest
// Bump a template's "version" whenever its questions change: every installed copy
// picks it up, and documents started from the old version show what changed.

struct PackManifest: Codable, Equatable {
    var id: String
    var name: String
    var description: String?
    var homepage: String?
    /// Where this pack now lives, if it moved. Installed copies switch to it on their next check.
    var source: String?
    /// Raise this to make every installed copy re-download the pack's files without marking
    /// any template as updated (for edits that aren't changes to the questions, like intros).
    var revision: Int?
    var templates: [Entry]

    struct Entry: Codable, Equatable {
        var file: String
        var name: String
        var version: Int
        var updated: String?    // e.g. "2026-12-10", shown as "Updated …"
        var formURL: String?    // the official form
        var note: String?       // what changed in this version
        var id: String { (file as NSString).deletingPathExtension }
    }
}

/// One template you can start a document from.
struct TemplateItem: Identifiable, Hashable {
    enum Source: Hashable { case builtIn, user, pack(String) }
    let id: String
    let name: String
    let url: URL
    let source: Source
    let entry: PackManifest.Entry?
    let questions: Int
    let groups: Int
    /// When the template's questions were copied from the form: the header's
    /// "generated" date, or the pack's "updated" date.
    let generated: Date?

    static func == (a: TemplateItem, b: TemplateItem) -> Bool { a.id == b.id && a.entry == b.entry }
    func hash(into h: inout Hasher) { h.combine(id) }

    var text: String { (try? String(contentsOf: url, encoding: .utf8)) ?? "" }

    /// Text for a new document. Pack templates start with a one-line note recording
    /// which template and version they came from, so later form changes can be shown.
    var newDocumentText: String {
        guard case .pack(let packID) = source, let e = entry else { return text }
        return TemplateMarker(pack: packID, template: e.id, version: e.version).line + "\n\n" + text
    }
}

/// `<!-- applier-template: ai-safety/tailwind v3 -->` on a document's first line.
struct TemplateMarker: Equatable {
    let pack: String
    let template: String
    let version: Int

    var line: String { "<!-- applier-template: \(pack)/\(template) v\(version) -->" }

    private static let regex = try! NSRegularExpression(
        pattern: #"^<!-- (?:applier|clipper|applicata)-template: ([a-z0-9-]+)/([^ ]+) v(\d+) -->"#)

    /// Finds the marker on the document's first line, with its range (UTF-16).
    static func find(in text: String) -> (TemplateMarker, NSRange)? {
        let ns = text as NSString
        let first = ns.lineRange(for: NSRange(location: 0, length: 0))
        guard let m = regex.firstMatch(in: text, range: first),
              let v = Int(ns.substring(with: m.range(at: 3))) else { return nil }
        return (TemplateMarker(pack: ns.substring(with: m.range(at: 1)),
                               template: ns.substring(with: m.range(at: 2)), version: v), m.range)
    }
}

/// An installed pack, as stored in Packs/<id>/.
struct InstalledPack: Identifiable {
    var manifest: PackManifest
    var folder: URL
    var state: PackState
    var id: String { manifest.id }
}

/// Bookkeeping kept next to an installed pack (Packs/<id>/state.json).
struct PackState: Codable {
    var source: String?            // base URL updates come from
    var lastChecked: Date?
    var lastError: String?
    var updated: [String: Date] = [:]  // template id -> when this Mac last received a new version
    var added: [String: Date]?         // template id -> when it first arrived in an update (shown as New)
}

enum PackError: LocalizedError {
    case badLink, badManifest(String), download(String)
    var errorDescription: String? {
        switch self {
        case .badLink: return "That doesn't look like a template pack link. Use an https address or github.com/owner/repo/folder."
        case .badManifest(let s): return "The pack's pack.json isn't valid: \(s)"
        case .download(let s): return "Couldn't download the pack: \(s)"
        }
    }
}

// MARK: - Library

@MainActor
final class TemplateLibrary: ObservableObject {
    static let shared = TemplateLibrary()

    @Published private(set) var builtIns: [TemplateItem] = []
    @Published private(set) var userTemplates: [TemplateItem] = []
    @Published private(set) var packs: [InstalledPack] = []
    @Published private(set) var checking = false

    /// How often installed packs are re-checked while the app runs.
    static let checkInterval: TimeInterval = 3 * 3600
    /// How long a template shows "Updated" in the library after a new version arrives.
    static let freshFor: TimeInterval = 14 * 24 * 3600

    static var supportFolder: URL { History.supportFolder }
    static var packsFolder: URL { supportFolder.appendingPathComponent("Packs", isDirectory: true) }
    static var userFolder: URL { supportFolder.appendingPathComponent("Templates", isDirectory: true) }

    private init() { reload() }

    // MARK: Loading

    func reload() {
        builtIns = Self.items(in: Bundle.main.resourceURL?.appendingPathComponent("Templates"), source: .builtIn)
        userTemplates = Self.items(in: Self.userFolder, source: .user)
        let dirs = (try? FileManager.default.contentsOfDirectory(at: Self.packsFolder, includingPropertiesForKeys: nil)) ?? []
        packs = dirs.compactMap(Self.loadPack).sorted { $0.manifest.name < $1.manifest.name }
    }

    private static func items(in dir: URL?, source: TemplateItem.Source) -> [TemplateItem] {
        guard let dir else { return [] }
        let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return urls.filter { $0.pathExtension == "md" }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            .map { url in
                var name = url.deletingPathExtension().lastPathComponent
                if let r = name.range(of: #"^\d+\s+"#, options: .regularExpression) { name.removeSubrange(r) }
                let prefix = source == .builtIn ? "builtin" : "user"
                return item(url: url, id: "\(prefix)/\(url.lastPathComponent)", name: name, source: source, entry: nil)
            }
    }

    private static func item(url: URL, id: String, name: String, source: TemplateItem.Source,
                             entry: PackManifest.Entry?) -> TemplateItem {
        let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        let parsed = Parser.parse(text, mode: 0)
        let day = DateFormatter(); day.dateFormat = "yyyy-MM-dd"; day.locale = Locale(identifier: "en_US_POSIX")
        let generated = (Parser.frontmatter(text)["generated"] ?? entry?.updated).flatMap { day.date(from: String($0.prefix(10))) }
        return TemplateItem(id: id, name: name, url: url, source: source, entry: entry,
                            questions: parsed.sections.count,
                            groups: Set(parsed.sections.compactMap(\.groupID)).count,
                            generated: generated)
    }

    private static func loadPack(_ dir: URL) -> InstalledPack? {
        guard let data = try? Data(contentsOf: dir.appendingPathComponent("pack.json")),
              let m = try? JSONDecoder().decode(PackManifest.self, from: data) else { return nil }
        let state = (try? Data(contentsOf: dir.appendingPathComponent("state.json")))
            .flatMap { try? decoder.decode(PackState.self, from: $0) } ?? PackState()
        return InstalledPack(manifest: m, folder: dir, state: state)
    }

    func templates(in pack: InstalledPack) -> [TemplateItem] {
        pack.manifest.templates.compactMap { e in
            let url = pack.folder.appendingPathComponent(e.file)
            guard FileManager.default.fileExists(atPath: url.path) else { return nil }
            return Self.item(url: url, id: "\(pack.id)/\(e.id)", name: e.name, source: .pack(pack.id), entry: e)
        }
    }

    /// The installed version of the template a document was started from.
    func current(for marker: TemplateMarker) -> TemplateItem? {
        guard let pack = packs.first(where: { $0.id == marker.pack }) else { return nil }
        return templates(in: pack).first { $0.entry?.id == marker.template }
    }

    /// A template that arrived in a pack update recently (rather than a new version of one you had).
    func isNew(_ item: TemplateItem) -> Bool {
        guard case .pack(let id) = item.source, let e = item.entry,
              let when = packs.first(where: { $0.id == id })?.state.added?[e.id] else { return false }
        return Date().timeIntervalSince(when) < Self.freshFor
    }

    func isFresh(_ item: TemplateItem) -> Bool {
        guard case .pack(let id) = item.source, let e = item.entry,
              let when = packs.first(where: { $0.id == id })?.state.updated[e.id] else { return false }
        return Date().timeIntervalSince(when) < Self.freshFor
    }

    // MARK: Sources

    /// Turns a pack link into the folder URL that holds pack.json.
    /// Accepts https URLs, github.com/owner/repo[/tree/branch]/folder, and http://localhost for testing.
    static func resolve(_ raw: String) -> URL? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("github.com/") { s = "https://" + s }
        guard var comps = URLComponents(string: s), let scheme = comps.scheme?.lowercased(),
              let host = comps.host?.lowercased() else { return nil }
        if host == "github.com" {
            var parts = comps.path.split(separator: "/").map(String.init)
            guard parts.count >= 2 else { return nil }
            let owner = parts.removeFirst(), repo = parts.removeFirst()
            var branch = "main"
            if parts.count >= 2, parts[0] == "tree" || parts[0] == "blob" {
                branch = parts[1]; parts.removeFirst(2)
            }
            if parts.last == "pack.json" { parts.removeLast() }
            let path = ([owner, repo, branch] + parts).joined(separator: "/")
            return URL(string: "https://raw.githubusercontent.com/\(path)/")
        }
        let local = host == "localhost" || host == "127.0.0.1"
        guard scheme == "https" || (scheme == "http" && local) else { return nil }
        if comps.path.hasSuffix("pack.json") { comps.path = String(comps.path.dropLast("pack.json".count)) }
        if !comps.path.hasSuffix("/") { comps.path += "/" }
        comps.query = nil; comps.fragment = nil
        return comps.url
    }

    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.timeoutIntervalForRequest = 20
        return URLSession(configuration: c)
    }()

    /// Downloads at most `limit` bytes; stops as soon as a response is bigger.
    private static func get(_ url: URL, limit: Int) async throws -> Data {
        // raw.githubusercontent.com caches files for 5 minutes; a unique query skips
        // that, so a check right after a pack changes sees the change.
        var c = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let query = (c?.queryItems ?? []) + [URLQueryItem(name: "t", value: String(Int(Date().timeIntervalSince1970)))]
        c?.queryItems = query
        let (bytes, response) = try await session.bytes(from: c?.url ?? url)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw PackError.download("\(url.lastPathComponent): HTTP \(http.statusCode)")
        }
        let tooLarge = PackError.download("\(url.lastPathComponent) is too large")
        if response.expectedContentLength > Int64(limit) { throw tooLarge }
        var data = Data()
        data.reserveCapacity(min(limit, max(0, Int(response.expectedContentLength))))
        for try await byte in bytes {
            data.append(byte)
            if data.count > limit { throw tooLarge }
        }
        return data
    }

    /// Links from a pack (homepage, form) open only if they're ordinary web links.
    static func webURL(_ s: String?) -> URL? {
        guard let s, let url = URL(string: s), let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http", url.host != nil else { return nil }
        return url
    }

    private static let safeID = try! NSRegularExpression(pattern: #"^[a-z0-9][a-z0-9-]{0,40}$"#)
    private static let safeFile = try! NSRegularExpression(pattern: #"^[A-Za-z0-9][A-Za-z0-9 ._-]{0,80}\.md$"#)

    static func validate(_ m: PackManifest) throws {
        func ok(_ re: NSRegularExpression, _ s: String) -> Bool {
            re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
        }
        guard ok(safeID, m.id) else { throw PackError.badManifest("id must be lowercase letters, digits and dashes") }
        guard !m.templates.isEmpty, m.templates.count <= 100 else { throw PackError.badManifest("needs 1 to 100 templates") }
        for e in m.templates {
            guard ok(safeFile, e.file), !e.file.contains("..") else { throw PackError.badManifest("bad file name \(e.file)") }
        }
        guard Set(m.templates.map(\.file)).count == m.templates.count else { throw PackError.badManifest("duplicate files") }
    }

    func fetchManifest(_ base: URL) async throws -> PackManifest {
        let data = try await Self.get(base.appendingPathComponent("pack.json"), limit: 256_000)
        let m: PackManifest
        do { m = try JSONDecoder().decode(PackManifest.self, from: data) }
        catch { throw PackError.badManifest(error.localizedDescription) }
        try Self.validate(m)
        return m
    }

    // MARK: Installing and updating

    /// Downloads a pack and installs it (or replaces the installed copy).
    /// Returns the ids of templates that are new or have a higher version than before.
    @discardableResult
    func install(from base: URL, manifest given: PackManifest? = nil) async throws -> [String] {
        let m: PackManifest
        if let given { m = given } else { m = try await fetchManifest(base) }
        var files: [String: Data] = [:]
        for e in m.templates {
            files[e.file] = try await Self.get(base.appendingPathComponent(e.file), limit: 1_000_000)
        }
        let old = packs.first { $0.id == m.id }
        var state = old?.state ?? PackState()
        state.source = base.absoluteString
        return try write(m, files: files, state: &state, previous: old?.manifest)
    }

    /// Installs a pack snapshot shipped inside the app (editions), unless already installed.
    func installBundled(folder: URL, source: String?) throws {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("pack.json")) else { return }
        let m = try JSONDecoder().decode(PackManifest.self, from: data)
        try Self.validate(m)
        guard !packs.contains(where: { $0.id == m.id }) else { return }
        var files: [String: Data] = [:]
        for e in m.templates { files[e.file] = try Data(contentsOf: folder.appendingPathComponent(e.file)) }
        var state = PackState(source: source.flatMap(Self.resolve)?.absoluteString)
        _ = try write(m, files: files, state: &state, previous: nil)
    }

    private func write(_ m: PackManifest, files: [String: Data], state: inout PackState,
                       previous: PackManifest?) throws -> [String] {
        let fm = FileManager.default
        try fm.createDirectory(at: Self.packsFolder, withIntermediateDirectories: true)
        let staging = Self.packsFolder.appendingPathComponent(".\(m.id)-\(UUID().uuidString)")
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }

        var changed: [String] = []
        for e in m.templates {
            let before = previous?.templates.first { $0.file == e.file }
            if previous != nil, before == nil || e.version > (before?.version ?? 0) {
                changed.append(e.id)
                state.updated[e.id] = Date()
                if before == nil { state.added = (state.added ?? [:]).merging([e.id: Date()]) { $1 } }
            }
            try files[e.file]?.write(to: staging.appendingPathComponent(e.file))
        }
        state.updated = state.updated.filter { id, _ in m.templates.contains { $0.id == id } }
        state.added = state.added?.filter { id, _ in m.templates.contains { $0.id == id } }
        state.lastChecked = Date()
        state.lastError = nil
        try JSONEncoder().encode(m).write(to: staging.appendingPathComponent("pack.json"))
        try Self.encoder.encode(state).write(to: staging.appendingPathComponent("state.json"))

        let dest = Self.packsFolder.appendingPathComponent(m.id)
        if fm.fileExists(atPath: dest.path) {
            _ = try fm.replaceItemAt(dest, withItemAt: staging)
        } else {
            try fm.moveItem(at: staging, to: dest)
        }
        reload()
        NotificationCenter.default.post(name: Self.didChange, object: nil)
        return changed
    }

    static let didChange = Notification.Name("ApplierTemplatesChanged")

    /// Re-checks every installed pack that has a source. Without `force`, only packs
    /// not checked in the last `checkInterval`.
    func checkForUpdates(force: Bool = false) async {
        guard !checking else { return }
        checking = true
        defer { checking = false }
        for pack in packs {
            guard let src = pack.state.source, let base = URL(string: src) else { continue }
            if !force, let t = pack.state.lastChecked, Date().timeIntervalSince(t) < Self.checkInterval { continue }
            do {
                let m = try await fetchManifest(base)
                guard m.id == pack.id else { throw PackError.badManifest("pack id changed to \(m.id)") }
                // A pack can announce a new home; follow it from now on.
                let moved = m.source.flatMap(Self.resolve).flatMap { $0 != base && $0.scheme == "https" ? $0 : nil }
                if m == pack.manifest {
                    saveState(of: pack) { $0.lastChecked = Date(); $0.lastError = nil; if let moved { $0.source = moved.absoluteString } }
                } else {
                    let changed = try await install(from: moved ?? base, manifest: m)
                    DebugLog.shared.add("pack \(pack.id) updated: \(changed)")
                }
            } catch {
                saveState(of: pack) { $0.lastChecked = Date(); $0.lastError = error.localizedDescription }
            }
        }
        reload()
    }

    private func saveState(of pack: InstalledPack, _ change: (inout PackState) -> Void) {
        var s = pack.state
        change(&s)
        try? Self.encoder.encode(s).write(to: pack.folder.appendingPathComponent("state.json"))
    }

    func remove(_ pack: InstalledPack) {
        try? FileManager.default.trashItem(at: pack.folder, resultingItemURL: nil)
        reload()
    }

    // MARK: Your own templates

    func saveUserTemplate(name: String, text: String) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: Self.userFolder, withIntermediateDirectories: true)
        let clean = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        var url = Self.userFolder.appendingPathComponent((clean.isEmpty ? "Template" : clean) + ".md")
        var n = 2
        while fm.fileExists(atPath: url.path) {
            url = Self.userFolder.appendingPathComponent("\(clean) \(n).md"); n += 1
        }
        try text.write(to: url, atomically: true, encoding: .utf8)
        reload()
        return url
    }

    func removeUserTemplate(_ item: TemplateItem) {
        try? FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
        reload()
    }

    /// The document with every answer taken out: headings, help subheadings and the
    /// text before the first question stay.
    static func stripAnswers(_ text: String) -> String {
        var body = text
        if let (_, r) = TemplateMarker.find(in: text) {
            body = (text as NSString).replacingCharacters(in: r, with: "")
                .trimmingCharacters(in: .newlines)
        }
        guard let q = Parser.parse(body, mode: 0).questionLevel else { return body }
        var out: [String] = []
        var inQuestion = false
        for line in body.components(separatedBy: "\n") {
            let hashes = line.prefix { $0 == "#" }.count
            let isHeading = (1...6).contains(hashes) && line.dropFirst(hashes).first == " "
            if isHeading {
                if hashes <= q {
                    // A blank line before each new question, except right under its section heading.
                    if let last = out.last, !last.trimmingCharacters(in: .whitespaces).isEmpty,
                       !last.hasPrefix("#") || last.prefix(while: { $0 == "#" }).count > q { out.append("") }
                    inQuestion = hashes == q
                }
                out.append(line)
            } else if !inQuestion {
                out.append(line)
            }
        }
        return out.joined(separator: "\n").trimmingCharacters(in: .newlines) + "\n"
    }

    // MARK: Editions

    /// An edition (e.g. "Applier for AI Safety") is this same app with
    /// Resources/Edition/edition.json and pack snapshots in Resources/Edition/Packs/.
    struct Edition: Codable {
        var name: String
        var packs: [Pack]
        struct Pack: Codable { var folder: String; var source: String? }
    }

    static let edition: Edition? = {
        guard let url = Bundle.main.resourceURL?.appendingPathComponent("Edition/edition.json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Edition.self, from: data)
    }()

    /// Installs the edition's packs the first time this edition runs. After an app
    /// update, a pack shipped inside the app that is newer than the installed copy
    /// replaces it, so updating the app never leaves you with older templates.
    func seedEdition() {
        guard let ed = Self.edition, let res = Bundle.main.resourceURL else { return }
        var seeded = Set(UserDefaults.standard.stringArray(forKey: "SeededEditionPacks") ?? [])
        for p in ed.packs {
            let folder = res.appendingPathComponent("Edition/Packs/\(p.folder)")
            do {
                if seeded.contains(p.folder) {
                    try refreshBundled(folder: folder, source: p.source)
                } else {
                    try installBundled(folder: folder, source: p.source)
                    seeded.insert(p.folder)
                }
            } catch {
                DebugLog.shared.add("edition pack \(p.folder) failed: \(error.localizedDescription)")
            }
        }
        UserDefaults.standard.set(Array(seeded), forKey: "SeededEditionPacks")
    }

    /// True the first time this version of the app runs (once per launch).
    static let isFirstRunOfThisVersion: Bool = {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        defer { UserDefaults.standard.set(v, forKey: "LastRunVersion") }
        return UserDefaults.standard.string(forKey: "LastRunVersion") != v
    }()

    /// Replaces an installed edition pack with the app's snapshot when the snapshot
    /// is strictly newer: it has every installed template at the same or a later
    /// version, plus at least one new or newer one. Packs you removed, or replaced
    /// with one from somewhere else, are left alone.
    func refreshBundled(folder: URL, source: String?) throws {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("pack.json")) else { return }
        let m = try JSONDecoder().decode(PackManifest.self, from: data)
        try Self.validate(m)
        guard let pack = packs.first(where: { $0.id == m.id }) else { return }
        let home = source.flatMap(Self.resolve)
        let installedHomes = [pack.state.source.flatMap(URL.init(string:)), pack.manifest.source.flatMap(Self.resolve)]
        guard let home, installedHomes.contains(home) else { return }
        let old = pack.manifest
        let newer = m.templates.contains { e in old.templates.first { $0.file == e.file }.map { e.version > $0.version } ?? true }
        let keepsAll = old.templates.allSatisfy { o in m.templates.contains { $0.file == o.file && $0.version >= o.version } }
        guard newer, keepsAll else { return }
        var files: [String: Data] = [:]
        for e in m.templates { files[e.file] = try Data(contentsOf: folder.appendingPathComponent(e.file)) }
        var state = pack.state
        let changed = try write(m, files: files, state: &state, previous: old)
        DebugLog.shared.add("edition pack \(m.id) refreshed from the app: \(changed)")
    }

    // MARK: Links

    /// Links made under the app's earlier names (clipper://, applicata://) still work.
    nonisolated static let linkSchemes = ["applier", "clipper", "applicata"]

    /// applier://add-pack?source=<pack link>
    func handle(link: URL) {
        guard Self.linkSchemes.contains(link.scheme?.lowercased() ?? ""), link.host == "add-pack",
              let raw = URLComponents(url: link, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "source" || $0.name == "url" })?.value else {
            return
        }
        Task { await addPack(fromLink: raw) }
    }

    /// Fetches a pack, asks before installing it, then shows the result.
    func addPack(fromLink raw: String) async {
        NSApp.activate(ignoringOtherApps: true)
        guard let base = Self.resolve(raw) else { return alert("Couldn't add template pack", PackError.badLink.localizedDescription) }
        do {
            let m = try await fetchManifest(base)
            let existing = packs.first { $0.id == m.id }
            if let existing, existing.state.source != base.absoluteString {
                let old = existing.state.source ?? "a copy built into Applier (no update source)"
                // Same pack id from somewhere else: never a routine update.
                let w = NSAlert()
                w.alertStyle = .critical
                w.messageText = "Replace “\(existing.manifest.name)” with a pack from a different source?"
                w.informativeText = "You already have this pack from:\n\(old)\n\nThis link would replace it with templates from:\n\(base.absoluteString)\n\nOnly continue if you trust the new source."
                w.addButton(withTitle: "Cancel")
                w.addButton(withTitle: "Replace Pack")
                guard w.runModal() == .alertSecondButtonReturn else { return }
            }
            let a = NSAlert()
            a.messageText = existing == nil ? "Add “\(m.name)”?" : "Update “\(m.name)”?"
            let count = "\(m.templates.count) template\(m.templates.count == 1 ? "" : "s")"
            a.informativeText = "\(count) from \(base.host ?? "the web").\(m.description.map { "\n\n\($0)" } ?? "")\n\nApplier checks this pack for updates, so templates stay current when the forms change."
            a.addButton(withTitle: existing == nil ? "Add Pack" : "Update Pack")
            a.addButton(withTitle: "Cancel")
            guard a.runModal() == .alertFirstButtonReturn else { return }
            try await install(from: base, manifest: m)
            Self.showWelcome()
        } catch {
            alert("Couldn't add template pack", error.localizedDescription)
        }
    }

    private func alert(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.runModal()
    }

    /// Opens the welcome window (where the library lives) through its menu item.
    static func showWelcome() {
        guard let file = NSApp.mainMenu?.items.first(where: { $0.submenu?.items.contains { $0.title.hasPrefix("New from Template") } == true })?.submenu,
              let i = file.items.firstIndex(where: { $0.title.hasPrefix("New from Template") }) else { return }
        file.performActionForItem(at: i)
    }

    private static let encoder: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }()
    private static let decoder: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()
}

// MARK: - What changed between a document and a newer template

struct TemplateDiff {
    struct LimitChange { let title: String; let old: String; let new: String }
    var added: [String] = []
    var removed: [String] = []
    var limits: [LimitChange] = []
    var isEmpty: Bool { added.isEmpty && removed.isEmpty && limits.isEmpty }

    init(document: String, template: String) {
        func key(_ s: Section) -> String {
            s.sidebarTitle.lowercased().filter { $0.isLetter || $0.isNumber || $0 == " " }
                .split(separator: " ").joined(separator: " ")
        }
        func limit(_ s: Section) -> String {
            [s.charLimit.map { "\($0.formatted()) C" }, s.wordLimit.map { "\($0.formatted()) W" }]
                .compactMap { $0 }.joined(separator: " · ").ifEmpty("no limit")
        }
        let doc = Parser.parse(document, mode: 0).sections
        let tpl = Parser.parse(template, mode: 0).sections
        let docByKey = Dictionary(doc.map { (key($0), $0) }, uniquingKeysWith: { a, _ in a })
        let tplKeys = Set(tpl.map(key))
        for t in tpl {
            if let d = docByKey[key(t)] {
                if d.charLimit != t.charLimit || d.wordLimit != t.wordLimit {
                    limits.append(.init(title: t.sidebarTitle, old: limit(d), new: limit(t)))
                }
            } else {
                added.append(t.sidebarTitle)
            }
        }
        removed = doc.filter { !tplKeys.contains(key($0)) }.map(\.sidebarTitle)
    }
}

private extension String {
    func ifEmpty(_ s: String) -> String { isEmpty ? s : self }
}
