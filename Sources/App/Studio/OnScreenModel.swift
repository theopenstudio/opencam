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
    /// Another background was picked, or none.
    var onBackground: (OnScreenItem?) -> Void = { _ in }

    let folder: URL
    /// Makes what plays a sound. Tests swap it for a silent one.
    var player: (URL) throws -> any SoundPlaying = { try SoundPlayer($0) }
    private var playing: [String: any SoundPlaying] = [:]
    private var pictures: [String: NSImage] = [:], thumbs: [String: NSImage] = [:]
    private var ending: [String: Task<Void, Never>] = [:]
    private var file: URL { folder.appendingPathComponent("studio.json") }

    /// A test never reads or changes the person's own.
    private static var own: URL {
        NSClassFromString("XCTestCase") == nil ? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Free the Cam/Studio")
            : FileManager.default.temporaryDirectory.appendingPathComponent("Studio-\(UUID().uuidString)")
    }

    init(folder: URL? = nil) {
        let folder = folder ?? Self.own
        self.folder = folder
        guard let data = try? Data(contentsOf: file) else { return }
        if let kit = try? JSONDecoder().decode(OnScreenKit.self, from: data) { self.kit = kit } else {
            // It can't be read: it is kept under another name, so saving never writes over it.
            try? FileManager.default.moveItem(at: file, to: folder.appendingPathComponent("studio-\(UUID().uuidString.prefix(8)).json"))
        }
        // The watermark from the last time is on from the start.
        if let logo = kit.items.first(where: { $0.id == kit.logo && $0.kind == .logo && $0.seconds == nil }), url(logo) != nil { up = [logo.id] }
    }

    func items(_ kinds: OnScreenItem.Kind...) -> [OnScreenItem] { kit.items.filter { kinds.contains($0.kind) } }
    var showing: [OnScreenItem] { up.compactMap { id in kit.items.first { $0.id == id } } }
    func url(_ item: OnScreenItem) -> URL? { item.file.flatMap { Layer.file($0, in: folder) } }

    // MARK: Showing

    func toggle(_ id: String) { up.contains(id) ? hide(id) : show(id) }

    func show(_ id: String) {
        guard let item = kit.items.first(where: { $0.id == id }), !up.contains(id) else { return }
        if item.kind != .banner, url(item) == nil { return onProblem("\(item.label) isn't in the Studio's folder any more. Add it again.") }
        // One banner, one watermark, one overlay and one picture at a time.
        // Sounds play together.
        for other in showing where other.kind == item.kind && item.kind != .sound { hide(other.id) }
        if item.kind == .sound { guard play(item) else { return } }
        up.append(id)
        onChange(item, true)
        if item.kind == .logo, item.seconds == nil { kept { $0.logo = id } }
        ending[id]?.cancel()
        ending[id] = item.seconds.map { seconds in
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(seconds))
                if !Task.isCancelled { self?.hide(id) }
            }
        }
    }

    private func play(_ item: OnScreenItem) -> Bool {
        do {
            guard let url = url(item) else { throw CocoaError(.fileNoSuchFile) }
            let one = try player(url)
            one.volume = item.volume ?? 1
            one.onEnd = { [weak self] in
                guard let self, up.contains(item.id) else { return }
                hide(item.id)
                if kit.items.first(where: { $0.id == item.id })?.repeats == true { show(item.id) }
            }
            guard one.start() else { throw CocoaError(.fileReadCorruptFile) }
            playing[item.id] = one
            return true
        } catch {
            onProblem("Could not play \(item.label): \(error.localizedDescription)")
            return false
        }
    }

    func hide(_ id: String) {
        guard let i = up.firstIndex(of: id) else { return }
        playing.removeValue(forKey: id)?.stop()
        ending.removeValue(forKey: id)?.cancel()
        up.remove(at: i)
        if let item = kit.items.first(where: { $0.id == id }) { onChange(item, false) }
        if kit.logo == id { kept { $0.logo = nil } }
    }

    /// Nobody can see the list any more, so nothing goes on playing.
    func stopSounds() { for item in showing where item.kind == .sound { hide(item.id) } }

    // MARK: Changing

    /// What shows and changed by this is taken off and put back, so the take has both.
    func change(_ body: (inout OnScreenKit) -> Void) {
        var new = kit
        body(&new)
        guard new != kit else { return }
        let changed = showing.filter { item in new.items.first { $0.id == item.id }.map { new.layer($0).looks != kit.layer(item).looks } ?? true }
        for item in changed { onChange(item, false) }
        kit = new
        for (id, one) in playing { one.volume = new.items.first { $0.id == id }?.volume ?? 1 }
        up.removeAll { id in !new.items.contains { $0.id == id } }
        for item in changed { if let now = new.items.first(where: { $0.id == item.id }) { onChange(now, true) } }
        save()
    }

    /// What was picked, for the next time. Nothing that shows changes by it.
    private func kept(_ body: (inout OnScreenKit) -> Void) {
        var new = kit
        body(&new)
        guard new != kit else { return }
        kit = new
        save()
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let e = JSONEncoder()
            e.outputFormatting = [.prettyPrinted, .sortedKeys]
            try e.encode(kit).write(to: file, options: .atomic)
        } catch { onProblem("Could not save your banners and pictures: \(error.localizedDescription)") }
    }

    /// A new overlay takes the old one's place. Of the rest there can be many. Its id, when it's there.
    @discardableResult func add(_ kind: OnScreenItem.Kind, file source: URL) -> String? {
        guard let item = bring(kind, source) else { return nil }
        change { kit in
            if kind == .overlay { kit.items.removeAll { $0.kind == kind } }
            kit.items.append(item)
        }
        return item.id
    }

    /// Copied into the Studio's folder.
    private func bring(_ kind: OnScreenItem.Kind, _ source: URL) -> OnScreenItem? {
        let fits = kind == .sound ? ProjectAssets.isSound(source) : ProjectAssets.kind(source) == .picture && NSImage(contentsOf: source) != nil
        guard fits else {
            onProblem("\(source.lastPathComponent) isn't a \(kind == .sound ? "sound" : "picture") OpenCam can use.")
            return nil
        }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let name = UUID().uuidString + "." + source.pathExtension.lowercased()
            try FileManager.default.copyItem(at: source, to: folder.appendingPathComponent(name))
            return .init(kind, file: name, name: source.deletingPathExtension().lastPathComponent)
        } catch {
            onProblem("Could not add \(source.lastPathComponent): \(error.localizedDescription)")
            return nil
        }
    }

    /// Off the list. Its file stays in the Studio's folder.
    func remove(_ id: String) {
        hide(id)
        change { $0.items.removeAll { $0.id == id } }
    }

    // MARK: Behind the tiles

    var background: OnScreenItem? { kit.backgrounds.first { $0.id == kit.background } }

    @discardableResult func addBackground(_ source: URL) -> String? {
        guard let item = bring(.picture, source) else { return nil }
        change { $0.backgrounds.append(item) }
        return item.id
    }

    /// nil: the plain color.
    func useBackground(_ id: String?) {
        let item = id.flatMap { id in kit.backgrounds.first { $0.id == id } }
        if let item, url(item) == nil { return onProblem("\(item.label) isn't in the Studio's folder any more. Add it again.") }
        keepBackground(item?.id)
        onBackground(item)
    }

    /// The one there is now, after an undo too.
    func keepBackground(_ id: String?) { kept { $0.background = id } }

    /// Off the list. Its file stays in the Studio's folder, and takes have their own copy.
    func removeBackground(_ id: String) {
        if kit.background == id { useBackground(nil) }
        change { $0.backgrounds.removeAll { $0.id == id } }
    }

    /// Small, for the strips: a photo can be very large.
    func thumb(_ item: OnScreenItem) -> NSImage? {
        guard let file = item.file else { return nil }
        if let there = thumbs[file] { return there }
        let small: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 240]
        let image = url(item).flatMap { CGImageSourceCreateWithURL($0 as CFURL, nil) }.flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, small as CFDictionary) }.map { NSImage(cgImage: $0, size: .zero) }
        thumbs[file] = image
        return image
    }

    func picture(_ item: OnScreenItem) -> NSImage? {
        guard let file = item.file, item.kind != .sound else { return nil }
        if let there = pictures[file] { return there }
        let image = url(item).flatMap { NSImage(contentsOf: $0) }
        pictures[file] = image
        return image
    }

    // MARK: After the take

    /// The layer for a take at `movie`, with its file copied into the take's project.
    /// Where it is in a frame of that size.
    func layer(_ item: OnScreenItem, in frame: CGSize?) -> Layer {
        guard item.kind == .logo, let frame, frame.width > 1, frame.height > 1, let p = picture(item)?.size, p.width > 0, p.height > 0 else { return kit.layer(item) }
        return kit.layer(item, shape: p.width / p.height * frame.height / frame.width)
    }

    func layer(_ item: OnScreenItem, for movie: URL, in frame: CGSize? = nil) throws -> Layer {
        var l = layer(item, in: frame)
        if item.kind != .banner {
            guard let url = url(item) else { throw CocoaError(.fileNoSuchFile) }
            l.asset = item.kind == .sound ? try ProjectAssets.addSound(url, for: movie) : try ProjectAssets.add(url, for: movie).asset
            // It may have been playing for a while.
            if item.kind == .sound { l.from = playing[item.id]?.position ?? 0 }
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
