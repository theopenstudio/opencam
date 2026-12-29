import AppKit
import Carbon.HIToolbox
import Capture
import SwiftUI

/// The menu for quick recordings: from the menu bar, and by right-clicking OpenCam in the Dock. Both are made here, so they are always the same.
@MainActor
final class SnippetMenu: NSObject, NSMenuDelegate {
    nonisolated static let shownKey = "snippetMenuBar", keyKey = "snippetKey"
    private unowned let model: SnippetModel
    private var item: NSStatusItem?
    private var keys: GlobalKeys?, pauseKey: GlobalKeys?, presenterKey: GlobalKeys?
    private lazy var menu: NSMenu = {
        let menu = NSMenu()
        menu.delegate = self
        return menu
    }()
    /// While presenter mode is on, the item, the menu and the keys are about its take.
    weak var present: PresentModel? { didSet { if SnippetWindows.isOff { changed() } else { install() } } }

    init(_ model: SnippetModel) { self.model = model }

    /// In the menu bar. On unless it was turned off in Settings.
    static var isShown: Bool { UserDefaults.standard.object(forKey: shownKey) as? Bool ?? true }
    static var hasKey: Bool { UserDefaults.standard.object(forKey: keyKey) as? Bool ?? true }

    /// When the app opens, and after a change in Settings.
    func install() {
        // Without it there would be no way back while the face is hidden.
        let shown = Self.isShown || present != nil
        if shown, item == nil {
            let new = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            new.autosaveName = "OpenCam"
            new.button?.toolTip = "OpenCam: record your screen"
            new.button?.setAccessibilityLabel("OpenCam")
            item = new
        } else if !shown, let old = item {
            NSStatusBar.system.removeStatusItem(old)
            item = nil
        }
        if Self.hasKey, keys == nil {
            keys = GlobalKeys([SnippetKey.record.code], first: 100, with: SnippetKey.record.modifiers) { [weak self] _ in self?.recordKey() }
        } else if !Self.hasKey { keys = nil }
        if Self.hasKey, presenterKey == nil {
            presenterKey = GlobalKeys([SnippetKey.presenter.code], first: 120, with: SnippetKey.presenter.modifiers) { [weak self] _ in self?.pressPresenter() }
        } else if !Self.hasKey { presenterKey = nil }
        present?.pen.registerKeys()
        wire()
        changed()
    }

    /// Other keys were picked, or are about to be typed: the old ones must not start a recording then.
    func rest(_ resting: Bool) {
        (keys, pauseKey, presenterKey) = (nil, nil, nil)
        present?.pen.dropKeys()
        if !resting { install() }
    }

    func recordKey() { if let present { present.recordKey() } else { model.key() } }
    func pressPause() { if let present { present.togglePause() } else { model.togglePause() } }

    /// Presenter mode, on or off, from its keys and the menus.
    func pressPresenter() {
        let app = model.app, present = app.present
        let was = present.phase
        present.toggle()
        // What it asks, or why it can't be, is in OpenCam's window.
        guard was == .off, present.phase == .off else { return }
        if present.choosing, !app.isTaking, !app.inPodcast, app.room != .record { app.go(.record) }
        model.windows.openMain()
    }

    /// While presenting, a click goes back to OpenCam, and a right-click opens the menu. Else any click opens it.
    private func wire() {
        guard let item else { return }
        item.menu = present == nil ? menu : nil
        item.button?.target = present == nil ? nil : self
        item.button?.action = present == nil ? nil : #selector(clicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        says()
    }

    private func says() {
        let tip = present.map { "\($0.mark.says). Click to turn off presenter mode. \($0.app.isTaking ? "Your take goes on. " : "")Right-click for more." }
        item?.button?.toolTip = tip ?? "OpenCam: record your screen"
        item?.button?.setAccessibilityLabel(present.map { "OpenCam: \($0.mark.says)" } ?? "OpenCam")
    }

    @objc private func clicked() {
        let event = NSApp.currentEvent
        press(right: event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true)
    }

    func press(right: Bool) {
        guard right else { present?.back(); return }
        guard let item else { return }
        item.menu = menu
        item.button?.performClick(nil)
        wire()
    }

    func changed() {
        let on = model.isRecording || present != nil, paused = present?.isPaused ?? (model.phase == .paused)
        if on, keys != nil, pauseKey == nil {
            pauseKey = GlobalKeys([SnippetKey.pause.code], first: 110, with: SnippetKey.pause.modifiers) { [weak self] _ in self?.pressPause() }
        } else if !on { pauseKey = nil }
        guard let button = item?.button else { return }
        let icon = present != nil ? PresenterModeButton.icon : on ? paused ? "pause.circle" : "record.circle.fill" : "video"
        let image = NSImage(systemSymbolName: icon, accessibilityDescription: present?.mark.says ?? "OpenCam")
        image?.isTemplate = true
        button.image = image
        button.contentTintColor = present.map { $0.mark.tint } ?? (on && !paused ? .systemRed : nil)
        button.imagePosition = .imageLeading
        button.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        says()
        tick()
    }

    func tick() {
        guard let button = item?.button else { return }
        let title = present.map { " " + $0.mark.title } ?? (model.isRecording ? " " + SnippetPlaces.clock(model.seconds) : "")
        if button.title != title { button.title = title }
    }

    // MARK: What is in it

    func menuNeedsUpdate(_ menu: NSMenu) {
        model.lookForCameras()
        menu.removeAllItems()
        fill(menu, dock: false)
    }

