import Capture
import Document
import Editing
import SwiftUI

struct ContentView: View {
    let model: AppModel
    let prompter: PrompterModel

    var body: some View {
        GeometryReader { geo in
            MainView(model: model, prompter: prompter).environment(\.fit, Fit.of(geo.size)).frame(width: geo.size.width, height: geo.size.height)
        }
        .ignoresSafeArea()
        .background { WindowDress() }
        .dropDestination(for: URL.self) { urls, _ in
            model.dropped(urls.filter(\.isFileURL))
            return true
        }
        .onAppear { model.begin() }
    }
}

extension AppModel {
    /// Files dropped anywhere in the window that nothing else took. Beside an open take, one that just missed the picture is for that take.
    /// It doesn't become a take of its own.
    func dropped(_ files: [URL]) {
        if let edit, state == .idle { edit.addAssets(files) } else { importVideos(files) }
    }
}

/// A few words that go away by themselves, such as "Copied".
struct FlashWords: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.system(size: 20, weight: .semibold)).multilineTextAlignment(.center)
            .padding(.horizontal, 20).padding(.vertical, 10)
            .background(.black.opacity(0.75), in: Capsule())
            .allowsHitTesting(false)
    }
}

struct MainView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var prompter: PrompterModel
    @ObservedObject var full: FullPicture
    @ObservedObject private var not: NotRecording
    @Environment(\.fit) private var fit
    @AppStorage(StudioPanel.hiddenKey) private var panelHidden = false
    @AppStorage(StudioPanel.widthKey) private var panelWidth = 0.0
    /// The whole window, for the wallpaper and the glass.
    @State private var size = CGSize.zero
    /// The parts that lie on a full display: the big buttons, the recording's name, and the notices with the bar above them.
    @State private var buttonsHeight = 0.0
    @State private var nameHeight = 0.0
    @State private var noticesHeight = 0.0

    init(model: AppModel, prompter: PrompterModel) {
        self.model = model
        self.prompter = prompter
        full = model.full
        not = model.notRecording
    }

    /// Nothing but the picture. Only while the recorder is on screen.
    private var filled: Bool { full.on && model.recording }
    /// Record's page is on screen. Not while a take runs on Home.
    private var showsRecorder: Bool { model.recording && !model.filmsAtHome }
    private var scriptBeside: Bool { prompter.layout == .side && (filled ? prompter.script != nil || prompter.draft != nil : model.fullRecorder || prompter.script != nil) }

    /// The Studio's panel is beside the picture, and as wide as it was dragged.
    private var panelBeside: Bool { model.over == nil && model.inPodcast && (!panelHidden || model.inLobby) }
    private var panelPicked: Double? { panelBeside && panelWidth > 0 ? panelWidth : nil }

    /// The picture is never under the bars. When they go, it is as big as the display, but not while recording: there it stays still.
    private var clear: StageLayout.Kind.Clear? {
        guard filled else { return nil }
        let marks = model.isTaking || not.isOn || model.state == .finishing || model.muted || model.ownCard && model.cameraID != nil
        return .init(shown: full.shown, still: model.isTaking || model.state == .finishing, marks: marks, notices: noticesHeight, buttons: StageLayout.Kind.over.below + buttonsHeight + nameHeight + 2 * Kit.gap * max(fit, 0.7))
    }

    /// The sidebar has no room for names.
    private var tight: Bool { fit < 0.84 }

    var body: some View {
        HStack(spacing: Kit.gap) {
            if !filled {
                Sidebar(model: model, library: model.library, footage: model.footageRoom, jobs: model.jobs, content: model.content, tight: tight)
                    .zIndex(1)
            }
            VStack(spacing: 0) {
                if !filled {
                    WindowStatus(model: model, library: model.footageRoom, recordings: model.library, jobs: model.jobs)
                        .zIndex(1)
                }
                if model.looking != nil, !model.isTaking { RecordingLine(model: model).padding(.bottom, Kit.gap) }
                // On a full display they lie above the picture, and only what went wrong stays when the buttons go.
                Notices(model: model)
                    .onHover { full.pointer("notices", over: $0) }
                    .environment(\.onlyProblems, filled && !full.shown)
                    .frame(maxWidth: filled ? 760 : nil)
                    .padding(.top, filled ? StageLayout.Kind.over.bar : 0).padding(.horizontal, filled ? Kit.edge : 0)
                    .padding(.trailing, filled && (scriptBeside || panelBeside) ? StageLayout.Kind.script(size.width, picked: panelPicked) : 0)
                    .onGeometryChange(for: Double.self) { $0.size.height } action: { noticesHeight = $0 }
                    .frame(height: filled ? 0 : nil, alignment: .top)
                    .zIndex(filled ? 2 : 0)
                if !filled { ArrivalLine(model: model, library: model.footageRoom) }
                ZStack {
                    recorder.opacity(showsRecorder ? 1 : 0)
                    pages
                }
            }
        }
        .padding(filled ? 0 : Kit.edge)
        .foregroundStyle(.white)
        .background { if filled { Color.black } else { WallpaperView(quiet: model.showTakes || model.page == .jobs || model.page.place != nil) } }
        .environment(\.windowSize, size)
        .coordinateSpace(name: WindowSpace.name)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .overlay { guides }
        .overlayPreferenceValue(EndTargets.self) { targets in
            EndLayer(model: model, controls: model.floatingControls, targets: targets, headerVisible: !filled)
        }
        .tourLayer(model.tour, hidden: model.showHelp || model.showWhatsNew) { model.explain($0) }
        .onChange(of: model.edit?.take.id) { _, now in if now != nil { model.offerTour(.editor) } }
        // What is new in the Studio, the first time you come in. A room that is opening shows its card first.
        .onChange(of: model.room) { _, now in if now.films, !model.invite.isOpen { model.offerNew(.recording) } }
        .overlay { StreamInviteLayer(model: model, invite: model.invite) }
        .overlay { if let asked = model.asked { AskedOverlay(asked: asked) { model.asked = nil } } }
        .confirmationDialog(model.asking?.question ?? "", isPresented: Binding(get: { model.asking != nil }, set: { if !$0 { model.asking = nil } }),
                            presenting: model.asking) { over in
            Button(over.kind.name) { model.recordInto(over) }
            if model.isAtEnd(over) { Button("Add to the End") { model.recordMore() } }
            Button("Cancel", role: .cancel) {}
        } message: { Text($0.details) }
        .dialogSuppressionToggle("Don't ask again", isSuppressed: Binding(get: { !model.askFirst }, set: { model.askFirst = !$0 }))
        .background { TrashQuestion(model: model) }
        .background {
            LeftOutQuestion(model: model)
            OverlaySheets(model: model)
            TracksSheets(model: model)
            SessionLogSheets(model: model, rooms: model.rooms)
        }
        .background {
            ImportSheets(model: model)
            GenerateScriptSheets(model: model)
            StudioSheets(model: model)
            AddOnsFirstSheet(model: model)
        }
    }

    /// The page over the recorder. On its own, or the body is too much for the compiler.
    @ViewBuilder private var pages: some View {
        if let edit = model.edit {
            // Another page over it while a take goes on: it stays, for when you are back.
            let hidden = model.recording || model.looking != nil
            EditorView(model: model, edit: edit).id(ObjectIdentifier(edit)).opacity(hidden ? 0 : 1).allowsHitTesting(!hidden).accessibilityHidden(hidden)
        }
        if model.edit != nil, model.looking == nil {
            EmptyView()
        } else if model.showTakes {
            TakesList(model: model, library: model.library)
                .overlay(alignment: .bottom) { if let flash = model.flash { FlashWords(flash).padding(24) } }
        } else if let room = model.looking == nil && model.filmsAtHome ? .home : model.recording ? nil : model.page.content {
            // One branch for Home with a take and without, so the camera's picture stays the same view.
            ContentRoomView(model: model, room: room, go: { model.go(AppRoom($0)) }, toRecord: { model.go(.record) }, toTake: { model.openEditor($0) })
        } else if model.page == .meetings, !model.recording {
            MeetingsRoom(model: model, library: model.library, book: model.meetings)
        } else if model.page == .jobs, !model.recording {
            JobsRoom(model: model)
                .overlay(alignment: .bottom) { if let flash = model.flash { FlashWords(flash).padding(24) } }
        } else if !model.recording, let place = model.page.place {
            LibraryRoom(model: model, library: model.footageRoom, place: place)
                .overlay(alignment: .bottom) { if let flash = model.flash { FlashWords(flash).padding(24) } }
        }
    }

    /// The How to card and the What's new guide. On their own, or the body is too much for the compiler.
    @ViewBuilder private var guides: some View {
        if model.showHelp { HowToOverlay(model: model).environment(\.windowSize, size) }
        if model.closingCall { ClosingCall(model: model, call: model.call) }
        // Over the whole window: in a small one the picture has no room for corners to drag.
        if model.recording || model.previewAtHome { LiveCorners(scene: model.scene) } else if model.looking == nil, let edit = model.edit { EditorCorners(edit: edit) }
        if model.showWhatsNew { WhatsNewOverlay(model: model).environment(\.windowSize, size) }
    }

    /// Stays in place behind the editor: rebuilding the preview would disturb the camera.
    private var recorder: some View {
        let edit = model.over == nil ? nil : model.edit
        let fullRecorder = model.fullRecorder
        let kind = filled ? StageLayout.Kind.full : fullRecorder ? .record : edit.map { EditorView.kind($0) } ?? .record
        return StageLayout(kind: kind, gap: Kit.gap * max(fit, 0.7), column: fullRecorder ? max(230, 400 * fit) : EditorView.column(kind, fit),
                           picked: fullRecorder || filled ? panelPicked : EditorColumns.picked(EditorColumns.key(kind))) {
            if let edit, !fullRecorder, !filled { EditorHeader(model: model, edit: edit).disabled(true).stage(.top) } else {
                RecordBar(model: model).tourStop(.sessionHeader)
                    .onGeometryChange(for: Double.self) { $0.size.height } action: { nameHeight = $0 }
                    .overPicture(full, "name").stage(.top)
            }
            PreviewArea(model: model, prompter: prompter, clear: clear)
                .tourStop(.picture)
                .overlay(alignment: .top) { if let over = model.over { OverBadge(over: over, count: model.count).padding(.top, filled ? StageLayout.Kind.over.bar : 0) } }
                .stage(.picture)
            if filled {
                // The recording bar and the levels would hide the picture.
            } else if let edit {
                if fullRecorder, model.state == .idle, !model.placing {
                    VStack(spacing: 0) {
                        EditTimeline(edit: edit, recorder: model).allowsHitTesting(false)
                        meters
                    }
                    .glass().stage(.lane)
                } else if fullRecorder {
                    panels.stage(.lane)
                } else {
                    EditTimeline(edit: edit, recorder: model).allowsHitTesting(false).glass().stage(.lane)
                }
            } else if model.inPodcast {
                StudioBottom(model: model, prompter: prompter, gap: Kit.gap * max(fit, 0.7)).stage(.lane)
            } else { panels.stage(.lane) }
            if edit == nil, model.inPodcast {
                if !panelHidden {
                    StudioPanel(model: model, prompter: prompter, filled: filled)
                        .modifier(ColumnGrip(StudioPanel.widthKey, edge: .leading, gap: filled ? StageLayout.Kind.over.edge : Kit.gap * max(fit, 0.7), help: "Side panel"))
                        .stage(.side)
                }
            } else if scriptBeside {
                VStack(spacing: 0) {
                    PrompterHeader(model: model)
                    PrompterView(model: prompter, overlay: false)
                }
                .clipShape(RoundedRectangle(cornerRadius: Kit.Corner.panel, style: .continuous))
                .glass()
                .stage(.side)
            } else if let edit, !fullRecorder, !filled {
                ItemsPanel(model: model, edit: edit).disabled(true).stage(.side)
            }
            ControlBar(model: model, prompter: prompter).tourStop(.controls)
                .onGeometryChange(for: Double.self) { $0.size.height } action: { buttonsHeight = $0 }
                .overPicture(full, "buttons").stage(.tools)
        }
        .onContinuousHover { if case .active = $0 { full.moved(to: NSEvent.mouseLocation) } }
        .allowsHitTesting(showsRecorder)
        .accessibilityHidden(!showsRecorder)
        // In the Studio the script has a tab of the panel.
        .onChange(of: prompter.layout) { _, now in if model.inPodcast { StudioPanel.follow(now) } }
        .onChange(of: prompter.script?.title) { _, now in if model.inPodcast, now != nil { StudioPanel.follow(prompter.layout, opened: true) } }
        .onChange(of: prompter.draft != nil) { _, on in if model.inPodcast, on { StudioPanel.follow(prompter.layout, opened: true) } }
    }

    /// What is recorded so far, and the picture and sound arriving.
    private var panels: some View {
        VStack(spacing: 0) {
            TimelineStrip(model: model, clock: model.clock).tourStop(.recordingBar)
            meters
        }
        .padding(.top, 8)
        .glass()
    }

    private var meters: some View {
        VStack(spacing: 0) {
            Rectangle().fill(.white.opacity(0.12)).frame(height: 1).padding(.horizontal, 14)
            let small = fit < 0.8, layout = small ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
            layout {
                VideoPanel(clock: model.clock, lowDisk: model.lowDisk).apart()
                AudioPanel(meter: model.meter, mic: model.micName, muted: model.muted, ofCamera: model.micLikeCamera).apart()
            }
            .frame(height: small ? 110 : 78)
        }
    }
}

