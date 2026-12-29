import AppKit
import Document
import Editing
import SwiftUI
import Transcription

/// What the Items panel lists, one kind at a time.
enum ItemKind: String, CaseIterable {
    case repeats, pauses, fillers, cuts, slips, blurs, stars, parts

    /// What was taken out of the video. The others are what was put in.
    static let cutting: [ItemKind] = [.repeats, .pauses, .fillers, .cuts, .slips]
    /// What is looked for, and listed as found and cut.
    static let finding: [ItemKind] = [.repeats, .pauses, .fillers, .slips]
    var isCut: Bool { Self.cutting.contains(self) }

    /// What its cuts are called.
    var why: String { self == .repeats ? "Repeat" : self == .fillers ? "Filler" : self == .pauses ? Timeline.Cut.pause : label }

    var label: String { self == .cuts ? "My cuts" : self == .parts ? "Added part" : self == .blurs ? "Masking" : rawValue.capitalized }
    var color: Color {
        switch self {
        case .blurs: return .purple
        case .stars: return .yellow
        case .parts: return .blue
        default: return .red
        }
    }

    init(_ cut: Timeline.Cut) {
        if cut.fill != nil { self = .parts } else {
            switch cut.why {
            case "Filler": self = .fillers
            case Timeline.Cut.pause: self = .pauses
            case "Repeat": self = .repeats
            default: self = cut.hint == nil ? .cuts : .slips
            }
        }
    }
}

enum ItemID: Hashable { case cut(UUID), blur(UUID), star(Double) }

struct Item: Identifiable, Equatable {
    let id: ItemID
    let start: Double
    let title: String, detail: String
    var cut: Timeline.Cut?
}

extension EditorModel {
    func items(_ kind: ItemKind) -> [Item] {
        switch kind {
        case .blurs:
            return timeline.hidden.sorted { $0.start < $1.start }.map {
                Item(id: .blur($0.id), start: $0.start, title: "Masking", detail: "\(clockText($0.start)) to \(clockText($0.end))")
            }
        case .stars: return timeline.stars.map { Item(id: .star($0), start: $0, title: "Star", detail: clockText($0)) }
        default:
            return timeline.cuts.filter { $0.gone != true && ItemKind($0) == kind }.sorted { $0.start < $1.start }.map(item)
        }
    }

    /// How a cut is listed.
    func item(_ cut: Timeline.Cut) -> Item {
        let said = cut.fill == nil ? spoken(cut.start, cut.end) : ""
        var detail = "\(clockText(cut.start)), \(String(format: "%.1f s", cut.fill?.length ?? cut.end - cut.start))"
        if let hint = cut.hint, !hint.reason.isEmpty { detail += ". \(hint.by.map { "\($0): " } ?? "")\(hint.reason)" }
        return Item(id: .cut(cut.id), start: cut.start, title: said.isEmpty ? cut.why : "\u{201C}\(said)\u{201D}", detail: detail, cut: cut)
    }

    func count(_ kind: ItemKind) -> Int {
        switch kind {
        case .blurs: return timeline.hidden.count
        case .stars: return timeline.stars.count
        default: return timeline.cuts.filter { $0.gone != true && ItemKind($0) == kind }.count
        }
    }

    /// What was said there, if there is a transcript.
    func spoken(_ start: Double, _ end: Double) -> String {
        guard case let .ready(words) = words else { return "" }
        return words.filter { $0.cut == nil && ($0.start + $0.end) / 2 >= start && ($0.start + $0.end) / 2 < end }.map(\.text).joined(separator: " ")
    }
}

/// The right side of the editor.
struct ItemsPanel: View {
    let model: AppModel
    @ObservedObject var edit: EditorModel
    /// Starts with Already cut open. For pictures of the panel.
    var cutsOpen = false
    @AppStorage("editTab") private var panel = "transcript"
    @Environment(\.fit) private var fit

