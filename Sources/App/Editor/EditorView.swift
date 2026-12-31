import AVFoundation
import Document
import Editing
import Render
import SwiftUI
import Transcription

struct EditorView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var edit: EditorModel
    @Environment(\.fit) private var fit
    @AppStorage("editTab") private var panel = "transcript"

    var body: some View {
        VStack(spacing: gap) {
            EditorHeader(model: model, edit: edit).fixedSize(horizontal: false, vertical: true)
            GeometryReader { geo in EditorTilesView(model: model, edit: edit, size: geo.size, gap: gap) }
        }
        .foregroundStyle(.white)
        .onChange(of: panel, initial: true) { _, next in
            // Builds before the dock remembered Overlays as one of the left tabs.
            if next == "overlays" { panel = "transcript"; edit.showOverlays = true }
        }
    }

    private var gap: Double { Kit.gap * max(fit, 0.7) }

    /// A tall video stands beside everything else. A wide one sits over the timeline.
    static func kind(_ edit: EditorModel) -> StageLayout.Kind { isTall(edit) ? .tall : .wide }

    private static func isTall(_ edit: EditorModel) -> Bool {
        let camera = CGSize(width: max(edit.take.width, 1), height: max(edit.take.height, 1))
        let shape = edit.frameSize == .zero ? edit.frame.size(camera: camera) : edit.frameSize
        return shape.height > shape.width
    }

    /// How wide the words are beside a wide video, or a tall video beside the words. The recorder over an open take goes by it.
    static func column(_ kind: StageLayout.Kind, _ fit: Double) -> Double { kind == .tall ? max(240, 400 * fit) : side(fit) }
    static func side(_ fit: Double) -> Double { max(250, 380 * fit) }
}

/// The video, and the play bar under it.
struct EditorPicture: View {
    @ObservedObject var model: AppModel
    @ObservedObject var edit: EditorModel
    let host: TileHost
    @Environment(\.fit) private var fit
    @Environment(\.tile) private var tile

    var body: some View {
        VStack(spacing: 8) {
            picture.tourStop(.editorPicture)
                // In the gap under the video, never on it.
                .overlay(alignment: .bottomLeading) { TileGrip(part: .picture, host: host, drag: host.drag).offset(x: 18, y: 10) }
                .zIndex(1)
            // In a small window the row would take the video's room, so it's a menu next to Original.
            let folds = fit < 0.8 && EditorView.kind(edit) == .wide || PlayBar.isLow(tile)
            Group {
                if edit.hasLayouts, !edit.original, !folds { EditorLayoutBar(edit: edit, head: edit.head) }
                PlayBar(edit: edit, layouts: edit.hasLayouts && !edit.original && folds)
            }
        }
    }

    @State private var pictureLocation = MenuLocation()

    private var picture: some View {
        ZStack {
            PlayerView(player: edit.player)
            if let flash = model.flash {
                FlashWords(flash)
                    .frame(maxHeight: .infinity, alignment: .bottom).padding(20)
            }
        }
        .contentShape(Rectangle())
        .overlay { NoteClicks(edit: edit) }
        .overlay { CardLayer(edit: edit, watched: edit.playing ? .still : edit.head) }
        .overlay { BlurLayer(edit: edit, watched: edit.playing ? .still : edit.head) }
        .overlay { LayerOnPicture(edit: edit, watched: edit.playing ? .still : edit.head) }
        .overlay { NoteLayer(edit: edit) }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .modifier(DropOnPicture(edit: edit))
        .background(MenuSurface(location: pictureLocation).allowsHitTesting(false))
        .contextMenu {
            PictureNoteAction()
            PictureMenu(model: model, edit: edit)
        }
        .environment(\.pictureNote, (edit, pictureLocation))
    }
}

/// Play, the time, and how the picture shows, right under it.
private struct PlayBar: View {
    @ObservedObject var edit: EditorModel
    /// The layouts are in here, as a menu.
    var layouts = false
    /// There is one row, and the rest is in a menu, so the video keeps its room. Two rows are fine in a bit more, three in a lot more.
    static func isLow(_ tile: TileRoom) -> Bool { tile.height < 160 || tile.height < 300 && tile.width < 320 }
    @Environment(\.tile) private var tile
    /// My cuts, opened from the menu.
    @State private var listing = false

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { play; HeadClock(head: edit.head, length: edit.length); Spacer(minLength: 6); shape; looks }
            if Self.isLow(tile) {
                HStack(spacing: 10) { play; HeadClock(head: edit.head, length: edit.length); Spacer(minLength: 6); more }
                HStack(spacing: 8) { play; HeadClock(head: edit.head, length: edit.length, total: false); Spacer(minLength: 0); more }
                HStack(spacing: 8) { play; Spacer(minLength: 0); more }
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) { play; HeadClock(head: edit.head, length: edit.length); Spacer(minLength: 6); shape }
                HStack(spacing: 8) { looks }
            }
            // Beside a tall video in the smallest window.
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) { play; HeadClock(head: edit.head, length: edit.length) }
                Flow { shape; looks }
            }
        }
        .padding(.leading, 6).padding(.trailing, 8).padding(.vertical, 6)
        .glass(24)
    }

    private var play: some View {
        Button { edit.togglePlay() } label: { Image(systemName: edit.playing ? "pause.fill" : "play.fill").foregroundStyle(Color(hex: 0x1a1c22)) }
            .buttonStyle(WhiteRound()).focusable(false)
            .howTo("Play, Pause").accessibilityLabel(edit.playing ? "Pause" : "Play")
    }

    // A menu of actions, not a picker: Frame: expanded opens Expansion every time, also when it is the one shown.
    @ViewBuilder private var shape: some View {
        if hasGuests { GuestPill(edit: edit) }
        frame
    }
    private var hasGuests: Bool { edit.take.podcast || !edit.guests.isEmpty }

    /// Everything else in one menu.
    private var more: some View {
        Menu {
            frames
            Divider()
            if layouts { Menu("View") { EditorLayoutItems(edit: edit, head: edit.head) } }
            if hasGuests { Menu("Guest") { GuestItems(model: .shared, edit: edit) } }
            Toggle("Original", isOn: Binding(get: { edit.original }, set: { _ in edit.toggleOriginal() }))
            Toggle("Show Cuts", isOn: Binding(get: { !edit.hidesCuts }, set: { _ in edit.toggleCuts() }))
            Button("My Cuts...") { listing = true }.disabled(edit.count(.cuts) == 0)
        } label: { Image(systemName: "ellipsis") }
            .menuStyle(.button).buttonStyle(.round).menuIndicator(.hidden).fixedSize().focusable(false)
            .help("The frame, the layout, the original and your cuts. Make the video bigger to see them side by side.").accessibilityLabel("More for the picture")
            .popover(isPresented: $listing, arrowEdge: .bottom) { MyCuts(edit: edit).padding(12).frame(width: 300).frame(maxHeight: 360).kitSheet() }
            .modifier(GuestNaming(edit: edit))
    }

    @ViewBuilder private var frames: some View {
        ForEach(FrameShape.allCases) { shape in
            Toggle(shape.label, isOn: Binding(get: { edit.room == nil && edit.frame == shape }, set: { _ in edit.pickFrame(shape) }))
        }
        Toggle("Frame: expanded", isOn: Binding(get: { edit.room != nil }, set: { _ in UserDefaults.standard.set("room", forKey: "editTab") }))
    }

    private var frame: some View {
        PillMenu { frames } face: {
            Image(systemName: "aspectratio")
            Text(edit.room != nil ? "Frame: expanded" : edit.frame.label)
        }
        .fixedSize().focusable(false)
        .howTo("Frame")
    }

    @ViewBuilder private var looks: some View {
        if layouts { EditorLayoutMenu(edit: edit, head: edit.head) }
        Button("Original") { edit.toggleOriginal() }.buttonStyle(.pill(on: edit.original)).fixedSize().focusable(false)
            .howTo("Show original").accessibilityAddTraits(edit.original ? .isSelected : [])
        Button("Show cuts") { edit.toggleCuts() }.buttonStyle(.pill(on: !edit.hidesCuts)).fixedSize().focusable(false)
            .howTo("Show or hide cuts").accessibilityAddTraits(edit.hidesCuts ? [] : .isSelected)
        MyCutsButton(edit: edit).fixedSize()
    }

    /// The one solid white button: what you press most.
    private struct WhiteRound: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.font(.system(size: 14, weight: .bold)).frame(width: 36, height: 36).background(.white, in: Circle()).contentShape(Circle())
                .opacity(configuration.isPressed ? 0.8 : 1)
        }
    }
}

struct EditorHeader: View {
    @ObservedObject var model: AppModel
    @ObservedObject var edit: EditorModel
    @Environment(\.fit) private var fit
    /// The new name, while it is typed.
    @State private var naming: String?
    @State private var choosingSkill = false

    @State private var stage = EditStage.all

    private func chooseSkill() { choose(.all) }

    private func choose(_ choice: EditStage) {
        stage = choice
        edit.pause()
        choosingSkill = true
    }

    var body: some View {
        HStack(spacing: 12) {
            Button { model.closeEditor() } label: { Image(systemName: "chevron.left") }
                .buttonStyle(.round(34)).focusable(false)
                .help("Back to your takes.").accessibilityLabel("Back to the Cutting room")
            title.tourStop(.takeSkill)
            Button { model.trashOpenTake() } label: { Image(systemName: "trash") }
                .buttonStyle(.round(30)).focusable(false)
                .howTo("Delete the take you are editing", "Moves this whole recording to the Trash. Asks first.").accessibilityLabel("Move this take to the Trash")
            Spacer(minLength: 8)
            PillMenu {
                Button("Edit with AI") { edit.openEditorTool("assistant") }
                Button("AI Re-cut") { edit.openEditorTool("recut") }
                Button("Change history") { edit.openEditorTool("history") }
                Divider()
                Button("Tighten the cut") { choose(.tighten) }
                Button("Make a short") { choose(.short) }
                Button("Add overlays") { edit.pause(); edit.reviewOverlayRequest += 1; edit.showOverlays = true }
                if edit.timeline.notes?.isEmpty == false {
                    Button("Make overlays from my notes") { model.makeOverlays() }.disabled(model.exporting)
                }
                Divider()
                Button("All skills…", action: chooseSkill)
            } face: { Label("Edit", systemImage: "wand.and.stars") }
            .fixedSize().howTo("Edit with skill, step by step")
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { kept; footage; send; makeOverlays; versions; export; overlays }
                HStack(spacing: 10) { kept; footage; send; versions; export; overlays }
                HStack(spacing: 10) { footage; send; versions; export; overlays }
                // An export's progress, its Cancel and what went wrong always show.
                HStack(spacing: 10) { status; footage; versionsMenu; export; overlays }
                HStack(spacing: 10) { status; versionsMenu; export; overlays }
                HStack(spacing: 10) { status; versionsMenu; export; overlaysButton(compact: true) }
                HStack(spacing: 10) { status; export; overlaysButton(compact: true) }
            }
        }
        .padding(.leading, 8).padding(.trailing, 11)
        .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
        .glass(25)
        .modifier(VersionQuestions(model: model))
        .sheet(isPresented: $choosingSkill) {
            TakeSkillSheet(content: model.content, take: edit.take, stage: stage) {
                choosingSkill = false
                model.go(.jobs)
            }.id(edit.take.id).kitSheet()
        }
    }

    @ViewBuilder private var versions: some View {
        SaveVersionButton(model: model, edit: edit)
        if !edit.versions.versions.isEmpty { versionsMenu }
    }

    private var versionsMenu: some View { VersionsMenu(model: model, edit: edit) }

    private var kept: some View {
        Text("\(clockText(edit.editedLength)) kept of \(clockText(edit.length))").font(.system(size: 12, design: .monospaced)).foregroundStyle(.quiet).fixedSize()
            .help("How long the video is after your cuts, and how long you recorded.")
    }

    @ViewBuilder private var makeOverlays: some View {
        if edit.timeline.notes?.isEmpty == false {
            Button("Make Overlays") { model.makeOverlays() }
                .buttonStyle(.pill).fixedSize().focusable(false).disabled(model.exporting).help(HelpCatalog.tip("Overlays"))
        }
    }

    private var overlays: some View { overlaysButton(compact: false) }

    private func overlaysButton(compact: Bool) -> some View {
        Button { edit.showOverlays.toggle() } label: {
            HStack(spacing: 6) {
                Image(systemName: "text.bubble")
                if !compact { Text("AI Overlays") }
            }
        }
        .buttonStyle(.pill(on: edit.showOverlays)).fixedSize().focusable(false)
        .howTo("Overlays", "Open the AI Overlays chat for this take.")
        .accessibilityLabel("AI Overlays")
        .accessibilityAddTraits(edit.showOverlays ? .isSelected : [])
    }

    private var footage: some View {
        Button { edit.toggleFootage() } label: { HStack(spacing: 6) { Image(systemName: "sidebar.right"); Text("Footage") } }
            .buttonStyle(.pill(on: edit.inspector == .footage && !edit.showOverlays)).fixedSize().focusable(false).disabled(edit.original).howTo("Footage beside the editor")
    }

    private var export: some View {
        ExportMenu(model: model, edit: edit).tourStop(.export)
    }

    @ViewBuilder private var title: some View {
        if naming != nil {
            NameField(text: $naming) {
                guard let new = naming else { return }
                naming = nil
                if new != edit.take.title { model.attempt { try model.rename(edit.take, to: new) } }
            }
        } else {
            Button { naming = edit.take.title } label: {
                HStack(spacing: 5) {
                    Text(edit.take.title).font(.kit(.title)).lineLimit(1)
                    Image(systemName: "pencil").font(.system(size: 11)).foregroundStyle(.quiet)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).focusable(false)
            .howTo("Rename a take", "\(edit.take.title). Click to rename it.")
            .contextMenu {
                Button("Rename...") { naming = edit.take.title }
                Button("Edit with skill...", action: chooseSkill)
                TranscriptMenuItems(model: model, take: edit.take)
                Divider()
                Button("Move to Trash...") { model.trashOpenTake() }
            }
        }
    }

    @ViewBuilder private var send: some View {
        FootageButton(model: model, library: model.library, take: edit.take)
        status
    }

    @ViewBuilder private var status: some View {
        if let job = model.export { ExportStatus(job: job, model: model) }
    }
}