// MARK: Record's bar

/// The recording's name and destination live above the camera, independent of its controls.
private struct RecordBar: View {
    @ObservedObject var model: AppModel
    @ObservedObject var library: TakeLibrary
    @Environment(\.fit) private var fit

    init(model: AppModel) { self.model = model; self.library = model.library }

    var body: some View {
        // The buttons are icons before a word is cut off.
        ViewThatFits(in: .horizontal) {
            row(words: true)
            row(words: false)
        }
        .padding(.horizontal, 14).padding(.vertical, fit < 0.8 ? 6 : 9)
        .frame(maxWidth: .infinity, alignment: .leading).glass()
    }

    private func row(words: Bool) -> some View {
        HStack(spacing: 8) {
            if let over = model.over {
                Text(over.take.title).font(.kit(.body)).fontWeight(.semibold).lineLimit(1)
            } else if model.state == .idle && !model.warming {
                TextField(model.suggestedTakeTitle, text: $model.nextTakeTitle)
                    .textFieldStyle(.plain).font(.kit(.body)).fontWeight(.semibold)
                    .lineLimit(1).frame(minWidth: 90, idealWidth: 150, maxWidth: .infinity).accessibilityLabel("Recording name").howTo("Projects", "Name the next recording before pressing Record.")
            } else {
                Text(model.recordingTitle).font(.kit(.body)).fontWeight(.semibold).lineLimit(1)
            }
            Spacer(minLength: 2)
            if model.state == .idle && model.over == nil { MeetingEntry(model: model, compact: !words) }
            OffstageSources(app: model, scene: model.scene, compact: !words)
            if let over = model.over {
                Label(over.take.project ?? TakeLibrary.unsorted, systemImage: "folder")
                    .font(.kit(.small)).foregroundStyle(.quiet).lineLimit(1)
                    .help("This part is saved in the same project as the take.")
            } else if model.inPodcast {
                // A room's takes go in the room's project.
                RoomPill(model: model, rooms: model.rooms, words: words)
            } else {
                ProjectPill(model: model, library: library, words: words)
            }
            TopTime(state: model.state, clock: model.clock, base: model.before, not: model.notRecording)
            if model.isTaking, model.over == nil {
                SessionEnd { model.end(.session) }
                Button { model.floatingControls.show() } label: { Image(systemName: "pip.enter") }
                    .buttonStyle(.pill).accessibilityLabel("Floating controls").howTo("Floating controls")
            }
            // Last, at the panel's own side.
            if model.over == nil, model.inPodcast { PanelButton(floating: model.floating, rooms: model.rooms, words: words) }
        }
    }
}

