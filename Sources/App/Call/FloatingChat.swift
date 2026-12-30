import AppKit
import Call
import Combine
import SwiftUI

/// The chat as a panel of its own, over everything while the call runs: in the Studio, on every other page, and over your monitors in presenter mode.
/// There is one chat (`ChatModel`) and one place to see it. The buttons for it open this one and make it small.
@MainActor
final class FloatingChat: ObservableObject {
    unowned let app: AppModel
    /// Its place, size and form with the monitors there are now.
    @Published private(set) var place = ChatPlace()
    /// The small one shows the last lines, while the mouse is on it.
    @Published private(set) var peeking = false
    /// One guest it is only for. nil: everyone.
    @Published var to: String?
    /// What is written and not sent yet.
    var draft = ""
    /// Where it is while the mouse has it.
    private(set) var held: CGRect?
    private(set) var panel: SnippetPanel?
    private(set) var content: ChatContent?
    private var folding: Task<Void, Never>?
    private var watching: Set<AnyCancellable> = []
    private var screens = ""
    private let store = UserDefaults.standard
    static let placesKey = "chatPlaces", lastKey = "chatPlaceLast"

    // For tests to put their own in place of.
    lazy var there: () -> [Monitor] = { [weak self] in Monitor.all(first: self?.app.window) }
    lazy var isOn: () -> Bool = { [weak self] in self?.app.call.isOn == true }
    lazy var say: (String, String?) -> Bool = { [weak self] in self?.app.call.say($0, to: $1) == true }
    var foldsAfter = 0.6

    init(_ app: AppModel) { self.app = app }

    var chat: ChatModel { app.call.chat }
    var form: ChatForm { place.form }
    /// What was written can be read.
    var isUp: Bool { isOn() && (form == .open || form == .small && peeking) }
    /// What waits for you.
    var new: Int { isOn() && !isUp ? chat.unread : 0 }
    /// Where it is on the screen. nil: nowhere.
    var rect: CGRect? {
        guard isOn(), form != .away else { return nil }
        return held ?? ChatPlaces.rect(place, peeking: peeking, in: there())
    }