private struct HeadClock: View {
    @ObservedObject var head: Playhead
    let length: Double
    /// With how long it is.
    var total = true

    var body: some View {
        let rest = total ? " / \(clockText(length))" : ""
        Text(clockText(length) + rest).hidden()
            .overlay(alignment: .leading) { Text(clockText(head.time) + rest) }
            .font(.system(size: 12, design: .monospaced)).lineLimit(1).fixedSize()
    }
}

/// Everything that can come out of a take.
private struct ExportMenu: View {
    @ObservedObject var model: AppModel
    @ObservedObject var edit: EditorModel

    var body: some View {
        Menu {
            Section("Final video, with your cuts") {
                ForEach(ExportKind.allCases, id: \.self) { kind in Button(kind.label) { model.startExport(kind) }.help("Your edit, as one file. It never replaces an earlier one.") }
                if let gain = edit.sizeGain { ExportSizeMenu(size: $model.exportSize, gain: gain) }
            }
            Section("Each part on its own, as recorded") {
                Button("Separate Tracks...") { model.showTracks(edit.take) }.help(HelpCatalog.tip("Separate tracks"))
            }
            Section("Raw files for editing software, not a finished video") {
                Button("Raw Package") { model.startRaw(elsewhere: false) }.help(HelpCatalog.tip("Raw package"))
                Button("Raw Package in Another Folder...") { model.startRaw(elsewhere: true) }.help("The same, on another drive or in a shared folder.")
            }
            Section("For an AI agent") {
                Button("Make Overlays") { model.makeOverlays() }.help(HelpCatalog.tip("Overlays"))
                Button("Copy Finished Video for Claude") { model.copyFinishedHandoff() }.help(HelpCatalog.tip("Copy finished video for Claude"))
                Button("Copy Raw Files for Claude") { model.copyRawHandoff() }.help(HelpCatalog.tip("Copy raw files for Claude"))
                AISettingsButton(page: .overlays) { Text("AI Settings...") }
            }
        } label: {
            HStack(spacing: 6) { Text("Export"); Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)) }
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(Color(hex: 0x1a1c22))
                .padding(.horizontal, 14).frame(height: 28).background(.white, in: Capsule()).contentShape(Capsule())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .disabled(!edit.ready || model.exporting)
        .opacity(!edit.ready || model.exporting ? 0.45 : 1)
        .focusable(false)
        .howTo("Export")
    }
}

/// How big the finished video is, with the real pixels, and what a bigger one is good for in this take.
struct ExportSizeMenu: View {
    @Binding var size: ExportSize
    let gain: SizeGain

    static func words(_ size: ExportSize, _ frame: CGSize) -> String {
        let s = size.size(of: frame)
        return "\(size.label), \(Int(s.width.rounded())) x \(Int(s.height.rounded()))"
    }

    var body: some View {
        Menu("Size: \(Self.words(size, gain.frame))") {
            Picker("Size", selection: $size) { ForEach(ExportSize.allCases) { Text(Self.words($0, gain.frame)).tag($0) } }
                .pickerStyle(.inline).labelsHidden()
            if let line = gain.line { Section { Text(line) } }
        }
        .help(HelpCatalog.tip("Size of the video"))
        // Where it can't be missed, as long as the size that was picked shows less than there is.
        if gain.helpsScreen, size.size(of: gain.frame).width < (gain.best ?? size).size(of: gain.frame).width || size == .camera, let line = gain.line { Text(line) }
    }
}

private struct ExportStatus: View {
    @ObservedObject var job: ExportJob
    let model: AppModel

    var body: some View {
        if let url = job.done {
            HStack {
                // A raw package is not a finished video, so it never says the same.
                Label(job.isRaw ? "Raw files saved, not the finished video" : "Exported", systemImage: job.isRaw ? "folder.fill" : "checkmark.circle.fill")
                    .foregroundStyle(job.isRaw ? Kit.amber : Kit.green).lineLimit(1).frame(maxWidth: 260).fixedSize()
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }.fixedSize()
            }
            .help(job.isRaw ? "The camera files as recorded: not cut, not cropped to your frame, no color. For a video to post, click Export and choose Video for posting." : url.path).focusable(false)
        } else if let problem = job.problem {
            Text(problem).foregroundStyle(Kit.warn).lineLimit(1).frame(maxWidth: 260).fixedSize().help(problem)
        } else {
            HStack {
                if let part = job.part {
                    ProgressView(value: part).frame(width: 110)
                    Text("\(Int(part * 100))%").monospacedDigit()
                } else {
                    ProgressView().controlSize(.small)
                    Text("Copying").fixedSize()
                }
                Button("Cancel") { job.cancel() }.focusable(false).help("Stops the export.")
            }
        }
    }
}

// MARK: Timeline

/// Picture and voice on separate rows, in recording time. Cuts are shaded in place.
struct EditTimeline: View {
    @ObservedObject var edit: EditorModel
    /// Records into the take, with the new part on the timeline.
    var recorder: AppModel?
    var more: () -> Void = {}
    @ObservedObject private var grip: Grip
    /// The tags' colors on the Notes row change with it.
    @ObservedObject private var kits: NoteKitStore

    init(edit: EditorModel, recorder: AppModel? = nil, more: @escaping () -> Void = {}) {
        self.edit = edit
        self.recorder = recorder
        self.more = more
        grip = edit.grip
        kits = edit.kits
    }

    /// What the mouse is doing.
    final class Grip: ObservableObject {
        @Published fileprivate var drag: Drag?
        /// What a press would grab, and where the mouse is.
        @Published fileprivate var over: Drag?
        /// The note whose full words show over its bar, and where along the row the mouse came in.
        @Published var tip: (id: UUID, x: Double)?
        fileprivate var mouse = CGPoint.zero
        /// A section being moved, or how far an end was dragged.
        @Published fileprivate var moving = false
        /// Command or Shift is held, so a part can be moved.
        @Published fileprivate var armed = false
        @Published fileprivate var trimmed = 0.0
    }

    var drag: Drag? { get { grip.drag } nonmutating set { if newValue != grip.drag { grip.drag = newValue } } }
    private var over: Drag? { get { grip.over } nonmutating set { if newValue != grip.over { grip.over = newValue } } }
    private var moving: Bool { get { grip.moving } nonmutating set { if newValue != grip.moving { grip.moving = newValue } } }
    private var armed: Bool { get { grip.armed } nonmutating set { if newValue != grip.armed { grip.armed = newValue } } }
    private var trimmed: Double { get { grip.trimmed } nonmutating set { if newValue != grip.trimmed { grip.trimmed = newValue } } }
    var mouse: CGPoint {
        get { grip.mouse }
        // Redraws only if something follows the mouse.
        nonmutating set {
            if held != nil { grip.objectWillChange.send() }
            grip.mouse = newValue
        }
    }

    @AppStorage("timelineSize") private var scale = 1.0

    enum Drag: Equatable {
        case head, section(Timeline.Section), trim(Timeline.Section, Bool), edge(UUID, Bool), blurEnd(UUID, Bool), blur(UUID), key(UUID), note(UUID), noteEnd(UUID, Bool), layout(EditorModel.LayoutPart), layoutEnd(EditorModel.LayoutPart, Bool), layoutRow(Double)
        /// A moment on the row of an item, and an end of a bar there, which is an end of a layout.
        case item(CardSource, Double), itemEnd(CardSource, Double, EditorModel.LayoutPart, Bool)
    }
    private static let ruler = 22.0, gap = 4.0
    static let blurRow = 20.0
    /// The rows of people and screens, under Layout. Open the first time, then as it was left.
    @AppStorage("timelineItems") var itemsOpen = true
    @Environment(\.fit) private var fit
    /// Where the Layout row was clicked.
    @State private var laying: LayoutSpot?
    @State private var menuLocation = MenuLocation()
    @Environment(\.tile) private var tile
    /// The labels' settings, opened from their button.
    @State private var tuning = false
    private var tall: Double {
        if tile.height.isFinite { return min(max((tile.height - 25 - Overview.height - 6 - LayerStrip.height(edit, fit, gap: 6) - around) / 2, 34), 160) }
        return tile.small ? 34 : max(34, 62 * fit * min(max(scale, 0.6), 2))
    }
    /// The rows without the picture and the voice.
    private var around: Double {
        let rows = edit.maskLines
        return Self.ruler + Self.gap + (rows > 0 ? Self.gap + Double(rows) * Self.blurRow : 0)
            + (noteLines > 0 ? Self.gap + Double(noteLines) * Self.blurRow : 0) + (edit.hasLayouts ? Self.gap + Self.blurRow + itemsHeight : 0)
            + (edit.hasAngles ? Self.gap + Self.blurRow : 0)
    }
    private var blurTop: Double { Self.ruler + tall * 2 + Self.gap * 2 }
    private var noteRows: [(note: Note, row: Int)] { Note.rows(edit.timeline.notes ?? [], length: edit.length) }
    private var noteLines: Int { (noteRows.map(\.row).max() ?? -1) + 1 }
    private var notesTop: Double {
        let rows = edit.maskLines
        return blurTop + Double(rows) * Self.blurRow + (rows > 0 ? Self.gap : 0)
    }
    var height: Double { tall * 2 + around }
    /// Several rows of notes have one label.
    private var noteGap: Double { Double(max(0, noteLines - 1)) * Self.blurRow }
    /// Several rows of blurs have one label.
    private var rowsGap: Double { Double(max(0, edit.maskLines - 1)) * Self.blurRow }
    private var angleTop: Double { edit.hasAngles ? height - Self.blurRow : .infinity }
    var layoutTop: Double { edit.hasLayouts ? (angleTop.isFinite ? angleTop - Self.gap : height) - Self.blurRow - itemsHeight : .infinity }

