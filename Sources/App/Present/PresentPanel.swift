import AppKit
import Call
import Combine
import Document
import SwiftUI

// The panel that is on your monitor while you stream: the time, pause and stop, who is there, the link, the shape of the faces and the screens.
// It is two windows of OpenCam's, so it is in no recording: the dark glass, which every click goes through, and over it the column of buttons.

/// What the panel shows, at one moment.
struct PanelState: Equatable {
    struct Person: Equatable, Identifiable {
        let id: String
        var name: String
        var picture: NSImage?
    }
    struct Waiting: Equatable, Identifiable {
        var knock: CallKnock
        var picture: NSImage?
        var letting = false
        var id: String { knock.id }
    }
    struct Screen: Equatable, Identifiable {
        var monitor: Monitor
        var on = false
        /// On its way into the take.
        var adding = false
        /// It can't be switched now: the only one that is on, or another is on its way.
        var fixed = false
        var id: CGDirectDisplayID { monitor.id }
    }
    /// At the right of the monitor, else at the left.
    var right = true
    var paused = false
    var people: [Person] = []
    var waiting: [Waiting] = []
    /// The link was just copied, or a mail with it was just opened.
    var copied = false, mailed = false
    var mailOpen = false
    /// Why the mail wasn't made.
    var mailNote: String?
    /// nil: no face floats over a screen, so there is no shape to pick.
    var faces: FaceShape?
    var screens: [Screen] = []
}

/// Only sums, so they are tested without a screen.
enum PanelPlaces {
    /// The glass, and the column of buttons on it at the side of the monitor's edge. What is between fades out.
    static let width = 272.0, column = 224.0
    /// What is in the column: how wide, and how far from the monitor's edge.
    static let content = 206.0, margin = 18.0
    static let row = 28.0, top = 30.0, bottom = 24.0, between = 16.0, label = 22.0, note = 36.0
    static let pillSize = CGSize(width: 190, height: 34)

    /// The time and Hide, Pause and Stop. They never scroll away.
    static let head = top + row + 8 + row

    /// The list under them, as high as the view makes it.
    static func list(_ s: PanelState) -> Double {
        var h = between + label + row * Double(1 + s.people.count) + (row * 2 + 6) * Double(s.waiting.count)
        h += between + label + row
        if s.mailOpen { h += 6 + row }
        if s.mailNote != nil { h += note }
        if s.faces != nil { h += between + label + row }
        if !s.screens.isEmpty { h += between + label + row * Double(s.screens.count) }
        return h
    }

    static func height(_ s: PanelState) -> Double { head + list(s) }

    private static func strip(_ wide: Double, _ high: Double, in room: CGRect, right: Bool) -> CGRect {
        CGRect(x: right ? room.maxX - wide : room.minX, y: room.maxY - high, width: wide, height: high)
    }

    static func glass(in room: CGRect, right: Bool) -> CGRect { strip(width, room.height, in: room, right: right) }

    /// Where the buttons are, from the top. A long list stops above the bottom and scrolls.
    static func buttons(_ height: Double, in room: CGRect, right: Bool) -> CGRect {
        strip(column, min(height, room.height - bottom), in: room, right: right)
    }

    /// The right, unless a face lies over the buttons there and none over those at the left.
    static func right(height: Double, faces: [CGRect], in room: CGRect) -> Bool {
        func covered(_ right: Bool) -> Bool { faces.contains { $0.intersects(buttons(height, in: room, right: right)) } }
        return !covered(true) || covered(false)
    }

    /// The monitor beside the column, for the chat and the card at the door.
    static func beside(_ room: CGRect, right: Bool) -> CGRect {
        CGRect(x: right ? room.minX : room.minX + column, y: room.minY, width: room.width - column, height: room.height)
    }

    /// Hidden, in the top corner of the same side.
    static func pill(in room: CGRect, right: Bool) -> CGRect {
        strip(pillSize.width, pillSize.height, in: room.insetBy(dx: 8, dy: 8), right: right)
    }

