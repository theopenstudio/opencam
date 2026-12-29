import AppKit
import SwiftUI

/// The buttons that show what they will do, in a small moving picture.
enum ShowKind: String, CaseIterable {
    case camera, mic, screen, record, present, stream

    var name: String {
        switch self {
        case .camera: "Camera"
        case .mic: "Mic"
        case .screen: "Add screen"
        case .record: "Record"
        case .present: "Presenter mode"
        case .stream: "Open a room"
        }
    }
    var line: String { HelpCatalog.shown[self] ?? "" }
    /// Its entry in the How to card.
    var entry: String {
        switch self {
        case .camera, .mic: "Camera, mic and format"
        case .screen: "Add screen"
        case .record: "Record"
        case .present: "Presenter mode"
        case .stream: "Open a room"
        }
    }
    /// One loop.
    var seconds: Double { self == .stream ? 6 : 5 }
    /// The moment that says the most, for Reduce Motion.
    var still: Double { self == .mic ? 0.4 : 0.82 }
}

/// The card under the mouse. It comes about half a second after the mouse rests and goes at once when it leaves,
/// on a click, a key or a scroll, or when the window stops being in front. Nothing runs while no card is shown.
@MainActor
final class HowToShow {
    static let shared = HowToShow()
    var delay = 0.5
    private(set) var shown: ShowKind?
    var isWaiting: Bool { wait != nil }
    var isWatching: Bool { events != nil }
    /// The window of the button is the one in front. A test puts its own here.
    var inFront: (NSView?) -> Bool = { $0?.window?.isKeyWindow == true && NSApp.isActive }

    private var over: ShowKind?
    /// Something was pressed: nothing more until the mouse left.
    private var done = false
    private var wait: Task<Void, Never>?
    private var events: Any?
    private var watching: [NSObjectProtocol] = []
    private var panel: SnippetPanel?

    /// The mouse is on the button, and moved. Each move starts the wait again.
    func rest(_ kind: ShowKind, at anchor: @escaping () -> NSView?) {
        if over != kind {
            hide()
            (over, done) = (kind, false)
        }
        guard !done, shown == nil else { return }
        watch()
        wait?.cancel()
        wait = Task { [weak self] in
            try? await Task.sleep(for: .seconds(self?.delay ?? 0))
            if !Task.isCancelled { self?.show(kind, by: anchor()) }
        }
    }

    func leave(_ kind: ShowKind) {
        guard over == kind else { return }
        hide()
        (over, done) = (nil, false)
    }

    /// A click, a key, a scroll, or another window.
    func dismiss() {
        hide()
        done = over != nil
    }

    private func show(_ kind: ShowKind, by view: NSView?) {
        wait = nil
        guard over == kind, inFront(view) else { return dismiss() }
        shown = kind
        guard !SnippetWindows.isOff, let view, let window = view.window, let screen = window.screen else { return }
        let card = NSHostingView(rootView: ShowCard(kind: kind))
        let new = SnippetPanel(card, level: .popUpMenu)
        new.ignoresMouseEvents = true
        new.hasShadow = true
        let button = window.convertToScreen(view.convert(view.bounds, to: nil))
        new.setFrameOrigin(Self.place(card.fittingSize, by: button, on: screen.visibleFrame))
        new.orderFront(nil)
        panel = new
    }

    /// Under the button, above it when there is no room, and always on the screen. Counted from the bottom left.
    nonisolated static func place(_ card: CGSize, by button: CGRect, on screen: CGRect) -> CGPoint {
        let gap = 8.0, room = screen.insetBy(dx: gap, dy: gap)
        let x = min(max(button.midX - card.width / 2, room.minX), max(room.minX, room.maxX - card.width))
        let under = button.minY - gap - card.height
        let y = under >= room.minY ? under : min(button.maxY + gap, room.maxY - card.height)
        return CGPoint(x: x, y: y)
    }

    private func watch() {
        guard events == nil else { return }
        events = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown, .scrollWheel]) { [weak self] event in
            MainActor.assumeIsolated { self?.dismiss() }
            return event
        }
        watching = [NSWindow.didResignKeyNotification, NSApplication.didResignActiveNotification, NSMenu.didBeginTrackingNotification].map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.dismiss() }
            }
        }
    }

    private func hide() {
        wait?.cancel()
        wait = nil
        shown = nil
        panel?.orderOut(nil)
        // Its animation ends with it.
        panel?.contentView = nil
        panel = nil
        if let events { NSEvent.removeMonitor(events) }
        events = nil
        watching.forEach(NotificationCenter.default.removeObserver)
        watching = []
    }
}