private struct TopTime: View {
    let state: EngineState
    @ObservedObject var clock: ClockModel
    let base: Double
    @ObservedObject var not: NotRecording

    var body: some View {
        if state == .idle, not.isOn {
            // A guest is here, so it is said where the time will be.
            Text("Not recording").font(.system(size: 14, weight: .bold)).foregroundStyle(Kit.amber).fixedSize()
        } else if state == .recording || state == .paused {
            let name = state == .recording ? "REC" : "PAUSED"
            SteadyText(text: "\(name) \(clockText(base + clock.time))", widest: "\(name) \(clockText(0))")
                .font(.system(size: 14, weight: .bold)).monospacedDigit()
                .foregroundStyle(state == .recording ? Kit.red : Kit.amber)
                .fixedSize()
        }
    }
}

// MARK: Questions. Each its own view: two dialogs on one don't always both show.

private struct TrashQuestion: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Color.clear.confirmationDialog(
            model.trashing?.question ?? "", isPresented: Binding(get: { model.trashing?.copies.isEmpty == true }, set: { if !$0 { model.trashing = nil } }), presenting: model.trashing
        ) { what in
            Button("Move to Trash", role: .destructive) { if let project = what.project { model.trash(project: project) } else { model.trash(what.takes) } }
            Button("Cancel", role: .cancel) {}
        } message: { Text($0.details) }
            .background {
                Color.clear.sheet(isPresented: Binding(get: { model.trashing?.copies.isEmpty == false }, set: { if !$0 { model.trashing = nil } })) {
                    if let what = model.trashing { EverywhereSheet(model: model, what: what).kitSheet() }
                }
            }
    }
}

/// A sheet covers the window's own questions, so the one for separate tracks asks on itself.
struct LeftOutQuestion: View {
    @ObservedObject var model: AppModel
    var inSheet = false

    var body: some View {
        Color.clear.confirmationDialog(
            model.leavingOut?.title ?? "", isPresented: Binding(get: { model.leavingOut != nil && (model.tracksOf != nil) == inSheet }, set: { if !$0 { model.leavingOut = nil } }), presenting: model.leavingOut
        ) { what in
            if let more = what.more { Button(more.name) { more.go() } }
            Button(what.yes) { what.go() }
            Button("Cancel", role: .cancel) {}
        } message: { Text($0.details) }
    }
}

// MARK: Notices

private struct Notices: View {
    @ObservedObject var model: AppModel