    /// Sound is offered only for a take with its own voice. Asked for on one without, Items shows.
    private var shown: String { panel == "sound" && edit.take.wav == nil ? "cuts" : panel }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            KitTabs(tabs: tabs, picked: Binding(get: { shown }, set: { panel = $0 }))
            .howTo("Pick a type", "Transcript lets you cut by deleting words. Items lists what was found to cut, what is cut, masking and stars. Your own cuts are under My cuts, by the picture. Color changes how the picture looks."
                + (edit.take.wav != nil ? " Sound changes how your voice sounds." : "")
                + (showsRoom ? " Expansion widens your frame with a bigger scene made by AI." : "")
                + " Overlays adds captions anytime and lists your notes for Claude-made overlays.")
            if let problem = edit.problem { Text(problem).font(.system(size: 13)).foregroundStyle(Kit.amber) }
            if shown == "transcript" {
                TranscriptPanel(model: model, edit: edit)
            } else if shown == "color" {
                ColorPanel(edit: edit, color: edit.color)
            } else if shown == "sound" {
                SoundPanel(edit: edit)
            } else if shown == "room" {
                RoomPanel(edit: edit)
            } else if shown == "overlays" {
                OverlaysPanel(model: model, edit: edit, jobs: model.jobs)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        LayersInItems(model: model, edit: edit)
                        if case .ready = edit.words { CleanUpTools(edit: edit, cleaner: edit.cleaner) } else { transcriptFirst }
                        KitLine()
                        Flow(spacing: 5, line: 5) { ForEach(ItemKind.finding.filter { $0 != .slips || edit.kind == .slips || edit.left(.slips) > 0 || !edit.cutOnes(.slips).isEmpty }, id: \.self) { chip($0) } }
                        Flow(spacing: 5, line: 5) { ForEach([ItemKind.blurs, .stars], id: \.self) { chip($0) } }
                        KitLine()
                        section
                        CleanUp(model: model, library: model.library, takes: [edit.take])
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .buttonStyle(.pill)
        .glass()
        .onChange(of: edit.selection) { _, new in if case .blur? = new { panel = "cuts" } }
        .onChange(of: edit.pickedKey) { _, new in if new != nil { panel = "cuts" } }
        .onChange(of: panel) { edit.clearPicks() }
        .task { edit.autoFind() }
    }

    /// Room is there only while the take has a room, or once Frame: room opened it.
    private var showsRoom: Bool { edit.timeline.room != nil || panel == "room" }
    private var tabs: [(tag: String, name: String, icon: String)] {
        var all = [("transcript", "Transcript", "text.alignleft"), ("cuts", "Items", "list.bullet"), ("color", "Color", "paintpalette")]
        if edit.take.wav != nil { all.append(("sound", "Sound", "waveform")) }
        if showsRoom { all.append(("room", "Expansion", "arrow.up.left.and.arrow.down.right")) }
        all.append(("overlays", "Overlays", "square.3.layers.3d"))
        return all.map { (tag: $0.0, name: $0.1, icon: $0.2) }
    }

    @ViewBuilder private var section: some View {
        switch edit.kind {
        case .repeats, .pauses, .fillers, .slips: FoundSection(model: model, edit: edit, finder: edit.finder, kind: edit.kind, open: cutsOpen).id(edit.kind)
        case .cuts: Others(edit: edit)
        case .blurs:
            if edit.hasScreenToCheck {
                KeysSection(edit: edit)
                KitLine()
            }
            Others(edit: edit)
        case .stars: Others(edit: edit)
        case .parts: Others(edit: edit)
        }
    }