    func layout(at p: CGPoint, _ per: Double) -> Drag? {
        guard p.y >= layoutTop, p.y < layoutTop + Self.blurRow else { return nil }
        let t = edit.recorded(at: edit.left + p.x * per), slack = 6 * per
        guard let part = edit.layoutParts.last(where: { t >= $0.range.start - slack && t <= $0.range.end + slack }) else { return .layoutRow(t) }
        if abs(t - part.range.end) <= slack { return .layoutEnd(part, false) }
        return abs(t - part.range.start) <= slack ? .layoutEnd(part, true) : .layout(part)
    }

    var body: some View {
        VStack(spacing: 6) {
            Overview(edit: edit)
            rows
            LayerStrip(edit: edit)
        }
        .padding(12)
    }

    private var continuing: Bool { recorder?.over?.kind == .more }

    private var rows: some View {
        HStack(spacing: 8) {
            Group { if tile.slim, !continuing { icons } else { labels } }.frame(width: tile.slim && !continuing ? Self.iconsWidth : continuing ? max(66, 80 * fit) : max(116, 140 * fit))
            GeometryReader { geo in
                let width = max(Double(geo.size.width), 1)
                ZStack(alignment: .topLeading) {
                    if let recorder, let g = edit.growing {
                        GrowingPart(model: recorder, clock: recorder.clock) { c, seconds in drawGrowing(&c, width, g, seconds, recorder.clock) }
                    } else {
                        Canvas { context, _ in
                            drawRuler(context, width, edit.left, perPoint(width))
                            draw(&context, width, edit.left, perPoint(width))
                        }
                        HeadLine(head: edit.head, axis: edit.axis, left: edit.left, perPoint: perPoint(width))
                            .allowsHitTesting(false)
                        itemAccess(width, perPoint(width))
                    }
                }
                .contentShape(Rectangle())
                .gesture(gesture(width))
                // Double-click a note's bar to change its words. Apart from the drags above.
                .simultaneousGesture(SpatialTapGesture(count: 2).onEnded { g in
                    switch grab(g.location, perPoint(width), exactNote: true) {
                    case let .note(id)?, let .noteEnd(id, _)?: edit.editNote(id)
                    default: break
                    }
                })
                .onContinuousHover { phase in
                    if case let .active(p) = phase { hover(p, width) } else {
                        over = nil
                        if grip.tip != nil { grip.tip = nil }
                    }
                }
                .pointer(pointer)
                .background(MenuSurface(location: menuLocation).allowsHitTesting(false))
                .contextMenu { TimelineMenu(timeline: self, width: width) }
                .overlay(alignment: .topLeading) {
                    if let text = hint { let half = min(text.count > 40 ? 210.0 : 120, width / 2)
                        DragHint(text: text).position(x: min(max(mouse.x, half), width - half), y: 11) }
                }
                // With all of the take in view there is nothing to scroll along, so up and down scrolls the tile: the rows can be taller than it.
                .overlay(Wheel(passes: { x, y in edit.zoom <= 1 && abs(y) > abs(x) }) { x, y, pinch, at in
                    if grip.tip != nil { grip.tip = nil }
                    wheel(x, y, pinch, at, width)
                })
                .clipped()
                .modifier(DropOnTime(edit: edit, perPoint: perPoint(width), rows: Self.ruler...Self.ruler + tall * 2 + Self.gap))
                .overlay(alignment: .topLeading) { noteTip(width) }
                .popover(item: $laying, attachmentAnchor: .rect(.rect(CGRect(x: laying?.x ?? 0, y: layoutTop.isFinite ? layoutTop : 0, width: 1, height: Self.blurRow))), arrowEdge: .top) {
                    LayoutPicker(edit: edit, time: $0.time).kitSheet()
                }
            }
            .frame(height: height)
            if !continuing {
                Button { more() } label: {
                    VStack(spacing: 5) {
                        Image(systemName: "plus").font(.system(size: 16, weight: .bold))
                        // It goes on as what it is, and says so.
                        if edit.take.ofScreen, !tile.slim { Text("Continue as a screen recording").font(.system(size: 10.5, weight: .semibold)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true) }
                    }
                    .padding(.horizontal, edit.take.ofScreen && !tile.slim ? 6 : 0)
                    .frame(width: edit.take.ofScreen && !tile.slim ? 96 : 30, height: tall * 2 + Self.gap)
                    .background(Color.red.opacity(0.8), in: RoundedRectangle(cornerRadius: 6))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).focusable(false).disabled(edit.media == nil)
                .howTo(edit.take.ofScreen ? "Continue a screen recording" : "Continue recording",
                       edit.take.ofScreen ? "Continue as a screen recording. It's added to the end of this one." : "Open the Recorder to add to the end of this take.")
                .accessibilityLabel(edit.take.ofScreen ? "Continue as a screen recording" : "Continue recording")
                .padding(.top, Self.ruler).frame(height: height, alignment: .top)
            }
        }
    }

    // SwiftUI builds the contextMenu closure during layout. Resolve the point only when opened.
    private struct TimelineMenu: View {
        let timeline: EditTimeline
        let width: Double
        var body: some View { timeline.menuItems(width) }
    }

    @ViewBuilder private func menuItems(_ width: Double) -> some View {
        let point = menuLocation.point ?? mouse
        let view = edit.left + point.x * perPoint(width)
        let hit = grab(point, perPoint(width), exactNote: true)
        if !edit.original, edit.typing == nil, edit.blurTool == nil {
            Button("Add Another Note Here") { edit.addNote(view: view) }.howTo("Note")
            Divider()
        }
        switch hit {
        case let .blur(id)?, let .blurEnd(id, _)?: BlurMenu(edit: edit, id: id, at: view)
        case let .note(id)?, let .noteEnd(id, _)?: NoteMenu(edit: edit, id: id, at: view)
        default: EmptyView()
        }
        switch hit {
        case let .layout(part)?, let .layoutEnd(part, _)?:
            LayoutChoicesMenu(edit: edit, time: (part.range.start + part.range.end) / 2)
            Divider()
            splitViewItem(edit.left + mouse.x * perPoint(width))
            if edit.canJoinScreen(at: part.range.start) { Button("Join with the Part Before") { edit.joinScreen(at: part.range.start) } }
        case let .layoutRow(t)?:
            LayoutChoicesMenu(edit: edit, time: t)
            Divider()
            splitViewItem(edit.left + mouse.x * perPoint(width))
            if edit.canJoinScreen(at: t) { Button("Join with the Part Before") { edit.joinScreen(at: t) }.howTo("Split") }
        case let .item(source, t)?, let .itemEnd(source, t, _, _)?: itemMenu(source, at: t)
        case let .section(s)?, let .trim(s, _)?: sectionMenu(s, width)
        case let .edge(id, _)?: Button("Don't Cut") { edit.restore(id) }
        default: Button(edit.hidesCuts ? "Show Cuts" : "Hide Cuts") { edit.toggleCuts() }
        }
    }

