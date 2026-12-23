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
    @Environment(\.fit) private var fit
    @AppStorage(StudioPanel.hiddenKey) private var panelHidden = false
    /// The whole window, for the wallpaper and the glass.
    @State private var size = CGSize.zero

    /// The sidebar has no room for names.
    private var tight: Bool { fit < 0.84 }

    var body: some View {
        HStack(spacing: Kit.gap) {
            Sidebar(model: model, library: model.library, footage: model.footageRoom, jobs: model.jobs, content: model.content, tight: tight)
                .zIndex(1)
            VStack(spacing: 0) {
                Notices(model: model)
                ArrivalLine(model: model, library: model.footageRoom)
                ZStack {
                    recorder.opacity(model.recording ? 1 : 0)
                    if let edit = model.edit {
                        EditorView(model: model, edit: edit).id(ObjectIdentifier(edit)).opacity(model.recording ? 0 : 1).allowsHitTesting(!model.recording)
                    } else if model.showTakes {
                        TakesList(model: model, library: model.library)
                            .overlay(alignment: .bottom) { if let flash = model.flash { FlashWords(flash).padding(24) } }
                    } else if !model.recording, let room = model.room.content {
                        ContentRoomView(model: model, room: room, go: { model.go(AppRoom($0)) }, toRecord: { model.go(.record) }, toTake: { model.openEditor($0) })
                    } else if model.room == .jobs, !model.recording {
                        JobsRoom(model: model)
                            .overlay(alignment: .bottom) { if let flash = model.flash { FlashWords(flash).padding(24) } }
                    } else if !model.recording, let place = model.room.place {
                        LibraryRoom(model: model, library: model.footageRoom, place: place)
                            .overlay(alignment: .bottom) { if let flash = model.flash { FlashWords(flash).padding(24) } }
                    }
                }
            }
        }
        .padding(Kit.edge)
        .foregroundStyle(.white)
        .background { WallpaperView(quiet: model.showTakes || model.room == .jobs || model.room.place != nil) }
        .environment(\.windowSize, size)
        .coordinateSpace(name: WindowSpace.name)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .overlay { guides }
        .tourLayer(model.tour, hidden: model.showHelp || model.showWhatsNew) { model.explain($0) }
        .onChange(of: model.edit?.take.id) { _, now in if now != nil { model.offerTour(.editor) } }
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
        }
        .background {
            ImportSheets(model: model)
            GenerateScriptSheets(model: model)
            StudioSheets(model: model)
        }
    }

    /// The How to card and the What's new guide. On their own, or the body is too much for the compiler.
    @ViewBuilder private var guides: some View {
        if model.showHelp { HowToOverlay(model: model).environment(\.windowSize, size) }
        if model.showWhatsNew { WhatsNewOverlay(model: model).environment(\.windowSize, size) }
    }

    /// Stays in place behind the editor: rebuilding the preview would disturb the camera.
    private var recorder: some View {
        let edit = model.over == nil ? nil : model.edit
        let kind = edit.map { EditorView.kind($0) } ?? .record
        return StageLayout(kind: kind, gap: Kit.gap * max(fit, 0.7), column: edit == nil ? max(230, 400 * fit) : EditorView.column(kind, fit),
                           picked: edit == nil ? nil : EditorColumns.picked(EditorColumns.key(kind))) {
            // Recording into a take looks like the editor, with the camera where the video was.
            if let edit { EditorHeader(model: model, edit: edit).disabled(true).stage(.top) } else { RecordBar(model: model, prompter: prompter).stage(.top) }
            PreviewArea(model: model, prompter: prompter)
                .tourStop(.picture)
                .overlay(alignment: .top) { if let over = model.over { OverBadge(over: over, count: model.count) } }
                .stage(.picture)
            if let edit { EditTimeline(edit: edit, recorder: model).allowsHitTesting(false).glass().stage(.lane) } else { panels.stage(.lane) }
            if edit == nil, model.inPodcast {
                if !panelHidden { StudioPanel(model: model, prompter: prompter).stage(.side) }
            } else if prompter.layout == .side, edit == nil || prompter.script != nil {
                VStack(spacing: 0) {
                    PrompterHeader(model: model)
                    PrompterView(model: prompter, overlay: false)
                }
                .clipShape(RoundedRectangle(cornerRadius: Kit.Corner.panel, style: .continuous))
                .glass()
                .stage(.side)
            } else if let edit {
                ItemsPanel(model: model, edit: edit).disabled(true).stage(.side)
            }
            ControlBar(model: model, prompter: prompter).tourStop(.controls).stage(.tools)
        }
        .allowsHitTesting(model.recording)
        .accessibilityHidden(!model.recording)
        // In the Studio the script has a tab of the panel.
        .onChange(of: prompter.layout) { _, now in if model.inPodcast { StudioPanel.follow(now) } }
        .onChange(of: prompter.script?.title) { _, now in if model.inPodcast, now != nil { StudioPanel.follow(prompter.layout, opened: true) } }
        .onChange(of: prompter.draft != nil) { _, on in if model.inPodcast, on { StudioPanel.follow(prompter.layout, opened: true) } }
    }

    /// What is recorded so far, and the picture and sound arriving.
    private var panels: some View {
        VStack(spacing: 0) {
            TimelineStrip(model: model, clock: model.clock).tourStop(.recordingBar)
            Rectangle().fill(.white.opacity(0.12)).frame(height: 1).padding(.horizontal, 14)
            let small = fit < 0.8, panels = small ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
            panels {
                VideoPanel(clock: model.clock, lowDisk: model.lowDisk).apart()
                AudioPanel(meter: model.meter, mic: model.micName, muted: model.muted).apart()
            }
            .frame(height: small ? 110 : 78)
        }
        .padding(.top, 8)
        .glass()
    }
}

