import AppKit
import Assist
import Ideas
import SwiftUI

/// Where the studio goes: asked once when the app first opens, and from Settings, Content.
@MainActor final class StudioPick: ObservableObject {
    static let askedKey = "studioAsked"
    let defaults: UserDefaults
    @Published private(set) var studio: Studio
    @Published var problem: String?

    init(defaults: UserDefaults = .standard, home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.defaults = defaults
        studio = Self.suggested(defaults, home: home)
    }

    /// The one there is, else a content library that is laid out like one already, else a new one in the home folder.
    static func suggested(_ defaults: UserDefaults, home: URL) -> Studio {
        if let now = Studio.folder(defaults) { return .look(at: now) }
        // Only a picked one: with a studio there is nothing to suggest.
        if let path = defaults.string(forKey: ContentLibrary.key), !path.isEmpty {
            let there = Studio.look(at: URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true))
            if there.wasThere { return there }
        }
        return .look(at: home)
    }

    /// Someone who picked folders, or was asked before, isn't asked again.
    static func isDue(_ defaults: UserDefaults) -> Bool {
        !defaults.bool(forKey: askedKey) && Studio.folder(defaults) == nil && ContentFolders.folder(ContentFolders.idea, defaults) == nil
    }

    func pick(_ place: URL) {
        studio = .look(at: place)
        problem = nil
    }

    /// True: the app reads from it now.
    func make() -> Bool {
        do {
            // What is there may have changed while the person was reading.
            let now = Studio.look(at: studio.root)
            guard now == studio else {
                studio = now
                problem = "Something in that folder just changed. Look again, then click once more."
                return false
            }
            try now.make()
            now.use(defaults)
            return true
        } catch {
            problem = "The folders couldn't be made there: \(error.localizedDescription) Pick another place."
            return false
        }
    }
}

struct StudioSheets: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Color.clear.sheet(isPresented: $model.showStudio, onDismiss: { model.studioClosed() }) {
            StudioSheet(pick: StudioPick(), done: { model.studioPicked() }, close: { model.showStudio = false }, learn: {
                model.showStudio = false
                model.explain("The studio folder")
            }).kitSheet()
        }
    }
}

struct StudioSheet: View {
    @StateObject private var pick: StudioPick
    let done: () -> Void, close: () -> Void, learn: () -> Void

    init(pick: @autoclosure @escaping () -> StudioPick, done: @escaping () -> Void, close: @escaping () -> Void, learn: @escaping () -> Void) {
        _pick = StateObject(wrappedValue: pick())
        (self.done, self.close, self.learn) = (done, close, learn)
    }

    private var studio: Studio { pick.studio }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Where should your studio live?").font(.system(size: 17, weight: .bold))
                Spacer()
                Button(action: learn) { Image(systemName: "questionmark.circle") }
                    .buttonStyle(.borderless).howTo("The studio folder").accessibilityLabel("How the studio folder works")
            }
            Text(studio.wasThere ? "This folder is laid out like a studio already. OpenCam uses it as it is, and changes nothing that is there."
                 : "One folder for your ideas, your scripts and what Claude makes. OpenCam sets it up, you pick the place.")
                .foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Image(systemName: "folder").foregroundStyle(.quiet)
                Text(Self.plain(studio.root)).lineLimit(1).truncationMode(.middle).help(studio.root.path)
                Spacer(minLength: 8)
                Button("Choose...") { choose() }.howTo("The studio folder", "Pick the place. A new folder named OpenCam goes in it, or the folder you pick is used if it is a studio already.")
            }
            .padding(.horizontal, 12).padding(.vertical, 9).plate()
            VStack(alignment: .leading, spacing: 7) {
                ForEach(studio.parts) { part in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(part.name).font(.system(size: 12.5, design: .monospaced)).frame(width: 118, alignment: .leading)
                        Text(Self.about(part.what)).font(.system(size: 12.5)).foregroundStyle(.quiet).lineLimit(1)
                        Spacer(minLength: 0)
                        if studio.wasThere { Text(part.isThere ? "Yours" : "New").font(.system(size: 11, weight: part.isThere ? .regular : .semibold)).foregroundStyle(part.isThere ? AnyShapeStyle(.quiet) : AnyShapeStyle(.white)) }
                    }
                }
            }
            .padding(.horizontal, 12)
            Text(guides).font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            if let problem = pick.problem { Text(problem).foregroundStyle(Kit.warn).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Text("You can change this in Settings, Content.").font(.callout).foregroundStyle(.quiet)
                Spacer()
                Button("Not now", action: close).keyboardShortcut(.cancelAction)
                Button(studio.wasThere ? "Use this folder" : "Make my studio") { if pick.make() { done() } }
                    .buttonStyle(.pillMain).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20).frame(width: 540)
    }

    private var guides: String {
        let way = "The layout follows ICM, where numbered folders are the steps and a short guide in each tells Claude what to do there."
        guard studio.wasThere else { return way }
        let n = studio.guides.count
        return n == 0 ? "\(way) Yours has its guides." : "\(way) Added to yours: \(studio.guides.joined(separator: ", "))."
    }

    static func about(_ what: Studio.Part.What) -> String {
        switch what {
        case .idea: "Ideas you haven't started"
        case .inProgress: "What you are writing, filming or editing"
        case .published: "What went out"
        case .skills: "How Claude does each kind of job"
        case .styles: "Looks you liked"
        case .config: "How you sound, and your rules"
        case .logs: "Every job, step by step, with its cost"
        }
    }

    static func plain(_ url: URL) -> String { (url.path as NSString).abbreviatingWithTildeInPath }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        panel.directoryURL = studio.wasThere ? studio.root : studio.root.deletingLastPathComponent()
        if panel.runModal() == .OK, let url = panel.url { pick.pick(url) }
    }
}
