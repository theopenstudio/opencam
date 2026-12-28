import Foundation

/// What decides which camera is used: every one the Mac reports, unless the person hid it.
struct CameraFacts: Equatable {
    enum Kind { case external, builtIn, iPhone }
    let id: String, name: String, kind: Kind

    /// The chosen camera first. When it isn't there: an Osmo, another camera of its own, the Mac's, then an iPhone.
    static func pick(_ all: [CameraFacts], saved: String?, hidden: Set<String>) -> CameraFacts? {
        let shown = all.filter { !hidden.contains($0.id) }
        return shown.first { $0.id == saved } ?? shown.first { CaptureEngine.isOsmo($0.name) }
            ?? shown.first { $0.kind == .external } ?? shown.first { $0.kind == .builtIn } ?? shown.first
    }
}