    /// A white card with all of a note's words, over its bar. Drawn here, quick, and above the row, so nothing clips it.
    @ViewBuilder private func noteTip(_ width: Double) -> some View {
        if let tip = grip.tip, drag == nil, !edit.playing, let n = edit.note(tip.id), let row = noteRows.first(where: { $0.note.id == n.id })?.row {
            let top = notesTop + Double(row) * Self.blurRow
            NoteTip(note: n, kit: kits.kit, length: edit.length, at: tip.x, width: width)
                .frame(width: width, height: max(top - 6, 0), alignment: .bottomLeading)
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder private func sectionMenu(_ s: Timeline.Section, _ width: Double) -> some View {
        Button("Duplicate") { edit.duplicate(s) }
        if edit.hasAngles {
            Button("Use Camera 1") { edit.switchCamera(1, in: s) }
            Button("Use Camera 2") { edit.switchCamera(2, in: s) }
        }
        splitMenu(s, width)
        ShapeMenu(edit: edit) { edit.recorded(at: edit.left + mouse.x * perPoint(width)) }
        let all = edit.sections
        Button("Move to Start") { edit.move(s, before: all.first?.section) }.disabled(all.first?.section == s)
        Button("Move to End") { edit.move(s, before: nil) }.disabled(all.last?.section == s)
        Divider()
        Button("Delete") { edit.delete(s) }
    }

    private func splitViewItem(_ v: Double) -> some View {
        Button("Split View Here") { edit.scrub(to: v); edit.splitScreen() }.disabled(!edit.canSplitScreen(at: edit.recorded(at: v))).howTo("Split")
    }

    /// Which of the two rows is at this height.
    private func track(at y: Double) -> Timeline.Track? {
        if y >= Self.ruler, y < Self.ruler + tall { return .picture }
        let voiceTop = Self.ruler + tall + Self.gap
        return y >= voiceTop && y < voiceTop + tall ? .voice : nil
    }

    /// The splits of the row under the mouse, and what goes with a stretch such a split made.
    @ViewBuilder private func splitMenu(_ s: Timeline.Section, _ width: Double) -> some View {
        let v = edit.left + mouse.x * perPoint(width), t = edit.recorded(at: v), row = track(at: mouse.y)
        // Footage that was put in: its picture and voice are one.
        let other = if case let .part(id) = s { edit.timeline.cuts.first { $0.id == id }?.fill?.isHere != true } else { false }
        if other {
            Button("Split Part Here") { edit.scrub(to: v); edit.splitPartHere() }.disabled(!edit.canSplitPart(at: v)).howTo("Split")
        } else if let row {
            Button(row == .voice ? "Split Voice Here" : "Split Picture Here") { edit.scrub(to: v); edit.splitRow(row) }.disabled(!edit.canSplitRow(row, at: t)).howTo("Split")
        }
        Button("Split Everything Here") { edit.scrub(to: v); edit.split() }.disabled(!edit.canSplitEverything(at: v)).howTo("Split")
        if let row, !other, let r = edit.offStretch(row, at: v, in: s) {
            if row == .voice {
                Button(edit.isSilent(r) ? "Bring Voice Back" : "Silence Voice") { edit.change("Silence") { $0.toggleQuiet(r, in: edit.length) } }.howTo("Silence")
            } else {
                Button(edit.isPictureHidden(r) ? "Bring Picture Back" : "Hide Picture") { edit.togglePictureHidden(r) }.howTo("Split")
            }
            if edit.canJoinRow(row, r) { Button("Join with the Part Before") { edit.joinRow(row, r) }.howTo("Split") }
        }
    }

    private var labels: some View {
        VStack(alignment: .leading, spacing: Self.gap) {
            if continuing {
                Color.clear.frame(height: Self.ruler)
                Text("Picture").frame(height: tall)
                Text("Voice").frame(height: tall)
            } else {
                zooms.frame(height: Self.ruler)
                Toggle("Picture", isOn: Binding(get: { edit.timeline.pictureOn }, set: { _ in edit.togglePicture() }))
                    .frame(height: tall)
                    .howTo("Picture and Voice", "Show or hide the picture, here and in the export. Right-click to replace it with a camera's video.")
                    .contextMenu { PictureMenu(model: .shared, edit: edit) }
                VStack(alignment: .leading, spacing: 4) {
                    let pair = tall < 60 ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                    pair {
                        Toggle("Voice", isOn: Binding(get: { edit.timeline.voiceOn }, set: { _ in edit.toggleVoice() }))
                            .howTo("Picture and Voice", "Turn the voice on or off, here and in the export.")
                        denoise(tall < 60 ? "Denoise" : "Remove noise")
                    }
                    volume
                }
                .frame(height: tall)
            }
            if edit.maskLines > 0 { Text("Masking").frame(height: Self.blurRow).howTo("When it shows") }
            if noteLines > 0 { Text("Notes").frame(height: Self.blurRow).padding(.top, rowsGap).howTo("Note") }
            if edit.hasLayouts {
                VStack(alignment: .leading, spacing: 0) {
                    layoutLabel.frame(height: Self.blurRow)
                    itemLabels
                }
                .padding(.top, noteLines > 0 ? noteGap : rowsGap)
                // The labels have a gap under the times that the rows don't, and names this close together have to sit level with their row.
                .offset(y: -Self.gap - 1)
            }
            if edit.hasAngles { Text("Angle").frame(height: Self.blurRow).padding(.top, edit.hasLayouts ? 0 : noteLines > 0 ? noteGap : rowsGap).howTo("Switch cameras") }
            Spacer(minLength: 0)
        }
        .font(.system(size: tall < 60 ? 11 : 13)).controlSize(tall < 60 ? .small : .regular)
        .focusable(false)
        .frame(height: height, alignment: .top)
    }

    private var zooms: some View {
        HStack(spacing: 4) {
            Button { edit.setZoom(edit.zoom / 1.6) } label: { Image(systemName: "minus.magnifyingglass") }.howTo("Zoom", "Zoom out, to see more.")
            Slider(value: Binding(get: { log(edit.zoom) / max(log(edit.mostZoom), 0.01) }, set: { edit.setZoom(exp($0 * log(edit.mostZoom))) }))
                .controlSize(.mini).howTo("Zoom", "How much of the take you see.")
            Button { edit.setZoom(edit.zoom * 1.6) } label: { Image(systemName: "plus.magnifyingglass") }.howTo("Zoom", "Zoom in, for small cuts.")
            Button { edit.setZoom(1) } label: { Image(systemName: "arrow.left.and.right.square") }.howTo("Zoom", "Show the whole take.")
        }
        .buttonStyle(.plain).focusable(false)
    }

    private func denoise(_ name: String) -> some View {
        HStack(spacing: 6) {
            Toggle(name, isOn: Binding(get: { edit.timeline.clean }, set: { _ in edit.toggleClean() }))
                .disabled(!edit.canClean || edit.cleaning)
                .howTo("Remove noise")
            if edit.cleaning { ProgressView().controlSize(.mini) }
        }
    }

    private var volume: some View { LetGoSlider(value: edit.timeline.volume) { edit.setVolume($0) }.controlSize(.mini).howTo("Picture and Voice", "Voice volume") }

    // MARK: Narrow

    static let iconsWidth = 24.0

    /// A narrow timeline: the time gets the room. The same rows, as icons, with the zoom, the noise and the volume in one button.
    private var icons: some View {
        VStack(spacing: Self.gap) {
            Button { tuning.toggle() } label: { Image(systemName: "slider.horizontal.3").frame(width: Self.iconsWidth, height: Self.ruler).contentShape(Rectangle()) }
                .howTo("Zoom", "Zoom, remove noise and volume.").accessibilityLabel("Timeline settings")
                .popover(isPresented: $tuning, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Zoom").font(.kit(.small)); zooms
                        Text("Volume").font(.kit(.small)); volume
                        denoise("Remove noise")
                    }
                    .padding(14).frame(width: 220).kitSheet()
                }
            row("Picture", edit.timeline.pictureOn, "video.fill", "video.slash", "Show or hide the picture, here and in the export. Right-click to replace it with a camera's video.") { edit.togglePicture() }
                .contextMenu { PictureMenu(model: .shared, edit: edit) }
            row("Voice", edit.timeline.voiceOn, "waveform", "speaker.slash", "Turn the voice on or off, here and in the export.") { edit.toggleVoice() }
            if edit.maskLines > 0 { mark("Masking", "eye.slash", "When it shows") }
            if noteLines > 0 { mark("Notes", "note.text", "Note").padding(.top, rowsGap) }
            if edit.hasLayouts { VStack(spacing: 0) { itemMarks }.padding(.top, noteLines > 0 ? noteGap : rowsGap).offset(y: -Self.gap - 1) }
            if edit.hasAngles { mark("Angle", "camera", "Switch cameras").padding(.top, edit.hasLayouts ? 0 : noteLines > 0 ? noteGap : rowsGap) }
            Spacer(minLength: 0)
        }
        .font(.system(size: 12)).buttonStyle(.plain).focusable(false)
        .frame(height: height, alignment: .top)
    }

    private func row(_ name: String, _ on: Bool, _ icon: String, _ off: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: on ? icon : off).opacity(on ? 1 : 0.55).frame(width: Self.iconsWidth, height: tall)
                .background(.white.opacity(on ? 0.12 : 0.04), in: RoundedRectangle(cornerRadius: 6, style: .continuous)).contentShape(Rectangle())
        }
        .howTo("Picture and Voice", help).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func mark(_ name: String, _ icon: String, _ help: String) -> some View {
        Image(systemName: icon).font(.system(size: 11)).foregroundStyle(.quiet).frame(width: Self.iconsWidth, height: Self.blurRow).howTo(help).accessibilityLabel(name)
    }

    private func grab(_ p: CGPoint, _ per: Double, exactNote: Bool = false) -> Drag? {
        if let hit = layout(at: p, per) ?? item(at: p, per) ?? note(at: p, per, exact: exactNote) ?? key(at: p, per) ?? blur(at: p, per) { return hit }
        guard p.y >= Self.ruler, p.y < blurTop else { return nil }  // above the blurs
        let v = edit.left + p.x * per, axis = edit.axis
        if let b = edit.section(at: v) {
            let slack = min(6 * per, b.length / 4)
            if v - b.view <= slack { return .trim(b.section, true) }
            if b.end - v <= slack { return .trim(b.section, false) }
            // The playhead can be dragged here too.
            return abs(v - axis.view(edit.head.time) - edit.head.inside) <= 4 * per ? .head : .section(b.section)
        }
        return edit.edge(near: edit.axis.time(edit.left + p.x * per), tolerance: 6 * per).map { .edge($0.id, $0.start) }
    }

    var held: Drag? { drag ?? over }

    private var pointer: Pointer? {
        switch held {
        case .edge?, .blurEnd?, .noteEnd?, .layoutEnd?, .itemEnd?, .trim?: return .sideways
        case .blur? where drag != nil || armed, .note? where drag != nil || armed, .section? where moving || armed: return .move
        case .blur?, .key?, .note?, .head?, .section?, .layout?, .layoutRow?, .item?, nil: return nil
        }
    }

    private var overNote: UUID? {
        switch over {
        case let .note(id)?, let .noteEnd(id, _)?: return id
        default: return nil
        }
    }

    /// While dragging, the time it is at.
    private var hint: String? {
        func time(_ t: Double?) -> String { t.map { String(format: "%d:%05.2f", Int($0) / 60, $0.truncatingRemainder(dividingBy: 60)) } ?? "" }
        switch held {
        case let .edge(id, start)?:
            let cut = edit.timeline.cuts.first { $0.id == id }
            if drag != nil { return time(start ? cut?.start : cut?.end) }
            return start ? "Drag to change where the cut starts" : "Drag to change where the cut ends"
        case let .blurEnd(id, start)?:
            let b = edit.timeline.blur(id)
            if drag != nil { return time(start ? b?.start : b?.end) }
            return start ? "Drag to change when the blur starts" : "Drag to change when the blur ends"
        case let .key(id)?: return edit.keyHint(id)
        case let .blur(id)?:
            return drag != nil ? time(edit.timeline.blur(id)?.start) : armed ? "Drag to move it" : "Drag: playhead. Cmd or Shift and drag: move it. Right-click for more."
        case let .noteEnd(id, start)?:
            let n = edit.note(id)
            if drag != nil { return time(start ? n?.start : n?.end) }
            return nil
        case let .note(id)?:
            return drag != nil ? time(edit.note(id)?.start) : nil
        case let .layoutEnd(_, start)?, let .itemEnd(_, _, _, start)?: return start ? "Drag to change when this view starts" : "Drag to change when this view ends"
        case let .item(source, t)?: return itemHint(source, at: t)
        // Its name too, for a bar too narrow to say it.
        case let .layout(part)?: return "\(edit.layoutName(part.shown.scene)). Click to change it."
        case .layoutRow?: return "Click to pick a view from here"
        case .trim?:
            if drag == nil || abs(trimmed) < 0.005 { return "Drag to make this part shorter or longer" }
            return String(format: "%@%.2f s", trimmed > 0 ? "+" : "\u{2212}", abs(trimmed))
        case .section? where moving: return "Drop it between two parts"
        case .section?: return armed ? "Drag to move this part" : "Drag: playhead. Cmd or Shift and drag: move this part."
        case .head?, nil: return nil
        }
    }

    /// The note under the mouse, and which end of it.
    private func note(at p: CGPoint, _ per: Double, exact: Bool = false) -> Drag? {
        guard noteLines > 0, p.y >= notesTop, p.y < notesTop + Double(noteLines) * Self.blurRow else { return nil }
        let row = Int((p.y - notesTop) / Self.blurRow)
        let view = edit.left + p.x * per
        // Only drag handles extend outside a bar. Menus and double-clicks use the painted spans.
        if exact {
            guard p.y - notesTop - Double(row) * Self.blurRow < Self.blurRow - 2 else { return nil }
            let axis = edit.axis
            return noteRows.first { n, line in
                line == row && edit.views(.init(start: n.start, end: n.end ?? edit.length), axis)
                    .contains { view >= $0.start && view < $0.end }
            }.map { .note($0.note.id) }
        }
        let t = edit.recorded(at: view), slack = 6 * per
        let candidates = noteRows.filter { $0.row == row }
        guard let n = candidates.first(where: { $0.note.shows(at: t) })?.note
            ?? candidates.last(where: { t >= $0.note.start - slack && t <= ($0.note.end ?? edit.length) + slack })?.note
        else { return nil }
        if n.end != nil, abs(t - n.end!) <= slack { return .noteEnd(n.id, false) }
        return abs(t - n.start) <= slack ? .noteEnd(n.id, true) : .note(n.id)
    }

    /// The found key under the mouse. It is picked, never dragged.
    private func key(at p: CGPoint, _ per: Double) -> Drag? {
        guard p.y >= blurTop, p.y < blurTop + Double(edit.maskLines) * Self.blurRow else { return nil }
        let t = edit.recorded(at: edit.left + p.x * per), slack = 3 * per
        return edit.keyBars.last { $0.row == Int((p.y - blurTop) / Self.blurRow) && t >= $0.range.start - slack && t <= $0.range.end + slack }.map { .key($0.id) }
    }

    /// The blur under the mouse, and which end of it.
    private func blur(at p: CGPoint, _ per: Double) -> Drag? {
        guard p.y >= blurTop else { return nil }
        let t = edit.recorded(at: edit.left + p.x * per), slack = 6 * per
        guard let b = edit.maskRows.last(where: { $0.row == Int((p.y - blurTop) / Self.blurRow) && t >= $0.blur.start - slack && t <= $0.blur.end + slack })?.blur
        else { return nil }
        if abs(t - b.end) <= slack { return .blurEnd(b.id, false) }
        return abs(t - b.start) <= slack ? .blurEnd(b.id, true) : .blur(b.id)
    }

    private func perPoint(_ width: Double) -> Double { max(edit.span, 0.1) / edit.zoom / width }