// MARK: Record's bar

/// Camera, mic and picture, the script, the project, then the frame and the screen.
private struct RecordBar: View {
    @ObservedObject var model: AppModel
    @ObservedObject var prompter: PrompterModel
    @Environment(\.fit) private var fit

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { pickers.tourStop(.pickers); Spacer(minLength: 8); right }
                VStack(alignment: .leading, spacing: 8) {
                    pickers.tourStop(.pickers)
                    HStack(spacing: 8) { right }
                }
            }
            SceneBar(model: model, scene: model.scene)
        }
        .focusable(false)
        .padding(.horizontal, 14).padding(.vertical, fit < 0.8 ? 8 : 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass()
    }

    @ViewBuilder private var right: some View {
        ProjectPill(model: model, library: model.library)
        PillMenu {
            Button("New Script") { model.newScript() }
            Button("Generate Script...") { model.generateScript() }.disabled(model.state != .idle)
            Button("Edit Script") { model.editScript() }
            Group {
                Button("Open Script...") { model.openScript() }
                RecentScriptsMenu(model: model, scripts: model.scripts)
                Divider()
                Button("Close Script") { model.closeScript() }.disabled(prompter.script == nil)
            }
            .disabled(model.state != .idle)
        } face: {
            Image(systemName: "text.alignleft")
            Text(Self.short(prompter.script?.title ?? "Script"))
        }
        .fixedSize()
        .focusable(false)
        .howTo("New Script", "Write, open or close a script to read from.")
        .tourStop(.script)
        Text(model.ownCard ? "On the camera" : model.format?.label ?? "No camera")
            .font(.system(size: 12, weight: .medium, design: .monospaced)).foregroundStyle(.quiet)
            .fixedSize()
            .howTo("Camera, mic and format", "The picture your camera sends.")
        TopTime(state: model.state, clock: model.clock, base: model.before)
    }

    static func short(_ title: String) -> String {
        title.count > 24 ? title.prefix(23) + "\u{2026}" : title
    }

    private var pickers: some View {
        HStack(spacing: 8) {
            PillMenu {
                Picker("Camera", selection: Binding(get: { model.ownCard ? AppModel.card : model.cameraID ?? "" }, set: { model.selectCamera($0) })) {
                    if model.cameraID == nil, !model.ownCard { Text("No camera").tag("") }
                    ForEach(model.cameras) { Text($0.name).tag($0.id) }
                    Divider()
                    Text("Camera records to its own card").tag(AppModel.card)
                }
                .pickerStyle(.inline).labelsHidden()
            } face: {
                Image(systemName: model.ownCard ? "sdcard" : "video")
                Text(Self.short(model.ownCard ? "On its own card" : model.cameraName ?? "No camera"))
            }
            .fixedSize()
            .howTo(model.ownCard ? "Camera records to its own card" : "Camera, mic and format", model.held ?? "The camera to record with, or your camera's own card.")
            .accessibilityLabel("Camera")
            .disabled(model.state != .idle)
            PillMenu {
                Picker("Mic", selection: Binding(get: { model.micID ?? "" }, set: { model.selectMic($0) })) {
                    if model.micID == nil { Text("No mic").tag("") }
                    ForEach(model.mics) { Text($0.name).tag($0.id) }
                }
                .pickerStyle(.inline).labelsHidden()
            } face: {
                Image(systemName: "mic")
                Text(Self.short(model.micName ?? "No mic"))
            }
            .fixedSize()
            .howTo("Camera, mic and format", model.held ?? "The mic to record with.")
            .accessibilityLabel("Mic")
            .disabled(model.state != .idle)
            // Open during a take: Zoom is live there. The rest of Picture waits.
            CameraButton(model: model)
        }
        .focusable(false)
    }
}