    /// What was typed, cut at commas and spaces. `bad`: the first piece that isn't an address, and then none is used.
    static func addresses(_ text: String) -> (good: [String], bad: String?) {
        var good: [String] = []
        for part in text.split(whereSeparator: { $0 == "," || $0 == ";" || $0.isWhitespace }) {
            guard let one = GuestEmail.clean(String(part)) else { return ([], String(part)) }
            if !good.contains(one) { good.append(one) }
        }
        return (good, nil)
    }
}

extension PresentModel {
    var streaming: Bool { isStreaming() || inStream() }
    /// Hidden or shown is remembered for one stream. "": presenting alone.
    var panelStream: String { streaming ? streamName() : "" }
    private var picked: Bool? { panelPick.flatMap { $0.stream == panelStream ? $0.shown : nil } }
    /// It comes up by itself in a stream. Presenting alone it is off until it is asked for.
    var panelUp: Bool { isOn && picked ?? streaming }
    /// It was hidden: the small pill with the time.
    var pillUp: Bool { isOn && picked == false }

    func showPanel(_ on: Bool) {
        guard isOn else { return }
        panelPick = (panelStream, on)
        if !on { closeMail() }
        windows.sync()
    }

    private var onMonitor: [CGRect] { (showsFace ? [circle] : []) + (hasGuest ? row.circles : []) }

    /// Which side it is on: looked at when it comes up, when the monitor or the faces change, and when a drag ends. Never during one.
    func placePanel() {
        for one in knocks() { if let picture = knockPictures()[one.id] { panelPictures[one.id] = picture } }
        guard panelUp || pillUp, let monitor else { panelKey = nil; return }
        let key = "\(monitor)|\(guestIDs.count)|\(showsFace)|\(faceShape)|\(faceSize)"
        guard key != panelKey, !windows.isDragging else { return }
        panelKey = key
        panelRight = PanelPlaces.right(height: PanelPlaces.height(panelState), faces: onMonitor, in: monitor.room)
    }

    var panelState: PanelState {
        var s = PanelState(right: panelRight, paused: isPaused, copied: panelCopied, mailed: mailSent, mailOpen: mailOpen, mailNote: mailNote)
        s.people = people().map { .init(id: $0.id, name: $0.name.isEmpty ? "Your guest" : $0.name, picture: panelPictures[$0.id]) }
        let letting = app.rooms.letting
        s.waiting = knocks().map { .init(knock: $0, picture: knockPictures()[$0.id], letting: letting[$0.id] != nil) }
        if app.scene.scene.floats, showsFace || hasGuest { s.faces = faceShape }
        s.screens = there().map { one in
            let on = monitors.contains { $0.id == one.id }
            return .init(monitor: one, on: on, adding: adding == one.id, fixed: adding != nil || on && monitors.count == 1)
        }
        return s
    }

    /// Where the glass is, on the screen. nil: there is no panel.
    var panelRect: CGRect? { panelUp ? monitor.map { PanelPlaces.glass(in: $0.room, right: panelRight) } : nil }
    var pillRect: CGRect? { pillUp ? monitor.map { PanelPlaces.pill(in: $0.room, right: panelRight) } : nil }
    /// The monitor without the panel's buttons.
    var besidePanel: CGRect { monitor.map { panelUp ? PanelPlaces.beside($0.room, right: panelRight) : $0.room } ?? .zero }

    // MARK: Invite

    /// The panel says Copied itself, so no card says it too.
    func copyFromPanel() {
        panelCopied = true
        invite()
        if case .cant? = door { panelCopied = false }
        windows.sync()
    }

    func openMailField() {
        mailOpen.toggle()
        mailNote = nil
        if !mailOpen { closeMail() }
        windows.sync()
    }

    func closeMail() {
        (mailOpen, mailNote, mailText) = (false, nil, "")
        windows.releasePanel()
    }

