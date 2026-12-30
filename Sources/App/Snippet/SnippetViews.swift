import AppKit
import Capture
import SwiftUI

/// What to record, and with what, at the bottom of the screen while you pick.
struct SnippetBar: View {
    @ObservedObject var model: SnippetModel

    /// What this is for, when it isn't a new recording.
    private var why: String? {
        if model.changing { return "Paused. Pick what comes next, and it goes on by itself." }
        return model.into.map { "Adds to \($0.take.title)" }
    }

    var body: some View {
        VStack(spacing: 9) {
            if let why { Text(why).font(.kit(.row)) }
            row
        }
        .focusable(false)
        .padding(.horizontal, 14).padding(.vertical, 11)
        .foregroundStyle(.white)
        .floatingGlass(Kit.Corner.panel)
        .fixedSize()
        .padding(26)  // room for the shadow
        .environment(\.colorScheme, .dark)
    }

    private var row: some View {
        HStack(spacing: 12) {
            Button { model.cancelPicking() } label: { Image(systemName: "xmark") }.buttonStyle(.round)
                .help(model.changing ? "Goes on with what you had. Or press Esc." : "Close. Or press Esc.").accessibilityLabel(model.changing ? "Go on with what you had" : "Close")
            KitTabs(tabs: SnippetModel.Mode.allCases.map { ($0, $0.label, $0.icon) }, picked: Binding { model.mode } set: { model.choose($0) }).fixedSize()
            // What it's recorded with stays as it began.
            if !model.changing { devices }
        }
    }

    @ViewBuilder private var devices: some View {
        Divider().frame(height: 22)
        SnippetDevice(on: $model.usesMic, chosen: $model.chosenMic, all: model.mics, icon: "mic", off: "mic.slash", name: model.micShown, none: "No mic", missing: model.noMic ? "No mic connected" : nil, blocked: model.micBlocked ? { model.openPrivacy("Microphone") } : nil)
        SnippetDevice(on: $model.usesFace, chosen: $model.chosenFace, all: model.cameras, icon: "person.crop.circle", off: "person.crop.circle.badge.xmark", name: model.faceShown, none: "No face", missing: model.noCamera ? "No camera connected" : nil, blocked: model.faceBlocked ? { model.openPrivacy("Camera") } : nil)
        Button { model.usesSound.toggle() } label: { Label(model.usesSound ? "Mac sound" : "No Mac sound", systemImage: model.usesSound ? "speaker.wave.2" : "speaker.slash").fixedSize() }
            .buttonStyle(.pill(on: model.usesSound)).help("Also records what your Mac plays: a video, music, a call.").accessibilityAddTraits(model.usesSound ? .isSelected : [])
    }
}

/// One click is on or off. The arrow picks which one.
private struct SnippetDevice: View {
    @Binding var on: Bool
    @Binding var chosen: String?
    let all: [DeviceInfo], icon: String, off: String, name: String, none: String
    /// There is none to use, in words.
    var missing: String?
    /// macOS doesn't let us use it. Opens the switch.
    var blocked: (() -> Void)?

    var body: some View {
        HStack(spacing: 2) {
            if let missing {
                Label(missing, systemImage: icon == "mic" ? "mic.slash" : "video.slash").font(.kit(.row)).foregroundStyle(Kit.amber).fixedSize().padding(.horizontal, 6)
                    .help("Plug one in, or bring your iPhone near. It shows up here by itself.")
            } else if let blocked {
                Button(action: blocked) { Label("\(name) is off in macOS", systemImage: "exclamationmark.triangle.fill") }.buttonStyle(.pill).foregroundStyle(Kit.amber).help("Click to open System Settings and turn it on for OpenCam.")
            }
            if missing == nil {
                Button { on.toggle() } label: {
                    HStack(spacing: 6) {
                        Image(systemName: on ? icon : off)
                        Text(on ? SnippetPlaces.short(name) : none).fixedSize()
                    }
                }
                .buttonStyle(.pill(on: on)).help(on ? "\(name) is on. Click to record without it." : "Off. Click to add \(name).").accessibilityAddTraits(on ? .isSelected : [])
            }
            if all.count > 1 {
                Menu {
                    ForEach(all, id: \.id) { one in Button { chosen = one.id; on = true } label: { Text(one.name) } }
                } label: { Image(systemName: "chevron.down") }
                    .menuStyle(.button).buttonStyle(.round(22)).menuIndicator(.hidden).fixedSize().accessibilityLabel("Pick another")
            }
        }
    }
}