private struct TopTime: View {
    let state: EngineState
    @ObservedObject var clock: ClockModel
    let base: Double

    var body: some View {
        if state == .recording || state == .paused {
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

private struct LeftOutQuestion: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Color.clear.confirmationDialog(
            model.leavingOut?.title ?? "", isPresented: Binding(get: { model.leavingOut != nil }, set: { if !$0 { model.leavingOut = nil } }), presenting: model.leavingOut
        ) { what in
            Button("Export Anyway") { what.go() }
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
                notice(problem, .bad) {
                    Button("Dismiss") { model.problem = nil }.focusable(false).help("Hides this message.")
                }
            }
            if let text = model.pictureNotice {
                notice(text, .careful) { EmptyView() }
            }
            if let told = model.overlayNotice {
                notice(told.text, .plain) {
                    if let job = told.job {
                        Button("Open in Jobs") {
                            model.tell(nil)
                            model.openJob(job)
                        }.focusable(false).help("Opens the job.")
                    }
                    Button("Dismiss") { model.tell(nil) }.focusable(false).help("Hides this message.")
                }
            }
            if let trashed = model.trashed {
                notice(trashed.message, .plain) {
                    if !trashed.copies.isEmpty {
                        Button("Show Footage's copy") { NSWorkspace.shared.activateFileViewerSelecting(trashed.copies) }
                            .focusable(false).help("Opens it in Finder. To free its space, move it to the Trash there.")
                    }
                    if trashed.elsewhere {
                        Button("Move back") { model.putBack() }.focusable(false).howTo("Move to a project", "Moves it back to where it was.")
                    } else {
                        Button("Put it back") { model.putBack() }.focusable(false).howTo("Trash a take", "Takes it out of the Trash again.")
                    }
                }
            }
            if let importing = model.importing {
                notice(ImportNotice.text(importing), importing.problems.isEmpty ? .plain : .bad) { ImportNotice(model: model, importing: importing) }
            }
            if model.state == .idle, model.lineUp == nil { MisfitNotice(model: model, library: model.library) }
            if let offer = model.cameraOffer, model.state == .idle, model.lineUp == nil {
                notice(offer.text, .plain) {
                    Button("Attach") { model.attach(offer) }.focusable(false).howTo("Attach the camera file", "Lines it up by sound. You check it before anything changes.")
                    Button("Not this one") { model.notNow(offer) }.focusable(false).help("Stops asking about this clip until you open OpenCam again.")
                }
            }
            if model.ownCard, !model.reminded, model.state == .idle, model.edit == nil || model.over != nil {
                notice("Press record on your camera first.", .plain) {
                    Button("Dismiss") { model.reminded = true }.focusable(false).help("Hides this until you open OpenCam again.")
                }
            }
            UpdateNotice(model: model, updater: model.updater)
            if let saving = model.saving {
                if saving.running {
                    notice("Saving video \(min(saving.done.count + saving.problems.count + 1, saving.count)) of \(saving.count) in \(saving.folder.lastPathComponent)", .plain) {
                        if let job = model.export { JobBar(job: job) }
                        Button("Cancel") { model.cancelSaving() }.focusable(false).help("Stops. Videos that are done stay.")
                    }
                } else {
                    notice((saving.done.isEmpty ? [] : ["Saved \(saving.done.count) \(saving.done.count == 1 ? "video" : "videos") in \(saving.folder.lastPathComponent)."])
                        .joined() + saving.problems.map { " Could not save \($0)" }.joined(), saving.problems.isEmpty ? .plain : .bad) {
                        if !saving.done.isEmpty { Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(saving.done) }.focusable(false).help("Shows the videos in Finder.") }
                        Button("Dismiss") { model.saving = nil }.focusable(false).help("Hides this message.")
                    }
                }
            }
            if model.state == .paused, model.over == nil {
                notice("Paused. Space keeps recording. E lets you go back and edit, then keep recording.", .careful) {
                    Button("Edit now (E)") { model.editNow() }.focusable(false).howTo("2. Messed up? Mark it")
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
            if model.lowDisk {
                notice("Less than 10 GB free. Recording stops at 2 GB.", .careful) { EmptyView() }
            }
            if model.codec == .proRes422HQ, !model.codecAsked, model.state == .idle {
                notice("You record in ProRes, which makes huge files: 2 GB a minute or more. HEVC takes about a tenth of that, and looks the same for talking videos.", .careful) {
                    Button("Switch to HEVC") { model.codec = .hevc; model.codecAsked = true }.focusable(false).howTo("Video codec")
                    Button("Keep ProRes") { model.codecAsked = true }.focusable(false).help("Doesn't ask again. You can change it in Settings.")
                }
            }
            if model.noSound, !model.noPicture {
                notice("The mic stopped sending sound. What you say now is not recorded. Stop, then check the mic.", .bad) {
                    Button("Stop and save") { model.stop() }.focusable(false).howTo("If something goes wrong")
                }
            }
            if model.noPicture, model.state == .recording {
                notice("The camera stopped sending a picture. Your sound is still being saved, with the last picture held. Stop, then reconnect the camera.", .bad) {
                    Button("Stop and save") { model.stop() }.focusable(false).howTo("If something goes wrong")
                }
            } else if model.noPicture, let format = model.format {
                notice("No picture is coming from the camera at \(format.label). Reconnect it here. If that doesn't help, turn the camera off, unplug it, plug it back in and turn it on. On an Osmo, then tap Webcam.", .bad) {
                    Button("Reconnect") { model.reconnectCamera() }.focusable(false).disabled(model.state != .idle).howTo("Camera settings", "Turns the camera's picture off and on again.")
                    if let lower = model.smallerFormat {
                        Button("Try a lower setting") { model.selectFormat(lower.id) }.focusable(false).disabled(model.state != .idle).howTo("Camera settings", "Tries \(lower.label).")
                    }
                    Button("Copy details") { model.copyCameraReport() }.focusable(false).howTo("No picture", "Copies what the camera was asked for and what it sends.")
                }
            }
            // Only where something can be done about it: the camera has 4K, and you are at the camera.
            if model.room == .record, model.edit == nil, let format = model.format, format.width < 3840, !model.ownCard, model.formats.contains(where: { $0.width >= 3840 }) {
                notice("Recording at \(format.width)x\(format.height). Your camera also has 4K.", .careful) {
                    Button("Camera settings") { model.showCamera = true }.focusable(false).disabled(model.state != .idle).howTo("Camera settings")
                }
            }
        }
    }

    private func notice<Extra: View>(_ message: String, _ kind: NoticeRow<Extra>.Kind, @ViewBuilder extra: () -> Extra) -> some View {
        NoticeRow(message: message, kind: kind, extra: extra())
    }
}

/// One thing to know, on glass at the top of the room. Its icon says how bad it is, so the words stay easy to read.
struct NoticeRow<Extra: View>: View {
    enum Kind { case bad, careful, plain }
    let message: String, kind: Kind
    let extra: Extra

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: kind == .plain ? "info.circle" : kind == .careful ? "exclamationmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 15, weight: .semibold)).foregroundStyle(kind == .plain ? Kit.quiet : kind == .careful ? Kit.amber : Color(hex: 0xff9aa3))
            Text(message).font(.system(size: 13.5, weight: .medium)).lineLimit(3).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            Spacer(minLength: 8)
            extra.buttonStyle(.pill)
        }
        .padding(.leading, 16).padding(.trailing, 10).padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .glass(22)
        .overlay { if kind == .bad { RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Kit.red.opacity(0.8), lineWidth: 1.5).allowsHitTesting(false) } }
        .accessibilityElement(children: .contain)
        .padding(.bottom, 8)
    }
}

