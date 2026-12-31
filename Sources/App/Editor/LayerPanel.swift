import Document
import Editing
import Jobs
import Render
import SwiftUI

/// What the panel beside the words shows. One thing at a time.
enum Inspector: Equatable { case layers, footage, chat }

struct InspectorPanel: View {
    let model: AppModel
    @ObservedObject var edit: EditorModel

    var body: some View {
        Group {
            if edit.showOverlays {
                OverlaysPanel(model: model, edit: edit, jobs: model.jobs)
            } else {
                switch edit.inspector {
                case .layers?: LayerPanel(model: model, edit: edit)
                case .footage?: FootagePanel(model: model, edit: edit, library: model.footageRoom, jobs: model.jobs)
                // It has its own edges, so what was said scrolls right up to them.
                case .chat?: ScriptChatView(chat: model.editorChat.model, pause: { if model.state == .recording { model.togglePause() } }) { edit.toggleChat() }
                case nil: EmptyView()
                }
            }
        }
        .padding(!edit.showOverlays && edit.inspector == .chat ? 0 : 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .buttonStyle(.pill)
        .glass()
    }
}

extension EditorModel {
    var showsInspector: Bool {
        switch inspector {
        case .layers?: return timeline.layers?.contains { $0.isUsable } == true && !original
        case .footage?: return !original
        case .chat?: return true
        case nil: return false
        }
    }
}

/// The selected layer's settings, and what each job added.
struct LayerPanel: View {
    let model: AppModel
    @ObservedObject var edit: EditorModel

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 12) {
                if let l = edit.selectedLayer, l.kind != nil {
                    LayerSettings(model: model, edit: edit, jobs: model.jobs, layer: l).id(l.id)
                } else {
                    HStack {
                        Text("Layers").font(.kit(.title))
                        Spacer()
                        Button { edit.inspector = nil } label: { Image(systemName: "xmark") }.buttonStyle(.round(22)).focusable(false).help("Closes this panel. Click a layer to open it again.").accessibilityLabel("Close")
                    }
                    Text("Click one in the words, under the timeline or on the picture to change it.").font(.kit(.small)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
                }
                KitLine()
                ForEach(LayerOwner.all(edit.timeline)) { owner in LayerCounts(model: model, edit: edit, owner: owner) }
            }
        }
        .howTo("Layers")
    }
}

/// Who added layers. A job's id means nothing to a person, so jobs are counted.
struct LayerOwner: Identifiable {
    let id: String, name: String, layers: [Layer]
    var isYou: Bool { id == Layer.you }

    static func all(_ t: Timeline) -> [LayerOwner] {
        let owners = t.layerOwners, jobs = owners.filter { $0.by != Layer.you }.map(\.by)
        return owners.compactMap { o in
            let known = o.layers.filter(\.isUsable).filter { $0.kind != nil }
            guard !known.isEmpty else { return nil }
            let name = o.by == Layer.you ? "Added by you" : jobs.count == 1 ? "Added by Claude" : "Added by Claude, job \((jobs.firstIndex(of: o.by) ?? 0) + 1)"
            return .init(id: o.by, name: name, layers: known)
        }
    }
}

private struct OwnerHeader: View {
    let model: AppModel
    @ObservedObject var jobs: JobCenter
    let owner: LayerOwner

    var body: some View {
        HStack(spacing: 8) {
            Text(owner.name).font(.kit(.row))
            CountPill(owner.layers.count)
            // A session of your own can add layers without a job.
            if let job = jobs.found(owner.id) {
                Spacer(minLength: 4)
                Button("See the Job") { model.openJob(job.id) }.controlSize(.small).focusable(false).help(JobRow.short(job.job.sentence, 120))
            }
        }
        .help(owner.isYou ? "What you laid over the take yourself." : "Job \(owner.id)")
    }
}

private struct TakeBack: View {
    let edit: EditorModel, owner: LayerOwner
    var body: some View {
        Button(owner.layers.count == 1 ? "Take back this one" : "Take back all \(owner.layers.count)") { edit.takeBack(job: owner.id) }.focusable(false)
            .howTo("Layers", owner.isYou ? "Removes what you added yourself. Undo brings it back." : "Removes everything this job added that is still there. Your cuts, and what you added, stay. Undo brings them back.")
    }
}