/// Where the button is, on the screen.
private struct ShowAnchor: NSViewRepresentable {
    final class Box { weak var view: NSView? }
    final class Spot: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
    let box: Box

    func makeNSView(context: Context) -> Spot {
        let view = Spot()
        box.view = view
        return view
    }

    func updateNSView(_ view: Spot, context: Context) { box.view = view }
}

private struct ShowsHow: ViewModifier {
    let kind: ShowKind
    @State private var box = ShowAnchor.Box()

    func body(content: Content) -> some View {
        content
            .background { ShowAnchor(box: box).accessibilityHidden(true) }
            .onContinuousHover { phase in
                if case .active = phase { HowToShow.shared.rest(kind) { [box] in box.view } } else { HowToShow.shared.leave(kind) }
            }
            .onDisappear { HowToShow.shared.leave(kind) }
            // VoiceOver reads the words the button had.
            .accessibilityHint(HelpCatalog.tip(kind.entry))
    }
}

extension View {
    /// A moving picture of what the button does. Use it with `.howTo(..., nativeTooltip: false)`, which keeps the ? key.
    @ViewBuilder func showsHow(_ kind: ShowKind?) -> some View {
        if let kind { modifier(ShowsHow(kind: kind)) } else { self }
    }
}

// MARK: The card

struct ShowCard: View {
    let kind: ShowKind
    /// One moment of the loop, for pictures. nil: it moves.
    var moment: Double?
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var began = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            picture.frame(width: ShowPicture.size.width, height: ShowPicture.size.height)
                .clipShape(RoundedRectangle(cornerRadius: Kit.Corner.small, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(kind.name).font(.kit(.title))
                Text(kind.line).font(.kit(.small)).foregroundStyle(.quiet).lineSpacing(1).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 2).padding(.bottom, 2)
        }
        .padding(10).frame(width: 260, alignment: .leading)
        .foregroundStyle(.white)
        .background(Color(hex: 0x0b0f14), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.2)))
    }

    @ViewBuilder private var picture: some View {
        if let moment = moment ?? (still ? kind.still : nil) {
            ShowPicture(kind: kind, t: moment)
        } else {
            TimelineView(.animation(minimumInterval: 1 / 30)) { time in
                ShowPicture(kind: kind, t: (time.date.timeIntervalSince(began) / kind.seconds).truncatingRemainder(dividingBy: 1))
            }
        }
    }
}

/// Drawn from the time alone, from 0 to 1, so any moment of it can be drawn. Drawn people, no photos.
struct ShowPicture: View {
    let kind: ShowKind
    let t: Double
    static let size = CGSize(width: 240, height: 138)

    /// 0 before `from`, 1 after `to`, soft in between.
    static func ease(_ t: Double, _ from: Double, _ to: Double) -> Double {
        let x = min(max((t - from) / (to - from), 0), 1)
        return x * x * (3 - 2 * x)
    }

    /// Comes between these two, and goes again at the end of the loop, so it starts over without a jump.
    private func on(_ from: Double, _ to: Double) -> Double { Self.ease(t, from, to) * (1 - Self.ease(t, 0.92, 1)) }