private struct JobBar: View {
    @ObservedObject var job: ExportJob

    var body: some View { ProgressView(value: job.part ?? 0).frame(width: 90) }
}

// MARK: Controls

struct ControlBar: View {
    @ObservedObject var model: AppModel
    @ObservedObject var prompter: PrompterModel
    @Environment(\.fit) private var fit

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.over != nil {
                small("Cancel", "Esc", "xmark", help: "Record over") { model.cancelOver() }.disabled(model.placing)
            } else if model.isTaking, !model.inPodcast {
                HStack(spacing: 8) {
                    small("Restart", "Cmd R", "arrow.counterclockwise", help: "Restart") { model.cancelTake(startOver: true) }
                    small("Cancel recording", "Cmd Delete", "trash", help: "Cancel recording") { model.cancelTake() }
                }
            }
            if model.inPodcast { studio } else {
                HStack(spacing: 20 * fit * fit) {
                    HStack(spacing: 8 * fit * fit) { transport }
                    HStack(spacing: 8 * fit * fit) { marks }.disabled(!model.isTaking)
                    HStack(spacing: 8 * fit * fit) { script }
                }
            }
        }
        .padding(12)
        .glass()
    }

    /// The Studio's: only what is pressed in the middle of a talk, centered. The rest has its keys, and is in More.
    private var studio: some View {
        HStack(spacing: 8 * fit) {
            Group {
                transport
                Group {
                    ControlButton("Marker", "D", "bookmark.fill", help: "Marker", tint: .teal) { model.marker() }
                    ControlButton("Star", "K", "star.fill", help: "Star", tint: .yellow) { model.keeper() }
                    scrap
                    ControlButton("Undo", "Cmd Z", "arrow.uturn.backward", help: "Undo") { model.undo() }
                }
                .disabled(!model.isTaking)
                StudioMore(model: model, prompter: prompter)
            }
            .frame(maxWidth: 128 * max(fit, 0.8))
        }
        .frame(maxWidth: .infinity)
    }

    private var scrap: some View {
        ControlButton("Scrap", "X", "scissors", help: "Scrap") { model.scrap() }
            .settings(.scrap, model.markSettings)
            .onHover { model.clock.aiming = $0 }
    }

    private func small(_ title: String, _ key: String, _ icon: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                Text(title)
                KeyCap(key)
            }
        }
        .buttonStyle(.pill).focusable(false).howTo(help)
    }

    @ViewBuilder private var transport: some View {
        let paused = model.state == .paused
        if model.isTaking {
            ControlButton("Stop", "Cmd .", "stop.fill", help: "Stop", tint: .red, filled: true) { model.stop() }
        } else {
            ControlButton(model.state == .finishing || model.placing ? "Saving" : model.warming ? "Starting" : "Record", "R", "record.circle", help: "Record",
                          tint: .red, filled: true) { model.record() }
            .disabled(!model.prepared || model.placing)
        }
        if model.pausedHere {
            // Recording again and playing back are two buttons, never one.
            ControlButton("Continue recording", "Return", "record.circle", help: "Continue recording after a pause",
                          tint: .yellow, filled: true) { model.continueRecording() }
            PlayButton(model: model, playback: model.playback)
        } else {
            ControlButton(paused ? "Resume" : "Pause", "Space", paused ? "play.fill" : "pause.fill", help: "Pause, Resume",
                          tint: .yellow, filled: paused) { model.togglePause() }
            .disabled(!model.isTaking)
        }
        ControlButton(model.muted ? "Unmute" : "Mute", "M", model.muted ? "mic.slash.fill" : "mic.fill", help: "Mute",
                      tint: model.muted ? .red : .white, filled: model.muted) { model.toggleMute() }
    }

    @ViewBuilder private var marks: some View {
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
        ControlButton("Back line", "B", "backward.end.fill", help: "Back line") { model.back() }
            .disabled(prompter.script == nil)
            .settings(.back, model.markSettings)
        ControlButton(layoutName, "T", "text.alignleft", help: "Script: side, box, off") { model.nextLayout() }
    }

    private var layoutName: String {
        switch prompter.layout {
        case .side: return "Script: side"
        case .overlay: return "Script: box"
        case .hidden: return "Script: off"
        }
    }
}

