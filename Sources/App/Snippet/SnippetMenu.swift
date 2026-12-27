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
    private var keys: GlobalKeys?, pauseKey: GlobalKeys?

    init(_ model: SnippetModel) { self.model = model }

    /// In the menu bar. On unless it was turned off in Settings.
    static var isShown: Bool { UserDefaults.standard.object(forKey: shownKey) as? Bool ?? true }
    static var hasKey: Bool { UserDefaults.standard.object(forKey: keyKey) as? Bool ?? true }

    /// When the app opens, and after a change in Settings.
    func install() {
        if Self.isShown, item == nil {
            let new = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            new.autosaveName = "OpenCam"
            new.button?.toolTip = "OpenCam: record your screen"
            new.button?.setAccessibilityLabel("OpenCam")
            let menu = NSMenu()
            menu.delegate = self
            new.menu = menu
            item = new
        } else if !Self.isShown, let old = item {
            NSStatusBar.system.removeStatusItem(old)
            item = nil
        }
        if Self.hasKey, keys == nil {
            keys = GlobalKeys([SnippetKey.record.code], first: 100, with: SnippetKey.record.modifiers) { [weak self] _ in self?.model.key() }
        } else if !Self.hasKey { keys = nil }
        changed()
    }

    /// Other keys were picked, or are about to be typed: the old ones must not start a recording then.
    func rest(_ resting: Bool) {
        (keys, pauseKey) = (nil, nil)
        if !resting { install() }
    }

    func changed() {
        let on = model.isRecording
        if on, keys != nil, pauseKey == nil {
            pauseKey = GlobalKeys([SnippetKey.pause.code], first: 110, with: SnippetKey.pause.modifiers) { [weak self] _ in self?.model.togglePause() }
        } else if !on { pauseKey = nil }
        guard let button = item?.button else { return }
        let image = NSImage(systemSymbolName: on ? model.phase == .paused ? "pause.circle" : "record.circle.fill" : "video", accessibilityDescription: "OpenCam")
        image?.isTemplate = true
        button.image = image
        button.contentTintColor = on && model.phase != .paused ? .systemRed : nil
        button.imagePosition = .imageLeading
        button.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        tick()
    }

    func tick() {
        guard let button = item?.button else { return }
        let title = model.isRecording ? " " + SnippetPlaces.clock(model.seconds) : ""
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
        if model.isRecording {
            add(menu, "Stop and Save", "stop.fill", key: .record) { [model] in model.stop() }
            add(menu, model.phase == .paused ? "Go On" : "Pause", model.phase == .paused ? "play.fill" : "pause.fill", key: .pause) { [model] in model.togglePause() }
            if model.hasMic { add(menu, model.muted ? "Turn Mic On" : "Turn Mic Off", model.muted ? "mic" : "mic.slash") { [model] in model.toggleMute() } }
            add(menu, "Record Something Else...", "viewfinder") { [model] in model.changeWhat() }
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

    private func add(_ menu: NSMenu, _ title: String, _ icon: String?, key: SnippetKey.Use? = nil, on: Bool = true, checked: Bool = false, _ body: @escaping @MainActor () -> Void) {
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