    /// One mail with the stream's link to all of them, in your mail app. You send it.
    func sendMail() {
        let (good, bad) = PanelPlaces.addresses(mailText)
        mailNote = nil
        if let bad {
            mailNote = "\"\(SnippetPlaces.short(bad, 24))\" isn't an email address."
            return windows.sync()
        }
        guard !good.isEmpty else { return }
        // Presenting alone, the stream is opened first. Nothing is copied.
        if !isStreaming() {
            quietOpening = true
            guard openStreamQuietly() else { quietOpening = false; return mailFailed("The stream could not be opened.") }
        }
        app.problem = nil
        guard mailLink(good) else { return mailFailed("No mail app opened. Copy the link instead.") }
        closeMail()
        mailSent = true
        windows.sync()
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(self?.noticeFor ?? 0))
            guard let self else { return }
            mailSent = false
            windows.sync()
        }
    }

    private func mailFailed(_ otherwise: String) {
        mailNote = app.problem ?? otherwise
        windows.sync()
    }
}

// MARK: The view

struct PresentPanel: View {
    let state: PanelState
    /// nil in a picture.
    var model: PresentModel?
    let clock: ClockModel
    /// The list is longer than the room there is.
    var scrolls = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.frame(height: PanelPlaces.row)
            transport.frame(height: PanelPlaces.row).padding(.top, 8)
            // A list that goes on below fades out there, so it is seen to scroll.
            if scrolls {
                ScrollView { list.padding(.bottom, PanelPlaces.bottom) }.scrollIndicators(.never).scrollBounceBehavior(.basedOnSize)
                    .mask { VStack(spacing: 0) { Color.black; LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: PanelPlaces.bottom) } }
            } else { list }
        }
        .frame(width: PanelPlaces.content, alignment: .leading)
        .padding(.top, PanelPlaces.top)
        .padding(state.right ? .trailing : .leading, PanelPlaces.margin)
        .frame(width: PanelPlaces.column, alignment: state.right ? .trailing : .leading)
        .frame(maxHeight: .infinity, alignment: .top)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .focusEffectDisabled()
    }

    private var header: some View {
        HStack(spacing: 7) {
            PanelTime(clock: clock, paused: state.paused)
            Spacer(minLength: 0)
            Button("Hide") { model?.showPanel(false) }.buttonStyle(.pill).focusable(false)
                .help("Hide the panel. The time stays in the corner.").accessibilityLabel("Hide Panel")
        }
    }

    private var transport: some View {
        HStack(spacing: 8) {
            Button { model?.togglePause() } label: { Label(state.paused ? "Go on" : "Pause", systemImage: state.paused ? "play.fill" : "pause.fill") }
                .buttonStyle(.pill).focusable(false)
            Button { model?.stop() } label: { Label("Stop", systemImage: "stop.fill") }
                .buttonStyle(.pill(tint: Color(hex: 0xd9435b))).focusable(false).accessibilityLabel("Stop and Save")
            Button { model?.cancel() } label: { Image(systemName: "trash").font(.system(size: 12)) }
                .buttonStyle(.round(28)).focusable(false).help("Cancel. The recording goes to the Trash, and you can put it back.").accessibilityLabel("Cancel Recording")
        }
        .labelStyle(.titleAndIcon)
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            section("People")
            person("You", nil)
            ForEach(state.people) { one in
                HStack(spacing: 0) {
                    person(one.name, one.picture)
                    Spacer(minLength: 4)
                    Menu {
                        Button("Take Out of the Stream", role: .destructive) { model?.removePerson(one.id) }
                    } label: {
                        Image(systemName: "ellipsis").font(.system(size: 12, weight: .bold)).frame(width: 28, height: 24).contentShape(Rectangle())
                    }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().focusable(false)
                    .accessibilityLabel("More for \(one.name)")
                }
                .frame(height: PanelPlaces.row)
            }
            ForEach(state.waiting) { waiting($0) }

            section("Invite")
            HStack(spacing: 8) {
                Button { model?.copyFromPanel() } label: { Label(state.copied ? "Copied" : "Copy link", systemImage: state.copied ? "checkmark" : "link") }
                    .buttonStyle(.pill).focusable(false)
                Button { model?.openMailField() } label: { Label(state.mailed ? "Mail ready" : "Email it", systemImage: state.mailed ? "checkmark" : "envelope") }
                    .buttonStyle(.pill(on: state.mailOpen)).focusable(false)
                    .help("Opens your mail app on the screen that is being recorded.")
            }
            .labelStyle(.titleAndIcon).frame(height: PanelPlaces.row)
            if state.mailOpen { mail.padding(.top, 6) }
            if let note = state.mailNote {
                Text(note).font(.system(size: 11.5)).foregroundStyle(Color(hex: 0xffb4bd)).lineLimit(2)
                    .frame(width: PanelPlaces.content, height: PanelPlaces.note - 4, alignment: .topLeading).padding(.top, 4)
            }

            if let shape = state.faces {
                section("Faces")
                HStack(spacing: 6) {
                    ForEach(FaceShape.allCases) { one in
                        Button(one.label) { model?.faceShape = one }.buttonStyle(PillStyle(main: one == shape)).focusable(false)
                            .accessibilityLabel("Faces: \(one.label)").accessibilityAddTraits(one == shape ? .isSelected : [])
                    }
                }
                .frame(height: PanelPlaces.row)
            }

            if !state.screens.isEmpty {
                section("Screens")
                ForEach(state.screens) { screen($0) }
            }
        }
        .frame(width: PanelPlaces.content, alignment: .leading)
    }

    private func section(_ name: String) -> some View {
        Text(name).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.72))
            .frame(height: PanelPlaces.label, alignment: .top).padding(.top, PanelPlaces.between).accessibilityAddTraits(.isHeader)
    }

    private func person(_ name: String, _ picture: NSImage?) -> some View {
        HStack(spacing: 8) {
            Group {
                if let picture {
                    Image(nsImage: picture).resizable().scaledToFill()
                } else {
                    Text(String(name.prefix(1)).uppercased()).font(.system(size: 11, weight: .semibold)).frame(maxWidth: .infinity, maxHeight: .infinity).background(Kit.on)
                }
            }
            .frame(width: 22, height: 22).clipShape(Circle()).accessibilityHidden(true)
            Text(name).font(.system(size: 13)).lineLimit(1)
        }
        .frame(height: PanelPlaces.row)
    }

    private func waiting(_ one: PanelState.Waiting) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 0) {
                person(one.knock.name, one.picture)
                Spacer(minLength: 4)
                Text("waiting").font(.system(size: 11)).foregroundStyle(.white.opacity(0.64))
            }
            HStack(spacing: 8) {
                Button(one.letting ? "Letting in" : "Let in") { model?.app.rooms.letIn(one.knock.id, visit: one.knock.visit) }
                    .buttonStyle(.pillMain).disabled(one.letting).focusable(false).accessibilityLabel("Let \(one.knock.name) in")
                Button("Not now") { model?.app.rooms.deny(one.knock.id) }.buttonStyle(.pill).focusable(false)
                    .accessibilityLabel("Not now, \(one.knock.name)")
            }
            .padding(.leading, 30).frame(height: PanelPlaces.row)
        }
    }

    private var mail: some View {
        HStack(spacing: 6) {
            PanelMail(model: model)
                .frame(height: 18).padding(.horizontal, 9).frame(height: PanelPlaces.row)
                .background(.white.opacity(0.12), in: Capsule()).overlay(Capsule().strokeBorder(Kit.line).allowsHitTesting(false))
            Button { model?.sendMail() } label: { Image(systemName: "paperplane.fill").font(.system(size: 11)) }
                .buttonStyle(.round).focusable(false).help("Opens a ready mail. You send it.").accessibilityLabel("Make the mail")
        }
        .frame(height: PanelPlaces.row)
    }

    private func screen(_ one: PanelState.Screen) -> some View {
        Button { model?.turn(one.monitor, on: !one.on) } label: {
            HStack(spacing: 8) {
                Image(systemName: one.on ? "checkmark.circle.fill" : "circle").font(.system(size: 15)).foregroundStyle(.white.opacity(one.on ? 1 : 0.6)).frame(width: 22)
                Text(one.monitor.name).font(.system(size: 13)).foregroundStyle(.white.opacity(one.on ? 1 : 0.8)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                if one.adding { Text("adding").font(.system(size: 11)).foregroundStyle(.white.opacity(0.64)) }
            }
            .frame(height: PanelPlaces.row).contentShape(Rectangle())
        }
        .buttonStyle(BareStyle()).focusable(false).disabled(one.fixed)
        .help(one.on ? one.fixed ? "The last screen stays on." : "Take this screen out of the video." : "Add this screen to the video.")
        .accessibilityLabel("Screen \(one.monitor.name)").accessibilityValue(one.on ? "On" : "Off")
    }
}

