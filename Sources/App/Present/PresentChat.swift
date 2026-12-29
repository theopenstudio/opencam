import AppKit
import Call
import Combine
import SwiftUI

// The chat you can see and write in while you present: one block of frosted glass over everything. It is a window of OpenCam's, so it is in no recording.

extension PresentModel {
    /// It comes with the first message of a stream, unless you hid it or asked for it in that stream.
    var chatUp: Bool {
        guard isOn, inStream() else { return false }
        if let chatPick, chatPick.stream == streamName() { return chatPick.shown }
        return app.call.chat.said
    }

    /// What waits for you while the chat is hidden.
    var chatNew: Int { inStream() && !chatUp ? app.call.chat.unread : 0 }

    func showChat(_ on: Bool) {
        guard isOn else { return }
        objectWillChange.send()
        chatPick = (streamName(), on)
        windows.sync()
    }

    func chatChanged() {
        objectWillChange.send()
        windows.sync()
    }

    /// Where the chat is: the place and size it was left at, on the monitor your face is on.
    var chatRect: CGRect {
        guard let monitor else { return .zero }
        let kept = UserDefaults.standard.array(forKey: "presentChatPlace") as? [Double]
        if let at = kept ?? chatStart, at.count == 4 { return ChatPlaces.rect(at, in: monitor.frame) }
        // Never on the panel's buttons.
        let start = ChatPlaces.start(in: besidePanel, face: circle, over: [circle] + (hasGuest ? row.circles : []))
        chatStart = ChatPlaces.parts(start, of: monitor.frame)
        return start
    }

    /// It was dragged or made another size.
    func chatMoved(to new: CGRect) {
        guard let monitor else { return }
        UserDefaults.standard.set(ChatPlaces.parts(ChatPlaces.kept(new, in: monitor.frame), of: monitor.frame), forKey: "presentChatPlace")
    }
}

/// Only sums, so they are tested without a screen.
enum ChatPlaces {
    static let least = CGSize(width: 220, height: 140), usual = CGSize(width: 320, height: 280)
    /// How much of the monitor it can take, each way.
    static let most = 0.6

    struct Edge: OptionSet, Hashable {
        let rawValue: Int
        static let left = Edge(rawValue: 1), right = Edge(rawValue: 2), top = Edge(rawValue: 4), bottom = Edge(rawValue: 8)
    }

    /// The edge or corner at a point, counted from the bottom left. Corners are easier to hit than edges.
    static func edge(at p: CGPoint, in size: CGSize) -> Edge {
        let near = 14.0, corner = 24.0
        func side(_ v: Double, _ length: Double, _ low: Edge, _ high: Edge, _ reach: Double) -> Edge { v <= reach ? low : v >= length - reach ? high : [] }
        let x = side(p.x, size.width, .left, .right, near), y = side(p.y, size.height, .bottom, .top, near)
        if !x.isEmpty { return x.union(side(p.y, size.height, .bottom, .top, corner)) }
        if !y.isEmpty { return y.union(side(p.x, size.width, .left, .right, corner)) }
        return []
    }

    private static func size(_ s: CGSize, in monitor: CGRect) -> CGSize {
        CGSize(width: max(least.width, min(s.width, monitor.width * most)), height: max(least.height, min(s.height, monitor.height * most)))
    }

    /// The side that is pulled moves, and the one across from it stays. Never past the monitor.
    static func resized(_ r: CGRect, _ edge: Edge, by d: CGSize, in monitor: CGRect) -> CGRect {
        var want = r.size
        if edge.contains(.right) { want.width = min(r.width + d.width, monitor.maxX - r.minX) }
        if edge.contains(.left) { want.width = min(r.width - d.width, r.maxX - monitor.minX) }
        if edge.contains(.top) { want.height = min(r.height + d.height, monitor.maxY - r.minY) }
        if edge.contains(.bottom) { want.height = min(r.height - d.height, r.maxY - monitor.minY) }
        let new = size(want, in: monitor)
        return CGRect(x: edge.contains(.left) ? r.maxX - new.width : r.minX, y: edge.contains(.bottom) ? r.maxY - new.height : r.minY, width: new.width, height: new.height)
    }

    static func kept(_ r: CGRect, in monitor: CGRect) -> CGRect {
        SnippetPlaces.kept(CGRect(origin: r.origin, size: size(r.size, in: monitor)), in: monitor)
    }

    /// From the left and from the top, and how wide and high, as fractions of the monitor.
    static func parts(_ r: CGRect, of monitor: CGRect) -> [Double] {
        [(r.minX - monitor.minX) / monitor.width, (monitor.maxY - r.maxY) / monitor.height, r.width / monitor.width, r.height / monitor.height]
    }

