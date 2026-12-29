import AppKit
import Document
import SwiftUI

// The pill by your face in presenter mode: the time, pause, stop, cancel, the chat, turning it off, and the rest.
// It and what opens from it are windows of OpenCam's, so they are in no recording.

/// What is open from the pill. The notices are there whatever is open.
enum PillOpen: Equatable { case none, all, chat }

/// Where the pill and what opens from it go. Only sums, so they are tested without a screen.
enum PillPlaces {
    static let height = 32.0
    /// Between the face and the pill, and between the pill and what opens from it.
    static let gap = 8.0, apart = 6.0
    static let all = 290.0
    static let chat = CGSize(width: 320, height: 340)
    /// With less room than this on the far side, it opens beside the pill.
    static let least = 170.0
    /// What opens stays this far from the screen's edges.
    static let margin = 12.0

    static let button = 26.0, time = 50.0
    /// The pen's colors, widths, undo, clear and key.
    static let strip = CGSize(width: 300, height: 34)

    /// The dot and the time, five buttons, the chat with people there, and the line after the take's own.
    static func size(chat: Bool) -> CGSize {
        // The pen is one more.
        let buttons = (chat ? 6.0 : 5.0) + 1
        return CGSize(width: 12 + 8 + 6 + time + 4 + buttons * button + (buttons - 1) * 2 + 9 + 4, height: height)
    }

    /// Above the face when its middle is in the lower half, else below. The other side when that is off the room or over a guest.
    /// Always inside the room.
    static func pill(_ size: CGSize, face: CGRect, guests: [CGRect], in room: CGRect) -> CGRect {
        let up = face.midY < room.midY
        func at(_ above: Bool) -> CGRect {
            let x = min(max(face.midX - size.width / 2, room.minX), room.maxX - size.width)
            return CGRect(x: x, y: above ? face.maxY + gap : face.minY - gap - size.height, width: size.width, height: size.height)
        }
        func free(_ r: CGRect) -> Bool { !guests.contains { $0.intersects(r) } }
        let tries = [at(up), at(!up)]
        if let one = tries.first(where: { $0.minY >= room.minY && $0.maxY <= room.maxY && free($0) }) { return one }
        let kept = tries.map { SnippetPlaces.kept($0, in: room) }
        return kept.first(where: free) ?? kept[0]
    }

    /// The pen's strip: on the far side of the pill from your face, and never over the pill.
    static func strip(pill: CGRect, face: CGRect, in room: CGRect) -> CGRect {
        drop(strip, pill: pill, above: above(pill, face: face), face: face, in: room)
    }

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
            Text(SnippetPlaces.clock(Double(seconds))).font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(paused ? .orange : .white)
                .lineLimit(1).minimumScaleFactor(0.8)
        }
        // In the middle of the room an hour needs, so the pill never changes size and a short time leaves no hole.
        .frame(width: 8 + 6 + PillPlaces.time)
        .onReceive(clock.$time.map { Int($0) }.removeDuplicates()) { seconds = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(paused ? "Paused" : "Recording").accessibilityValue(SnippetPlaces.clock(Double(seconds)))
    }
}

struct PresentPill: View {
    /// The window is gone and the take has not begun: there is no time yet, and nothing to press.
    var starting = false
    var paused = false
    /// There is a chat: a stream is on.
    var chat = false
    /// Messages nobody has read.
    var new = 0
    var open = PillOpen.none
    /// The pen is on.
    var pen = false
    var model: PresentModel?
    let clock: ClockModel

    var body: some View {
        HStack(spacing: 0) {
            Group {
                if starting {
                    Text("Starting").font(.system(size: 13, weight: .semibold)).frame(width: 8 + 6 + PillPlaces.time)
                } else {
                    PillTime(clock: clock, paused: paused)
                }
            }
            .padding(.leading, 12).padding(.trailing, 4)
            HStack(spacing: 2) {
                button(paused ? "play.fill" : "pause.fill", paused ? "Go on recording" : "Pause", tint: paused ? .orange : nil) { model?.togglePause() }
                button("stop.fill", "Stop and save", tint: Color(hex: 0xff6b81)) { model?.stop() }
                button("trash", "Cancel Recording", says: "Cancel. The recording goes to the Trash, and you can put it back.") { model?.cancel() }
                penButton
                if chat {
                    button(open == .chat ? "bubble.left.fill" : "bubble.left", open == .chat ? "Hide Chat" : "Show Chat", on: open == .chat) { model?.showChat(open != .chat) }
                        .overlay(alignment: .topTrailing) { badge }
                        .accessibilityValue(new == 0 ? "" : new == 1 ? "1 new message" : "\(new) new messages")
                }
            }
            Rectangle().fill(.white.opacity(0.2)).frame(width: 1, height: 16).padding(.horizontal, 4)
            button(PresenterModeButton.icon, "Turn Off Presenter Mode", says: SnippetMenu.hasKey ? "Turn Off Presenter Mode (\(SnippetKey.presenter.shown))" : nil, on: true) { model?.back() }
                .padding(.trailing, 2)
            button(open == .all ? "chevron.up" : "chevron.down", open == .all ? "Hide Controls" : "Show Controls", on: open == .all) { model?.toggleControls() }
        }
        .padding(.trailing, 4)
        .disabled(starting)
        .frame(width: PillPlaces.size(chat: chat).width, height: PillPlaces.height, alignment: .leading)
        .foregroundStyle(.white)
        .icy(PillPlaces.height / 2)
        .environment(\.colorScheme, .dark)
        // The pen's dot is for drawing: here it is the arrow.
        .onHover { if $0, pen { model?.pen.unpoint() } }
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

    @ViewBuilder private var badge: some View {
        if new > 0 {
            Text(new > 99 ? "99+" : "\(new)").font(.system(size: 9, weight: .bold)).monospacedDigit().foregroundStyle(.white).fixedSize()
                .padding(.horizontal, 3).frame(minWidth: 13, minHeight: 13).background(Kit.stop, in: Capsule())
                .offset(x: 3, y: -1).allowsHitTesting(false).accessibilityHidden(true)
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