    func start() {
        guard watching.isEmpty else { return }
        // A value is sent just before it changes, so it is looked at a moment later.
        app.call.$phase.map { $0 != .off }.removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] _ in MainActor.assumeIsolated { self?.sync() } }.store(in: &watching)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification).sink { [weak self] _ in MainActor.assumeIsolated { self?.sync() } }.store(in: &watching)
    }

    /// The panel as it should be. Also after presenter mode went on or off, and after a monitor came or went.
    func sync() {
        load()
        if !isOn() {
            (peeking, held, to, draft) = (false, nil, nil, "")
            folding?.cancel()
        }
        let up = isUp
        if chat.isShown != up { chat.isShown = up }
        if form != .open || !isOn() { content?.release() }
        guard !SnippetWindows.isOff else { return }
        guard let rect else {
            panel?.orderOut(nil)
            (panel, content) = (nil, nil)
            return
        }
        let panel = panel ?? make()
        panel.level = level
        content?.open = form == .open
        let frame = rect.insetBy(dx: -Icy.shadow, dy: -Icy.shadow)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        panel.orderFrontRegardless()
    }

    /// Over the faces and under the pill while you present, so Stop is always there to click.
    var level: NSWindow.Level { app.present.isAway ? PresentWindows.chatLevel : .floating }

    @discardableResult func make() -> SnippetPanel {
        let view = ChatContent(self), new = SnippetPanel(view, level: level)
        (panel, content) = (new, view)
        return new
    }

    // MARK: Open, small and away

    func open() { turn(.open) }
    func minimize() { turn(.small) }
    /// Until one of the buttons for the chat brings it back.
    func hide() { turn(.away) }
    /// The buttons for it: open, or small again.
    func toggle() { form == .open ? minimize() : open() }

    private func turn(_ new: ChatForm) {
        folding?.cancel()
        load()
        peeking = false
        if place.form != new {
            place.form = new
            save()
        }
        sync()
    }

    /// The mouse came over the small one, or left it.
    func hover(_ on: Bool) {
        folding?.cancel()
        guard form == .small, held == nil else { return }
        if on { return peek(true) }
        guard peeking else { return }
        folding = Task { [weak self] in
            try? await Task.sleep(for: .seconds(self?.foldsAfter ?? 0))
            if !Task.isCancelled { self?.peek(false) }
        }
    }

    private func peek(_ on: Bool) {
        guard peeking != on, form == .small else { return }
        peeking = on
        sync()
    }

    // MARK: Moved and resized

    func move(to new: CGRect) {
        guard isOn(), form != .away else { return }
        held = new
        sync()
    }

    func resize(_ from: CGRect, _ x: Int, _ y: Int, by d: CGSize) {
        let p = CGPoint(x: from.midX, y: from.midY)
        guard form == .open, let on = there().first(where: { $0.frame.contains(p) }) ?? there().first else { return }
        held = ChatPlaces.resized(from, x, y, by: d, in: on.room)
        sync()
    }

    /// The mouse let go of it.
    func dropped() {
        guard let at = held else { return }
        held = nil
        if form == .open { (place.width, place.height) = (at.width, at.height) }
        // A peek that was dragged is the small one again, where it was left.
        place = ChatPlaces.dropped(place, at: at, in: there())
        save()
        sync()
    }

    /// Into a corner, from the menu.
    func put(_ x: Double, _ y: Double) {
        (place.x, place.y) = (x, y)
        save()
        sync()
    }

    // MARK: Remembered

    private var places: [String: ChatPlace] {
        get { store.data(forKey: Self.placesKey).flatMap { try? JSONDecoder().decode([String: ChatPlace].self, from: $0) } ?? [:] }
        set { store.set(try? JSONEncoder().encode(newValue), forKey: Self.placesKey) }
    }

    /// The place for the monitors there are now. Ones it doesn't know: as it is now, or as it was the last time.
    private func load() {
        let all = there(), key = ChatPlaces.set(all)
        guard key != screens, !all.isEmpty else { return }
        let first = screens.isEmpty
        screens = key
        held = nil
        var new = places[key] ?? (first ? store.data(forKey: Self.lastKey).flatMap { try? JSONDecoder().decode(ChatPlace.self, from: $0) } : place) ?? ChatPlace()
        // What it is doing now goes on, whatever it did the last time these were connected.
        if !first, isOn() { new.form = place.form }
        place = new
    }

    private func save() {
        guard !screens.isEmpty else { return }
        places[screens] = place
        store.set(try? JSONEncoder().encode(place), forKey: Self.lastKey)
    }

    // MARK: Writing

    /// Who it is for, while they are here.
    var one: String? { to.flatMap { id in app.call.guests.contains { $0.id == id } ? id : nil } }

    /// false: it stays, to be sent once somebody is there.
    func send(_ text: String) -> Bool {
        guard say(text, one) else { return false }
        draft = ""
        return true
    }

    func fill(_ menu: NSMenu, with kit: SnippetMenu) {
        menu.autoenablesItems = false
        kit.add(menu, form == .open ? "Minimize Chat" : "Open Chat", form == .open ? "minus" : "bubble.left.and.text.bubble.right") { [weak self] in self?.toggle() }
        kit.add(menu, "Hide Chat", "eye.slash") { [weak self] in self?.hide() }
        menu.addItem(.separator())
        for (name, icon, x, y) in [("Top Left", "arrow.up.left", 0.0, 1.0), ("Top Right", "arrow.up.right", 1, 1), ("Bottom Left", "arrow.down.left", 0, 0), ("Bottom Right", "arrow.down.right", 1, 0)] {
            kit.add(menu, name, icon, checked: place.x == x && place.y == y) { [weak self] in self?.put(x, y) }
        }
    }
}

/// The panel's content. It takes keys only after a click in the line to write in, and its edges make it bigger and smaller.
final class ChatContent: KeyContent {
    private let edges: ChatEdges
    var open = false { didSet { edges.isHidden = !open; if open != oldValue { window?.invalidateCursorRects(for: edges) } } }
    private weak var chat: FloatingChat?

    init(_ chat: FloatingChat) {
        self.chat = chat
        edges = ChatEdges(chat)
        let host = SnippetHost(rootView: FloatingChatView(chat: chat, lines: chat.chat, call: chat.app.call))
        host.sizingOptions = []
        host.makeMenu = { [weak chat] in
            let menu = NSMenu()
            if let chat { chat.fill(menu, with: chat.app.present.menu) }
            return menu
        }
        super.init(host)
        edges.frame = bounds
        edges.autoresizingMask = [.width, .height]
        edges.isHidden = true
        addSubview(edges)
    }