    var body: some View {
        // Each has its own gap under it, so with none there is no gap.
        VStack(spacing: 0) {
            if let problem = model.problem {
                notice(problem, .bad, onDismiss: { model.problem = nil }) {}
            }
            GuestNotice(not: model.notRecording)
            SavedTakeNotice(model: model)
            LostClearVoiceNotice()
            if let text = model.deviceNotice {
                notice(text, .bad) { EmptyView() }
            }
            if let text = model.pictureNotice {
                notice(text, .careful) { EmptyView() }
            }
            if let told = model.overlayNotice {
                notice(told.text, .plain, identity: told.id, onDismiss: { model.tell(nil) }) {
                    if let run = told.cards {
                        Button("See them") {
                            model.tell(nil)
                            model.openCards(run)
                        }.focusable(false).howTo("Takes to record", "Shows their cards, in Ideas.")
                    }
                    if let job = told.job {
                        Button("Open in Jobs") {
                            model.tell(nil)
                            model.openJob(job)
                        }.focusable(false).help("Opens the job.")
                    }
                }
            }
            if let wait = model.keyWait {
                notice(KeyWaitNotice.text, .plain, identity: wait.id) { KeyWaitNotice(model: model, finder: model.keyFinder, wait: wait) }
            }
            if let trashed = model.trashed {
                notice(trashed.message, .plain, identity: trashed.id) {
                    if !trashed.copies.isEmpty {
                        Button("Show Footage's copy") { NSWorkspace.shared.activateFileViewerSelecting(trashed.copies) }
                            .focusable(false).help("Opens it in Finder. To free its space, move it to the Trash there.")
                    }
                    if trashed.elsewhere {
                        Button("Move back") { model.putBack() }.focusable(false).howTo("Move to a project", "Moves it back to where it was.")
                    } else {
                        Button("Put it back") { model.putBack() }.focusable(false).howTo(trashed.help, "Takes it out of the Trash again.")
                    }
                }
            }
            if let importing = model.importing {
                notice(ImportNotice.text(importing), importing.problems.isEmpty ? .plain : .bad,
                       identity: importing.running ? "importing-\(importing.id)" : "imported-\(importing.id)",
                       onDismiss: { if !importing.running { model.importing = nil } }) { ImportNotice(model: model, importing: importing) }
            }
            MisfitNotice(model: model, library: model.library, visible: model.state == .idle && model.lineUp == nil)
            if let offer = model.cameraOffer, model.state == .idle, model.lineUp == nil {
                notice(offer.text, .plain, identity: offer.key, onDismiss: { model.notNow(offer) }) {
                    Button("Attach") { model.attach(offer) }.focusable(false).howTo("Attach the camera file", "Lines it up by sound. You check it before anything changes.")
                }
            }
            if model.ownCard, !model.reminded, model.state == .idle, model.edit == nil || model.over != nil {
                notice("Press record on your camera first.", .plain, onDismiss: { model.reminded = true }) {}
            }
            UpdateNotice(model: model, updater: model.updater)
            if let save = model.trackSave, model.tracksOf == nil {
                notice(save.running ? "Copying \(save.what)" : save.problem ?? "Saved \(save.done?.lastPathComponent ?? "")", save.problem == nil ? .plain : .bad,
                       identity: save.running ? "copying-\(save.id)" : "copied-\(save.id)", onDismiss: { if !save.running { model.trackSave = nil } }) {
                    if save.running {
                        TrackBar(save: save)
                        Button("Cancel") { save.cancel() }.focusable(false).help("Stops, and leaves nothing half saved.")
                    } else if let done = save.done {
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([done]) }.focusable(false).help("Shows it in Finder.")
                    }
                }
            }
            if let saving = model.saving {
                if saving.running {
                    notice("Saving video \(min(saving.done.count + saving.problems.count + 1, saving.count)) of \(saving.count) in \(saving.folder.lastPathComponent)", .plain, identity: saving.id) {
                        if let job = model.export { JobBar(job: job) }
                        Button("Cancel") { model.cancelSaving() }.focusable(false).help("Stops. Videos that are done stay.")
                    }
                } else {
                    notice((saving.done.isEmpty ? [] : ["Saved \(saving.done.count) \(saving.done.count == 1 ? "video" : "videos") in \(saving.folder.lastPathComponent)."])
                        .joined() + saving.problems.map { " Could not save \($0)" }.joined(), saving.problems.isEmpty ? .plain : .bad, identity: saving.id, onDismiss: { model.saving = nil }) {
                        if !saving.done.isEmpty { Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(saving.done) }.focusable(false).help("Shows the videos in Finder.") }
                    }
                }
            }
            if model.state == .idle, model.room == .podcast, let movie = model.studioTake { StudioTakeNotice(model: model, library: model.library, call: model.call, movie: movie) }
            // In a room pausing is ordinary, and the button says what is next.
            if model.state == .paused, model.over == nil, !model.inRoom, model.looking == nil {
                notice("Paused. Space keeps recording. E lets you go back and edit, then keep recording.", .careful) {
                    Button("Edit now (E)") { model.end(.editButton) }.focusable(false).howTo("2. Messed up? Mark it")
                }
            }
            if !model.micAllowed {
                notice("OpenCam is not allowed to use the microphone", .bad) {
                    SettingsButton(pane: "Privacy_Microphone")
                }
            }
            if model.prepared, model.micAllowed, model.mics.isEmpty {
                notice("No mic found. Plug one in, then pick it at the top.", .careful) { EmptyView() }
            }
            // Only where the camera shows: that is where a take starts.
            if let advice = model.micAdvice {
                notice(advice.text, .careful, visible: !model.cameraUnseen, onDismiss: { if advice.offer != nil { model.keepMic() } }) {
                    if let better = advice.offer {
                        Button("Use \(better.name)") { model.selectMic(better.id) }.focusable(false).disabled(model.state != .idle)
                            .howTo("Which mic records", "Records your voice with \(better.name) from now on.")
                    }
                }
            }
            if model.lowDisk {
                notice(AppModel.diskWords(model.diskLeft), .careful) { EmptyView() }
            }
            if model.codec == .proRes422HQ, !model.codecAsked {
                notice("You record in ProRes, which makes huge files: 2 GB a minute or more. HEVC takes about a tenth of that, and looks the same for talking videos.", .careful, visible: model.state == .idle) {
                    Button("Switch to HEVC") { model.codec = .hevc; model.codecAsked = true }.focusable(false).howTo("Video codec")
                    Button("Keep ProRes") { model.codecAsked = true }.focusable(false).help("Doesn't ask again. You can change it in Settings.")
                }
            }
            if model.noSound, !model.noPicture, model.deviceNotice == nil {
                notice("The mic stopped sending sound. What you say now is not recorded. Check the mic. The recording goes on.", .bad) {
                    Button("Stop and save") { model.end(.warning) }.focusable(false).howTo("If something goes wrong")
                }
            }
            if model.noPicture, model.state == .recording, model.deviceNotice == nil {
                notice("The camera stopped sending a picture. Your sound is still being saved, with the last picture held. Check the camera. The recording goes on.", .bad) {
                    Button("Stop and save") { model.end(.warning) }.focusable(false).howTo("If something goes wrong")
                }
            } else if model.noPicture, let format = model.format, model.state != .idle {
                notice("The camera is unavailable at \(format.label).", .bad, identity: "\(model.cameraID ?? ""):\(format.id)") {
                    if let lower = model.smallerFormat {
                        Button("Try a lower setting") { model.selectFormat(lower.id) }.focusable(false).disabled(model.state != .idle).howTo("Camera settings", "Tries \(lower.label).")
                    }
                    Button("Copy details") { model.copyCameraReport() }.focusable(false).howTo("No picture", "Copies what the camera was asked for and what it sends.")
                }
            }
            // Only where something can be done about it: the camera has 4K, and you are at the camera.
            if let format = model.format, format.width < 3840, !model.ownCard, model.formats.contains(where: { $0.width >= 3840 }) {
                notice("Recording at \(format.width)x\(format.height). Your camera also has 4K.", .careful,
                       identity: "\(model.cameraID ?? ""):\(format.size)", visible: model.room.films && model.over == nil) {
                    Button("Camera settings") { model.showCamera = true }.focusable(false).disabled(model.state != .idle).howTo("Camera settings")
                }
            }
        }
    }

    private func notice<Extra: View>(_ message: String, _ kind: NoticeKind, identity: AnyHashable? = nil,
                                     visible: Bool = true, onDismiss: @escaping () -> Void = {}, @ViewBuilder extra: () -> Extra) -> some View {
        NoticeRow(message: message, kind: kind, identity: identity, visible: visible, onDismiss: onDismiss, extra: extra())
    }
}