    private func gesture(_ width: Double) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { dragged($0.startLocation, $0.location, width) }
            .onEnded { dropped($0.startLocation, $0.location, width) }
    }

    /// The mouse is at `p`, not pressed.
    func hover(_ p: CGPoint, _ width: Double, keys: NSEvent.ModifierFlags = NSEvent.modifierFlags) {
        mouse = p
        armed = !keys.isDisjoint(with: [.command, .shift])
        let new = grab(p, perPoint(width))
        if new != over { over = new }
        let tip = overNote
        if tip != grip.tip?.id { grip.tip = tip.map { ($0, p.x) } }
        if case .blur? = new { edit.prepareLive() }
        if case .blurEnd? = new { edit.prepareLive() }
    }

    /// Only the keys held as the drag starts count.
    func dragged(_ press: CGPoint, _ now: CGPoint, _ width: Double, keys: NSEvent.ModifierFlags = NSEvent.modifierFlags) {
        let per = perPoint(width)
        let axis = edit.axis
        mouse = now
        let at = { (x: CGFloat) in axis.time(edit.left + Double(x) * per) }
        if drag == nil {
            if let hit = layout(at: press, per) {
                if case .layoutEnd = hit { drag = hit } else { drag = .head }
                edit.pause()
            } else if let hit = item(at: press, per) {
                // A drag moves the playhead, except on an end, which is the end of a layout.
                if case let .itemEnd(_, _, part, start) = hit { drag = .layoutEnd(part, start) } else { drag = .head }
                edit.pause()
            } else if let hit = note(at: press, per) {
                drag = hit
                if case let .note(id) = hit {
                    edit.selection = .note(id)
                    if PressAction.at(.part, keys) != .move { edit.pause(); drag = .head }
                }
                if case let .noteEnd(id, _) = hit { edit.selection = .note(id) }
            } else if case let .key(id)? = key(at: press, per) {
                drag = .key(id)
                edit.pickKey(id, go: false)
            } else if let hit = blur(at: press, per) {
                drag = hit
                edit.pause()
                edit.prepareLive()
                if case let .blur(id) = hit {
                    edit.selection = .blur(id)
                    if PressAction.at(.part, keys) != .move { drag = .head }
                }
                if case let .blurEnd(id, _) = hit { edit.selection = .blur(id) }
            } else {
                drag = grab(press, per) ?? .head
                edit.pause()
                switch drag {
                case let .edge(id, _)?: edit.selection = .cut(id)
                case .section?:
                    edit.scrub(to: edit.left + Double(press.x) * per)
                    // Dragging a part moves the playhead, unless Cmd or Shift is held.
                    if edit.sections.count < 2 || PressAction.at(.part, keys) != .move { drag = .head }
                default: break
                }
            }
        }
        switch drag {
        case let .edge(id, start)? where abs(now.x - press.x) >= 2: edit.dragEdge(id, start: start, to: at(now.x))
        case let .blurEnd(id, start)? where abs(now.x - press.x) >= 2:
            edit.drag { $0.changeBlur(id) { $0.moveEnd(start: start, to: edit.recorded(at: edit.left + Double(now.x) * per), in: edit.length) } }
        case let .noteEnd(id, start)? where abs(now.x - press.x) >= 2:
            let to = edit.recorded(at: edit.left + Double(now.x) * per)
            edit.dragNote(id) { if start { $0.start = max(0, min(to, ($0.end ?? edit.length) - 0.1)) } else { $0.end = min(edit.length, max(to, $0.start + 0.1)) } }
        case let .note(id)? where abs(now.x - press.x) >= 2:
            let by = Double(now.x - press.x) * per
            edit.dragNote(id) {
                let span = ($0.end ?? edit.length) - $0.start, start = max(0, min($0.start + by, edit.length - span))
                if $0.end != nil { $0.end = start + span }
                $0.start = start
            }
        case let .blur(id)? where abs(now.x - press.x) >= 2:
            edit.drag { $0.changeBlur(id) { $0.shift(Double(now.x - press.x) * per, in: edit.length) } }
        case let .layoutEnd(part, start)? where abs(now.x - press.x) >= 2: edit.dragLayout(part, start: start, to: edit.recorded(at: edit.left + Double(now.x) * per))
        case let .trim(s, start)? where abs(now.x - press.x) >= 2 || trimmed != 0:
            let by = Double(now.x - press.x) * per
            trimmed = start ? -by : by
            edit.trim(s, start: start, by: by)
        case .section? where moving || abs(now.x - press.x) >= 5:
            moving = true
            if now.x < 24 { edit.scroll(to: edit.left - 8 * per) } else if now.x > width - 24 { edit.scroll(to: edit.left + 8 * per) }
        case .head?: edit.scrub(to: edit.left + Double(now.x) * per)
        default: break
        }
    }

    func dropped(_ press: CGPoint, _ now: CGPoint, _ width: Double) {
        let per = perPoint(width), v = edit.left + Double(now.x) * per
        defer { moving = false; trimmed = 0 }
        switch drag {
        case .head? where abs(now.x - press.x) < 3 && (note(at: press, per) ?? blur(at: press, per)) != nil: break
        case let .key(id)?: edit.pickKey(id)  // it was selected by the press
        case .head? where abs(now.x - press.x) < 3 && item(at: press, per) != nil: clickItem(at: now, per)
        case .layoutEnd? where abs(now.x - press.x) < 2 && item(at: press, per) != nil: clickItem(at: now, per)
        case .head? where abs(now.x - press.x) < 3 && layout(at: press, per) != nil:  // a click on the Layout row
            laying = .init(time: edit.recorded(at: v), x: now.x)
        case .head? where abs(now.x - press.x) < 3, .section? where !moving: edit.select(view: v, row: track(at: press.y))
        case .trim? where trimmed == 0:
            edit.scrub(to: v)
            edit.select(view: v, row: track(at: press.y))
        case let .section(s)?: if let to = edit.drop(s, at: v) { edit.move(s, before: to.before) }
        default: break
        }
        if case .trim? = drag { edit.endDrag("Trim") } else if case .edge? = drag { edit.endDrag("Move Cut") } else if case .layoutEnd? = drag { edit.endDrag("Move Layout") } else if case .key? = drag {} else if case .note? = drag { edit.endDrag("Move Note") } else if case .noteEnd? = drag { edit.endDrag("Move Note") } else { edit.endDrag("Move Masking") }
        drag = nil
    }

    private func wheel(_ x: Double, _ y: Double, _ pinch: Double, _ at: Double, _ width: Double) {
        if pinch != 0 {
            edit.setZoom(edit.zoom * (1 + pinch), around: edit.left + at * perPoint(width))
        } else {
            edit.scroll(to: edit.left - (abs(x) > abs(y) ? x : y) * perPoint(width))
        }
    }

    /// The part being recorded, between what is before and after it.
    private func drawGrowing(_ c: inout GraphicsContext, _ width: Double, _ g: EditorModel.Growing, _ seconds: Double, _ clock: ClockModel) {
        let per = g.shown / width, left = g.left(seconds), from = (g.start - left) / per, to = from + seconds / per
        drawRuler(c, width, left, per)
        if from > 0 {
            var before = c
            before.clip(to: Path(CGRect(x: 0, y: 0, width: from, height: height)))
            draw(&before, width, left, per)
        }
        if to < width {
            var after = c
            after.clip(to: Path(CGRect(x: to, y: 0, width: width - to, height: height)))
            draw(&after, width, edit.rest(after: seconds, g) - g.start - seconds + left, per)
        }
        let voiceTop = Self.ruler + tall + Self.gap
        let rows = [Self.ruler, voiceTop].map { CGRect(x: from + 1, y: $0, width: max(2, to - from - 2), height: tall) }
        let shapes = rows.map { Path(roundedRect: $0, cornerRadius: min(6, $0.width / 2)) }
        for p in shapes { c.fill(p, with: .color(.red.opacity(0.45))) }
        if seconds > 0 {
            var pictures = c, voice = c
            pictures.clip(to: shapes[0])
            voice.clip(to: shapes[1])
            let shots = clock.bar.pictures
            if let first = shots.first?.image {
                let w = max(8, tall * Double(first.width) / Double(max(first.height, 1)))
                var at = from + max(0, (-from / w).rounded(.down)) * w
                while at < min(to, width) {
                    let time = (at + w / 2 - from) * per
                    if let near = shots.min(by: { abs($0.t - time) < abs($1.t - time) }) { pictures.draw(Image(decorative: near.image, scale: 1), in: CGRect(x: at, y: Self.ruler, width: w, height: tall)) }
                    at += w
                }
            }
            var wave = Path()
            for level in clock.bar.sound where level.t <= seconds {
                let h = max(1, Double(min(1, max(0, (level.db + 60) / 55))) * (tall - 6))
                wave.addRect(CGRect(x: from + level.t / per, y: voiceTop + (tall - h) / 2, width: max(1, 0.05 / per - 0.5), height: h))
            }
            voice.fill(wave, with: .color(.green.opacity(0.9)))
            for case let .cut(a, b, _, _) in clock.take?.marks ?? [] {
                let cut = Path(CGRect(x: from + a / per, y: 0, width: max(1, (min(b, seconds) - a) / per), height: height))
                pictures.fill(cut, with: .color(.black.opacity(0.6)))
                voice.fill(cut, with: .color(.black.opacity(0.6)))
            }
        }
        for p in shapes { c.stroke(p, with: .color(.red), lineWidth: 2) }
        c.fill(Path(CGRect(x: to - 1, y: 0, width: 2, height: height)), with: .color(.white))
    }

    private func drawRuler(_ c: GraphicsContext, _ width: Double, _ shownLeft: Double, _ per: Double) {
        guard edit.length > 0 else { return }
        let shownRight = shownLeft + width * per
        let step = [0.5, 1, 2, 5, 10, 15, 30, 60, 120, 300, 600, 1800].first { $0 / per >= 70 } ?? 3600
        var mark = (shownLeft / step).rounded(.down) * step
        while mark <= shownRight {
            let at = (mark - shownLeft) / per
            if mark < 0 { mark += step; continue }
            c.draw(Text(clockText(mark) + (step < 1 && mark != mark.rounded() ? ".5" : "")).font(.system(size: 11)).foregroundColor(.secondary),
                   at: CGPoint(x: at + 3, y: 8), anchor: .leading)
            c.fill(Path(CGRect(x: at, y: 2, width: 1, height: 14)), with: .color(.white.opacity(0.25)))
            mark += step
        }
    }

    private func draw(_ c: inout GraphicsContext, _ width: Double, _ shownLeft: Double, _ per: Double) {
        let length = edit.length
        guard length > 0 else { return }
        let axis = edit.axis, shownRight = shownLeft + width * per
        let left = axis.time(shownLeft), right = axis.time(shownRight)
        let t = edit.timeline
        func x(_ time: Double) -> Double { (axis.view(time) - shownLeft) / per }
        func rect(_ a: Double, _ b: Double, _ y: Double, _ h: Double) -> CGRect {
            let from = max(-4, x(a)), to = min(width + 4, x(b))
            return CGRect(x: from, y: y, width: max(1, to - from), height: h)
        }
        /// Everywhere it shows, also in parts that were moved or copied.
        func spans(_ a: Double, _ b: Double, _ y: Double, _ h: Double) -> [CGRect] {
            edit.views(.init(start: a, end: b), axis).compactMap { r in
                let from = max(-4, (r.start - shownLeft) / per), to = min(width + 4, (r.end - shownLeft) / per)
                return to > from ? CGRect(x: from, y: y, width: max(1, to - from), height: h) : nil
            }
        }
        let top = Self.ruler, voiceTop = Self.ruler + tall + Self.gap, both = tall * 2 + Self.gap

        // Every part is a block of its own, with a gap between.
        var blocks: [CGRect] = [], starts: [Double] = [], ranges: [Timeline.Range] = []
        for part in edit.blocks where part.end > left && part.start < right {
            let begin = (axis.view(part.start) + axis.added(at: part.start) - shownLeft) / per
            let from = max(-8, begin), to = min(width + 8, x(part.end))
            guard to > from else { continue }
            blocks.append(CGRect(x: from, y: top, width: to - from, height: tall))
            starts.append(part.start + (from - begin) * per)
            ranges.append(part)
        }
        /// Each row is divided also where it alone was split.
        func divided(_ track: Timeline.Track) -> [CGRect] {
            let splits = t.splits(of: track)
            return zip(blocks, ranges).flatMap { b, part -> [CGRect] in
                let at = splits.filter { $0 > part.start + 0.001 && $0 < part.end - 0.001 }.map(x).filter { $0 > b.minX && $0 < b.maxX }
                let edges = [b.minX] + at + [b.maxX]
                return zip(edges, edges.dropFirst()).map { CGRect(x: $0, y: b.minY, width: $1 - $0, height: b.height) }
            }
        }
        let pictureBlocks = divided(.picture), voiceBlocks = divided(.voice)
        func shape(_ y: Double) -> Path {
            var p = Path()
            for b in y == top ? pictureBlocks : voiceBlocks {
                let r = CGRect(x: b.minX + 2.5, y: y, width: max(1, b.width - 5), height: tall)
                p.addRoundedRect(in: r, cornerSize: CGSize(width: min(6, r.width / 2), height: 6))
            }
            return p
        }
        // Picture
        c.fill(shape(top), with: .color(Color.blue.opacity(0.25)))
        var pictures = c
        pictures.clip(to: shape(top))
        pictures.opacity = t.pictureOn || edit.original ? 1 : 0.2
        if let first = edit.pictures.first?.image {
            let w = max(8, tall * Double(first.width) / Double(max(first.height, 1)))
            for (b, start) in zip(blocks, starts) {
                var g = pictures
                g.clip(to: Path(b))
                var at = b.minX
                while at < b.maxX {
                    let time = start + (min(at + w / 2, b.maxX) - b.minX) * per
                    if let near = edit.pictures.min(by: { abs($0.time - time) < abs($1.time - time) }) {
                        g.draw(Image(decorative: near.image, scale: 1), in: CGRect(x: at, y: top, width: w, height: tall))
                    }
                    at += w
                }
            }
        }

        // Voice
        c.fill(shape(voiceTop), with: .color(Color.green.opacity(0.12)))
        var voice = c
        voice.clip(to: shape(voiceTop))
        let rate = EditMedia.peakRate, mid = voiceTop + tall / 2
        var wave = Path()
        if !edit.peaks.isEmpty {
            let tallest = max(edit.tallestPeak, 0.05)
            for px in 0..<Int(width) {
                let from = axis.time(shownLeft + Double(px) * per), a = Int(from * rate), b = Int((from + per) * rate)
                guard a >= 0, a < edit.peaks.count else { continue }
                let peak = edit.peaks[a..<min(max(b, a + 1), edit.peaks.count)].max() ?? 0
                let h = max(1, Double(peak / tallest) * (tall - 6))
                wave.addRect(CGRect(x: Double(px), y: mid - h / 2, width: 1, height: h))
            }
        }
        voice.fill(wave, with: .color(.green.opacity(t.voiceOn || edit.original ? 0.9 : 0.25)))
        var silent: [CGRect] = []
        for q in t.quiet {
            silent += spans(q.start, q.end, voiceTop, tall)
        }
        func silence() {
            for r in silent {
                c.fill(Path(r), with: .color(.black.opacity(0.8)))
                c.draw(Text("silent").font(.system(size: 11)).foregroundColor(.white.opacity(0.7)), at: CGPoint(x: r.midX, y: mid))
            }
        }

        // Clips, cuts, splits
        c.stroke(shape(top), with: .color(.white.opacity(0.35)), lineWidth: 1)
        c.stroke(shape(voiceTop), with: .color(.white.opacity(0.35)), lineWidth: 1)
        for part in axis.inserts {
            let from = (part.view - shownLeft) / per, to = from + part.length / per
            guard to > 0, from < width, let cut = t.cuts.first(where: { $0.id == part.id }) else { continue }
            let on = edit.picked.contains(.cut(part.id))
            for y in [top, voiceTop] {
                let r = CGRect(x: from + 2.5, y: y, width: max(1, to - from - 5), height: tall)
                let p = Path(roundedRect: r, cornerRadius: min(6, r.width / 2))
                c.fill(Path(CGRect(x: from, y: y, width: to - from, height: tall)), with: .color(.black))
                c.fill(p, with: .color((cut.fill?.isHere == true ? Color.cyan : .blue).opacity(0.5)))
                c.stroke(p, with: .color(.white.opacity(on ? 1 : 0.5)), lineWidth: on ? 3 : 1)
            }
            if let fill = cut.fill {
                func clipped(_ y: Double, _ opacity: Double) -> GraphicsContext {
                    var g = c
                    g.clip(to: Path(roundedRect: CGRect(x: from + 2.5, y: y, width: max(1, to - from - 5), height: tall), cornerRadius: min(6, max(1, to - from - 5) / 2)))
                    g.opacity = opacity
                    return g
                }
                if let images = edit.pictures(of: fill), let first = images.first?.image {
                    let g = clipped(top, t.pictureOn || edit.original ? 1 : 0.2)
                    let w = max(8, tall * Double(first.width) / Double(max(first.height, 1)))
                    var at = from + max(0, (-from / w).rounded(.down)) * w
                    while at < min(to, width) {
                        let time = fill.time((at + w / 2 - from) * per)
                        if let near = images.min(by: { abs($0.time - time) < abs($1.time - time) }) {
                            g.draw(Image(decorative: near.image, scale: 1), in: CGRect(x: at, y: top, width: w, height: tall))
                        }
                        at += w
                    }
                }
                if let peaks = edit.peaks(of: fill), !peaks.isEmpty {
                    // As tall as the rest, so a quiet part looks quiet.
                    let tallest = max(edit.tallestPeak, edit.tallestPeak(of: fill), 0.05)
                    var wave = Path()
                    for px in Int(max(0, from))..<max(Int(max(0, from)), Int(min(width, to))) {
                        let a = Int(fill.time((Double(px) - from) * per) * rate)
                        guard a >= 0, a < peaks.count else { continue }
                        let h = max(1, Double((peaks[a..<min(a + max(1, Int(per * rate)), peaks.count)].max() ?? 0) / tallest) * (tall - 6))
                        wave.addRect(CGRect(x: Double(px), y: mid - h / 2, width: 1, height: h))
                    }
                    clipped(voiceTop, 1).fill(wave, with: .color(.green.opacity(t.voiceOn || edit.original ? 0.9 : 0.25)))
                }
            }
        }
        silence()
        for q in t.dark ?? [] {
            for r in spans(q.start, q.end, top, tall) {
                c.fill(Path(r), with: .color(.black.opacity(0.85)))
                if r.width > 40 { c.draw(Text("hidden").font(.system(size: 11)).foregroundColor(.white.opacity(0.7)), at: CGPoint(x: r.midX, y: top + tall / 2)) }
            }
        }
        // Where one row alone was split inside a moved or copied part of this take.
        for track in [Timeline.Track.picture, .voice] {
            let y = track == .picture ? top : voiceTop
            for s in edit.rowStretches(track) where s.own && edit.axis.inside(s.view + s.length / 2) != nil {
                if edit.axis.inside(s.view - 0.001) != nil { c.fill(Path(CGRect(x: (s.view - shownLeft) / per - 2.5, y: y, width: 5, height: tall)), with: .color(.black)) }
            }
        }
        // Not the ones inside something that was recorded over.
        for cut in t.cuts where cut.on && cut.gone != true && cut.fill == nil && cut.end >= left && cut.start < right && !edit.hidesCuts && axis.view(cut.end) - axis.view(cut.start) - axis.added(at: cut.start) > 0.001 {
            let r = rect(cut.start, cut.end, top, both)
            c.fill(Path(r), with: .color(.black.opacity(0.55)))
            c.fill(Path(r), with: .color(.red.opacity(0.4)))
            for edge in [r.minX, r.maxX - 3] { c.fill(Path(CGRect(x: edge, y: r.minY, width: 3, height: r.height)), with: .color(.red)) }
        }
        for cut in edit.suggested where cut.end >= left && cut.start < right && !edit.hidesCuts {
            for r in spans(cut.start, cut.end, top, both) {
                let p = Path(roundedRect: r.insetBy(dx: 1, dy: 1), cornerRadius: 4)
                c.fill(p, with: .color(.orange.opacity(0.2)))
                c.stroke(p, with: .color(.orange), style: .init(lineWidth: 2, dash: [5, 4]))
            }
        }
        var selected: Timeline.Range?
        switch edit.selection {
        case .card?, .voice?, .picture?: break
        case let .clip(r)?: selected = r
        case let .cut(id)?: selected = (t.cuts.first { $0.id == id } ?? edit.finds?.cuts?.first { $0.id == id }).map { .init(start: $0.start, end: $0.end) }
        case .blur?, .note?, .layer?, nil: break
        }
        for (n, row) in noteRows {
            for r in spans(n.start, n.end ?? edit.length, notesTop + Double(row) * Self.blurRow, Self.blurRow - 2) {
                let on = edit.selection == .note(n.id)
                c.fill(Path(roundedRect: r, cornerRadius: 4), with: .color(kits.kit.color(n.tag).opacity(on ? 1 : 0.75)))
                if on { c.stroke(Path(roundedRect: r.insetBy(dx: 1, dy: 1), cornerRadius: 4), with: .color(.white), lineWidth: 2) }
                // A short note lasts longer in exports. A dashed ghost shows how far, and the hover card says so.
                if let end = n.end, let longer = n.exportedEnd(kits.kit.minimumNoteLength, length: edit.length) {
                    for g in spans(end, longer, notesTop + Double(row) * Self.blurRow, Self.blurRow - 2) {
                        c.stroke(Path(roundedRect: g.insetBy(dx: 0.5, dy: 0.5), cornerRadius: 4), with: .color(kits.kit.color(n.tag).opacity(0.9)), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                    }
                }
                // The words stay inside the bar, on one line, from the left edge of what is shown. A bar too narrow has none.
                let from = max(r.minX, 0) + 6, room = min(r.maxX, width) - from - 6
                if room >= 24 {
                    var inside = c
                    inside.clip(to: Path(roundedRect: r, cornerRadius: 4))
                    inside.draw(Text(NoteText.line(n.text, width: room)).font(.system(size: 11, weight: .semibold)).foregroundColor(n.tag == nil ? .black : .white), at: CGPoint(x: from, y: r.midY), anchor: .leading)
                }
            }
        }
        for (b, row) in edit.maskRows {
          for r in spans(b.start, b.end, blurTop + Double(row) * Self.blurRow, Self.blurRow - 2) {
            let on = edit.picked.contains(.blur(b.id)) || edit.selection == .blur(b.id)
            c.fill(Path(roundedRect: r, cornerRadius: 4), with: .color(.purple.opacity(on ? 1 : 0.7)))
            if on { c.stroke(Path(roundedRect: r.insetBy(dx: 1, dy: 1), cornerRadius: 4), with: .color(.white), lineWidth: 2) }
            if b.moves {
                for k in b.keys where b.covers(k.at) {
                    c.draw(Text(Image(systemName: "diamond.fill")).font(.system(size: 8)).foregroundColor(.white), at: CGPoint(x: x(k.at), y: r.midY))
                }
            }
          }
        }
        // Keys found: covered ones solid, those asked about dashed.
        for bar in edit.keyBars {
            for r in spans(bar.range.start, bar.range.end, blurTop + Double(bar.row) * Self.blurRow, Self.blurRow - 2) {
                let on = edit.pickedKey == bar.id, shape = Path(roundedRect: r, cornerRadius: 4)
                if bar.asks {
                    c.fill(shape, with: .color(Kit.amber.opacity(on ? 0.45 : 0.22)))
                    c.stroke(Path(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), cornerRadius: 4), with: .color(Kit.amber), style: .init(lineWidth: on ? 2 : 1, dash: [3, 2]))
                } else {
                    c.fill(shape, with: .color(.purple.opacity(on ? 1 : 0.7)))
                    if on { c.stroke(Path(roundedRect: r.insetBy(dx: 1, dy: 1), cornerRadius: 4), with: .color(.white), lineWidth: 2) }
                }
                if r.width > 16 { c.draw(Text(Image(systemName: "key.fill")).font(.system(size: 8)).foregroundColor(.white), at: CGPoint(x: max(r.minX, 0) + 9, y: r.midY)) }
            }
        }
        if edit.hasLayouts {
            let monitors = edit.hasMonitors
            c.fill(Path(roundedRect: CGRect(x: 0, y: layoutTop, width: width, height: Self.blurRow - 2), cornerRadius: 4), with: .color(.white.opacity(0.06)))
            for part in edit.layoutParts { for r in spans(part.range.start, part.range.end, layoutTop, Self.blurRow - 2) {
                c.fill(Path(roundedRect: r.width > 3 ? r.insetBy(dx: 0.5, dy: 0) : r, cornerRadius: 4), with: .color(.white.opacity(0.26)))
                // The part that a change on the picture is for.
                if edit.pickedCard != nil, part.range.contains(edit.head.recorded) { c.stroke(Path(roundedRect: r.insetBy(dx: 1, dy: 1), cornerRadius: 4), with: .color(.white.opacity(0.55)), lineWidth: 1) }
                let seen = r.intersection(CGRect(x: 0, y: 0, width: width, height: height))
                // Many switches between monitors make short parts: they say their monitor's number.
                let number = monitors ? part.shown.scene.mainScreen?.screenNumber : nil, name = edit.layoutName(part.shown.scene)
                if seen.width > Double(name.count) * 6 + 12 {
                    c.draw(Text(name).font(.system(size: 11)).foregroundColor(.white), at: CGPoint(x: seen.midX, y: r.midY))
                } else if let number, seen.width > 12 {
                    c.draw(Text("\(number + 1)").font(.system(size: 11)).foregroundColor(.white), at: CGPoint(x: seen.midX, y: r.midY))
                }
            } }
            // Where only you show, fainter, and a line under where presenter mode was on.
            let gaps = edit.viewGaps
            for gap in gaps { for r in spans(gap.start, gap.end, layoutTop, Self.blurRow - 2) {
                if gaps.contains(where: { $0.start == gap.end }) { c.fill(Path(CGRect(x: r.maxX - 1.5, y: r.minY, width: 3, height: r.height)), with: .color(.black)) }
                let seen = r.intersection(CGRect(x: 0, y: 0, width: width, height: height))
                let name = edit.layoutName(edit.layout(at: (gap.start + gap.end) / 2)?.scene ?? SceneLayout())
                if seen.width > Double(name.count) * 6 + 12 { c.draw(Text(name).font(.system(size: 11)).foregroundColor(.white.opacity(0.55)), at: CGPoint(x: seen.midX, y: r.midY)) }
            } }
            for on in edit.presented { for r in spans(on.start, on.end, layoutTop + Self.blurRow - 4, 2) { c.fill(Path(r), with: .color(.accentColor)) } }
            drawItems(&c, width) { r, y in spans(r.start, r.end, y, Self.itemHeight) }
        }
        if edit.hasAngles {
            let row = CGRect(x: 0, y: angleTop, width: width, height: Self.blurRow - 2)
            c.fill(Path(roundedRect: row, cornerRadius: 4), with: .color(.gray.opacity(0.25)))
            c.draw(Text("1").font(.system(size: 11)).foregroundColor(.secondary), at: CGPoint(x: row.minX + 8, y: row.midY))
            for span in edit.secondCameraSpans { for r in spans(span.start, span.end, angleTop, Self.blurRow - 2) {
                c.fill(Path(roundedRect: r, cornerRadius: 4), with: .color(.orange.opacity(0.85)))
                if r.width > 14 { c.draw(Text("2").font(.system(size: 11)).foregroundColor(.white), at: CGPoint(x: r.midX, y: r.midY)) }
            } }
        }
        switch held {  // the edge that would move
        case let .layoutEnd(part, start)?:
            c.fill(Path(roundedRect: CGRect(x: x(drag == nil ? (start ? part.range.start : part.range.end) : axis.time(shownLeft + mouse.x * per)) - 3, y: layoutTop, width: 6, height: Self.blurRow - 2), cornerRadius: 3), with: .color(.yellow))
        case let .trim(s, start)? where drag == nil:
            if let b = edit.sections.first(where: { $0.section == s }) {
                c.fill(Path(roundedRect: CGRect(x: ((start ? b.view : b.end) - shownLeft) / per - (start ? 0 : 6), y: top, width: 6, height: both), cornerRadius: 3), with: .color(.yellow))
            }
        case let .section(s)? where moving:
            if let b = edit.sections.first(where: { $0.section == s }) {
                let r = CGRect(x: (b.view - shownLeft) / per, y: top, width: b.length / per, height: both)
                c.fill(Path(r), with: .color(.black.opacity(0.6)))
                let w = min(max(r.width, 30), 160)
                let ghost = Path(roundedRect: CGRect(x: mouse.x - w / 2, y: top + 6, width: w, height: both - 12), cornerRadius: 6)
                c.fill(ghost, with: .color(.cyan.opacity(0.45)))
                c.stroke(ghost, with: .color(.white), lineWidth: 2)
                if let to = edit.drop(s, at: shownLeft + mouse.x * per) {
                    let at = (to.view - shownLeft) / per
                    c.fill(Path(roundedRect: CGRect(x: min(max(at - 3, 0), width - 6), y: top - 6, width: 6, height: both + 12), cornerRadius: 3), with: .color(.yellow))
                }
            }
        case let .edge(id, start)?:
            if let cut = t.cuts.first(where: { $0.id == id }) {
                c.fill(Path(roundedRect: CGRect(x: x(start ? cut.start : cut.end) - 3, y: top, width: 6, height: both), cornerRadius: 3), with: .color(.yellow))
            }
        case let .noteEnd(id, start)?:
            if let (n, row) = noteRows.first(where: { $0.note.id == id }) {
                c.fill(Path(roundedRect: CGRect(x: x(start ? n.start : (n.end ?? edit.length)) - 3, y: notesTop + Double(row) * Self.blurRow, width: 6, height: Self.blurRow - 2), cornerRadius: 3), with: .color(.yellow))
            }
        case let .blurEnd(id, start)?:
            if let (b, row) = edit.maskRows.first(where: { $0.blur.id == id }) {
                c.fill(Path(roundedRect: CGRect(x: x(start ? b.start : b.end) - 3, y: blurTop + Double(row) * Self.blurRow, width: 6, height: Self.blurRow - 2), cornerRadius: 3), with: .color(.yellow))
            }
        default: break
        }
        // The tries of a group of retakes, each as a selected cut is marked.
        for r in edit.pickedTries + edit.hoveredTries where r.end > r.start && r.end >= left && r.start < right {
            c.stroke(Path(roundedRect: rect(r.start, r.end, top, both), cornerRadius: 3), with: .color(.white), lineWidth: 3)
        }
        if edit.picked.count > 1 {
            for cut in t.cuts where edit.picked.contains(.cut(cut.id)) && cut.end > cut.start {
                c.stroke(Path(roundedRect: rect(cut.start, cut.end, top, both), cornerRadius: 3), with: .color(.white), lineWidth: 3)
            }
        }
        if edit.hidesCuts, case let .cut(id)? = edit.selection, t.cuts.contains(where: { $0.id == id && $0.fill == nil }) { selected = nil }
        if case let .clip(r)? = edit.selection, let b = edit.sections.first(where: { $0.section == .clip(r) }) {
            selected = nil
            let from = max(-4, (b.view - shownLeft) / per), to = min(width + 4, (b.end - shownLeft) / per)
            if to > from { c.stroke(Path(roundedRect: CGRect(x: from, y: top, width: to - from, height: both), cornerRadius: 3), with: .color(.white), lineWidth: 3) }
        }
        // A stretch of one row is outlined in that row only.
        let stretch: (track: Timeline.Track, range: Timeline.Range)? = switch edit.selection {
        case let .voice(r)?: (.voice, r)
        case let .picture(r)?: (.picture, r)
        default: nil
        }
        if let stretch {
            for s in edit.rowStretches(stretch.track) where s.own && s.range == stretch.range {
                let r = CGRect(x: (s.view - shownLeft) / per, y: stretch.track == .picture ? top : voiceTop, width: s.length / per, height: tall)
                c.stroke(Path(roundedRect: r, cornerRadius: 3), with: .color(.white), lineWidth: 3)
            }
        }
        if let s = selected, s.length > 0 { c.stroke(Path(roundedRect: rect(s.start, s.end, top, both), cornerRadius: 3), with: .color(.white), lineWidth: 3) }
        if let start = edit.cutIn { c.fill(Path(CGRect(x: x(start) + edit.cutInside / per - 1, y: 0, width: 3, height: height)), with: .color(.orange)) }
        for at in edit.take.markers { c.draw(Text(Image(systemName: "bookmark.fill")).font(.system(size: 11)).foregroundColor(.teal), at: CGPoint(x: x(at), y: Self.ruler - 6)) }
        for s in t.stars {
            // With the part it is in, if that was moved.
            let moved = axis.gone.contains { $0.contains(s) } ? edit.views(.init(start: s, end: s + 0.02), axis).first.map { ($0.start - shownLeft) / per } : nil
            c.draw(Text(Image(systemName: "star.fill")).font(.system(size: edit.picked.contains(.star(s)) ? 19 : 13)).foregroundColor(.yellow), at: CGPoint(x: moved ?? x(s), y: 12))
        }
    }
}

