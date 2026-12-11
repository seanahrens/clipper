import AppKit
import Security
import SwiftUI

/// Keeps Applier itself up to date from its GitHub releases.
///
/// Checks the latest release a little after launch and every few hours. A newer
/// version is downloaded in the background and installed only if it is signed by
/// the same developer (Apple-issued Developer ID, same team, same app ID). Then it
/// asks: Restart Now, or Later, which installs it when you next quit. Nothing is
/// replaced while you're writing.
@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()

    /// GitHub repository the releases come from.
    static let repository = "seanahrens/applier"
    /// Only apps signed by this Apple developer team are ever installed.
    static let teamID = "6YH2N2B7KM"

    @Published private(set) var checking = false
    private var staged: URL?           // verified new Applier.app, waiting to be swapped in
    private var stagedVersion: String?
    private var timer: Timer?
    private var asked = false

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// Which download this copy came from: the AI Safety edition updates from its own zip.
    static var assetName: String {
        Bundle.main.object(forInfoDictionaryKey: "ApplierUpdateAsset") as? String ?? "Applier.zip"
    }

    /// The release feed. Test copies (app IDs ending in .test) may point it elsewhere.
    static var feedURL: URL {
        if Bundle.main.bundleIdentifier?.hasSuffix(".test") == true,
           let s = UserDefaults.standard.string(forKey: "UpdateFeedURL"), let u = URL(string: s) {
            return u
        }
        return URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!
    }

    func start() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { Task { await self.check(manual: false) } }
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { _ in
            Task { @MainActor in await Updater.shared.check(manual: false) }
        }
    }

    // MARK: Checking

    struct Release: Decodable {
        let tag_name: String
        let body: String?
        let assets: [Asset]
        struct Asset: Decodable { let name: String; let browser_download_url: String; let size: Int }
    }

    func check(manual: Bool) async {
        if let v = stagedVersion { if manual { askToRestart(version: v) }; return }
        guard !checking else { return }
        checking = true
        defer { checking = false }
        do {
            var req = URLRequest(url: Self.feedURL, timeoutInterval: 30)
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            let (data, response) = try await URLSession.shared.data(for: req)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                throw UpdateError("The update server answered \(http.statusCode).")
            }
            let release = try JSONDecoder().decode(Release.self, from: data)
            let version = release.tag_name.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
            guard Self.isNewer(version, than: Self.currentVersion) else {
                if manual { info("You're up to date", "Applier \(Self.currentVersion) is the newest version.") }
                return
            }
            guard let asset = release.assets.first(where: { $0.name == Self.assetName }) else {
                throw UpdateError("Applier \(version) has no \(Self.assetName) download.")
            }
            guard asset.size < 100_000_000, let url = URL(string: asset.browser_download_url),
                  url.scheme == "https" || url.host == "127.0.0.1" || url.host == "localhost" else {
                throw UpdateError("The download for Applier \(version) doesn't look right.")
            }
            let app = try await Self.download(url, version: version)
            staged = app
            stagedVersion = version
            askToRestart(version: version, notes: release.body)
        } catch {
            if manual { info("Couldn't check for updates", "\(error)") }
        }
    }

    /// "0.10.0" is newer than "0.9.2".
    nonisolated static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }

    // MARK: Download and verify

    private static func download(_ url: URL, version: String) async throws -> URL {
        let (file, response) = try await URLSession.shared.download(from: url)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw UpdateError("The download answered \(http.statusCode).")
        }
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("ApplierUpdate-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let zip = dir.appendingPathComponent("update.zip")
        try fm.moveItem(at: file, to: zip)
        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        unzip.arguments = ["-x", "-k", zip.path, dir.path]
        try unzip.run()
        unzip.waitUntilExit()
        guard unzip.terminationStatus == 0 else { throw UpdateError("The download couldn't be unzipped.") }
        let app = dir.appendingPathComponent("Applier.app")
        try verify(app, version: version)
        return app
    }

    /// The new app must be validly signed by our team, with our app ID, and be the version promised.
    private static func verify(_ app: URL, version: String) throws {
        guard let id = Bundle.main.bundleIdentifier else { throw UpdateError("This copy has no app ID.") }
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else {
            throw UpdateError("The download isn't an Applier app.")
        }
        var requirement: SecRequirement?
        // Developer ID only (not development or other certificates), our team, our app ID.
        let text = "anchor apple generic"
            + " and certificate 1[field.1.2.840.113635.100.6.2.6] exists"      // Developer ID CA
            + " and certificate leaf[field.1.2.840.113635.100.6.1.13] exists"  // Developer ID Application
            + " and certificate leaf[subject.OU] = \"\(teamID)\""
            + " and identifier \"\(id)\""
        guard SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess else {
            throw UpdateError("Couldn't set up the signature check.")
        }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        guard SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess else {
            throw UpdateError("The download isn't signed by Applier's developer, so it wasn't installed.")
        }
        let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
        guard info?["CFBundleShortVersionString"] as? String == version else {
            throw UpdateError("The download's version doesn't match the release.")
        }
    }

    // MARK: Installing

    private func askToRestart(version: String, notes: String? = nil) {
        guard !asked else { return }
        asked = true
        defer { asked = false }
        NSApp.requestUserAttention(.informationalRequest)
        let a = NSAlert()
        a.messageText = "Applier \(version) is ready"
        var text = "Restart now to start using it. Your writing is saved first, then Applier reopens.\n\nOr choose Later: it installs the next time you quit Applier."
        if let notes = notes?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
            text = String(notes.prefix(400)) + (notes.count > 400 ? "…" : "") + "\n\n" + text
        }
        a.informativeText = text
        a.addButton(withTitle: "Later")        // default, so a stray Return while typing is harmless
        a.addButton(withTitle: "Restart Now")
        guard a.runModal() == .alertSecondButtonReturn else { return }
        guard installStaged() else { return }
        Self.relaunchAfterQuit()
        NSApp.terminate(nil)
    }

    /// Swaps the verified new app into place. Called on Restart Now, or when Applier quits.
    @discardableResult
    func installStaged() -> Bool {
        guard let staged else { return false }
        let current = Bundle.main.bundleURL
        guard !current.path.contains("/AppTranslocation/"),
              FileManager.default.isWritableFile(atPath: current.deletingLastPathComponent().path) else {
            info("Applier couldn't update itself",
                 "Move Applier into your Applications folder, then open it from there so it can install updates.")
            self.staged = nil
            stagedVersion = nil
            return false
        }
        do {
            _ = try FileManager.default.replaceItemAt(current, withItemAt: staged)
            self.staged = nil
            stagedVersion = nil
            return true
        } catch {
            info("Applier couldn't update itself", "\(error.localizedDescription)")
            return false
        }
    }

    /// Opens the (new) app once this process has exited, at its new name if it was renamed on the way out.
    private static func relaunchAfterQuit() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while /bin/kill -0 \(getpid()) 2>/dev/null; do sleep 0.3; done; "
                       + "if [ -d \"$0\" ]; then /usr/bin/open \"$0\"; else /usr/bin/open \"$1\"; fi",
                       Bundle.main.bundleURL.path, renamedBundleURL.path]
        try? p.run()
    }

    // MARK: Renamed app

    /// Copies installed before the rename are …/Clipper.app (or Applicata.app); updates
    /// install in place, so the bundle keeps that name. Where Applier.app goes instead.
    nonisolated static var renamedBundleURL: URL {
        Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("Applier.app")
    }

    /// Renames an old-named bundle to Applier.app. Runs as the app quits, since renaming a
    /// running app can break it. Does nothing if Applier.app already exists there.
    nonisolated static func renameOldBundle() {
        let current = Bundle.main.bundleURL, target = renamedBundleURL
        let fm = FileManager.default
        guard ["Clipper.app", "Applicata.app"].contains(current.lastPathComponent),
              !current.path.contains("/AppTranslocation/"),
              fm.fileExists(atPath: current.path), !fm.fileExists(atPath: target.path),
              (try? fm.moveItem(at: current, to: target)) != nil else { return }
        LSRegisterURL(target as CFURL, true)   // so Finder, the Dock and Open With see the new name
    }

    private func info(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.runModal()
    }
}

struct UpdateError: Error, CustomStringConvertible {
    let description: String
    init(_ d: String) { description = d }
}

/// Applier › Check for Updates…
struct CheckForUpdatesMenuItem: View {
    @ObservedObject private var updater = Updater.shared
    var body: some View {
        Button(updater.checking ? "Checking for Updates…" : "Check for Updates…") {
            Task { await updater.check(manual: true) }
        }
        .disabled(updater.checking)
    }
}