/// A row as it is, also when it can't be switched: a screen that is on must not look off.
private struct BareStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label.opacity(configuration.isPressed ? 0.7 : 1) }
}

/// A red dot and the time, orange while paused. Only this is drawn again as the time goes.
struct PanelTime: View {
    let clock: ClockModel
    var paused = false
    @State private var seconds: Int

    init(clock: ClockModel, paused: Bool = false) {
        (self.clock, self.paused) = (clock, paused)
        _seconds = State(initialValue: Int(clock.time))
    }

    var body: some View {
        HStack(spacing: 7) {
            Circle().fill(paused ? Color.orange : Color(hex: 0xff5d6c)).frame(width: 9, height: 9)
            Text(SnippetPlaces.clock(Double(seconds))).font(.system(size: 14, weight: .semibold)).monospacedDigit().foregroundStyle(paused ? .orange : .white).fixedSize()
        }
        .onReceive(clock.$time.map { Int($0) }.removeDuplicates()) { seconds = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(paused ? "Paused" : "Recording").accessibilityValue(SnippetPlaces.clock(Double(seconds)))
    }
}

/// What the panel leaves when it is hidden: the time, and how many wait. A click brings it back.
struct PresentPill: View {
    let waiting: Int
    let paused: Bool
    let right: Bool
    var model: PresentModel?
    let clock: ClockModel

