import AppKit
import CoreImage
import Document
import Render

/// What can be put over the picture in the Studio, and what is there now.
@MainActor
final class OnScreenModel: ObservableObject {
    @Published private(set) var kit = OnScreenKit()
    /// The ids of what shows now, the last one shown last.
    @Published private(set) var up: [String] = []
    /// An item came on or went away.
    var onChange: (OnScreenItem, Bool) -> Void = { _, _ in }
    var onProblem: (String) -> Void = { _ in }

    let folder: URL
    private var pictures: [String: NSImage] = [:]
    private var ending: [String: Task<Void, Never>] = [:]
    private var file: URL { folder.appendingPathComponent("studio.json") }

    init(folder: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Free the Cam/Studio")) {
        self.folder = folder
        guard let data = try? Data(contentsOf: file) else { return }
        if let kit = try? JSONDecoder().decode(OnScreenKit.self, from: data) { self.kit = kit } else {
            // It can't be read: it is kept under another name, so saving never writes over it.
            try? FileManager.default.moveItem(at: file, to: folder.appendingPathComponent("studio-\(UUID().uuidString.prefix(8)).json"))
        }
    }

    func items(_ kinds: OnScreenItem.Kind...) -> [OnScreenItem] { kit.items.filter { kinds.contains($0.kind) } }
    var showing: [OnScreenItem] { up.compactMap { id in kit.items.first { $0.id == id } } }
    func url(_ item: OnScreenItem) -> URL? { item.file.flatMap { Layer.file($0, in: folder) } }

    // MARK: Showing

    func toggle(_ id: String) { up.contains(id) ? hide(id) : show(id) }

    func show(_ id: String) {
        guard let item = kit.items.first(where: { $0.id == id }), !up.contains(id) else { return }
        if item.kind != .banner, url(item) == nil { return onProblem("\(item.label) isn't in the Studio's folder any more. Add it again.") }
        // One banner, one logo, one overlay and one picture at a time.
        for other in showing where other.kind == item.kind { hide(other.id) }
        up.append(id)
        onChange(item, true)
        ending[id]?.cancel()
        ending[id] = item.seconds.map { seconds in
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(seconds))
                if !Task.isCancelled { self?.hide(id) }
            }
        }
    }

    func hide(_ id: String) {
        guard let i = up.firstIndex(of: id) else { return }
        ending.removeValue(forKey: id)?.cancel()
        up.remove(at: i)
        if let item = kit.items.first(where: { $0.id == id }) { onChange(item, false) }
    }

    // MARK: Changing

    /// What shows and changed by this is taken off and put back, so the take has both.
    func change(_ body: (inout OnScreenKit) -> Void) {
        var new = kit
        body(&new)
        guard new != kit else { return }
        let changed = showing.filter { item in new.items.first { $0.id == item.id }.map { new.layer($0).looks != kit.layer(item).looks } ?? true }
        for item in changed { onChange(item, false) }
        kit = new
        up.removeAll { id in !new.items.contains { $0.id == id } }
        for item in changed { if let now = new.items.first(where: { $0.id == item.id }) { onChange(now, true) } }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let e = JSONEncoder()
            e.outputFormatting = [.prettyPrinted, .sortedKeys]
            try e.encode(kit).write(to: file, options: .atomic)
        } catch { onProblem("Could not save your banners and pictures: \(error.localizedDescription)") }
    }

    func add(_ kind: OnScreenItem.Kind, file source: URL) {
        guard ProjectAssets.kind(source) == .picture, NSImage(contentsOf: source) != nil else { return onProblem("\(source.lastPathComponent) isn't a picture OpenCam can use.") }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let name = UUID().uuidString + "." + source.pathExtension.lowercased()
            try FileManager.default.copyItem(at: source, to: folder.appendingPathComponent(name))
            change { kit in
                if kind == .logo || kind == .overlay { kit.items.removeAll { $0.kind == kind } }
                kit.items.append(.init(kind, file: name, name: source.deletingPathExtension().lastPathComponent))
            }
        } catch { onProblem("Could not add \(source.lastPathComponent): \(error.localizedDescription)") }
    }

    /// Off the list. Its file stays in the Studio's folder.
    func remove(_ id: String) {
        hide(id)
        change { $0.items.removeAll { $0.id == id } }
    }

    func picture(_ item: OnScreenItem) -> NSImage? {
        guard let file = item.file else { return nil }
        if let there = pictures[file] { return there }
        let image = url(item).flatMap { NSImage(contentsOf: $0) }
        pictures[file] = image
        return image
    }

    // MARK: After the take

    /// The layer for a take at `movie`, with its file copied into the take's project.
    func layer(_ item: OnScreenItem, for movie: URL) throws -> Layer {
        var l = kit.layer(item)
        if item.kind != .banner {
            guard let url = url(item) else { throw CocoaError(.fileNoSuchFile) }
            l.asset = try ProjectAssets.add(url, for: movie).asset
        }
        return l
    }

    static func attach(to movie: URL, _ take: Take) throws {
        guard !take.shown.isEmpty else { return }
        var edit = try Edit.load(for: movie)
        var t = edit.timeline ?? Timeline(marks: take.marks, splits: take.splits, removed: take.removed)
        t.addShown(take.shown)
        edit.timeline = t
        try edit.save(for: movie)
    }
}

private extension Layer {
    /// Everything but its id.
    var looks: Layer {
        var l = self
        l.id = "x"
        return l
    }
}