    var body: some View {
        ZStack {
            switch kind {
            case .stream: stream
            case .present: present
            case .record: record
            case .screen: screen
            case .camera: camera
            case .mic: mic
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Color(hex: 0x232a35))
    }

    private var stream: some View {
        let gone = on(0.16, 0.36), link = on(0.42, 0.52), friend = on(0.62, 0.76)
        return ZStack {
            page
            window("Open a room").scaleEffect(1 - 0.5 * gone).offset(x: 62 * gone, y: 30 * gone).opacity(1 - gone)
            face(.me, 46).position(x: 208, y: 104).opacity(Self.ease(gone, 0.4, 1))
            face(.friend, 46).position(x: 156 - 14 * (1 - friend), y: 104).opacity(friend)
            pill("Link copied", "link").position(x: 120, y: 20).opacity(link)
        }
    }

    private var present: some View {
        let gone = on(0.16, 0.38), settled = on(0.38, 0.62)
        return ZStack {
            page
            window("Presenter mode").scaleEffect(1 - 0.3 * gone).opacity(1 - gone)
            face(.me, 50).position(x: 120 + 86 * settled, y: 70 + 34 * settled).opacity(Self.ease(gone, 0.3, 1))
        }
    }

    private var record: some View {
        let going = on(0.18, 0.24)
        return ZStack {
            Person(who: .me)
            HStack(spacing: 6) {
                Circle().fill(Kit.red).frame(width: 9, height: 9)
                Text("0:0\(min(5, max(0, Int((t - 0.18) * kind.seconds) + 1)))").font(.system(size: 12, weight: .semibold)).monospacedDigit()
            }
            .padding(.horizontal, 9).frame(height: 22).background(.black.opacity(0.6), in: Capsule())
            .position(x: 40, y: 20).opacity(going)
        }
    }

    private var screen: some View {
        let come = on(0.2, 0.52)
        let side = CGSize(width: 240 - 186 * come, height: 138 - 90 * come)
        return ZStack {
            page.offset(x: -40 * (1 - come)).opacity(Self.ease(come, 0, 0.5))
            Person(who: .me).frame(width: side.width, height: side.height)
                .clipShape(RoundedRectangle(cornerRadius: 9 * come, style: .continuous))
                .position(x: 120 + 87 * come, y: 69 + 37 * come)
        }
    }

    private var camera: some View {
        let lit = on(0.24, 0.46)
        return ZStack {
            Color.black
            Image(systemName: "video").font(.system(size: 26, weight: .light)).foregroundStyle(.white.opacity(0.6)).opacity(1 - lit)
            Person(who: .me).opacity(lit)
            Circle().fill(Kit.green).frame(width: 7, height: 7).position(x: 226, y: 14).opacity(lit)
        }
    }

    private var mic: some View {
        // Two slow waves over each other, a voice that rises and falls.
        let turn = t * 2 * Double.pi
        return HStack(spacing: 18) {
            Image(systemName: "mic.fill").font(.system(size: 30))
            HStack(spacing: 5) {
                ForEach(0..<9, id: \.self) { i in
                    let wave = abs(sin(turn * 3 + Double(i) * 0.9)) * (0.6 + 0.4 * sin(turn * 2 + Double(i) * 0.5))
                    Capsule().fill(Kit.green).frame(width: 6, height: 10 + 54 * max(0, wave))
                }
            }
            .frame(height: 70)
        }
    }

    /// A light page: somebody's screen.
    private var page: some View {
        ZStack(alignment: .topLeading) {
            Color(hex: 0xe8edf3)
            VStack(alignment: .leading, spacing: 8) {
                bar(92, 8, 0x8b9bb0)
                bar(128, 4, 0xbcc7d6)
                bar(112, 4, 0xbcc7d6)
                bar(120, 4, 0xbcc7d6)
                RoundedRectangle(cornerRadius: 4).fill(Color(hex: 0xa9bdd4)).frame(width: 128, height: 42)
            }
            .padding(14)
        }
        .frame(width: 240, height: 138)
    }

    private func bar(_ width: Double, _ height: Double, _ color: UInt32) -> some View {
        Capsule().fill(Color(hex: color)).frame(width: width, height: height)
    }

    /// OpenCam's window, with the button that was pressed.
    private func window(_ button: String) -> some View {
        VStack(spacing: 7) {
            HStack(spacing: 3) {
                ForEach(0..<3, id: \.self) { _ in Circle().fill(.white.opacity(0.35)).frame(width: 5, height: 5) }
                Spacer()
            }
            Person(who: .me).frame(height: 54).clipShape(RoundedRectangle(cornerRadius: 6))
            Text(button).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(Color(hex: 0x1a1c22))
                .padding(.horizontal, 10).frame(height: 18).background(.white, in: Capsule())
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(8).frame(width: 140)
        .background(Color(hex: 0x2c3542), in: RoundedRectangle(cornerRadius: 10))
        .shadow(color: .black.opacity(0.35), radius: 8, y: 4)
    }

    private func face(_ who: Person.Who, _ side: Double) -> some View {
        Person(who: who).frame(width: side, height: side).clipShape(Circle())
            .overlay(Circle().strokeBorder(.white, lineWidth: 1.5)).shadow(color: .black.opacity(0.3), radius: 4, y: 2)
    }

    private func pill(_ words: String, _ icon: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
            Text(words)
        }
        .font(.system(size: 11, weight: .semibold)).padding(.horizontal, 10).frame(height: 22)
        .background(Color(hex: 0x0b0f14, opacity: 0.9), in: Capsule())
    }
}

/// A head and shoulders, filling what it is given.
private struct Person: View {
    enum Who { case me, friend }
    let who: Who

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height, mid = geo.size.width / 2
            let skin = Color(hex: who == .me ? 0xc6987a : 0x8f6246), shirt = Color(hex: who == .me ? 0x46627c : 0x52755f)
            ZStack {
                Color(hex: who == .me ? 0x6b7f94 : 0x87796a)
                Ellipse().fill(shirt).frame(width: h * 0.96, height: h * 0.7).position(x: mid, y: h * 1.02)
                Circle().fill(skin).frame(width: h * 0.42, height: h * 0.42).position(x: mid, y: h * 0.44)
            }
        }
    }
}
