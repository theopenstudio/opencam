import AppKit
import AVFoundation
import Document
import SwiftUI

// The pill in presenter mode: your camera, small, the time, the take's buttons, the pen, the chat, turning it off, and the rest.
// In a room the first is one big button: Record, then Pause, then Continue. Marker is beside it, and End is apart, after the line.
// By yourself it is pause, marker, stop and cancel, and Record while nothing records. With a guest in the room it says Not recording then, in amber.
// It is under your face until it is dragged somewhere else. It and what opens from it are windows of OpenCam's, so they are in no recording.

/// What is open from the pill. The notices are there whatever is open. The chat is a window of its own.
enum PillOpen: Equatable { case none, all }

/// Where the pill and what opens from it go. Only sums, so they are tested without a screen.
enum PillPlaces {
    static let height = 44.0
    /// Your camera at its left end, and how far in it is.
    static let camera = CGSize(width: 58, height: 34), inset = 5.0
    /// Between the face and the pill, and between the pill and what opens from it.
    static let gap = 8.0, apart = 6.0
    static let all = 290.0
    /// With less room than this on the far side, it opens beside the pill.
    static let least = 170.0
    /// What opens stays this far from the screen's edges.
    static let margin = 12.0

    static let button = 26.0, time = 50.0
    /// The big button. With Marker it takes the place of pause, marker, stop and cancel.
    static let record = 3 * button + 2 * 2.0
    /// With a guest in the room the words are longer, and Record gives them the room: the pill keeps its size.
    static let unrecorded = 82.0
    /// The pen's colors, widths, undo, clear and key.
    static let strip = CGSize(width: 300, height: 34)

    /// Your camera, the dot and the time, the take's four, the pen, off and more, the chat with people there, and the line.
    /// `ends`: End, in a room. Its place is there before a take too, so the pill never changes size. `hidden`: somebody is, so there is a sign for it.
    static func size(chat: Bool, ends: Bool? = nil, hidden: Bool = false) -> CGSize {
        let buttons = 7.0 + (chat ? 1 : 0) + (ends ?? chat ? 1 : 0) + (hidden ? 1 : 0)
        return CGSize(width: inset + camera.width + 8 + 8 + 6 + time + 4 + buttons * button + (buttons - 1) * 2 + 9 + 4, height: height)
    }

    /// Under the face, in the middle. Above it when under it is off the room or over a guest. Always inside the room.
    static func pill(_ size: CGSize, face: CGRect, guests: [CGRect], in room: CGRect) -> CGRect {
        func at(_ above: Bool) -> CGRect {
            let x = min(max(face.midX - size.width / 2, room.minX), room.maxX - size.width)
            return CGRect(x: x, y: above ? face.maxY + gap : face.minY - gap - size.height, width: size.width, height: size.height)
        }
        func free(_ r: CGRect) -> Bool { !guests.contains { $0.intersects(r) } }
        let tries = [at(false), at(true)]
        if let one = tries.first(where: { $0.minY >= room.minY && $0.maxY <= room.maxY && free($0) }) { return one }
        let kept = tries.map { SnippetPlaces.kept($0, in: room) }
        return kept.first(where: free) ?? kept[0]
    }

    /// The face, moved no more than it takes for the pill to fit under its middle. For the widest pill, so nothing moves when the chat's button comes.
    static func over(_ face: CGRect, in room: CGRect, of frame: CGRect) -> CGRect {
        let inner = room.insetBy(dx: gap, dy: gap), half = size(chat: true).width / 2
        var at = face
        if inner.width >= half * 2 { at.origin.x = min(max(face.midX, inner.minX + half), inner.maxX - half) - face.width / 2 }
        at.origin.y = max(face.minY, inner.minY + height + gap)
        return SnippetPlaces.kept(at, in: frame)
    }

    /// Let go this near to its place under the face, it is there again.
    static let near = 24.0
    static func isNear(_ a: CGRect, _ b: CGRect) -> Bool { abs(a.midX - b.midX) <= near && abs(a.midY - b.midY) <= near }