    func dock() -> NSMenu {
        let menu = NSMenu()
        fill(menu, dock: true)
        return menu
    }

    private func fill(_ menu: NSMenu, dock: Bool) {
        menu.autoenablesItems = false
        if let present { return present.fill(menu, with: self) }
        if model.isRecording {
            add(menu, "Stop and Save", "stop.fill", key: .record) { [model] in model.stop() }
            add(menu, model.phase == .paused ? "Go On" : "Pause", model.phase == .paused ? "play.fill" : "pause.fill", key: .pause) { [model] in model.togglePause() }
            if model.hasMic { add(menu, model.muted ? "Turn Mic On" : "Turn Mic Off", model.muted ? "mic" : "mic.slash") { [model] in model.toggleMute() } }
            add(menu, "Record Something Else...", "viewfinder") { [model] in model.changeWhat() }
            HiddenFromScreen.shared.addSubmenu(model.hideScreen, to: menu)
            menu.addItem(.separator())
            add(menu, "Cancel or Start Over...", "xmark") { [model] in model.askToCancel() }
        } else {
            let free = model.phase == .idle || model.phase == .picking
            for mode in SnippetModel.Mode.allCases {
                // The key does what was picked last.
                add(menu, "Record \(mode.label.capitalized)...", mode.icon, key: mode == model.mode ? .record : nil, on: free) { [model] in model.choose(mode) }
            }
            if let last = model.lastArea {
                add(menu, "Record Same Area Again (\(Int(last.rect.width)) x \(Int(last.rect.height)))", "arrow.uturn.left", on: free) { [model] in model.recordSameArea() }
            }
            model.app.present.fillStart(menu, with: self)
            if model.thrown != nil { add(menu, "Put Back the One You Threw Away", "arrow.uturn.backward", on: free) { [model] in model.putBack() } }
            menu.addItem(.separator())
            devices(menu, "Mic", "mic", missing: model.noMic ? "No mic connected" : nil, on: model.usesMic, all: model.mics, chosen: model.chosenMic ?? model.app.micID) { [model] id in
                if let id { model.chosenMic = id }
                model.usesMic = id != nil
            }
            devices(menu, "My Face", "person.crop.circle", missing: model.noCamera ? "No camera connected" : nil, on: model.usesFace, all: model.cameras, chosen: model.chosenFace ?? model.app.cameraID) { [model] id in
                if let id { model.chosenFace = id }
                model.usesFace = id != nil
            }
            add(menu, "Mac Sound", "speaker.wave.2", checked: model.usesSound) { [model] in model.usesSound.toggle() }
        }
        // Also here, for when the window is closed.
        if model.app.updater.ready != nil, !model.app.cantRestart {
            menu.addItem(.separator())
            add(menu, UpdateNotice.button, "arrow.clockwise") { [model] in model.app.updater.restartNow() }
        }
        // The Dock adds its own Show and Quit.
        guard !dock else { return }
        menu.addItem(.separator())
        add(menu, "Open OpenCam", "macwindow.on.rectangle") { [model] in model.windows.openMain() }
        add(menu, "Quit OpenCam", nil) { NSApp.terminate(nil) }
    }

    private func devices(_ menu: NSMenu, _ name: String, _ icon: String, missing: String?, on: Bool, all: [DeviceInfo], chosen: String?, pick: @escaping (String?) -> Void) {
        let sub = NSMenu()
        sub.autoenablesItems = false
        if let missing {
            let item = NSMenuItem(title: "\(name): \(missing)", action: nil, keyEquivalent: "")
            item.image = NSImage(systemSymbolName: icon == "mic" ? "mic.slash" : "video.slash", accessibilityDescription: nil)
            item.toolTip = "Plug one in, or bring your iPhone near. It shows up here by itself."
            item.isEnabled = false
            return menu.addItem(item)
        }
        add(sub, "Off", nil, checked: !on) { pick(nil) }
        if !all.isEmpty { sub.addItem(.separator()) }
        let there = all.contains { $0.id == chosen } ? chosen : all.first?.id
        for one in all { add(sub, one.name, nil, checked: on && one.id == there) { pick(one.id) } }
        let shown = on ? all.first { $0.id == there }?.name ?? "On" : "Off"
        let item = NSMenuItem(title: "\(name): \(shown)", action: nil, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
        item.submenu = sub
        menu.addItem(item)
    }

    func add(_ menu: NSMenu, _ title: String, _ icon: String?, key: SnippetKey.Use? = nil, on: Bool = true, checked: Bool = false, _ body: @escaping @MainActor () -> Void) {
        let item = SnippetMenuItem(title, key: Self.hasKey ? key.map(SnippetKey.saved) : nil, body)
        item.image = icon.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
        item.isEnabled = on
        item.state = checked ? .on : .off
        menu.addItem(item)
    }
}

private final class SnippetMenuItem: NSMenuItem {
    private let body: @MainActor () -> Void

    init(_ title: String, key: SnippetKey?, _ body: @escaping @MainActor () -> Void) {
        self.body = body
        super.init(title: title, action: #selector(run), keyEquivalent: key?.menuKey ?? "")
        if let key { keyEquivalentModifierMask = key.flags }
        target = self
    }

    required init(coder: NSCoder) { fatalError("not used") }

    /// After the menu has closed, or it would be in the picture.
    @objc private func run() { DispatchQueue.main.async { MainActor.assumeIsolated { self.body() } } }
}