/// A guest came in: a recording started by itself, or nothing is recorded. The same words as at the pill, closed in both at once.
private struct GuestNotice: View {
    @ObservedObject var not: NotRecording

    var body: some View {
        if let said = not.notice {
            NoticeRow(message: said.words, kind: said.kind, stays: true, onDismiss: not.close, extra: Group {
                if case .started = said { Button("Pause", action: not.pause).focusable(false).howTo("Recording with a guest", "Pauses the recording. It goes on when you press Resume, never by itself.") }
                else { RecordNow(act: not.record) }
            })
        }
    }
}

/// After a recording in the Studio: it is saved, and each person's files are one click away.
struct StudioTakeNotice: View {
    @ObservedObject var model: AppModel
    /// The take gets into its list a moment after Stop.
    @ObservedObject var library: TakeLibrary
    @ObservedObject var call: CallModel
    let movie: URL

    static func words(_ title: String, guestComing: Bool) -> String { "Saved \(title)." + (guestComing ? " Your guest's part goes on coming in." : "") }

    var body: some View {
        if let take = library.takes.first(where: { $0.movie.standardizedFileURL == movie.standardizedFileURL }) {
            NoticeRow(message: Self.words(take.title, guestComing: call.coming(take.name) != nil), kind: .plain, identity: movie, visible: true, onDismiss: { model.studioTake = nil },
                      extra: HStack(spacing: 8) {
                          // Where the line is narrow, the two go into one menu, so no word is cut short.
                          ViewThatFits(in: .horizontal) {
                              HStack(spacing: 8) {
                                  Button("Separate tracks...") { model.showTracks(take) }.focusable(false).howTo("Separate tracks", "Each person's video and sound, the screen and the words, as files of their own.").fixedSize()
                                  Button("Copy transcript") { model.copyTranscript(take) }.focusable(false).howTo("Copy the transcript", "Who said what, and the chat, as text to paste anywhere. Made on this Mac.").fixedSize()
                              }
                              Menu {
                                  Button("Separate Tracks...") { model.showTracks(take) }
                                  TranscriptMenuItems(model: model, take: take)
                              } label: { Image(systemName: "ellipsis") }
                                  .menuStyle(.button).menuIndicator(.hidden).fixedSize().focusable(false).accessibilityLabel("More for this take")
                          }
                          DeleteNowButton(model: model, library: library, movie: movie)
                      })
        }
    }
}

private struct TrackBar: View {
    @ObservedObject var save: TrackSave

    var body: some View { ProgressView(value: save.progress).frame(width: 90) }
}

private struct JobBar: View {
    @ObservedObject var job: ExportJob

    var body: some View { ProgressView(value: job.part ?? 0).frame(width: 90) }
}

// MARK: Controls

struct ControlBar: View {
    @ObservedObject var model: AppModel
    @ObservedObject var prompter: PrompterModel
    @ObservedObject var scene: SceneModel
    @ObservedObject var present: PresentModel
    @Environment(\.fit) private var fit

    init(model: AppModel, prompter: PrompterModel) {
        self.model = model
        self.prompter = prompter
        scene = model.scene
        present = model.present
    }

    /// Nothing records, so the big buttons are the ways to start. Not in a room, which has its own bar.
    var starts: Bool {
        !model.inPodcast && !model.filmsAtHome && model.state == .idle && model.over == nil && !model.canRecoverTake && (!model.warming || present.phase == .starting)
    }

    /// Nothing is above the buttons. They take that room too, so the bar is as high as in a take and the picture doesn't jump.
    private var bare: Bool { !model.inPodcast && model.over == nil && !model.canRecoverTake && !model.isTaking && scene.choices.isEmpty }