    required init?(coder: NSCoder) { nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds.insetBy(dx: Icy.shadow, dy: Icy.shadow), options: [.mouseEnteredAndExited, .activeAlways], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { chat?.hover(true) }
    override func mouseExited(with event: NSEvent) { chat?.hover(false) }

    /// In the Studio the recording's keys work again.
    override func gaveBack() {
        guard let app = chat?.app, !app.present.isAway, NSApp.isActive else { return }
        app.window?.makeKey()
    }
}

/// Pulled at an edge or a corner. Everywhere else the mouse goes to what is under it.
final class ChatEdges: NSView {
    private weak var chat: FloatingChat?
    private var grab: (from: CGPoint, rect: CGRect, x: Int, y: Int)?

    init(_ chat: FloatingChat) {
        self.chat = chat
        super.init(frame: .zero)
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { nil }

    private var glass: CGRect { bounds.insetBy(dx: Icy.shadow, dy: Icy.shadow) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { !isHidden && ChatPlaces.edge(convert(point, from: superview), of: glass) != nil ? self : nil }
    override func mouseDown(with event: NSEvent) {
        guard let at = ChatPlaces.edge(convert(event.locationInWindow, from: nil), of: glass), let rect = chat?.rect else { return }
        grab = (NSEvent.mouseLocation, rect, at.x, at.y)
    }
    override func mouseDragged(with event: NSEvent) {
        guard let grab else { return }
        let p = NSEvent.mouseLocation
        chat?.resize(grab.rect, grab.x, grab.y, by: CGSize(width: p.x - grab.from.x, height: p.y - grab.from.y))
    }
    override func mouseUp(with event: NSEvent) {
        grab = nil
        chat?.dropped()
    }
    override func resetCursorRects() {
        guard !isHidden else { return }
        let g = glass, side = 5.0, corner = 14.0
        for (x, y) in [(-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (1, -1), (-1, 1), (1, 1)] {
            let w = y == 0 || x != 0 ? (x != 0 && y != 0 ? corner : side) : g.width - corner * 2, h = x == 0 || y != 0 ? (x != 0 && y != 0 ? corner : side) : g.height - corner * 2
            let r = CGRect(x: x < 0 ? g.minX : x > 0 ? g.maxX - w : g.minX + corner, y: y < 0 ? g.minY : y > 0 ? g.maxY - h : g.minY + corner, width: w, height: h)
            addCursorRect(r, cursor: Self.cursor(x, y))
        }
    }

    private static func cursor(_ x: Int, _ y: Int) -> NSCursor {
        guard #available(macOS 15, *) else { return x == 0 ? .resizeUpDown : y == 0 ? .resizeLeftRight : .crosshair }
        let at: NSCursor.FrameResizePosition = switch (x, y) {
        case (-1, 0): .left
        case (1, 0): .right
        case (0, -1): .bottom
        case (0, 1): .top
        case (-1, -1): .bottomLeft
        case (1, -1): .bottomRight
        case (-1, 1): .topLeft
        default: .topRight
        }
        return .frameResize(position: at, directions: .all)
    }
}

/// Dragged, the chat goes along. A click that doesn't move opens it, where it isn't open.
final class ChatGrip: NSView {
    weak var chat: FloatingChat?
    private var grab: (from: CGPoint, rect: CGRect, moved: Bool)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { press(NSEvent.mouseLocation) }
    override func mouseDragged(with event: NSEvent) { drag(NSEvent.mouseLocation) }
    override func mouseUp(with event: NSEvent) { release() }

    func press(_ p: CGPoint) { grab = chat?.rect.map { (p, $0, false) } }
    func drag(_ p: CGPoint) {
        guard let g = grab, g.moved || hypot(p.x - g.from.x, p.y - g.from.y) > 3 else { return }
        grab?.moved = true
        chat?.move(to: g.rect.offsetBy(dx: p.x - g.from.x, dy: p.y - g.from.y))
    }
    func release() {
        guard let g = grab else { return }
        grab = nil
        if g.moved { chat?.dropped() } else if chat?.form == .small { chat?.open() }
    }

    struct Host: NSViewRepresentable {
        let chat: FloatingChat
        func makeNSView(context: Context) -> ChatGrip { ChatGrip() }
        func updateNSView(_ view: ChatGrip, context: Context) { view.chat = chat }
    }
}
