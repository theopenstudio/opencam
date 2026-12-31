import AppKit
import Capture
import SwiftUI

// What is on screen while a take goes on somewhere else: another page of OpenCam, with a bar that is always in sight, or no window at all.
// Neither touches the take. `AppModel.room` stays the take's own, and `looking` is the page you see.

extension AppModel {
    /// Another page is only looked at. Nothing stops, nothing is asked, and nobody leaves the call.
    func look(_ new: AppRoom) {
        if new.films { return backToTake() }
        guard new.content.map(content.shows) ?? true else { return }
        if looking == new { return footageRoom.closeClip() }
        full.leave()
        showCamera = false
        looking = new
        if new == .jobs { jobs.close(); jobs.refresh(); jobs.count() }
        if new == .meetings || new == .cutting || new == .all || new == .finished { library.reload() }
    }

    /// The page the take, or your room, is on.
    func backToTake() {
        guard looking != nil else { return }
        pickNone()
        looking = nil
    }

    /// Nothing records any more and you are in no room: the page you look at is simply where you are.
    func stayHere() {
        guard let new = looking, rooms.here == nil, state == .idle, !hasTake, !placing, !warming, over == nil else { return }
        if edit != nil { closeEditor() }
        // In this order the page never changes in between.
        room = new
        looking = nil
    }

    /// Where you go when you leave a room that goes on recording.
    var outside: AppRoom { content.shows(.home) ? .home : .cutting }

    // MARK: The window

    /// The window is out of sight, and the take goes on. The menu bar has the time and the buttons, and brings it back.
    func hideWindow() {
        guard let window, !windowAway else { return }
        full.leave()
        windowAway = true
        // WebKit stops the camera, the mic and the pictures of a page whose window is gone, so with a call on it is only see-through.
        if call.isOn || call.isLive {
            window.alphaValue = 0
            window.ignoresMouseEvents = true
            window.orderBack(nil)
        } else {
            window.orderOut(nil)
        }
        present.menu.follow()
    }

    /// In sight again, from the menu bar, the Dock, or because something is asked there.
    func showWindow(front: Bool = true) {
        if windowAway {
            windowAway = false
            window?.alphaValue = 1
            window?.ignoresMouseEvents = false
            present.menu.follow()
            lastUse = Date()
            window?.orderFront(nil)
        }
        guard front, let window, !SnippetWindows.isOff else { return }
        if window.isMiniaturized { window.deminiaturize(nil) }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}

/// Between macOS and the window's own delegate, for one question: may it close? While a take runs it is hidden instead.
@MainActor
final class WindowKeeper: NSObject, NSWindowDelegate {
    private weak var model: AppModel?
    private weak var other: NSWindowDelegate?

    init(_ model: AppModel) { self.model = model }

    /// SwiftUI may put its own back at any time, so this is done again with every change of the window.
    func keep(_ window: NSWindow) {
        guard window.delegate !== self else { return }
        other = window.delegate
        window.delegate = self
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard let model else { return true }
        if model.isTaking { model.hideWindow(); return false }
        return other?.windowShouldClose?(sender) ?? true
    }

    func windowDidBecomeKey(_ notification: Notification) {
        if model?.windowAway == true, model?.window?.isVisible == true, NSApp.isActive { model?.comeBack() }
        other?.windowDidBecomeKey?(notification)
    }

    override func responds(to selector: Selector!) -> Bool { super.responds(to: selector) || other?.responds(to: selector) == true }
    override func forwardingTarget(for selector: Selector!) -> Any? { other?.responds(to: selector) == true ? other : super.forwardingTarget(for: selector) }
}

extension AppModel {
    /// macOS put the hidden window in front, as after a click on the Dock icon.
    func comeBack() { showWindow(front: false) }
}

// MARK: The bar

/// The room's or the take's buttons, on every other page: always the same ones, in the same order.
struct RecordingLine: View {
    @ObservedObject var model: AppModel
    @ObservedObject var rooms: RoomsModel
    let clock: ClockModel
    @Environment(\.fit) private var fit