struct LayerCounts: View {
    let model: AppModel
    let edit: EditorModel, owner: LayerOwner

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            OwnerHeader(model: model, jobs: model.jobs, owner: owner)
            ForEach(Layer.Kind.allCases.filter { k in owner.layers.contains { $0.kind == k } }, id: \.self) { kind in
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 3).fill(kind.color).frame(width: 9, height: 9)
                    Text(kind.row).font(.kit(.small))
                    Spacer()
                    CountPill(owner.layers.filter { $0.kind == kind }.count)
                }
            }
            TakeBack(edit: edit, owner: owner)
        }
    }
}

/// In Items: every layer by who added it, with one button that takes back all of a job's.
struct LayersInItems: View {
    let model: AppModel
    @ObservedObject var edit: EditorModel

    var body: some View {
        let owners = LayerOwner.all(edit.timeline)
        if !owners.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(owners) { owner in
                    OwnerHeader(model: model, jobs: model.jobs, owner: owner)
                    ForEach(owner.layers, id: \.id) { l in row(l) }
                    TakeBack(edit: edit, owner: owner)
                }
                KitLine()
            }
            .howTo("Layers")
        }
    }

    private func row(_ l: Layer) -> some View {
        let on = edit.selection == .layer(l.id), kind = l.kind ?? .graphic
        return Button { edit.selectLayer(l.id) } label: {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 3).fill(kind.color).frame(width: 9, height: 9)
                Text(Layer.clock(l.start)).monospacedDigit().foregroundStyle(.quiet)
                Text(l.kind == .zoom ? "Zoom \(l.label)" : l.label).lineLimit(1)
                Spacer(minLength: 4)
                if edit.missing(l) != nil { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Kit.amber).help(edit.missing(l) ?? "") }
                if l.isHidden { Image(systemName: "eye.slash").foregroundStyle(.quiet).help("Hidden: not in the video.") }
                Text(kind.title).foregroundStyle(.quiet)
            }
            .opacity(l.isHidden ? 0.55 : 1)
            .font(.kit(.small)).padding(.horizontal, 8).frame(height: 26).plate(Kit.Corner.small, on: on).contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false)
        .contextMenu { LayerMenu(edit: edit, id: l.id) }
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

private struct LayerSettings: View {
    let model: AppModel
    @ObservedObject var edit: EditorModel
    @ObservedObject var jobs: JobCenter
    let layer: Layer
    @State private var words = ""
    @FocusState private var typing: Bool