    // MARK: Dragged somewhere

    /// How far it can go: 0 and 1 are the edges, so a corner is a corner on every monitor and at every width. x from the left, y from the bottom.
    typealias Place = CGPoint
    /// Let go this near to an edge, it goes to it.
    static let pull = 16.0

    private static func free(_ size: CGSize, in room: CGRect) -> CGRect {
        let inner = room.insetBy(dx: margin, dy: margin)
        return CGRect(x: inner.minX, y: inner.minY, width: max(0, inner.width - size.width), height: max(0, inner.height - size.height))
    }

    static func placed(_ at: Place, _ size: CGSize, in room: CGRect) -> CGRect {
        let free = free(size, in: room)
        return SnippetPlaces.kept(CGRect(origin: CGPoint(x: free.minX + min(max(at.x, 0), 1) * free.width, y: free.minY + min(max(at.y, 0), 1) * free.height), size: size), in: room)
    }

    static func place(of pill: CGRect, in room: CGRect) -> Place {
        let free = free(pill.size, in: room)
        func part(_ v: Double, _ from: Double, _ length: Double) -> Double {
            guard length > 0 else { return 0 }
            return v - from < pull ? 0 : from + length - v < pull ? 1 : (v - from) / length
        }
        return Place(x: part(pill.minX, free.minX, free.width), y: part(pill.minY, free.minY, free.height))
    }

    /// The pen's strip: on the far side of the pill from your face, and never over the pill.
    static func strip(pill: CGRect, face: CGRect, in room: CGRect) -> CGRect {
        strip(pill: pill, above: above(pill, face: face), face: face, in: room)
    }

    static func strip(pill: CGRect, above: Bool, face: CGRect, in room: CGRect) -> CGRect { drop(strip, pill: pill, above: above, face: face, in: room) }

    /// Whether the pill is above the face, and so what opens goes further up.
    static func above(_ pill: CGRect, face: CGRect) -> Bool { pill.midY > face.midY }

    /// What is left on the far side of the pill.
    private static func far(_ pill: CGRect, above: Bool, in inner: CGRect) -> Double { above ? inner.maxY - pill.maxY - apart : pill.minY - inner.minY - apart }

    /// Whether something this wide goes beside the pill and the face, and on which side of them.
    private static func beside(_ width: Double, pill: CGRect, face: CGRect, in inner: CGRect) -> Double? {
        let both = pill.union(face), left = both.midX > inner.midX
        let x = left ? both.minX - apart - width : both.maxX + apart
        return x >= inner.minX && x + width <= inner.maxX ? x : nil
    }

    /// How high what needs this much can be. On the far side while it fits there. Else beside, with the whole height, so it needn't scroll.
    /// With no room beside, what is left on the far side. On a screen too small even for that, the whole height, under the pill.
    static func most(_ needs: CGSize, pill: CGRect, above: Bool, face: CGRect, in room: CGRect) -> Double {
        let inner = room.insetBy(dx: margin, dy: margin), far = far(pill, above: above, in: inner)
        if needs.height <= far { return far }
        if beside(needs.width, pill: pill, face: face, in: inner) != nil { return inner.height }
        return far >= least ? far : inner.height
    }

    /// On the far side of the pill, around its middle. Too high for that, beside the pill and the face.
    /// Never outside the room, and `margin` in from its edges. Where nothing else is possible it lies under the pill,
    /// whose window is in front, so Stop and Cancel are always there to click.
    static func drop(_ size: CGSize, pill: CGRect, above: Bool, face: CGRect, in room: CGRect) -> CGRect {
        let inner = room.insetBy(dx: margin, dy: margin)
        var at = CGRect(x: pill.midX - size.width / 2, y: above ? pill.maxY + apart : pill.minY - apart - size.height, width: size.width, height: size.height)
        if size.height > far(pill, above: above, in: inner), let x = beside(size.width, pill: pill, face: face, in: inner) {
            at.origin = CGPoint(x: x, y: above ? pill.minY : pill.maxY - size.height)
        }
        return SnippetPlaces.kept(at, in: inner)
    }
}