    var body: some View {
        Group {
            if bare {
                VStack(alignment: .leading, spacing: 8) {
                    // The room of the row a take has.
                    small("Restart", "Cmd R", "arrow.counterclockwise", help: "Restart") {}
                    Color.clear.frame(height: ControlButton.height(fit))
                }
                .hidden().accessibilityHidden(true)
                .overlay { row.environment(\.fillsBar, true) }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    // The Studio has the layouts in the Side panel, under People.
                    if scene.choices.isEmpty || model.inPodcast { extras } else {
                        // On one line with the small buttons, so the picture keeps its size when recording starts.
                        HStack(spacing: 12) {
                            extras.fixedSize()
                            LiveLayoutRow(scene: scene).frame(maxWidth: .infinity)
                        }
                    }
                    row
                }
            }
        }
        .padding(12)
        .glass()
    }

    @ViewBuilder private var row: some View {
        if model.inPodcast { inRoom } else if starts { ways } else {
            HStack(spacing: 20 * fit * fit) {
                HStack(spacing: 8 * fit * fit) { transport }
                // Not only over the picture: during a take it is here too.
                if model.over == nil, model.isTaking { addScreen(iconOnly: wordless) }
                HStack(spacing: 8 * fit * fit) { marks }.disabled(!model.isTaking)
                HStack(spacing: 8 * fit * fit) {
                    script
                    FullPictureButton(model: model, full: model.full).frame(maxWidth: 300 * fit - 80)  // 220, and 100 in the smallest window
                    // Always at the far right.
                    if model.over == nil, model.isTaking { presenterMode }
                }
            }
        }
    }

    /// Record, Add screen and Open a room, and Presenter mode at the far right. In a small window the lines under them go first, then the names stand under the icons.
    private var ways: some View {
        ViewThatFits(in: .horizontal) {
            startRow(lines: true)
            startRow(lines: false)
            startRow(lines: false, stacked: true)
        }
    }

    private func startRow(lines: Bool, stacked: Bool = false) -> some View {
        HStack(spacing: 20 * fit * fit) {
            startButtons(lines: lines, stacked: stacked)
            HStack(spacing: 8 * fit * fit) {
                Group {
                    mute
                    script
                    FullPictureButton(model: model, full: model.full)
                }
                .frame(width: max(68, 112 * fit * fit))
            }
            .environment(\.stackedControls, true)
            PresenterModeButton(present: present, big: true, line: lines ? StartWay.presenter.line : nil, stacked: stacked)
                .frame(maxWidth: lines ? 250 * fit : 230 * fit).tourStop(.presenter)
        }
    }

    private func startButtons(lines: Bool, stacked: Bool = false) -> some View {
        let starting = present.phase == .starting
        return HStack(spacing: 8 * fit) {
            StartButton(title: model.placing ? "Saving" : model.count != nil ? "Starting" : "Record", line: lines ? StartWay.record.line : nil,
                        key: stacked ? "" : "R", icon: "record.circle", filled: true, help: "Record", shows: .record, stacked: stacked) { model.pressRecord() }
                .disabled(!model.prepared || model.placing || model.startingContinuation || model.count != nil || starting)
            StartButton(title: "Add screen", line: lines ? StartWay.screen.line : nil, icon: "plus.rectangle.on.rectangle", help: "Add screen", shows: .screen, stacked: stacked) { scene.pickScreens() }
                .disabled(present.phase != .off).tourStop(.addScreen)
            StreamButton(present: present, title: starting && present.streams ? "Starting" : "Open a room", line: lines ? StartWay.room.line : nil, stacked: stacked).tourStop(.room)
        }
    }

    /// In a small window Add screen is its icon alone, so the words of a take's buttons stay whole.
    private var wordless: Bool { fit < 0.72 }

    /// After Record the one that matters most, so it keeps its words when others have lost theirs.
    private var presenterMode: some View {
        PresenterModeButton(present: present)
            .environment(\.keylessControls, true)
    }

    /// The same Add screen as over the picture, for while a take runs.
    private func addScreen(iconOnly: Bool) -> some View {
        let title = model.inRoom ? "Share screen" : "Add screen"
        return ControlButton(iconOnly ? "" : title, "", "plus.rectangle.on.rectangle", help: "Add screen") { scene.pickScreens() }
            .disabled(model.state == .finishing || present.phase != .off)
            .accessibilityLabel(title)
            .environment(\.keylessControls, true)
            .frame(width: iconOnly ? 40 : nil)
    }

    /// The Studio's in a room: only what is pressed in the middle of a talk, centered. The rest has its keys, and is in More.
    private var inRoom: some View {
        let most = 128 * max(fit, 0.8)
        // The room's row is the fullest. Add screen loses its words first, so Presenter mode keeps its own.
        let tight = fit < 0.8
        return HStack(spacing: 8 * fit) {
            // The one that matters most: wider than the rest, and its word is never cut off.
            if rolls { roll.frame(width: tight ? 68 : 104 * min(fit, 1)) }
            Group {
                if rolls { besideRoll } else { ownTransport }
            }
            .frame(maxWidth: most)
            // The people of the room come along, so there is no Open a room here. As an icon it takes no more than it needs.
            if model.over == nil, model.state != .finishing { addScreen(iconOnly: tight).frame(maxWidth: tight ? 40 : most) }
            Group {
                Group {
                    ControlButton("Star", "K", "star.fill", help: "Star", tint: .yellow) { model.keeper() }
                    scrap
                    ControlButton("Undo", "Cmd Z", "arrow.uturn.backward", help: "Undo") { model.undo() }
                }
                .disabled(!model.isTaking)
                CallOnly(call: model.call) { ReactButton(model: model) }
                StudioMore(model: model, prompter: prompter, call: model.call)
            }
            .frame(maxWidth: most)
            // Its name fits next to its picture. In a tight row it and Presenter mode have set widths, which are taken first: a range is
            // offered only an even share, and the row ran off the window.
            FullPictureButton(model: model, full: model.full).frame(minWidth: 172 * fit * fit, maxWidth: tight ? 172 * fit * fit : 190)
            // Always at the far right.
            if model.over == nil, model.state != .finishing {
                presenterMode.frame(width: tight ? 112 : 136 * min(fit, 1))
            }
        }
        .frame(maxWidth: .infinity)
        // Names under the pictures, or the row is wider than a middle window.
        .environment(\.stackedControls, tight)
    }

    private var scrap: some View {
        ControlButton("Scrap", "X", "scissors", help: "Scrap") { model.scrap() }
            .settings(.scrap, model.markSettings)
            .onHover { model.clock.aiming = $0 }
    }

    @ViewBuilder private var extras: some View {
        if model.over != nil {
            small(model.over?.kind == .more && !model.isTaking ? "Go to Cut" : "Cancel", "Esc", model.over?.kind == .more && !model.isTaking ? "scissors" : "xmark",
                  help: model.over?.kind == .more ? "Continue recording" : "Record over") { model.cancelOver() }.endTarget(.part).disabled(model.placing || model.state == .finishing)
        } else if model.canRecoverTake {
            HStack(spacing: 8) {
                small("Go to Cut", "", "scissors", help: "If something goes wrong") { model.recoverTake(continueRecording: false) }
                small("New Recording", "", "record.circle", help: "Record") { model.recordNew() }
            }
        } else if model.isTaking || model.filmsAtHome, !model.inPodcast {
            // The Studio has these in More.
            HStack(spacing: 8) {
                if model.isTaking {
                    small("Restart", "Cmd R", "arrow.counterclockwise", help: "Restart") { model.end(.restart) }.endTarget(.restart)
                    small("Cancel recording", "Cmd Delete", "trash", help: "Cancel recording") { model.end(.cancel) }.endTarget(.cancel)
                }
                if model.filmsAtHome {
                    Button { model.openInRecord() } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                            Text("Open in Studio")
                        }
                    }
                    .buttonStyle(.pill).focusable(false).help("Shows the whole Studio page. The take goes on.")
                }
            }
        }
    }

    private func small(_ title: String, _ key: String, _ icon: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                Text(title)
                if !key.isEmpty { KeyCap(key) }
            }
        }
        .buttonStyle(.pill).focusable(false).howTo(help)
    }

    /// In a room: one big button that records, pauses and goes on, and Marker beside it. Ending is its own small button, apart.
    private var rolls: Bool { model.inRoom && model.over == nil && !model.canRecoverTake }

    @ViewBuilder private var transport: some View {
        if rolls { roll; besideRoll } else { ownTransport }
    }

    private var roll: some View {
        let face = RollButton.face(model.state), starting = model.warming || model.count != nil
        return ControlButton(model.placing ? "Saving" : starting ? "Starting" : face.name, "R", face.icon, help: "Pause, Resume", tint: face.red ? .red : .yellow, filled: true) { model.roll() }
            .disabled(model.state == .finishing || model.placing || starting || !model.isTaking && !model.prepared)
    }

    @ViewBuilder private var besideRoll: some View {
        ControlButton("Marker", "D", "bookmark.fill", help: "Marker", tint: .teal) { model.marker() }.disabled(!model.isTaking)
        if model.pausedHere { PlayButton(model: model, playback: model.playback, key: "") }
        mute
    }

    @ViewBuilder private var ownTransport: some View {
        let paused = model.state == .paused
        if model.isTaking {
            if model.over != nil || model.filmsAtHome {
                SessionEnd { model.end(.session) }
            }
        } else {
            let continuing = model.over?.kind == .more || model.canRecoverTake
            ControlButton(model.state == .finishing || model.placing ? "Saving" : model.warming || model.startingContinuation || model.count != nil ? "Starting" : continuing ? "Continue Recording" : "Record",
                          "R", "record.circle", help: model.canRecoverTake ? "If something goes wrong" : continuing ? "Continue recording" : "Record",
                          tint: .red, filled: true) { model.pressRecord() }
            .frame(minWidth: continuing ? 152 * fit : 0)
            .disabled(!model.prepared || model.placing || model.warming || model.startingContinuation || model.count != nil)
        }
        if model.pausedHere {
            // Recording again and playing back are two buttons, never one.
            // A shorter word in a small window, or it is cut off.
            ControlButton(fit < 0.84 ? "Continue" : "Continue recording", "Return", "record.circle", help: "Continue recording after a pause",
                          tint: .yellow, filled: true) { model.continueRecording() }
            PlayButton(model: model, playback: model.playback)
        } else {
            ControlButton(paused ? "Resume" : "Pause", "Space", paused ? "play.fill" : "pause.fill", help: "Pause, Resume",
                          tint: .yellow, filled: paused) { model.pressPause() }
            .disabled(!model.isTaking)
        }
        mute
    }

    private var mute: some View {
        ControlButton(model.muted ? "Unmute" : "Mute", "M", model.muted ? "mic.slash.fill" : "mic.fill", help: "Mute",
                      tint: model.muted ? .red : .white, filled: model.muted) { model.toggleMute() }
    }

    @ViewBuilder private var marks: some View {
        ControlButton("Marker", "D", "bookmark.fill", help: "Marker", tint: .teal) { model.marker() }
        scrap
        ControlButton("Cut in", "I", "arrow.right.to.line", help: "Cut in", tint: .orange, filled: model.cutting) { model.markIn() }
            .settings(.cutIn, model.markSettings)
        ControlButton("Cut out", "O", "arrow.left.to.line", help: "Cut out") { model.markOut() }
            .disabled(!model.cutting)
            .settings(.cutOut, model.markSettings)
        ControlButton("Star", "K", "star.fill", help: "Star", tint: .yellow) { model.keeper() }
        ControlButton("Undo", "Cmd Z", "arrow.uturn.backward", help: "Undo") { model.undo() }
    }

    @ViewBuilder private var script: some View {
        if prompter.layout == .hidden || (prompter.layout == .overlay && prompter.script == nil) {
            ControlButton("Script", "T", "text.alignleft", help: "Script: side, box, off") { model.setScriptLayout(.side) }
        }
    }
}