/// Draws again and again while it is recording.
private struct GrowingPart: View {
    @ObservedObject var model: AppModel
    @ObservedObject var clock: ClockModel
    let draw: (inout GraphicsContext, Double) -> Void

    var body: some View {
        SwiftUI.TimelineView(.animation(minimumInterval: 0.05, paused: model.state != .recording)) { _ in
            // Until it starts, the clock still has the last take's time.
            let seconds = model.count != nil || model.state == .idle && !model.placing ? 0 : model.state == .recording ? model.engine.currentTime : clock.time
            Canvas { c, _ in draw(&c, seconds) }
        }
        .accessibilityLabel("The new part in your take")
    }
}

struct HeadLine: View {
    @ObservedObject var head: Playhead
    let axis: Timeline.Axis
    let left: Double, perPoint: Double

    var body: some View {
        // Only moved, never measured or drawn again.
        Rectangle().fill(.white).frame(width: 2)
            .offset(x: (axis.view(head.time) + head.inside - left) / perPoint - 1)
            .apart()
            .clipped()
    }
}

/// The whole take, small. The frame is what the timeline shows.
struct Overview: View {
    @ObservedObject var edit: EditorModel
    static let height = 18.0
    /// From the frame's left to the mouse, as a share of the width.
    @State private var hold: Double?