/// Beside the area that was drawn.
struct SnippetGo: View {
    let record: () -> Void

    var body: some View {
        Button(action: record) {
            HStack(spacing: 8) {
                Circle().fill(.white).frame(width: 11, height: 11)
                Text("Record").font(.system(size: 15, weight: .semibold))
                Text("Return").font(.system(size: 11, weight: .medium)).opacity(0.8)
            }
            .foregroundStyle(.white).padding(.horizontal, 20).frame(height: 40)
            .background(Kit.stop, in: Capsule()).overlay(Capsule().strokeBorder(.white.opacity(0.5)))
            .shadow(color: .black.opacity(0.4), radius: 10, y: 4)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain).focusable(false).padding(14).fixedSize().help("Starts recording this area. Or press Return.")
    }
}

/// On the screen while it records. Drag it anywhere. It's never in the video.
struct SnippetPill: View {
    @ObservedObject var model: SnippetModel

    private var paused: Bool { model.phase == .paused }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                if model.phase == .saving || model.phase == .starting {
                    ProgressView().controlSize(.small).frame(width: 30, height: 30)
                    Text(model.phase == .saving ? "Saving" : "Starting").font(.system(size: 13.5, weight: .semibold)).padding(.trailing, 6)
                } else {
                    stop
                    pause
                    Text(SnippetPlaces.clock(model.seconds)).font(.system(size: 15, weight: .semibold)).monospacedDigit().foregroundStyle(paused ? Kit.amber : .white)
                        .frame(minWidth: 40, alignment: .leading).accessibilityLabel("Recorded \(SnippetPlaces.clock(model.seconds))")
                    HStack(spacing: 5) {
                        Image(systemName: model.pick?.icon ?? "display").font(.system(size: 11, weight: .semibold))
                        Text(paused ? "Paused" : SnippetPlaces.short(model.pick?.label ?? "Screen", 26)).font(.system(size: 12, weight: .medium)).fixedSize()
                    }
                    .foregroundStyle(paused ? AnyShapeStyle(Kit.amber) : AnyShapeStyle(.quiet)).fixedSize()
                    if !model.asks {
                        Kit.line.frame(width: 1, height: 20)
                        if model.hasMic { mic }
                        button("viewfinder", "Record something else", "Pauses, and lets you pick another area, window or screen. It goes on in the same video as soon as you have.") { model.changeWhat() }
                        button("xmark", "Cancel", "Asks what to do with what you have. It goes on recording meanwhile.") { model.askToCancel() }
                    }
                }
            }
            if model.asks { question } else if let ending = model.ending { mayEnd(ending) }
            if let trouble = model.trouble, model.phase != .saving {
                Text(trouble).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Kit.warn).multilineTextAlignment(.center).frame(maxWidth: 340).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.leading, 9).padding(.trailing, 11).padding(.vertical, 8)
        .foregroundStyle(.white)
        .floatingGlass(24)
        .fixedSize()
        .padding(26)
        .environment(\.colorScheme, .dark)
    }

    /// After X. The safe answer is first, and nothing is thrown away by a key.
    private var question: some View {
        HStack(spacing: 7) {
            Button(EndQuestion.keep) { model.keep() }.buttonStyle(.pillMain).help("The recording goes on. Or press Return or Esc.")
            Button("Save it") { model.stop() }.buttonStyle(.pill).help("Stops and saves what you have.")
            Button("Start over") { model.startOver() }.buttonStyle(.pill).help("Throws this one in the Trash and records the same again.")
            Button("Throw away") { model.cancel() }.buttonStyle(.pill).foregroundStyle(Kit.warn).help("Stops, and puts it in the Trash. You can still put it back.")
        }
        .focusable(false).padding(.top, 2)
    }

    /// After the key, or while quitting. It records on.
    private func mayEnd(_ why: SnippetModel.Ending) -> some View {
        VStack(spacing: 6) {
            Text(why == .quit ? "Quit and end this recording? It is saved first." : "Stop this recording? Press \(SnippetKey.record.shown) again for yes.").font(.system(size: 12, weight: .medium)).fixedSize()
            HStack(spacing: 7) {
                Button(EndQuestion.keep) { model.keepGoing() }.buttonStyle(.pillMain).help("The recording goes on.")
                Button(why == .quit ? "Stop, Save and Quit" : "Stop and Save") { model.endAnyway() }.buttonStyle(.pill)
            }
        }
        .focusable(false).padding(.top, 2)
    }

    private var stop: some View { RecordStop(tip: "Stop and save. Or press \(SnippetKey.record.shown) twice.") { model.stop() } }
    private var pause: some View { RecordPause(paused: paused) { model.togglePause() } }

    /// Fills with your voice, so you see that it's heard.
    private var mic: some View {
        Button { model.toggleMute() } label: {
            ZStack(alignment: .bottom) {
                Circle().fill(Kit.fill)
                Rectangle().fill(Kit.green.opacity(0.55)).frame(height: model.muted || paused ? 0 : 30 * min(1, CGFloat(model.level) * 2.2))
                Image(systemName: model.muted ? "mic.slash.fill" : "mic.fill").font(.system(size: 12.5, weight: .medium)).frame(width: 30, height: 30)
            }
            .frame(width: 30, height: 30).clipShape(Circle()).overlay(Circle().strokeBorder(model.muted ? Kit.warn : Kit.line)).contentShape(Circle())
        }
        .buttonStyle(.plain).focusable(false).help(model.muted ? "Your mic is off. Click to turn it on." : "Your mic is on. Click to turn it off.").accessibilityLabel(model.muted ? "Turn the mic on" : "Turn the mic off")
    }

    private func button(_ icon: String, _ name: String, _ help: String, _ body: @escaping () -> Void) -> some View {
        Button(action: body) { Image(systemName: icon) }.buttonStyle(.round(30)).focusable(false).help("\(name). \(help)").accessibilityLabel(name)
    }
}