/// The time, with a red dot, orange while paused. Only this is drawn again as the time goes.
struct PillTime: View {
    let clock: ClockModel
    var paused = false
    @State private var seconds: Int

    init(clock: ClockModel, paused: Bool = false) {
        (self.clock, self.paused) = (clock, paused)
        _seconds = State(initialValue: Int(clock.time))
    }

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(paused ? Color.orange : Color(hex: 0xff5d6c)).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: -1) {
                Text(SnippetPlaces.clock(Double(seconds))).font(.system(size: 13, weight: .semibold)).monospacedDigit()
                if paused { Text("Paused").font(.system(size: 10, weight: .bold)) }
            }
            .foregroundStyle(paused ? .orange : .white).lineLimit(1).minimumScaleFactor(0.8)
        }
        // In the middle of the room an hour needs, so the pill never changes size and a short time leaves no hole.
        .frame(width: 8 + 6 + PillPlaces.time)
        .onReceive(clock.$time.map { Int($0) }.removeDuplicates()) { seconds = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(paused ? "Paused" : "Recording").accessibilityValue(SnippetPlaces.clock(Double(seconds)))
    }
}

/// Behind the pill's buttons and all around them: a drag here moves the pill, and a click on a button never does.
final class PillGrip: NSView {
    /// macOS moves the window along with the mouse, for tests to put their own in place of.
    var drag: (NSWindow, NSEvent) -> Void = { $0.performDrag(with: $1) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { if let window { drag(window, event) } }

    struct Host: NSViewRepresentable {
        let says: String
        func makeNSView(context: Context) -> PillGrip { PillGrip() }
        func updateNSView(_ view: PillGrip, context: Context) { view.toolTip = says }
    }
}

/// Your camera in the pill, as in a mirror.
private struct PillCamera: NSViewRepresentable {
    let picture: AVSampleBufferDisplayLayer

    final class Box: NSView {
        let picture: AVSampleBufferDisplayLayer
        init(_ picture: AVSampleBufferDisplayLayer) {
            self.picture = picture
            super.init(frame: CGRect(origin: .zero, size: PillPlaces.camera))
            wantsLayer = true
            picture.videoGravity = .resizeAspectFill
            layer?.addSublayer(picture)
        }
        required init?(coder: NSCoder) { nil }
        /// The grip under it has the mouse.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            picture.setAffineTransform(.identity)
            picture.frame = bounds
            picture.setAffineTransform(CGAffineTransform(scaleX: -1, y: 1))
            CATransaction.commit()
        }
    }

    func makeNSView(context: Context) -> Box { Box(picture) }
    func updateNSView(_ view: Box, context: Context) {}
}

struct PresentPill: View {
    /// Your camera, live. nil: only the sign for it.
    var picture: AVSampleBufferDisplayLayer?
    /// Stands in for it in a drawn picture.
    var still: CGImage?
    var noCamera = false
    /// The window is gone and the take has not begun: there is no time yet, and nothing to press.
    var starting = false
    /// A take runs. Else it says Presenting, and has Record.
    var taking = true
    /// Why Record waits, as the word it says then: the take is starting, or the last one is being saved.
    var busy: String?
    /// Somebody is in the room, so it says Not recording.
    var unrecorded = false
    var paused = false
    /// In a room: one big button, and End apart.
    var room = false
    /// There is a chat: a stream is on.
    var chat = false
    /// Messages nobody has read.
    var new = 0
    /// The chat is open, wherever it is.
    var chatUp = false
    /// Who is hidden, you first.
    var hidden: [CardSource] = []
    var open = PillOpen.none
    /// The pen is on.
    var pen = false
    var model: PresentModel?
    let clock: ClockModel