    var body: some View {
        GeometryReader { geo in
            let width = max(Double(geo.size.width), 1), total = max(edit.span, 0.1), wide = max(width / edit.zoom, 10)
            let x = min(edit.left / total * width, width - wide)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 4).fill(.black.opacity(0.22))
                Canvas { c, size in draw(c, size) }
                HeadLine(head: edit.head, axis: edit.axis, left: 0, perPoint: total / width).opacity(0.7)
                RoundedRectangle(cornerRadius: 4).fill(.white.opacity(edit.zoom > 1 ? 0.16 : 0))
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.white.opacity(edit.zoom > 1 ? 0.9 : 0.25), lineWidth: 1.5))
                    .frame(width: wide).offset(x: x)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { drag($0.startLocation.x, $0.location.x, x, wide, width) }
                .onEnded { _ in hold = nil })
            .pointer(edit.zoom > 1 ? .sideways : nil)
        }
        .frame(height: Self.height)
        .howTo("Overview")
        .accessibilityLabel("Overview of the whole take")
    }

    /// Takes the frame along. Pressed beside it, the frame comes to the mouse. Zoomed out, the playhead does.
    private func drag(_ press: Double, _ now: Double, _ x: Double, _ wide: Double, _ width: Double) {
        guard edit.zoom > 1 else {
            edit.pause()
            return edit.scrub(to: min(max(now / width, 0), 1) * edit.span)
        }
        if hold == nil { hold = press >= x && press <= x + wide ? press - x : wide / 2 }
        edit.scroll(to: (now - (hold ?? 0)) / width * edit.span)
    }

    private func draw(_ c: GraphicsContext, _ size: CGSize) {
        let axis = edit.axis, columns = Int(size.width / 2), total = axis.total, rate = EditMedia.peakRate, peaks = edit.peaks
        let loud = edit.tallestPeak
        guard columns > 0, total > 0, loud > 0 else { return }
        let cuts = edit.timeline.removed(in: edit.length)
        var wave = Path(), off = Path(), added = Path(), at = 0
        for i in 0..<columns {
            let v = total * Double(i) / Double(columns), x = Double(i) * 2
            if axis.inside(v) != nil {
                added.addRect(.init(x: x, y: size.height / 2 - 3, width: 2, height: 6))
                continue
            }
            let t = axis.time(v), first = max(0, Int(t * rate)), last = min(peaks.count, first + max(1, Int(total / Double(columns) * rate)))
            guard first < last else { continue }
            while at < cuts.count, cuts[at].end <= t { at += 1 }
            let h = max(1, Double((peaks[first..<last].max() ?? 0) / loud) * (size.height - 4)), bar = CGRect(x: x, y: (size.height - h) / 2, width: 1.4, height: h)
            if at < cuts.count, cuts[at].contains(t) { off.addRect(bar) } else { wave.addRect(bar) }
        }
        c.fill(wave, with: .color(.white.opacity(0.45)))
        c.fill(off, with: .color(.red.opacity(0.6)))
        c.fill(added, with: .color(.green.opacity(0.6)))
    }
}