    var body: some View {
        Button { model?.showPanel(true) } label: {
            HStack(spacing: 8) {
                PanelTime(clock: clock, paused: paused)
                if waiting > 0 { Text("\(waiting) waiting").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.black).padding(.horizontal, 7).frame(height: 18).background(.white, in: Capsule()) }
            }
            .padding(.horizontal, 12).frame(height: 30)
            .background(.black.opacity(0.82), in: Capsule()).overlay(Capsule().strokeBorder(Kit.line))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain).focusable(false).help("Show the panel")
        .accessibilityLabel("Show Panel").accessibilityValue(waiting > 0 ? "\(waiting) waiting" : "")
        .frame(width: PanelPlaces.pillSize.width, height: PanelPlaces.pillSize.height, alignment: right ? .trailing : .leading)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }
}

/// The line for addresses, which is AppKit's so it takes keys only while it is typed in.
struct PanelMail: NSViewRepresentable {
    var model: PresentModel?

    func makeCoordinator() -> Typing { Typing(model) }

    func makeNSView(context: Context) -> ChatField {
        let field = ChatField("Email addresses")
        field.font = .systemFont(ofSize: 12.5)
        field.lineBreakMode = .byTruncatingHead
        field.delegate = context.coordinator
        field.onClick = { [weak field] in
            if let field { (field.window?.contentView as? PanelContent)?.takeKeys(field) }
        }
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateNSView(_ field: ChatField, context: Context) {
        if field.currentEditor() == nil, let text = model?.mailText, field.stringValue != text { field.stringValue = text }
    }

    @MainActor final class Typing: NSObject, NSTextFieldDelegate {
        private weak var model: PresentModel?
        init(_ model: PresentModel?) { self.model = model }

        func controlTextDidChange(_ note: Notification) {
            if let field = note.object as? NSTextField { model?.mailText = field.stringValue }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            switch command {
            case #selector(NSResponder.cancelOperation(_:)): model?.windows.releasePanel()
            case #selector(NSResponder.insertNewline(_:)):
                model?.mailText = textView.string
                model?.sendMail()
            default: return false
            }
            return true
        }
    }
}

/// The column of buttons in its window. It takes keys only after a click in the email line, and gives them back on Esc, when the line goes,
/// and with a click elsewhere. While it has them, none of them reaches the take.
final class PanelContent: NSView {
    let host: SnippetHost<PresentPanel>
    private weak var field: NSTextField?
    private var watching: AnyCancellable?