    private func chip(_ kind: ItemKind) -> some View {
        let on = edit.kind == kind
        var n = kind.isCut && kind != .cuts ? edit.left(kind) : edit.count(kind)
        // Masking counts what was found too: covered, and asked about.
        if kind == .blurs { n += edit.keyRows.filter { $0.key.isCovered || $0.key.asks }.count }
        return Button { edit.show(kind) } label: {
            HStack(spacing: 4) {
                Circle().fill(kind.color).frame(width: 7, height: 7)
                Text(kind.label)
                if n > 0 { Text("\(n)").monospacedDigit().opacity(0.7) }
            }
            .font(.system(size: 12, weight: .semibold)).lineLimit(1).fixedSize()
            .foregroundStyle(on ? Color.black : .white.opacity(n > 0 ? 1 : 0.55))
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(on ? Color.white : Kit.fill, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain).focusable(false)
        .howTo("Pick a type")
        .accessibilityLabel(n > 0 ? "\(kind.label), \(n)" : kind.label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var transcriptFirst: some View {
        Button("Make transcript first") { panel = "transcript" }.focusable(false).howTo("Make transcript", "Clean up reads your transcript. Make one first.")
    }
}

/// Blurs, stars, and a part that is selected.
struct Others: View {
    @ObservedObject var edit: EditorModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Group {
                switch edit.kind {
                case .blurs: BlurButton(edit: edit)
                case .stars: Button("Star this spot") { edit.star() }.howTo("Star")
                default: EmptyView()
                }
            }
            .focusable(false)
            let items = edit.kind == .cuts ? edit.items(.cuts).filter { edit.picked.contains($0.id) } : edit.items(edit.kind)
            if items.isEmpty { Text(empty).font(.callout).foregroundStyle(.quiet) } else {
                let blurs = edit.pickedBlurs
                if !blurs.isEmpty { BlurSettings(edit: edit, blurs: blurs) }
                LazyVStack(spacing: 6) { ForEach(items) { ItemRow(edit: edit, item: $0, mode: edit.kind == .cuts ? .cut : .plain) } }
            }
        }
    }

    private var empty: String {
        switch edit.kind {
        case .blurs: return "No masking yet. Press B and drag over what to hide."
        case .stars: return "No stars yet. Press K at a moment you like."
        case .cuts: return "Click one of your cuts on the timeline to see it here."
        default: return "Click a part on the timeline to change it here."
        }
    }
}

/// The cuts you made, by hand or in the transcript, next to Show cuts in the toolbar. It opens the list.
struct MyCutsButton: View {
    @ObservedObject var edit: EditorModel
    @State private var open = false
    /// Starts open. For pictures.
    var shown = false

    var body: some View {
        let n = edit.count(.cuts)
        Button { open.toggle() } label: {
            HStack(spacing: 4) {
                Text(n > 0 ? "My cuts \(n)" : "My cuts").lineLimit(1).fixedSize()
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
            }
        }
        .buttonStyle(.pill).focusable(false).disabled(n == 0)
        .howTo("My cuts")
        .accessibilityLabel(n > 0 ? "My cuts, \(n)" : "My cuts")
        .popover(isPresented: Binding(get: { open && n > 0 }, set: { open = $0 }), arrowEdge: .bottom) { MyCuts(edit: edit).padding(12).frame(width: 300).frame(maxHeight: 360).kitSheet() }
        .onAppear { open = shown }
    }
}

/// The list in the popover of My cuts.
struct MyCuts: View {
    @ObservedObject var edit: EditorModel

    var body: some View {
        let items = edit.items(.cuts), cuts = items.compactMap(\.cut)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle().fill(ItemKind.cuts.color).frame(width: 7, height: 7)
                Text("My cuts \(cuts.count)").font(.system(size: 12, weight: .semibold))
                Spacer(minLength: 0)
                if cuts.count > 1 { Button("Undo all") { edit.putBack(cuts.map(\.id)) }.controlSize(.small).howTo("Undo a cut", "Takes every cut of yours out of the video again, as one undo step.") }
            }
            if edit.agentCuts > 0 { Button("Undo Claude's cuts (\(edit.agentCuts))") { edit.undoAgents() }.controlSize(.small).howTo("Cuts by Claude", "Everything Claude cut by itself stays in the video. Undo cuts it again.") }
            if items.isEmpty { Text("No cuts of your own. Press I where a bad part starts and O where it ends.").font(.callout).foregroundStyle(.quiet) } else {
                ScrollView { LazyVStack(spacing: 6) { ForEach(items) { ItemRow(edit: edit, item: $0, mode: .cut) } } }
            }
        }
        .focusable(false)
    }
}

/// How a cut is shown in its list.
struct ItemRow: View {
    enum Mode { case plain, cut }
    @ObservedObject var edit: EditorModel
    let item: Item
    let mode: Mode