    static func rect(_ parts: [Double], in monitor: CGRect) -> CGRect {
        let w = parts[2] * monitor.width, h = parts[3] * monitor.height
        return kept(CGRect(x: monitor.minX + parts[0] * monitor.width, y: monitor.maxY - parts[1] * monitor.height - h, width: w, height: h), in: monitor)
    }

    /// At the bottom, on the other side from your face. Where faces are there too, above them.
    static func start(in room: CGRect, face: CGRect, over faces: [CGRect]) -> CGRect {
        let gap = 12.0, s = size(usual, in: room), left = face.midX > room.midX
        let near = left ? room.minX + gap : room.maxX - gap - s.width, far = left ? room.maxX - gap - s.width : room.minX + gap
        let low = room.minY + gap, above = faces.reduce(low) { max($0, $1.maxY) } + gap, high = room.maxY - gap - s.height
        let tries = [CGPoint(x: near, y: low), CGPoint(x: near, y: min(above, high)), CGPoint(x: near, y: high), CGPoint(x: far, y: high)]
        let places = tries.map { kept(CGRect(origin: $0, size: s), in: room) }
        return places.first { r in !faces.contains { $0.intersects(r) } } ?? places[0]
    }
}

/// The block itself. Drag it by its body, pull any edge or corner. It takes keys only after a click in the box, and gives them back on Esc,
/// when it is hidden, and with a click elsewhere. While it has them, none of them reaches the take.
final class PresentChatView: NSView, NSTextFieldDelegate {
    private unowned let model: PresentModel
    let glass = IcedGlass()
    let lines: NSHostingView<PresentChatLines>
    let field = ChatField()
    let close = ChatClose()
    private let rule = CALayer()
    /// Held by the mouse: the edge that is pulled, or none for the whole of it.
    private var held: (edge: ChatPlaces.Edge, at: CGPoint, frame: CGRect)?
    var isHeld: Bool { held != nil }
    private var watching: AnyCancellable?
    private static let side = 28.0, foot = 52.0

    init(_ model: PresentModel) {
        self.model = model
        lines = NSHostingView(rootView: PresentChatLines(chat: model.app.call.chat, name: { [weak model] in model?.app.call.name(of: $0) ?? "" }))
        super.init(frame: CGRect(origin: .zero, size: ChatPlaces.usual))
        wantsLayer = true
        lines.sizingOptions = []
        rule.backgroundColor = NSColor.white.withAlphaComponent(0.13).cgColor
        addSubview(glass)
        addSubview(lines)
        layer?.addSublayer(rule)
        field.delegate = self
        field.onClick = { [weak self] in self?.takeKeys() }
        addSubview(field)
        close.target = self
        close.action = #selector(hide)
        addSubview(close)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Chat")
        watching = NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification).sink { [weak self] note in
            MainActor.assumeIsolated { if let self, note.object as? NSWindow === self.window { self.release() } }
        }
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        let w = bounds.width, h = bounds.height, side = Self.side
        glass.frame = bounds
        lines.frame = CGRect(x: side, y: Self.foot, width: w - side * 2, height: max(0, h - Self.foot - 20))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        rule.frame = CGRect(x: side, y: Self.foot - 4, width: w - side * 2, height: 1)
        CATransaction.commit()
        field.frame = CGRect(x: side - 2, y: 22, width: w - side * 2 + 4, height: 20)
        close.frame = CGRect(x: w - 44, y: h - 44, width: 22, height: 22)
    }

    // MARK: Keys

    private var panel: SnippetPanel? { window as? SnippetPanel }
    var takesKeys: Bool { panel?.takesKeys == true }

    /// After a click in the box, and never by itself.
    func takeKeys() {
        guard let panel else { return }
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

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        case #selector(NSResponder.cancelOperation(_:)): release()
        case #selector(NSResponder.insertNewline(_:)):
            // Not sent, it stays to be sent once somebody is there.
            if model.say(textView.string) { (textView.string, field.stringValue) = ("", "") }
        default: return false
        }
        return true
    }

    /// Command keys stop, pause and save in OpenCam's menus, so while you write none goes on. Writing's own are done here.
    /// Control with Option are yours from anywhere, and go on working.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard takesKeys, event.modifierFlags.contains(.command) else { return super.performKeyEquivalent(with: event) }
        ChatField.edit(field, event)
        return true
    }

    // MARK: The mouse

    @objc private func hide() {
        release()
        model.showChat(false)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        // The lines scroll.
        if NSApp.currentEvent?.type == .scrollWheel { return hit }
        if hit === close || hit.isDescendant(of: close) { return close }
        let p = convert(point, from: superview)
        if !ChatPlaces.edge(at: p, in: bounds.size).isEmpty { return self }
        return hit === field || hit.isDescendant(of: field) ? hit : self
    }

    private func screenPoint(_ event: NSEvent) -> CGPoint { window?.convertPoint(toScreen: event.locationInWindow) ?? event.locationInWindow }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        held = (ChatPlaces.edge(at: convert(event.locationInWindow, from: nil), in: bounds.size), screenPoint(event), window.frame)
    }

    override func mouseDragged(with event: NSEvent) {
        let p = screenPoint(event)
        if let held { pull(by: CGSize(width: p.x - held.at.x, height: p.y - held.at.y)) }
    }

    override func mouseUp(with event: NSEvent) { held = nil }

    /// Moved, or made another size, by this much since the mouse went down.
    private func pull(by d: CGSize) {
        guard let held, let window, let monitor = model.monitor else { return }
        let new = held.edge.isEmpty ? ChatPlaces.kept(held.frame.offsetBy(dx: d.width, dy: d.height), in: monitor.frame) : ChatPlaces.resized(held.frame, held.edge, by: d, in: monitor.frame)
        window.setFrame(new, display: true)
        model.chatMoved(to: new)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { close.isHidden = false }
    override func mouseExited(with event: NSEvent) {
        close.isHidden = true
        NSCursor.arrow.set()
    }
    override func mouseMoved(with event: NSEvent) {
        let edge = ChatPlaces.edge(at: convert(event.locationInWindow, from: nil), in: bounds.size)
        if edge.isEmpty { NSCursor.arrow.set() } else if edge == .left || edge == .right { NSCursor.resizeLeftRight.set() } else if edge == .top || edge == .bottom { NSCursor.resizeUpDown.set() } else { NSCursor.crosshair.set() }
    }
}