    var body: some View {
        HStack(spacing: 0) {
            camera.padding(.leading, PillPlaces.inset).allowsHitTesting(false)
            Group {
                if starting {
                    Text("Starting").font(.system(size: 13, weight: .semibold)).frame(width: 8 + 6 + PillPlaces.time)
                } else if !taking, unrecorded {
                    Text("Not recording").font(.system(size: 12, weight: .bold)).foregroundStyle(Kit.amber).lineLimit(1).minimumScaleFactor(0.8)
                        .frame(width: PillPlaces.unrecorded).accessibilityLabel("Not recording. A guest is in the room.")
                } else if !taking {
                    Text("Presenting").font(.system(size: 12, weight: .semibold)).foregroundStyle(Kit.presentWords).lineLimit(1).minimumScaleFactor(0.8)
                        .frame(width: 8 + 6 + PillPlaces.time).accessibilityLabel("Presenting, not recording")
                } else {
                    PillTime(clock: clock, paused: paused)
                }
            }
            .padding(.leading, 8).padding(.trailing, 4).allowsHitTesting(false)
            HStack(spacing: 2) {
                if taking, !room {
                    button(paused ? "play.fill" : "pause.fill", paused ? "Go on recording" : "Pause", tint: paused ? .orange : nil) { model?.togglePause() }
                    marker
                    button("stop.fill", "Stop and save", tint: Color(hex: 0xff6b81)) { model?.stop() }
                    button("trash", "Cancel Recording", says: "Cancel. It asks first, and the recording goes on meanwhile.") { model?.cancel() }
                } else {
                    big
                    marker.disabled(!taking).opacity(taking ? 1 : 0.4)
                }
                penButton
                if !hidden.isEmpty { hiddenSign }
                if chat {
                    button(chatUp ? "bubble.left.fill" : "bubble.left", chatUp ? "Minimize Chat" : "Open Chat", on: chatUp) { model?.showChat(!chatUp) }
                        .overlay(alignment: .topTrailing) { ChatCount(new: new).offset(x: 3, y: -1) }
                        .accessibilityValue(ChatCount.says(new))
                }
            }
            Rectangle().fill(.white.opacity(0.2)).frame(width: 1, height: 16).padding(.horizontal, 4).allowsHitTesting(false)
            if room {
                button("stop.fill", "End the recording", says: "End the recording. It asks first, and the recording goes on meanwhile.") { model?.stop() }
                    .disabled(!taking).opacity(taking ? 1 : 0.4).padding(.trailing, 2)
            }
            button(PresenterModeButton.icon, "Turn Off Presenter Mode", says: SnippetMenu.hasKey ? "Turn Off Presenter Mode (\(SnippetKey.presenter.shown))" : nil, on: true) { model?.back() }
                .padding(.trailing, 2)
            button(open == .all ? "chevron.up" : "chevron.down", open == .all ? "Hide Controls" : "Show Controls", on: open == .all) { model?.toggleControls() }
        }
        .padding(.trailing, 4)
        .disabled(starting)
        .frame(width: PillPlaces.size(chat: chat, ends: room, hidden: !hidden.isEmpty).width, height: PillPlaces.height, alignment: .leading)
        .foregroundStyle(.white)
        .background { PillGrip.Host(says: (noCamera ? "No camera is connected. " : "") + "Drag to move this. Right-click for a corner.").accessibilityHidden(true) }
        .icy(PillPlaces.height / 2)
        .overlay { if unrecorded, !taking, !starting { Capsule().strokeBorder(Kit.amber, lineWidth: 2).allowsHitTesting(false) } }
        .environment(\.colorScheme, .dark)
        // The pen's dot is for drawing: here it is the arrow.
        .onHover { if $0, pen { model?.pen.unpoint() } }
    }