/// Play and Stop playing, while a new take is paused.
private struct PlayButton: View {
    let model: AppModel
    @ObservedObject var playback: PausedPlayback

    var body: some View {
        ControlButton(playback.isPlaying ? "Stop playing" : "Play", "Space", playback.isPlaying ? "stop.fill" : "play.fill",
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

struct ControlFace: View {
    let title: String, key: String, icon: String
    var tint = Color.white
    var filled = false
    @Environment(\.fit) private var fit
    @Environment(\.stackedControls) private var stacked
    @Environment(\.tallControls) private var tall
    @Environment(\.isEnabled) private var enabled
    @State private var over = false

    private var textColor: Color { filled && tint != .red ? .black : .white }

    var body: some View {
        VStack(spacing: 5 * fit) {
            if stacked {
                VStack(spacing: 3 * fit) {
                    Image(systemName: icon).font(.system(size: 20 * max(fit, 0.8))).frame(height: 22 * max(fit, 0.8))
                        .foregroundStyle(filled ? textColor : tint)
                    Text(title).font(.system(size: 14 * max(fit, 0.9), weight: .semibold)).lineLimit(1).minimumScaleFactor(0.6)
                }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        Image(systemName: icon).font(.system(size: 17)).foregroundStyle(filled ? textColor : tint)
                        Text(title).font(.system(size: 16, weight: .semibold)).fixedSize()
                    }
                    VStack(spacing: 2) {
                        Image(systemName: icon).font(.system(size: 13)).frame(height: 14).foregroundStyle(filled ? textColor : tint)
                        Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.5)
                    }
                }
            }
            if key.isEmpty { KeyCap("M").hidden() } else { KeyCap(key) }
        }
        .foregroundStyle(textColor)
        .padding(.horizontal, 3)
        .frame(maxWidth: .infinity)
        .frame(height: ControlButton.height(fit, tall: tall))
        .background(filled ? tint == .red ? Kit.stop : tint == .yellow ? Kit.amber : tint : over && enabled ? .white.opacity(0.2) : Kit.fill, in: shape)
        .overlay(shape.strokeBorder(.white.opacity(filled ? 0.3 : 0.14)))
        .contentShape(shape)
        .onHover { over = $0 }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Kit.Corner.card, style: .continuous) }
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
