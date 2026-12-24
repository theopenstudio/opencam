import AppKit
import SwiftUI

/// The live picture filling the display: whether it does, and whether the buttons over it show.
/// It only moves views and the window. It knows nothing about recording, or about which room it is in: that room says when to leave.
@MainActor
final class FullPicture: ObservableObject {
    @Published private(set) var on = false
    /// The buttons over the picture. They go a little after the mouse stops.
    @Published private(set) var shown = true

    /// Seconds without the mouse moving before the buttons go.
    nonisolated static let rest = 3.0
    /// Longer than macOS takes to go in or out. After it, a change that never ended no longer counts.
    private static let longest = 3.0

    /// macOS's own full screen. Tests put their own here, so no window ever opens.
    lazy var isFull: () -> Bool = { [weak self] in self?.window?.styleMask.contains(.fullScreen) == true }
    lazy var toggle: () -> Void = { [weak self] in self?.window?.toggleFullScreen(nil) }
    /// The app's own reasons to keep the buttons, such as an open panel.
    var holds: () -> Bool = { false }

    private weak var window: NSWindow?
    private var watching: [NSObjectProtocol] = []
    /// macOS's full screen was opened for this, so it closes with it.
    private var opened = false
    private var moving: Date?
    private var last = Date(), at: CGPoint?
    private var under: Set<String> = []
    private var menu = false
    private var timer: Timer?

    private var isMoving: Bool { moving.map { Date().timeIntervalSince($0) < Self.longest } ?? false }

    // MARK: In and out

    func enter() {
        guard !on, !isMoving else { return }
        on = true
        wake()
        opened = !isFull()
        if opened {
            moving = Date()
            toggle()
        }
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func leave() {
        guard on else { return }
        close()
        settle()
    }

    private func close() {
        on = false
        shown = true
        under = []
        at = nil
        timer?.invalidate()
        timer = nil
    }

    /// Closes macOS's full screen if it was opened for this. Halfway in, macOS ignores that, so it waits for the end.
    private func settle() {
        guard opened, !on, !isMoving else { return }
        opened = false
        if isFull() {
            moving = Date()
            toggle()
        }
    }

    func use(_ new: NSWindow?) {
        guard new !== window else { return }
        watching.forEach(NotificationCenter.default.removeObserver)
        watching = []
        window = new
        guard let new else { return }
        func watch(_ name: Notification.Name, _ object: Any?, _ act: @escaping @MainActor (FullPicture) -> Void) {
            watching.append(NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if let self { act(self) } }
            })
        }
        watch(NSWindow.willEnterFullScreenNotification, new) { $0.willMove() }
        watch(NSWindow.willExitFullScreenNotification, new) { $0.willMove() }
        watch(NSWindow.didEnterFullScreenNotification, new) { $0.didEnter() }
        watch(NSWindow.didExitFullScreenNotification, new) { $0.didExit() }
        watch(NSMenu.didBeginTrackingNotification, nil) { $0.menu = true }
        watch(NSMenu.didEndTrackingNotification, nil) { $0.menu = false; $0.wake() }
    }

    func willMove() {
        // The person's own, and not the end of one that never finished.
        if !on, !isMoving { opened = false }
        moving = Date()
    }

    func didEnter() {
        moving = nil
        settle()
    }

    /// Also by the green button or the menu bar.
    func didExit() {
        moving = nil
        opened = false
        if on { close() }
    }

    // MARK: The buttons over it

    /// Only when it really moved: a view that moves under a still mouse also reports it.
    func moved(to point: CGPoint) {
        guard on, point != at else { return }
        at = point
        wake()
    }

    func wake(_ now: Date = Date()) {
        last = now
        if !shown { shown = true }
    }

    func pointer(_ name: String, over: Bool) {
        guard on else { return }
        if over { under.insert(name) } else { under.remove(name) }
    }

    private var held: Bool { !under.isEmpty || menu || holds() || assisted || popover }
    private var assisted: Bool { NSWorkspace.shared.isVoiceOverEnabled || NSWorkspace.shared.isSwitchControlEnabled }
    private var popover: Bool { window?.childWindows?.contains { $0.isVisible && $0.className.contains("Popover") } == true }

    func look(_ now: Date = Date()) {
        guard on else { return }
        if held { return wake(now) }
        guard shown, now.timeIntervalSince(last) >= Self.rest else { return }
        shown = false
        if window?.isKeyWindow == true { NSCursor.setHiddenUntilMouseMoves(true) }
    }
}

/// Something that lies over the full picture, and goes when the mouse rests. Anywhere else it changes nothing.
private struct OverPicture: ViewModifier {
    @ObservedObject var full: FullPicture
    let name: String
    @Environment(\.accessibilityReduceMotion) private var still

    func body(content: Content) -> some View {
        let gone = full.on && !full.shown
        content
            .onHover { full.pointer(name, over: $0) }
            .opacity(gone ? 0 : 1)
            .allowsHitTesting(!gone)
            .animation(still ? nil : Kit.move, value: gone)
            .zIndex(full.on ? 1 : 0)
    }
}

extension View {
    func overPicture(_ full: FullPicture, _ name: String) -> some View { modifier(OverPicture(full: full, name: name)) }
}

/// On the picture's own bar.
struct FullPictureButton: View {
    let model: AppModel
    @ObservedObject var full: FullPicture

    var body: some View {
        Button { model.toggleFull() } label: {
            Image(systemName: full.on ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
        }
        .buttonStyle(.pill).focusable(false)
        .howTo("Full screen", full.on ? "Leave full screen. Press F or Esc." : "Fill the display with the picture. Press F.")
        .accessibilityLabel(full.on ? "Leave full screen" : "Full screen")
    }
}