    private var kind: Layer.Kind { layer.kind ?? .graphic }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 3).fill(kind.color).frame(width: 10, height: 10)
                Text(kind.title).font(.kit(.title))
                Text(layer.when).font(.kit(.body)).monospacedDigit().foregroundStyle(.quiet)
                Spacer(minLength: 0)
                Button { edit.clearSelection() } label: { Image(systemName: "xmark") }.buttonStyle(.round(22)).focusable(false).help("Selects nothing.").accessibilityLabel("Close")
            }
            if let why = edit.missing(layer) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(why).font(.kit(.small)).foregroundStyle(Kit.amber).fixedSize(horizontal: false, vertical: true)
                    Button("Look again") { edit.findMissingLayers() }.focusable(false).help("Looks for its file again, such as after you connected a drive.")
                }
            }
            if layer.isHidden {
                HStack(spacing: 8) {
                    Label("Hidden. It isn't in the video.", systemImage: "eye.slash").font(.kit(.small)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button("Show") { edit.hideLayer(layer.id, false) }.focusable(false).help("Puts it back in the video.")
                }
            }
            switch kind {
            case .transition:
                HStack(alignment: .top, spacing: 10) {
                    name("Style").frame(height: 28)
                    Flow(spacing: 6, line: 6) {
                        ForEach(FilmTransition.allCases, id: \.self) { s in
                            Button(s.name) { edit.changeLayer(layer.id, "Change Transition") { $0.transition = s } }.buttonStyle(.pill(on: layer.transition == s)).focusable(false).help(s.meaning)
                        }
                    }
                }
                note("It covers the whole film, over everything else. Drag its bar under the timeline to move it, or an end to make it longer.")
            case .zoom:
                slide("How far", layer.amount, 1...3, "\(String(format: "%.1f", layer.amount))x", "Change Zoom") { $0.amount = $1 }
                note("Drag the picture to choose what it's on.")
            case .caption:
                HStack(spacing: 10) {
                    name("Words")
                    TextField("Words", text: $words).focused($typing).kitField()
                        .onSubmit(save)
                        .onChange(of: typing) { if !typing { save() } }
                        .onChange(of: layer.words) { if !typing { words = layer.words ?? "" } }
                        .onAppear { words = layer.words ?? "" }
                        .onDisappear(perform: save)
                }
                HStack(alignment: .top, spacing: 10) {
                    name("Style").frame(height: 28)
                    Flow(spacing: 6, line: 6) {
                        ForEach(styles, id: \.self) { s in
                            Button(s) { edit.changeLayer(layer.id, "Change Style") { $0.style = s } }.buttonStyle(.pill(on: (layer.style ?? CaptionStyle(nil).rawValue) == s)).focusable(false)
                        }
                    }
                }
                HStack(alignment: .top, spacing: 10) {
                    name("Color").frame(height: 28)
                    CaptionColors(style: .init(layer.style), text: layer.textColor, accent: layer.accentColor) { text, accent in
                        edit.changeLayer(layer.id, "Change Caption Color") { ($0.textColor, $0.accentColor) = (text, accent) }
                    }
                }
                HStack(spacing: 10) {
                    name("Show")
                    ForEach(CaptionShow.allCases, id: \.self) { s in
                        Button(s.name) { relook { $0.show = s } }.buttonStyle(.pill(on: layer.showsWords == s)).focusable(false)
                    }
                }
                .howTo("Captions", "One word at a time, or rows of one word each, up to five, as you say them.")
                if layer.showsWords != nil {
                    HStack(spacing: 10) {
                        name("Size")
                        ForEach(CaptionSize.allCases, id: \.self) { s in
                            Button(s.name) { relook { $0.size = s } }.buttonStyle(.pill(on: layer.textSize == s)).focusable(false)
                        }
                    }
                    if edit.captions.count > 1 {
                        Button("Use for All \(edit.captions.count) Captions") { edit.lookOfAllCaptions(edit.look(of: layer)) }.focusable(false).help("Gives every caption this style, size, way of showing and colors. Each stays where it is. Undo takes it back.")
                    }
                } else { size }
                if edit.captions.count > 1 {
                    Button("Put All Captions Here") { edit.putAllCaptions(where: layer.id) }.focusable(false).howTo("Where captions go", "Drag this one where you want it, then click this. Every caption goes to the same place. Undo takes it back.")
                }
                enter
                if layer.asset != nil, !layer.clipIsCurrent { note("The app writes these words itself now, since they changed. Ask Claude to make its animation again if you want it back.") }
            case .broll:
                Text(layer.label).font(.kit(.row)).lineLimit(2)
                if let made { note("Made by AI, with \(made.tool)\(made.dollars.map { " for " + JobDesk.money($0) } ?? ""): \(made.prompt)") }
                Flow {
                    Button("Swap Clip...") { edit.swapClip() }.howTo("Cover with B-roll", "Opens your library. The clip you pick takes this one's place.")
                    if let made {
                        Button("Make Another\(jobs.clips.price(.init(prompt: made.prompt, seconds: made.seconds, shape: made.shape)).map { ", about " + JobDesk.money($0) } ?? "")") { model.makeAnother(layer, for: edit) }
                            .disabled(jobs.block != nil).howTo("Make a clip with AI", jobs.block?.text ?? "Makes a new clip from the same words, in the same place. It costs about as much as this one did.")
                    }
                }
                .focusable(false)
                if let clip = clipLength, clip > layer.length + 0.05 {
                    slide("Shown part", layer.from, 0...(clip - layer.length), "from \(Layer.clock(layer.from))", "Slide B-roll", "Which part of the clip shows. It stays as long as it is.") { $0.from = $1 }
                }
                size
                enter
                if edit.media?.layerMedia(layer)?.isSmall == true { note("You see a small copy. The export uses the original, and says so if its drive isn't connected.") }
            case .picture:
                size
                enter
            case .graphic:
                size
                enter
                note("What's inside was made by Claude. To change it, ask Claude: it makes this one clip again.")
            case .sound:
                slide("Volume", layer.volume, 0...1, "\(Int((layer.volume * 100).rounded()))%", "Change Volume") { $0.volume = $1 }
            }
            HStack(spacing: 8) {
                Button("Delete") { edit.deleteLayer(layer.id) }.help("Removes it from the video. Undo brings it back.")
                Button("Duplicate") { edit.duplicateLayer(layer.id) }.help("A copy right after it.")
                if kind.isPlaced { LayerOrderMenu(edit: edit, id: layer.id) }
                if kind == .caption { Menu("Split") {
                    SplitItem(edit: edit, can: { edit.canSplitLayer(layer.id, at: $0) }, split: { edit.splitLayer(layer.id, at: $0) })
                    CaptionCutMenus(edit: edit, id: layer.id)
                }.help("Cuts the caption in two at a word, or takes one word out. The recording stays as it is.") }
            }
            .focusable(false)
        }
    }

    private var styles: [String] {
        let known = CaptionStyle.allCases.map(\.rawValue)
        // Claude's own, so it can be picked again.
        return known + Set([layer.style, layer.madeWith.style].compactMap { $0 }).subtracting(known).sorted()
    }

    /// Set when AI made this clip, in a job that is still there.
    private var made: Job.Clip? { layer.asset.flatMap { a in jobs.found(a.job)?.job.clips?.first { $0.file == a.file } } }

    private var clipLength: Double? { edit.media?.layerMedia(layer)?.length }

    private func relook(_ body: (inout CaptionLook) -> Void) {
        var look = edit.look(of: layer)
        body(&look)
        edit.changeLayer(layer.id, "Change Caption") { look.put(on: &$0, aspect: edit.pictureAspect) }
    }

    private func save() {
        let new = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !new.isEmpty, let now = edit.timeline.layer(layer.id), now.words != new else { return }
        edit.changeLayer(layer.id, "Change Words") { $0.words = new }
    }

    private var size: some View {
        slide("Size", layer.box.width, min(0.05, layer.box.width)...max(1, layer.box.width), "\(Int((layer.box.width * 100).rounded()))%", "Resize \(kind.title)", "How wide it is. Drag it on the picture to move it.") { $0.box = $0.box.scaled(to: $1) }
    }

    private var enter: some View {
        HStack(alignment: .top, spacing: 10) {
            name("Comes in").frame(height: 24)
            Flow(spacing: 4, line: 4) {
                ForEach(Layer.Enter.allCases, id: \.self) { e in
                    Button(e.title) { edit.changeLayer(layer.id) { $0.enter = e } }.buttonStyle(.pill(on: layer.enter == e)).controlSize(.small).focusable(false)
                }
            }
        }
    }

    private func name(_ text: String) -> some View { Text(text).font(.kit(.small)).foregroundStyle(.quiet).frame(width: 66, alignment: .leading) }
    private func note(_ text: String) -> some View { Text(text).font(.kit(.small)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true) }

    /// Shows while it's dragged, and is one undo.
    private func slide(_ title: String, _ value: Double, _ range: ClosedRange<Double>, _ shown: String, _ step: String, _ help: String? = nil, _ set: @escaping (inout Layer, Double) -> Void) -> some View {
        HStack(spacing: 10) {
            name(title)
            Slider(value: Binding(get: { min(max(value, range.lowerBound), range.upperBound) }, set: { new in edit.dragLayer(layer.id) { $0.changeLayer(layer.id) { set(&$0, new) } } }), in: range) { down in
                if !down { edit.endDrag(step) }
            }
            .controlSize(.small).accessibilityLabel(title)
            Text(shown).font(.kit(.small)).monospacedDigit().foregroundStyle(.quiet).frame(minWidth: 38, alignment: .trailing)
        }
        .help(help ?? title)
    }
}