/// The one quiet line to write in. A click in it is what gives the chat the keys.
final class ChatField: NSTextField {
    var onClick: () -> Void = {}

    /// The command keys that are writing's own.
    static func edit(_ field: NSTextField?, _ event: NSEvent) {
        guard let editor = field?.currentEditor() as? NSTextView else { return }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "x": editor.cut(nil)
        case "c": editor.copy(nil)
        case "v": editor.pasteAsPlainText(nil)
        case "a": editor.selectAll(nil)
        case "z": if event.modifierFlags.contains(.shift) { editor.undoManager?.redo() } else { editor.undoManager?.undo() }
        default: break
        }
    }

    init(_ words: String = "Message") {
        super.init(frame: .zero)
        isBordered = false
        drawsBackground = false
        focusRingType = .none
        font = .systemFont(ofSize: 13)
        textColor = .white
        usesSingleLineMode = true
        lineBreakMode = .byTruncatingHead
        cell?.isScrollable = true
        placeholderAttributedString = NSAttributedString(string: words, attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.white.withAlphaComponent(0.55)])
        setAccessibilityLabel(words)
    }

    required init?(coder: NSCoder) { nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        onClick()
        super.mouseDown(with: event)
    }
}

/// The small x, there only with the mouse over the chat.
final class ChatClose: NSButton {
    init() {
        super.init(frame: .zero)
        image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Hide Chat")?.withSymbolConfiguration(.init(pointSize: 9.5, weight: .bold))
        imagePosition = .imageOnly
        isBordered = false
        contentTintColor = .white
        wantsLayer = true
        layer?.backgroundColor = NSColor.white.withAlphaComponent(0.16).cgColor
        layer?.cornerRadius = 11
        toolTip = "Hide Chat"
        isHidden = true
    }

    required init?(coder: NSCoder) { nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// What was said, the newest at the bottom, fading out at the top. Words from outside are shown as they are: no links, no markdown.
struct PresentChatLines: View {
    @ObservedObject var chat: ChatModel
    /// Whom a line of yours was only for.
    var name: (String) -> String = { _ in "" }

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 11) {
                    ForEach(chat.lines) { line($0).id($0.id) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 6)
            }
            .scrollIndicators(.never).scrollBounceBehavior(.basedOnSize).defaultScrollAnchor(.bottom)
            .onChange(of: chat.lines.last?.id) { _, last in reader.scrollTo(last, anchor: .bottom) }
        }
        .mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 34)
                Color.black
            }
        }
        .environment(\.colorScheme, .dark)
    }

    private func line(_ l: ChatLine) -> some View {
        VStack(alignment: .leading, spacing: 1.5) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(verbatim: l.from == nil ? "You" : l.name).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(chat.tint(l.from)).lineLimit(1)
                Text(verbatim: ChatTint.clock(l.at)).font(.system(size: 10.5)).monospacedDigit().foregroundStyle(.white.opacity(0.64)).fixedSize()
                if l.only {
                    Text(verbatim: l.to.map { "only \(name($0))" } ?? "only you").font(.system(size: 10.5)).italic().foregroundStyle(.white.opacity(0.64)).lineLimit(1)
                }
            }
            Text(verbatim: l.text).font(.system(size: 13)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
        }
        .shadow(color: .black.opacity(0.35), radius: 1.5, y: 0.5)
        .accessibilityElement(children: .combine)
    }
}