    private var camera: some View {
        ZStack {
            Color.black.opacity(0.45)
            Image(systemName: noCamera ? "video.slash.fill" : "video.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.75))
            if let still { Image(decorative: still, scale: 1).resizable().scaledToFill() }
            if let picture, !noCamera { PillCamera(picture: picture) }
        }
        .frame(width: PillPlaces.camera.width, height: PillPlaces.camera.height)
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.35)).allowsHitTesting(false))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(noCamera ? "No camera" : "Your camera")
    }

    /// Record, then Pause, then Continue. It never ends a recording.
    private var big: some View {
        let name = busy ?? (!taking ? "Record" : paused ? "Continue" : "Pause"), red = !taking || paused
        return Button { if taking { model?.togglePause() } else { model?.pressRecord() } } label: {
            HStack(spacing: 5) {
                if !unrecorded || taking { Image(systemName: red ? "record.circle.fill" : "pause.fill").font(.system(size: red ? 13 : 11.5, weight: .bold)) }
                Text(name).font(.system(size: 12.5, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.85)
            }
            .frame(width: PillPlaces.record - (unrecorded && !taking ? PillPlaces.unrecorded - 8 - 6 - PillPlaces.time : 0), height: PillPlaces.button)
            .background(red ? Kit.stop : .white.opacity(0.22), in: Capsule()).contentShape(Capsule())
        }
        .buttonStyle(.plain).focusable(false).disabled(busy != nil)
        .help(name + (SnippetMenu.hasKey ? " (\(SnippetKey.record.shown))" : ""))
        .accessibilityLabel(name)
    }

    private var marker: some View {
        button("bookmark.fill", "Marker", says: "Marker" + (SnippetMenu.hasKey ? " (\(SnippetKey.marker.shown))" : ""), tint: Kit.on) { model?.app.marker() }
    }

    /// Filled while the pen is on. Its name and tooltip say the key.
    private var penButton: some View {
        let key = SnippetMenu.hasKey ? SnippetKey.pen : nil
        return Button { model?.pen.toggle() } label: {
            Image(systemName: "pencil").font(.system(size: 13, weight: .bold)).foregroundStyle(pen ? .black : .white)
                .frame(width: PillPlaces.button, height: PillPlaces.button).background(.white.opacity(pen ? 0.95 : 0), in: Circle()).contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false)
        .help("Draw on the screen." + (key.map { " \($0.spoken), from any app." } ?? ""))
        .accessibilityLabel("Draw on the screen" + (key.map { ", \($0.spoken)" } ?? "")).accessibilityValue(pen ? "On" : "Off")
    }

    /// Who is hidden, and one click to bring them back. With several a list opens.
    @ViewBuilder private var hiddenSign: some View {
        let names = hidden.map { $0 == .me ? "You" : model?.app.call.personName($0) ?? "Your guest" }
        let says = "\(names.formatted(.list(type: .and))) \(names == ["You"] || names.count > 1 ? "are" : "is") hidden, still heard and recorded."
        let face = Image(systemName: "eye.slash.fill").font(.system(size: 11.5, weight: .bold)).foregroundStyle(Kit.amber)
            .frame(width: PillPlaces.button, height: PillPlaces.button).contentShape(Rectangle())
            .overlay(alignment: .topTrailing) {
                if hidden.count > 1 {
                    Text("\(hidden.count)").font(.system(size: 9, weight: .bold)).foregroundStyle(.black).frame(minWidth: 13, minHeight: 13).background(Kit.amber, in: Capsule()).offset(x: 3, y: -1).accessibilityHidden(true)
                }
            }
        if hidden.count == 1 {
            Button { model?.bringBack(hidden[0]) } label: { face }.buttonStyle(.plain).focusable(false)
                .help("\(says) Click to show.").accessibilityLabel("\(says) Show")
        } else {
            Menu {
                ForEach(Array(zip(hidden, names)), id: \.0) { one, name in Button("Show \(one == .me ? "My Face" : name)") { model?.bringBack(one) } }
            } label: { face }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().focusable(false)
                .help(says).accessibilityLabel("\(says) Show one of them")
        }
    }

    private func button(_ icon: String, _ name: String, says: String? = nil, tint: Color? = nil, on: Bool = false, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Image(systemName: icon).font(.system(size: 11.5, weight: .bold)).foregroundStyle(tint ?? .white)
                .frame(width: PillPlaces.button, height: PillPlaces.button).background(.white.opacity(on ? 0.24 : 0), in: Circle()).contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false).help(says ?? name).accessibilityLabel(name)
    }
}
