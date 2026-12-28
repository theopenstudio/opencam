import AppKit
import Document
import Security
import SwiftUI

/// Switches to a newer version that was put in a folder on this Mac: `scripts/bundle.sh` does that when OpenCam is open. Downloads nothing.
@MainActor
final class Updater: ObservableObject {
    /// The version that's ready.
    @Published private(set) var ready: String?
    /// Something is running that a restart would end.
    @Published private(set) var busy = false
    /// Is something like that running now?
    var isBusy: () -> Bool = { false }
    private var timer: Timer?
    private var restart = false

    nonisolated static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Free the Cam/Update")
    }

    private var app: URL { Bundle.main.bundleURL }

    func begin() {
        look()
        let timer = Timer(timeInterval: 10, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func look() {
        askBusy()
        let app = app, known = ready
        Task {
            let found = await Task.detached { Self.update(in: Self.folder, for: app, known: known) }.value
            if ready != found { ready = found }
        }
    }

    @discardableResult func askBusy() -> Bool {
        let now = isBusy()
        if busy != now { busy = now }
        return now
    }

    func restartNow() {
        // It began since the button was drawn. The button goes, and comes back when it's done.
        guard !askBusy() else { return }
        restart = true
        NSApp.terminate(nil)
        restart = false  // it was cancelled
    }

    func willQuit() {
        if Self.update(in: Self.folder, for: app) != nil { Self.install(from: Self.folder, over: app) }
        guard restart else { return }
        Self.openAgain(app)
    }

    /// Opens it once this one is gone.
    nonisolated private static func openAgain(_ app: URL) {
        let open = Process()
        open.executableURL = URL(fileURLWithPath: "/bin/sh")
        open.arguments = ["-c", "n=0; while kill -0 \"$1\" 2>/dev/null && [ $n -lt 100 ]; do sleep 0.1; n=$((n+1)); done; exec /usr/bin/open \"$2\"", "sh", "\(ProcessInfo.processInfo.processIdentifier)", app.path]
        try? open.run()
    }

    // MARK: The name

    /// Until 1.71 the app was Free the Cam, and an update keeps the file's name. Renames the file. nil: there is nothing to rename, or it can't be.
    nonisolated static func renamed(_ app: URL) -> URL? {
        let new = app.deletingLastPathComponent().appendingPathComponent("OpenCam.app"), fm = FileManager.default
        guard app.lastPathComponent == "Free the Cam.app", !fm.fileExists(atPath: new.path), (try? fm.moveItem(at: app, to: new)) != nil else { return nil }
        return new
    }

    /// True: it was renamed, and opens again once this one ends.
    nonisolated static func takesNewName() -> Bool {
        guard let new = renamed(Bundle.main.bundleURL) else { return false }
        openAgain(new)
        return true
    }

    // MARK: The work

    nonisolated static func staged(_ folder: URL) -> URL { folder.appendingPathComponent("OpenCam.app") }

    private nonisolated static func info(_ app: URL) -> (id: String, version: String)? {
        guard let all = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")), let id = all["CFBundleIdentifier"] as? String, let v = all["CFBundleShortVersionString"] as? String else { return nil }
        return (id, v)
    }

    /// The version of a newer, whole copy. `known` was checked before.
    nonisolated static func update(in folder: URL, for app: URL, known: String? = nil) -> String? {
        let new = staged(folder)
        guard app.pathExtension == "app", let a = info(app), let b = info(new), a.id == b.id, b.version.compare(a.version, options: .numeric) == .orderedDescending,
              FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path) else { return nil }
        return b.version == known || isWhole(new) ? b.version : nil
    }

    nonisolated static func isWhole(_ app: URL) -> Bool {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else { return false }
        return SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate), nil) == errSecSuccess
    }

    /// Only moves, so it's done at once or not at all.
    @discardableResult nonisolated static func install(from folder: URL, over app: URL) -> Bool {
        let fm = FileManager.default, new = staged(folder), past = folder.appendingPathComponent("Old"), old = past.appendingPathComponent(UUID().uuidString + ".app")
        // An app with an add-on inside leaves it to the one that takes its place.
        AddOns.carryOver(from: app)
        do {
            let before = (try? fm.contentsOfDirectory(at: past, includingPropertiesForKeys: nil)) ?? []
            try fm.createDirectory(at: past, withIntermediateDirectories: true)
            try fm.moveItem(at: app, to: old)
            do { try fm.moveItem(at: new, to: app) } catch {
                try fm.moveItem(at: old, to: app)
                return false
            }
            for url in before { try? fm.removeItem(at: url) }
            return true
        } catch { return false }
    }
}

struct UpdateNotice: View {
    @ObservedObject var model: AppModel
    @ObservedObject var updater: Updater

    static let button = "Update ready, restart"
    static func message(_ version: String) -> String { "New version: OpenCam \(version)." }

    var body: some View {
        if let version = updater.ready {
            NoticeRow(message: Self.message(version), kind: .success, visible: !updater.busy && !model.cantRestart, extra: Button(Self.button) { updater.restartNow() }.focusable(false).howTo(Self.button))
        }
    }
}

extension AppModel {
    /// What a restart for an update waits for: everything it would stop, or that isn't saved yet. A job that waits for the person doesn't count.
    var cantRestart: Bool {
        state != .idle || mustFinish || warming || countdown != nil || present.keepsOpen
            || call.isOn || closingCall
            || exporting || importing?.running == true || rough.runs.count > 0
            || SnippetModel.shared.isOn || SnippetModel.shared.isMaking
            || !AddOnStore.shared.adding.isEmpty
            || jobs.all.contains { [.working, .waiting].contains($0.job.state) }
            || prompter.draft?.changed == true
    }
}