    private func play(_ r: Timeline.Range, _ help: String) -> some View {
        Button { edit.play(r) } label: { Image(systemName: "play.fill") }.buttonStyle(.plain).howTo("Cut it or not", help).accessibilityLabel(help)
    }

    var body: some View {
        let picked = edit.picked.contains(item.id), cut = item.cut?.fill == nil ? item.cut : nil, waiting = cut?.on == false
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title).font(.system(size: 13, weight: .semibold)).strikethrough(cut != nil && !waiting, color: .red).lineLimit(3)
                    Text(item.detail).font(.system(size: 12)).monospacedDigit().foregroundStyle(.quiet).lineLimit(3)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if cut == nil {
                    Button { edit.remove([item.id]) } label: { Image(systemName: "trash") }
                        .help("Deletes this. Undo brings it back.").accessibilityLabel("Delete \(item.title), \(item.detail)")
                }
            }
            if let cut {
                Flow(spacing: 6) {
                    if waiting { play(.init(start: cut.start, end: cut.end), "Plays this part.") }
                    if mode == .cut && !waiting {
                        Button("Undo") { edit.putBack([cut.id]) }.howTo("Undo a cut", "Takes this cut out of the video again. A cut that was found goes back to the list of finds. One you made yourself is just removed.")
                    } else {
                        if waiting { Button("Cut") { edit.accept([cut.id]) }.howTo("Cut it or not", "Takes this part out of the video.") }
                        Button("Don't cut") { edit.dontCut([cut.id]) }.howTo("Cut it or not", "This part stays in the video, and it is not found again. Show declined, in the gear, brings it back.")
                    }
                }
            }
            if let cut, let keep = cut.hint?.keep {
                Text("Stays: \u{201C}\(edit.spoken(keep.start, keep.end))\u{201D}").font(.system(size: 12)).foregroundStyle(Kit.green).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                Flow(spacing: 6) {
                    play(keep, "Plays the one that stays.")
                    Button("Keep this one instead") { edit.keepInstead(cut.id) }.howTo("Cut it or not", "This one stays, and the other one is cut.")
                }
            }
            if let part = item.cut, part.fill != nil {
                Flow(spacing: 6) {
                    if !part.on { Button("Use this part") { edit.accept([part.id]) }.help("Puts this part in the video again.") }
                    if picked, edit.picked.count == 1, !part.isInsert, part.settled != true {
                        Button("Go back to the original") { edit.restore(part.id) }.help("Plays what you recorded first.")
                        Button("Delete the original") { edit.deleteOriginal(of: part.id) }.help("Keeps only the new part. Undo brings the original back.")
                    }
                }
            }
            if case let .blur(id) = item.id, picked, edit.picked.count == 1 { Button("Duplicate") { edit.duplicateBlur(id) }.howTo("Duplicate a mask") }
        }
        .controlSize(.small).focusable(false)
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .plate(10)
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(picked ? Color.white : waiting ? .orange : .clear, style: .init(lineWidth: 2, dash: waiting && !picked ? [5, 4] : [])).allowsHitTesting(false))
        .contentShape(Rectangle())
        .onTapGesture {
            let keys = NSEvent.modifierFlags
            edit.pick(item.id, add: keys.contains(.command), through: keys.contains(.shift))
            if !keys.contains(.command), !keys.contains(.shift) {
                edit.pause()
                if cut == nil { edit.seek(item.start) } else { edit.hear(item.start) }
            }
        }
    }
}

/// Every shape of blur.
struct BlurButton: View {
    @ObservedObject var edit: EditorModel
    var title = "Add masking"

    var body: some View {
        Menu { BlurShapes(edit: edit) } label: { Label(title, systemImage: "eye.slash") }
        .fixedSize().focusable(false).disabled(edit.frameSize == .zero)
        .howTo("Masking")
    }
}

struct BlurShapes: View {
    let edit: EditorModel

    var body: some View {
        ForEach(Blur.Shape.allCases, id: \.self) { s in Button { edit.startBlur(s) } label: { Label(s.label, systemImage: s.icon) }.help(HelpCatalog.tip(s == .drawn ? "Draw it" : "Masking")) }
    }
}