/// Scrolling and pinching. Every other event goes through.
struct Wheel: NSViewRepresentable {
    /// true: this much across and up is not for `action`, but for what is around.
    var passes: (_ x: Double, _ y: Double) -> Bool = { _, _ in false }
    let action: (_ x: Double, _ y: Double, _ pinch: Double, _ at: Double) -> Void

    func makeNSView(context: Context) -> Catcher { Catcher() }
    func updateNSView(_ view: Catcher, context: Context) { view.action = action; view.passes = passes }

    final class Catcher: NSView {
        var action: (Double, Double, Double, Double) -> Void = { _, _, _, _ in }
        var passes: (Double, Double) -> Bool = { _, _ in false }

        override func hitTest(_ point: NSPoint) -> NSView? {
            switch NSApp.currentEvent?.type {
            case .scrollWheel?, .magnify?: return super.hitTest(point)
            default: return nil
            }
        }

        private func at(_ e: NSEvent) -> Double { Double(convert(e.locationInWindow, from: nil).x) }
        override func scrollWheel(with e: NSEvent) {
            if e.modifierFlags.contains(.command) {
                // A mouse wheel moves in big steps.
                let by = Double(e.scrollingDeltaY) * (e.hasPreciseScrollingDeltas ? 0.006 : 0.08)
                return action(0, 0, min(max(by, -0.4), 0.4), at(e))
            }
            if passes(Double(e.scrollingDeltaX), Double(e.scrollingDeltaY)) { return super.scrollWheel(with: e) }
            action(Double(e.scrollingDeltaX), Double(e.scrollingDeltaY), 0, at(e))
        }
        override func magnify(with e: NSEvent) { action(0, 0, Double(e.magnification), at(e)) }
    }
}

/// Shows up when there is something to clean up.
struct CleanUp: View {
    let model: AppModel
    @ObservedObject var library: TakeLibrary
    let takes: [TakeItem]
    @State private var asking = false

    var body: some View {
        let parts = library.unused(in: takes.map(\.name)), size = sizeText(parts.reduce(0) { $0 + $1.bytes })
        if !parts.isEmpty {
            Button("Clean up unused parts (\(size))") { asking = true }
                .focusable(false).howTo("Clean up unused parts")
                .confirmationDialog("Move \(parts.count) unused \(parts.count == 1 ? "part" : "parts") to the Trash?", isPresented: $asking) {
                    Button("Move to Trash", role: .destructive) { model.cleanUp(parts) }
                } message: {
                    Text("This frees \(size) once you empty the Trash. They're recordings you deleted or undid, and nothing uses them.")
                }
        }
    }
}

/// What is being recorded into the take, and the countdown to it.
struct OverBadge: View {
    let over: AppModel.Over
    let count: Int?

    var body: some View {
        ZStack(alignment: .top) {
            if let count {
                Text("\(count)").font(.system(size: 120, weight: .black)).monospacedDigit().shadow(radius: 12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Text("\(text)   Esc cancels").lineLimit(1).font(.system(size: 15, weight: .semibold))
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(.red.opacity(0.85), in: Capsule()).padding(12)
        }
        .foregroundStyle(.white)
        .allowsHitTesting(false)
    }

    private var text: String {
        switch over.kind {
        case .from: return "Recording over from \(clockText(over.shown))"
        case .insert: return "Inserting at \(clockText(over.shown)), nothing removed"
        case .more: return "Adding to \(over.take.title)"
        }
    }
}

struct EditorBar: View {
    @ObservedObject var model: AppModel
    @ObservedObject var edit: EditorModel
    @Environment(\.fit) private var fit
    @Environment(\.openSettings) private var openSettings
    @Environment(\.tile) private var tile

    var body: some View {
        let icons = onlyIcons
        HStack(spacing: 12 * fit * fit) {
            ButtonRow(spacing: 6 * fit, least: icons ? 34 : 60, most: tile.slim ? 6 : 1) {
                Group {
                    ControlButton("Cut in", "I", "arrow.right.to.line", help: "Cut in and Cut out", tint: .orange, filled: edit.cutIn != nil) { edit.markIn() }
                    ControlButton("Cut out", "O", "arrow.left.to.line", help: "Cut in and Cut out") { edit.markOut() }.disabled(edit.cutIn == nil)
                    ControlButton("Split", "C", "square.split.2x1", help: "Split") { edit.split() }
                    ControlButton(isCut ? "Don't cut" : pickedStretch ?? (item != nil ? "Hide" : edit.selectedBlur != nil ? "Unmask" : edit.selectedNote != nil ? "End note" : "Delete"), "Delete", isCut ? "plus.rectangle" : item != nil ? "eye.slash" : edit.selectedBlur != nil ? "eye" : edit.selectedNote != nil ? "xmark.circle" : "trash", help: edit.selectedNote != nil ? "End a note" : "Delete or Don't cut",
                                  tip: stays ? "It's the only thing in the video here, so it can't be hidden." : nil) { edit.deleteSelection() }
                        .disabled(edit.selection == nil && edit.picked.isEmpty || stays)
                    if let all = edit.showAllScreens {
                        ControlButton(all.title.replacingOccurrences(of: " screens", with: ""), "", "rectangle.split.2x1", help: "Timeline rows", tip: "Show the other screens here too, for as long as the picked bar allows.") { edit.showOtherScreens() }
                    }
                    ControlButton("Record over", "N", "record.circle", help: "Record over", tint: Kit.warn) { model.recordOver() }
                    ControlButton("Insert", "A", "plus.circle", help: "Insert", tint: Kit.warn) { model.insertHere() }
                    ControlButton("Silence", "M", "speaker.slash.fill", help: "Silence") { edit.silence() }.disabled(!edit.canSilence)
                }.tourStop(.editTools)
                Menu {
                    BlurShapes(edit: edit)
                    Divider()
                    Button("Masking Settings") {
                        UserDefaults.standard.set("cuts", forKey: "editTab")
                        edit.show(.blurs)
                    }
                } label: { ControlFace(title: "Masking", key: "B", icon: "eye.slash", filled: edit.blurTool != nil) }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
                    .focusable(false).disabled(edit.frameSize == .zero).opacity(edit.frameSize == .zero ? 0.35 : 1).howTo("Masking")
                    .tourStop(.masking)
                ControlButton("Note", "W", "note.text", help: "Note", tip: HelpCatalog.tip("Note") + " Right-click for notes for the whole video and notes settings.") { edit.addNote() }
                    .disabled(edit.frameSize == .zero)
                    .tourStop(.note)
                    .contextMenu {
                        Button("AI Overlays...") { edit.showOverlays = true }.howTo("Overlays")
                        Button("Notes for the Whole Video...") { edit.openGeneral() }.howTo("Notes for the whole video")
                        Button("Notes Settings...") {
                            SettingsTab.notes.pick()
                            NSApp.activate(ignoringOtherApps: true)
                            openSettings()
                        }.howTo("Notes settings")
                    }
                    .popover(isPresented: $edit.showGeneral, arrowEdge: .top) { GeneralNotesPage(edit: edit, kits: edit.kits, general: edit.general).kitSheet() }
                ControlButton("Star", "K", "star.fill", help: "Star", tint: .yellow) { edit.star() }
                ControlButton("Undo", "Cmd Z", "arrow.uturn.backward", help: "Undo an edit") { edit.undo() }.disabled(!edit.canUndo)
            }
        }
        .environment(\.iconControls, icons)
        .padding(10)
    }

    /// The person or screen that is picked, on the picture or on its row.
    private var item: CardSource? { if edit.picked.isEmpty, case let .card(source)? = edit.selection { source } else { nil } }
    /// What Delete does to a picked stretch of the Picture or Voice row.
    private var pickedStretch: String? {
        guard edit.picked.isEmpty else { return nil }
        switch edit.selection {
        case let .voice(r)?: return edit.isSilent(r) ? "Unsilence" : "Silence"
        case let .picture(r)?: return edit.isPictureHidden(r) ? "Unhide" : "Hide"
        default: return nil
        }
    }
    /// It is all there is where it was picked.
    private var stays: Bool { item.map { !edit.canHideCard($0) } ?? false }

    /// Small, or narrow without the height for the names.
    private var onlyIcons: Bool {
        if !tile.slim && tile.width < 20 + (edit.showAllScreens == nil ? 11.0 : 12.0) * (60 + 6 * fit) { return true }
        guard tile.slim, !tile.small, tile.height.isFinite else { return tile.small || tile.slim }
        let gap = 6 * fit, rows = ((edit.showAllScreens == nil ? 11 : 12) / max(1, ((tile.width - 20 + gap) / (60 + gap)).rounded(.down))).rounded(.up)
        return rows * (ControlButton.height(fit) + gap) + 20 > tile.height
    }

    /// A cut, and not a part that was recorded in.
    private var isCut: Bool { if edit.picked.count > 1 { return edit.kind.isCut }; if case let .cut(id)? = edit.selection { return edit.timeline.cuts.first { $0.id == id }?.fill == nil } else { return false } }
}
