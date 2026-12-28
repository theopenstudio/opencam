import AppKit

extension PresentModel {
    /// The same menu on your face, in the menu bar and on the Dock icon.
    func fill(_ menu: NSMenu, with kit: SnippetMenu) {
        menu.autoenablesItems = false
        kit.add(menu, isPaused ? "Go On" : "Pause", isPaused ? "play.fill" : "pause.fill", key: .pause) { [weak self] in self?.togglePause() }
        kit.add(menu, "Stop and Save", "stop.fill", key: .record) { [weak self] in self?.stop() }
        kit.add(menu, app.muted ? "Turn Mic On" : "Turn Mic Off", app.muted ? "mic" : "mic.slash") { [weak self] in self?.app.toggleMute() }
        menu.addItem(.separator())
        // A take keeps its camera, so here it only says which one it is.
        kit.add(menu, "Camera: \(app.cameraName ?? "None")", "video", on: false) {}
        menu.items.last?.toolTip = "A take keeps its camera from start to end. Stop recording to change it."
        sub(menu, "Face Size", "person.crop.circle") { sizes in
            for one in FaceSize.allCases { kit.add(sizes, one.label, nil, checked: one == faceSize) { [weak self] in self?.faceSize = one } }
        }
        let shown = showsFace
        kit.add(menu, shown ? "Hide My Face" : "Show My Face", shown ? "eye.slash" : "eye") { [weak self] in self?.showFace(!shown) }
        let all = there()
        if all.count > 1 {
            sub(menu, "Monitor", "display.2") { list in
                for one in all { kit.add(list, one.name, nil, checked: one.id == monitor?.id) { [weak self] in self?.move(to: one) } }
            }
        }
        menu.addItem(.separator())
        kit.add(menu, "Back to OpenCam", "macwindow.on.rectangle") { [weak self] in self?.back() }
    }

    private func sub(_ menu: NSMenu, _ title: String, _ icon: String, _ fill: (NSMenu) -> Void) {
        let list = NSMenu(), item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        list.autoenablesItems = false
        fill(list)
        item.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
        item.submenu = list
        menu.addItem(item)
    }
}