    init(_ view: PresentPanel) {
        host = SnippetHost(rootView: view)
        super.init(frame: CGRect(x: 0, y: 0, width: PanelPlaces.column, height: PanelPlaces.head))
        host.sizingOptions = []
        host.frame = bounds
        host.autoresizingMask = [.width, .height]
        addSubview(host)
        watching = NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification).sink { [weak self] note in
            MainActor.assumeIsolated { if let self, note.object as? NSWindow === self.window { self.release() } }
        }
    }

    required init?(coder: NSCoder) { nil }

    private var panel: SnippetPanel? { window as? SnippetPanel }
    var takesKeys: Bool { panel?.takesKeys == true }

    /// After a click in the line, and never by itself.
    func takeKeys(_ field: NSTextField) {
        guard let panel else { return }
        self.field = field
        panel.takesKeys = true
        if !SnippetWindows.isOff { panel.makeKey() }
        panel.makeFirstResponder(field)
    }

    /// Back to the app you were in, which stayed in front all along.
    func release() {
        guard let panel, panel.takesKeys else { return }
        panel.takesKeys = false
        panel.makeFirstResponder(nil)
        guard !SnippetWindows.isOff, panel.isKeyWindow else { return }
        // A window that stays up keeps the keys, so it goes and comes back.
        panel.orderOut(nil)
        panel.orderFrontRegardless()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard takesKeys, event.modifierFlags.contains(.command) else { return super.performKeyEquivalent(with: event) }
        ChatField.edit(field, event)
        return true
    }
}

/// The dark glass under the buttons: what is behind is blurred and black, and it fades into the screen at every edge that isn't the monitor's.
/// No click stops at it.
final class PanelGlass: NSView {
    private let blur = NSVisualEffectView(), shade = NSImageView()
    var right = true { didSet { if right != oldValue { paint() } } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        blur.material = .hudWindow
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.appearance = NSAppearance(named: .vibrantDark)
        shade.imageScaling = .scaleAxesIndependently
        addSubview(blur)
        addSubview(shade)
        paint()
    }

    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        blur.frame = bounds
        shade.frame = bounds
    }

    private func paint() {
        let see = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency || NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        blur.maskImage = Self.mask(right: right, strength: 1)
        shade.image = Self.mask(right: right, strength: see ? 0.97 : 0.86)
    }

    /// Black that is `strength` at the monitor's edge and nothing toward its middle, at the top and at the bottom. It stretches to any height.
    static func mask(right: Bool, strength: Double) -> NSImage {
        let fade = 32.0, width = PanelPlaces.width
        // How strong from the inner edge on, as a part of the width.
        let across: [(at: Double, a: Double)] = [(0, 0), (0.05, 0.1), (0.11, 0.42), (0.18, 0.82), (0.3, 0.95), (1, 1)]
        let down: [(at: Double, a: Double)] = [(0, 0), (0.25, 0.14), (0.5, 0.45), (0.75, 0.82), (1, 1)]
        func curve(_ stops: [(at: Double, a: Double)], _ v: Double) -> Double {
            guard let next = stops.firstIndex(where: { $0.at >= v }), next > 0 else { return v <= 0 ? stops[0].a : stops[stops.count - 1].a }
            let a = stops[next - 1], b = stops[next]
            return a.a + (b.a - a.a) * (v - a.at) / (b.at - a.at)
        }
        let w = Int(width), h = Int(fade) * 2 + 2
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        for y in 0..<h {
            let end = min(Double(y) + 0.5, Double(h - y) - 0.5)
            for x in 0..<w {
                let from = right ? Double(x) + 0.5 : width - Double(x) - 0.5
                bytes[(y * w + x) * 4 + 3] = UInt8((curve(across, from / width) * curve(down, min(1, end / fade)) * strength * 255).rounded())
            }
        }
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let drawn = bytes.withUnsafeMutableBytes { CGContext(data: $0.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage() }
        let image = drawn.map { NSImage(cgImage: $0, size: CGSize(width: w, height: h)) } ?? NSImage()
        image.capInsets = NSEdgeInsets(top: fade, left: 0, bottom: fade, right: 0)
        image.resizingMode = .stretch
        return image
    }
}