/// The one that matters is red and first.
struct RecordStop: View {
    let tip: String, action: () -> Void

    var body: some View {
        Button(action: action) {
            RoundedRectangle(cornerRadius: 2.5).fill(.white).frame(width: 11, height: 11).frame(width: 30, height: 30).background(Kit.stop, in: Circle()).contentShape(Circle())
        }
        .buttonStyle(.plain).focusable(false).help(tip).accessibilityLabel("Stop and save")
    }
}

/// Orange while it's paused, so it can't be missed that nothing is recorded.
struct RecordPause: View {
    let paused: Bool
    var back = Kit.fill
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: paused ? "play.fill" : "pause.fill").font(.system(size: 12.5, weight: .bold)).foregroundStyle(paused ? .black.opacity(0.8) : .white)
                .frame(width: 30, height: 30).background(paused ? Self.orange : back, in: Circle()).overlay(Circle().strokeBorder(paused ? .clear : Kit.line)).contentShape(Circle())
        }
        .buttonStyle(.plain).focusable(false)
        .help(paused ? "Go on recording. Or press \(SnippetKey.pause.shown)." : "Pause. Nothing is recorded until you go on. Or press \(SnippetKey.pause.shown).").accessibilityLabel(paused ? "Go on recording" : "Pause")
    }
    private static let orange = Color(hex: 0xff9f2e)
}