    init(model: AppModel) { (self.model, rooms, clock) = (model, model.rooms, model.clock) }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(words: true)
            row(words: false)
        }
        .padding(.leading, 14).padding(.trailing, 8).frame(height: 46)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(23)
        .overlay { if model.isTaking { RoundedRectangle(cornerRadius: 23, style: .continuous).strokeBorder((model.state == .paused ? Kit.amber : Kit.red).opacity(0.75), lineWidth: 1.5).allowsHitTesting(false) } }
        .focusable(false)
        .accessibilityElement(children: .contain).accessibilityLabel("The recording that goes on")
    }

    private var title: String { rooms.now?.name ?? model.recordingTitle }

    private func row(words: Bool) -> some View {
        HStack(spacing: 8) {
            LineTime(clock: clock, state: model.state, before: model.before, unrecorded: model.notRecording.isOn)
            Text(title).font(.kit(.row)).lineLimit(1).frame(minWidth: words ? 60 : 24, maxWidth: 220, alignment: .leading).fixedSize(horizontal: words, vertical: false)
            Spacer(minLength: 4)
            RollButton(model: model, words: words)
            if model.isTaking {
                Button { model.marker() } label: { face("Marker", "bookmark.fill", words) }
                    .buttonStyle(.pill).howTo("Marker", "Marks this moment.\(key(.marker))").accessibilityLabel("Marker")
            }
            if model.isTaking { EndButton(model: model, words: words) }
            Button { model.backToTake() } label: { face(model.inRoom ? "Back to the room" : "Back to it", "arrow.uturn.backward", words) }
                .buttonStyle(.pillMain).howTo("Keep recording on another page", "Shows the recording again. It never stopped.").accessibilityLabel("Back to the recording")
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func face(_ name: String, _ icon: String, _ words: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
            if words { Text(name).fixedSize() }
        }
    }

    private func key(_ use: SnippetKey.Use) -> String { SnippetMenu.hasKey ? " Or press \(SnippetKey.saved(use).shown), from any app." : "" }
}

/// The dot and the time, red, or orange while paused. With a guest in the room, Not recording is orange too.
private struct LineTime: View {
    @ObservedObject var clock: ClockModel
    let state: EngineState, before: Double
    var unrecorded = false

    var body: some View {
        let on = state == .recording, paused = state == .paused, tint = on ? Kit.red : paused || unrecorded && state == .idle ? Kit.amber : Kit.quiet
        HStack(spacing: 7) {
            Circle().fill(tint).frame(width: 9, height: 9)
            Text(on || paused ? SnippetPlaces.clock(before + clock.time) : state == .finishing ? "Saving" : "Not recording")
                .font(.system(size: 14, weight: .bold)).monospacedDigit().foregroundStyle(tint)
            if paused { Text("Paused").font(.kit(.small)).foregroundStyle(Kit.amber) }
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}

/// The one big button in a small place: Record, then Pause, then Continue.
struct RollButton: View {
    @ObservedObject var model: AppModel
    var words = true

    /// What it says, its picture, and whether it is red.
    static func face(_ state: EngineState) -> (name: String, icon: String, red: Bool) {
        switch state {
        case .recording: ("Pause", "pause.fill", false)
        case .paused: ("Continue", "record.circle", true)
        case .finishing: ("Saving", "record.circle", true)
        case .idle: ("Record", "record.circle", true)
        }
    }

    var body: some View {
        let face = Self.face(model.state)
        Button { model.roll() } label: {
            HStack(spacing: 6) {
                Image(systemName: face.icon)
                // As wide as its longest word, so the others stay where they are.
                if words { ZStack { Text("Continue").hidden(); Text(face.name) }.fixedSize() }
            }
        }
        .buttonStyle(.pill(tint: face.red ? Kit.stop : Kit.on))
        .disabled(model.state == .finishing || model.placing || model.warming || model.count != nil || model.state == .idle && !model.prepared)
        .howTo("Pause, Resume", "Records, pauses and continues." + (SnippetMenu.hasKey ? " Or press \(SnippetKey.record.shown), from any app." : ""))
        .accessibilityLabel(face.name)
    }
}

/// Small, and apart from the big one. In a room it asks. By yourself it is Stop.
struct EndButton: View {
    @ObservedObject var model: AppModel
    var words = true

    var body: some View {
        Button { model.end(.stop) } label: {
            HStack(spacing: 6) {
                Image(systemName: "stop.fill")
                if words { Text(model.inRoom ? "End" : "Stop").fixedSize() }
            }
        }
        .buttonStyle(.pill)
        .howTo(model.inRoom ? "End a room's recording" : "Stop", model.inRoom ? "Asks first, and saves the recording. The recording goes on while it asks." : nil)
        .accessibilityLabel(model.inRoom ? "End the recording" : "Stop and save")
    }
}
