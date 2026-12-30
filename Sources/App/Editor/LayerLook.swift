import Document
import Editing
import SwiftUI

extension Layer.Kind {
    /// One of them, and its row.
    var title: String { switch self { case .transition: "Transition"; case .zoom: "Zoom"; case .caption: "Caption"; case .broll: "B-roll"; case .picture: "Picture"; case .graphic: "Graphic"; case .sound: "Sound" } }
    var row: String { self == .broll ? title : title + "s" }

    /// The same in the words, on the strip and on the picture.
    var rgb: (Double, Double, Double) {
        switch self {
        case .transition: (255, 150, 130)
        case .zoom: (140, 200, 255)
        case .caption: (255, 233, 170)
        case .broll: (123, 224, 160)
        case .picture: (203, 170, 255)
        case .graphic: (255, 158, 206)
        case .sound: (120, 226, 224)
        }
    }
    var color: Color { Color(.sRGB, red: rgb.0 / 255, green: rgb.1 / 255, blue: rgb.2 / 255) }
    var nsColor: NSColor { NSColor(srgbRed: rgb.0 / 255, green: rgb.1 / 255, blue: rgb.2 / 255, alpha: 1) }
    /// Words on the solid color.
    static let ink = NSColor(srgbRed: 0x10 / 255, green: 0x20 / 255, blue: 0x2e / 255, alpha: 1)
}

extension Layer {
    /// What its chip and its bar say.
    var chip: String {
        kind == .broll ? "\(label), \(Int(length.rounded()))s" : label
    }

    /// "0:46 to 0:49".
    var when: String { "\(Self.clock(start)) to \(Self.clock(end))" }
    static func clock(_ t: Double) -> String { let s = max(0, Int(t)); return String(format: "%d:%02d", s / 60, s % 60) }

    /// Covers the whole picture, so a click there isn't for it until it is selected.
    var isWhole: Bool { box.width >= 0.95 && box.height >= 0.95 }
}

extension Layer.Enter {
    var title: String { switch self { case .cut: "At once"; case .fade: "Fade"; case .pop: "Pop"; case .slide: "Slide" } }
}

/// The split in the menu of one layer, mask or note. `view`: under the mouse, in the timeline's time, or nil to split at the playhead, offered only where it can be.
struct SplitItem: View {
    let edit: EditorModel
    var view: Double?
    let can: (Double) -> Bool
    let split: (Double) -> Void

    var body: some View {
        if let view {
            Button("Split Here") {
                edit.scrub(to: view)
                split(edit.recorded(at: view))
            }.disabled(!can(edit.recorded(at: view))).howTo("Split")
        } else if can(edit.head.recorded) {
            Button("Split at Playhead") { split(edit.head.recorded) }.howTo("Split")
        }
    }
}

struct LayerMenu: View {
    let edit: EditorModel
    let id: String
    /// Where the mouse is on its bar, in the timeline's time.
    var at: Double?

    var body: some View {
        if edit.timeline.layer(id)?.kind == .caption {
            if edit.captions.count > 1 { Button("Put All Captions Here") { edit.putAllCaptions(where: id) } }
            Menu("Place") { ForEach(CaptionPlace.allCases, id: \.self) { p in Button(p.name) { edit.placeCaption(id, at: p) } } }
            CaptionCutMenus(edit: edit, id: id)
            Divider()
        }
        if let l = edit.timeline.layer(id), l.canHide {
            Button(l.isHidden ? "Show This" : "Hide This") { edit.hideLayer(id, !l.isHidden) }.howTo("Hide on the timeline")
        }
        if edit.timeline.layer(id)?.kind?.isPlaced == true { LayerOrderMenu(edit: edit, id: id) }
        SplitItem(edit: edit, view: at, can: { edit.canSplitLayer(id, at: $0) }, split: { edit.splitLayer(id, at: $0) })
        Button("Duplicate") { edit.duplicateLayer(id) }
        Button("Delete") { edit.deleteLayer(id) }
    }
}

/// The menu of a row under the timeline: all of it out of the picture, or back.
struct LayerRowMenu: View {
    let edit: EditorModel
    let kind: Layer.Kind

    var body: some View {
        let all = edit.timeline.layers(kind)
        if all.contains(where: { $0.canHide && !$0.isHidden }) { Button("Hide \(kind.row)") { edit.hideRow(kind, true) }.howTo("Hide on the timeline") }
        if all.contains(where: \.isHidden) { Button("Show \(kind.row)") { edit.hideRow(kind, false) }.howTo("Hide on the timeline") }
    }
}

/// Which layer is over which: B-roll, pictures, graphics and captions share the picture, and a caption can be under a picture.
struct LayerOrderMenu: View {
    let edit: EditorModel
    let id: String

    var body: some View {
        Menu("Order") {
            ForEach(Restack.allCases, id: \.self) { move in
                Button(move.title) { edit.restackLayer(id, move) }.disabled(!edit.timeline.canRestack(id, move))
            }
        }
        .help("Pictures, B-roll, graphics and captions lie over each other in this order. Forward and Backward pass the next one that shows at the same time.")
    }
}

/// Cutting a caption: in two at a word, or one word out of it. The recording is never touched.
struct CaptionCutMenus: View {
    let edit: EditorModel
    let id: String

    var body: some View {
        if let l = edit.timeline.layer(id), l.kind == .caption {
            let words = CaptionSplit.words(l.words ?? "")
            if words.count > 1 {
                Menu("Split Before") { ForEach(Array(words.enumerated()).dropFirst(), id: \.offset) { item in Button(item.element) { edit.splitCaption(id, before: item.offset) } } }
                Menu("Delete Word") { ForEach(Array(words.enumerated()), id: \.offset) { item in Button(item.element) { edit.removeCaptionWord(id, word: item.offset) } } }
            }
        }
    }
}