/// Comes up when it's saved, in the corner, and goes by itself.
struct SnippetCard: View {
    @ObservedObject var model: SnippetModel

    var body: some View {
        Group {
            switch model.card {
            case .saved(let s)?: saved(s)
            case .permission?: permission
            case .message(let text)?: message(text, icon: "exclamationmark.triangle.fill", color: Kit.amber) { EmptyView() }
            case .cancelled(let text)?:
                message(text, icon: "trash", color: Kit.quiet) { Button("Put it back") { model.putBack() }.buttonStyle(.pill) }
            case nil: EmptyView()
            }
        }
        .foregroundStyle(.white)
        .padding(14).frame(width: 316)
        .floatingGlass(Kit.Corner.panel)
        .padding(26)
        .fixedSize()
        .focusable(false)
        .environment(\.colorScheme, .dark)
    }

    private var close: some View {
        Button { model.show(nil) } label: { Image(systemName: "xmark") }.buttonStyle(.round(24)).help(closing).accessibilityLabel("Close")
    }

    private var closing: String {
        switch model.card {
        case .saved?: "Closes this. Your recording stays saved."
        case .cancelled?: "Closes this. The recording stays in the Trash."
        default: "Closes this."
        }
    }

    private func saved(_ s: SnippetModel.Saved) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Kit.green)
                Text("Saved").font(.kit(.title))
                Spacer()
                if s.canGoOn {
                    Button { model.goOn() } label: { Label("Continue", systemImage: "record.circle") }.buttonStyle(.pill)
                        .help("Stopped too soon? Goes on recording the same thing, in this same video.")
                }
                close
            }
            ZStack(alignment: .bottomTrailing) {
                SnippetDrag(file: s.share, picture: s.picture).frame(height: 162).frame(maxWidth: .infinity)
                    .background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 10)).clipShape(RoundedRectangle(cornerRadius: 10))
                CornerPill(SnippetPlaces.clock(s.length)).padding(7)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(s.title).font(.kit(.row)).lineLimit(1).truncationMode(.middle)
                if let problem = s.problem {
                    Text(problem).font(.kit(.small)).foregroundStyle(Kit.warn).fixedSize(horizontal: false, vertical: true)
                } else if let part = s.looking {
                    HStack(spacing: 8) {
                        ProgressView(value: part).progressViewStyle(.linear).tint(.white)
                        Text("Looking for keys").font(.kit(.small)).foregroundStyle(.quiet).fixedSize()
                    }
                } else if s.share == nil {
                    HStack(spacing: 8) {
                        ProgressView(value: s.progress).progressViewStyle(.linear).tint(.white)
                        Text("Getting it ready").font(.kit(.small)).foregroundStyle(.quiet).fixedSize()
                    }
                } else {
                    Text("Drag the picture into a message or a folder").font(.kit(.small)).foregroundStyle(.quiet)
                }
            }
            if s.looking == nil { keys(s) }
            HStack(spacing: 7) {
                Button { model.copy() } label: { Label(model.copied ? "Copied" : "Copy", systemImage: model.copied ? "checkmark" : "doc.on.doc") }
                    .buttonStyle(.pillMain).disabled(s.share == nil).help("Copies the video. Paste it in a message, a mail or a folder.")
                Button("Edit") { model.edit() }.buttonStyle(.pill).help("Opens it in the Cutting room, to cut it, add captions or move your face.")
                Button("Finder") { model.reveal() }.buttonStyle(.pill).help("Shows the video's file.")
                    // Without a covered video it would show the recording itself.
                    .disabled(s.looking != nil || s.made == nil && s.covered > 0)
                Spacer(minLength: 0)
                Button { model.trash() } label: { Image(systemName: "trash") }.buttonStyle(.round).help("Moves it to the Trash. You can put it back.").accessibilityLabel("Move to the Trash")
            }
        }
    }

    /// What the look for keys found, with a way to look at it.
    @ViewBuilder private func keys(_ s: SnippetModel.Saved) -> some View {
        if s.covered > 0 { keyNote(Self.coveredWords(s.covered), "key.fill", Kit.green) }
        if s.asked > 0 { keyNote("\(s.asked) \(s.asked == 1 ? "thing may be a password. It is" : "things may be passwords. They are") not covered.", "exclamationmark.triangle.fill", Kit.amber) }
        if s.unchecked { keyNote("Your screen could not be checked for keys.", "exclamationmark.triangle.fill", Kit.amber) }
    }

    static func coveredWords(_ n: Int) -> String {
        n == 1 ? "1 key covered. Drag, copy and share have it covered." : "\(n) keys covered. Drag, copy and share have them covered."
    }

    private func keyNote(_ text: String, _ icon: String, _ color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: icon).font(.system(size: 10)).foregroundStyle(color)
            Text(text).font(.kit(.small)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button("Look") { model.edit(look: true) }.buttonStyle(.kitLink).font(.kit(.small))
                .howTo("Keys and passwords", "Opens it in the Cutting room, on Masking.")
        }
    }

    private var permission: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                Image(systemName: "rectangle.dashed.badge.record").foregroundStyle(Kit.amber)
                Text("One switch first").font(.kit(.title))
                Spacer()
                close
            }
            Text("macOS lets OpenCam record your screen only after you turn it on. In the list that opens, switch on OpenCam, also if you did that before an update. If macOS asks to reopen it, say yes.")
                .font(.kit(.body)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            Button("Open the list") { model.openPermission() }.buttonStyle(.pillMain)
            if model.waiting == nil {
                Button("Or pick one window, without the switch") { model.pickWithApple() }.buttonStyle(.kitLink).font(.kit(.small))
                    .help("Opens macOS's own list of windows. An area or a whole screen needs the switch.")
            }
        }
    }

    private func message(_ text: String, icon: String, color: Color, @ViewBuilder more: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).foregroundStyle(color).padding(.top, 3)
            Text(text).font(.kit(.body)).fixedSize(horizontal: false, vertical: true).padding(.top, 2)
            Spacer(minLength: 4)
            more()
            close
        }
    }
}