/// The ways to start, and the line that says what each is.
enum StartWay: CaseIterable {
    case record, presenter, screen, room

    var line: String {
        switch self {
        case .record: "You, on camera"
        case .presenter: "Your screen,\nwith your face on it"
        case .screen: "A window, app or monitor"
        case .room: "People join by link"
        }
    }
    /// Every button is as wide as the longest line needs, so they all show their lines, or none does.
    static let longest = allCases.flatMap { $0.line.split(separator: "\n").map(String.init) }.max { $0.count < $1.count }!
}

/// One of the big buttons of an idle Record.
struct StartButton: View {
    let title: String
    var line: String?
    var key = ""
    let icon: String
    var filled = false
    /// Presenter mode's: green, and solid while it is on.
    var green = false
    /// The name of its entry in the help catalog.
    let help: String
    /// The moving picture under the mouse, in place of the words.
    var shows: ShowKind?
    /// The name under the icon, where they don't fit side by side.
    var stacked = false
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) { StartFace(title: title, line: line, key: key, icon: icon, filled: filled, green: green, stacked: stacked) }
            .buttonStyle(PressStyle())
            .focusable(false)
            .opacity(enabled ? 1 : 0.35)
            .accessibilityLabel(title)
            .howTo(help, nativeTooltip: shows == nil)
            .showsHow(shows)
    }
}

private struct StartFace: View {
    let title: String
    let line: String?
    let key: String, icon: String
    let filled: Bool
    var green = false
    let stacked: Bool
    @Environment(\.fit) private var fit
    @Environment(\.fillsBar) private var fills
    @Environment(\.isEnabled) private var enabled
    @State private var over = false

    private var height: CGFloat? {
        if fills { return nil }
        return CGFloat(ControlButton.height(fit))
    }
    private var tallest: CGFloat? { fills ? .infinity : nil }
    private var back: Color {
        if green { return filled ? Kit.presentOn : Kit.present.opacity(over && enabled ? 1 : 0.88) }
        return filled ? Kit.stop : over && enabled ? Color.white.opacity(0.2) : Kit.fill
    }
    private var text: Color { green && filled ? .black : .white }
    private var edge: Color { Color.white.opacity(filled || green ? 0.3 : 0.14) }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Kit.Corner.card, style: .continuous) }

    var body: some View {
        VStack(spacing: 6 * fit) {
            name
            if let line { words(line) }
        }
        .foregroundStyle(text)
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .frame(maxHeight: tallest)
        .background(back, in: shape)
        .overlay(shape.strokeBorder(edge))
        .contentShape(shape)
        .onHover { over = $0 }
    }

    @ViewBuilder private var name: some View {
        if stacked {
            VStack(spacing: 4 * fit) {
                Image(systemName: icon).font(.system(size: 19 * max(fit, 0.8))).frame(height: 22 * max(fit, 0.8))
                Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.6)
            }
        } else {
            HStack(spacing: 7) {
                Image(systemName: icon).font(.system(size: 19 * max(fit, 0.8)))
                Text(title).font(.system(size: 18 * max(fit, 0.8), weight: .semibold)).lineLimit(1).minimumScaleFactor(0.6)
                if !key.isEmpty { KeyCap(key) }
            }
        }
    }

    private func words(_ line: String) -> some View {
        // Two lines high on all of them, so the names stay level.
        ZStack(alignment: .top) {
            Text(StartWay.longest + "\n ").hidden()
            Text(line).opacity(filled || green ? 0.9 : 0.65)
        }
        .font(.system(size: 12 * max(fit, 0.92))).lineLimit(2).multilineTextAlignment(.center)
    }
}

private struct FillsBarKey: EnvironmentKey { static let defaultValue = false }

private extension EnvironmentValues {
    /// The bar's buttons are as high as the whole bar.
    var fillsBar: Bool {
        get { self[FillsBarKey.self] }
        set { self[FillsBarKey.self] = newValue }
    }
}

/// Play and Stop playing, while a new take is paused.
private struct PlayButton: View {
    let model: AppModel
    @ObservedObject var playback: PausedPlayback
    var key = "Space"

    var body: some View {
        ControlButton(playback.isPlaying ? "Stop playing" : "Play", key, playback.isPlaying ? "stop.fill" : "play.fill",
                      help: "Play back while paused") { model.togglePlayback() }
    }
}

/// A big button with its hotkey. Never takes focus, so Space always goes to the recording keys.
struct ControlButton: View {
    let title: String, key: String, icon: String
    /// The name of its entry in the help catalog.
    let help: String
    /// The tooltip, when it is not the catalog's words as they are.
    var tip: String?
    let tint: Color
    let filled: Bool
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled
    @Environment(\.fit) private var fit

    static func height(_ fit: Double, tall: Bool = false) -> Double { max(58, (tall ? 76 : 64) * fit) }

    init(_ title: String, _ key: String, _ icon: String, help: String, tip: String? = nil, tint: Color = .white, filled: Bool = false,
         action: @escaping () -> Void) {
        self.tip = tip
        self.title = title
        self.key = key
        self.icon = icon
        self.help = help
        self.tint = tint
        self.filled = filled
        self.action = action
    }

    var body: some View {
        Button(action: action) { ControlFace(title: title, key: key, icon: icon, tint: tint, filled: filled) }
            .buttonStyle(PressStyle())
            .focusable(false)
            .opacity(enabled ? 1 : 0.35)
            .howTo(help, tip)
    }
}

/// Only there with a call.
private struct CallOnly<Content: View>: View {
    @ObservedObject var call: CallModel
    @ViewBuilder let content: Content
    var body: some View { if call.isLive { content } }
}

struct ControlFace: View {
    let title: String, key: String, icon: String
    var tint = Color.white
    var filled = false
    @Environment(\.fit) private var fit
    @Environment(\.stackedControls) private var stacked
    @Environment(\.tallControls) private var tall
    @Environment(\.keylessControls) private var keyless
    @Environment(\.iconControls) private var icons
    @Environment(\.fillsBar) private var fills
    @Environment(\.isEnabled) private var enabled
    @State private var over = false

    /// Presenter mode's: its face is green whether it is on or not.
    private var green: Bool { tint == Kit.present }
    private var textColor: Color { filled && tint != .red ? .black : .white }
    private var iconColor: Color { filled || green ? textColor : tint }
    /// nil: as high as the bar.
    private var height: CGFloat? {
        if icons { return 34 }
        if fills { return nil }
        return CGFloat(ControlButton.height(fit, tall: tall))
    }
    private var tallest: CGFloat? { fills ? .infinity : nil }
    private var back: Color {
        if green { return filled ? Kit.presentOn : Kit.present.opacity(over && enabled ? 1 : 0.88) }
        if filled { return tint == .red ? Kit.stop : tint == .yellow ? Kit.amber : tint }
        return over && enabled ? Color.white.opacity(0.2) : Kit.fill
    }
    private var edge: Color { Color.white.opacity(filled || green ? 0.3 : 0.14) }

    var body: some View {
        VStack(spacing: 5 * fit) {
            if icons {
                Image(systemName: icon).font(.system(size: 15)).foregroundStyle(iconColor).accessibilityLabel(title)
            } else if title.isEmpty {
                Image(systemName: icon).font(.system(size: 17)).foregroundStyle(iconColor)
            } else if stacked {
                VStack(spacing: 3 * fit) {
                    Image(systemName: icon).font(.system(size: 20 * max(fit, 0.8))).frame(height: 22 * max(fit, 0.8))
                        .foregroundStyle(iconColor)
                    Text(title).font(.system(size: 14 * max(fit, 0.9), weight: .semibold)).lineLimit(1).minimumScaleFactor(0.6)
                }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        Image(systemName: icon).font(.system(size: 17)).foregroundStyle(iconColor)
                        Text(title).font(.system(size: 16, weight: .semibold)).fixedSize()
                    }
                    VStack(spacing: 2) {
                        Image(systemName: icon).font(.system(size: 13)).frame(height: 14).foregroundStyle(iconColor)
                        Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.5)
                    }
                }
            }
            if icons {} else if !key.isEmpty { KeyCap(key) } else if !keyless { KeyCap("M").hidden() }
        }
        .foregroundStyle(textColor)
        .padding(.horizontal, icons ? 0 : 3)
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .frame(maxHeight: tallest)
        .background(back, in: shape)
        .overlay(shape.strokeBorder(edge))
        .contentShape(shape)
        .onHover { over = $0 }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: icons ? Kit.Corner.small : Kit.Corner.card, style: .continuous) }
}

private struct SettingsOnRightClick: ViewModifier {
    let panel: MarkSettings.Panel
    let settings: MarkSettings
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .overlay(RightClick { shown = true })
            .popover(isPresented: $shown, arrowEdge: .top) { MarkSettingsView(settings: settings, panel: panel).kitSheet() }
    }
}

private extension View {
    func settings(_ panel: MarkSettings.Panel, _ settings: MarkSettings) -> some View {
        modifier(SettingsOnRightClick(panel: panel, settings: settings))
    }
}

/// Gives a little when pressed.
struct PressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var still

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.8 : 1).scaleEffect(configuration.isPressed && !still ? 0.97 : 1)
            .animation(Kit.quick, value: configuration.isPressed)
    }
}

struct KeyCap: View {
    let key: String
    init(_ key: String) { self.key = key }
    @Environment(\.fit) private var fit

    var body: some View {
        Text(key)
            .font(.system(size: 12 * max(fit, 0.8), weight: .bold, design: .rounded))
            .padding(.horizontal, 7 * fit).padding(.vertical, 2)
            .background(.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .fixedSize()
    }
}