/// The picture of the video. Dragged, it's the video's file, for any app.
struct SnippetDrag: NSViewRepresentable {
    let file: URL?, picture: NSImage?

    func makeNSView(context: Context) -> Source { Source() }
    func updateNSView(_ view: Source, context: Context) {
        (view.file, view.image) = (file, picture)
        view.toolTip = file == nil ? nil : "Drag it into a message, a mail or a folder."
        view.needsDisplay = true
    }

    final class Source: NSView, NSDraggingSource {
        var file: URL?, image: NSImage?
        private var from: NSEvent?

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }

        private var shown: CGRect {
            guard let size = image?.size, size.width > 0, size.height > 0 else { return bounds }
            let k = min(bounds.width / size.width, bounds.height / size.height)
            return CGRect(x: bounds.midX - size.width * k / 2, y: bounds.midY - size.height * k / 2, width: size.width * k, height: size.height * k)
        }

        override func draw(_ dirtyRect: NSRect) { image?.draw(in: shown) }
        override func resetCursorRects() { if file != nil { addCursorRect(bounds, cursor: .openHand) } }
        override func mouseDown(with event: NSEvent) { from = event }

        override func mouseDragged(with event: NSEvent) {
            guard let file, let from, hypot(event.locationInWindow.x - from.locationInWindow.x, event.locationInWindow.y - from.locationInWindow.y) > 4 else { return }
            self.from = nil
            let item = NSDraggingItem(pasteboardWriter: file as NSURL)
            item.setDraggingFrame(shown, contents: image)
            beginDraggingSession(with: [item], event: from, source: self)
        }

        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }
    }
}
