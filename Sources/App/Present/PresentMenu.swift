import AppKit
import Document

extension PresentModel {
    /// A right-click on your face or a guest's: a little ball, out of the way, how the faces look, and Cancel.
    func fillFace(_ menu: NSMenu, with kit: SnippetMenu, of who: CardSource) {
        menu.autoenablesItems = false
        personItems(menu, kit, who)
        if !menu.items.isEmpty { menu.addItem(.separator()) }
        if app.scene.scene.floatsFaces {
            for one in FaceShape.allCases { kit.add(menu, one.label, one.icon, checked: one == faceShape) { [weak self] in self?.faceShape = one } }
        }
        faceItems(menu, kit, hides: false)
        guard app.isTaking else { return }
        menu.addItem(.separator())
        kit.add(menu, "Cancel Recording", "trash") { [weak self] in self?.cancel() }
    }

    /// A right-click on the pill: where it goes.
    func fillPill(_ menu: NSMenu, with kit: SnippetMenu) {
        menu.autoenablesItems = false
        let now = pillPlace
        for (name, icon, place) in [("Top Left", "arrow.up.left", PillPlaces.Place(x: 0, y: 1)), ("Top Right", "arrow.up.right", .init(x: 1, y: 1)),
                                    ("Bottom Left", "arrow.down.left", .init(x: 0, y: 0)), ("Bottom Right", "arrow.down.right", .init(x: 1, y: 0))] {
            kit.add(menu, name, icon, checked: now == place) { [weak self] in self?.putPill(place) }
        }
        // With no camera there is no face to be by.
        if faceless { return }
        menu.addItem(.separator())
        kit.add(menu, "By My Face", "person.crop.circle", checked: now == nil) { [weak self] in self?.putPill(nil) }
    }

    /// For one person: a little ball or big again, and hidden or back.
    private func personItems(_ menu: NSMenu, _ kit: SnippetMenu, _ who: CardSource) {
        if who == .me, faceless { return }
        let you = who == .me, name = you ? "My Face" : app.call.personName(who)
        guard !hiddenPeople.contains(who) else { return kit.add(menu, "Show \(name)", "eye") { [weak self] in self?.bringBack(who) } }
        let ball = isBall(who)
        kit.add(menu, ball ? "Big Again" : "Little Ball", ball ? "arrow.up.left.and.arrow.down.right" : "circle.circle") { [weak self] in self?.ball(who, !ball) }
        // Your face can be out of the picture because of the view too.
        kit.add(menu, you && !showsFace ? "Show My Face" : "Hide \(name)", you && !showsFace ? "eye" : "eye.slash") { [weak self] in
            guard let self else { return }
            if you { showFace(!showsFace) } else { hide(who) }
        }
    }

    private func faceItems(_ menu: NSMenu, _ kit: SnippetMenu, shapes: Bool = false, hides: Bool = true) {
        // With no camera there is no face of yours, only your guests'.
        if faceless, !hasGuest { return }
        sub(menu, "Face Size", "person.crop.circle") { sizes in
            for one in FaceSize.allCases { kit.add(sizes, one.label, nil, checked: one == faceSize) { [weak self] in self?.faceSize = one } }
        }
        if shapes, app.scene.scene.floatsFaces {
            sub(menu, "Face Shape", faceShape.icon) { list in
                for one in FaceShape.allCases { kit.add(list, one.label, one.icon, checked: one == faceShape) { [weak self] in self?.faceShape = one } }
            }
        }
        if faceless || !hides { return }
        let shown = showsFace
        kit.add(menu, shown ? "Hide My Face" : "Show My Face", shown ? "eye.slash" : "eye") { [weak self] in self?.showFace(!shown) }
    }

    /// The menu in the menu bar and on the Dock icon: everything.
    func fill(_ menu: NSMenu, with kit: SnippetMenu) {
        menu.autoenablesItems = false
        if app.isTaking {
            kit.add(menu, isPaused ? "Go On" : "Pause", isPaused ? "play.fill" : "pause.fill", key: .pause) { [weak self] in self?.togglePause() }
            kit.add(menu, "Stop and Save", "stop.fill", key: .record) { [weak self] in self?.stop() }
            kit.add(menu, "Cancel Recording", "trash") { [weak self] in self?.cancel() }
        } else {
            kit.add(menu, "Start Recording", "record.circle", key: .record, on: busy == nil) { [weak self] in self?.record() }
        }
        kit.add(menu, app.muted ? "Turn Mic On" : "Turn Mic Off", app.muted ? "mic" : "mic.slash") { [weak self] in self?.app.toggleMute() }
        kit.add(menu, "Draw on the Screen", "pencil", key: .pen, checked: pen.isOn) { [weak self] in self?.pen.toggle() }
        menu.addItem(.separator())
        // Here it only says which one it is. A take keeps its camera from start to end.
        kit.add(menu, "Camera: \(app.cameraName ?? "None")", "video", on: false) {}
        menu.items.last?.toolTip = app.isTaking ? "A take keeps its camera from start to end. Stop recording to change it." : "Turn off presenter mode to change it."
        faceItems(menu, kit, shapes: true)
        // With no camera and no guest every view is just the screen.
        if !faceless || hasGuest {
            sub(menu, "View", "rectangle.3.group") { list in
                let picked = shownView, guest = hasGuest
                for one in PresentView.allCases { kit.add(list, one.label(guest: guest), one.icon, checked: one == picked) { [weak self] in self?.setView(one) } }
            }
        }
        let all = there()
        if all.count > 1 {
            sub(menu, "Screens", "rectangle.on.rectangle") { list in
                for one in all {
                    let on = monitors.contains { $0.id == one.id }
                    kit.add(list, one.name, nil, on: adding == nil && !(on && monitors.count == 1), checked: on) { [weak self] in self?.turn(one, on: !on) }
                }
            }
        }
        if monitors.count > 1 {
            // Only over the screen is there more than one monitor to show.
            if view == .over || shownView == .over { sub(menu, "Show", "display.2") { list in
                for way in MonitorWay.allCases { kit.add(list, way.menuTitle, nil, checked: way == shownWay) { [weak self] in self?.setWay(way) } }
            } }
        } else if all.count > 1 {
            sub(menu, "Monitor", "display.2") { list in
                for one in all { kit.add(list, one.name, nil, checked: one.id == monitor?.id) { [weak self] in self?.move(to: one) } }
            }
        }
        HiddenFromScreen.shared.addSubmenu(to: menu)
        menu.addItem(.separator())
        kit.add(menu, isStreaming() ? "Copy Room Link" : "Let Someone Join", isStreaming() ? "link" : "person.badge.plus") { [weak self] in self?.invite() }
        if inStream() {
            let up = chatUp, new = chatNew
            kit.add(menu, up ? "Minimize Chat" : new > 0 ? "Show Chat (\(new) new)" : "Show Chat", up ? "bubble.left.and.text.bubble.right" : "bubble.left.fill") { [weak self] in self?.showChat(!up) }
            if app.floating.form != .away { kit.add(menu, "Hide Chat", "eye.slash") { [weak self] in self?.app.floating.hide() } }
        }
        // The main window is hidden and can't ask, so the menu's second step does.
        for one in app.call.guests {
            sub(menu, app.call.name(of: one.id), "person.crop.circle") { list in
                if guestIDs.contains(one.id) {
                    personItems(list, kit, .guest(one.id))
                    list.addItem(.separator())
                }
                kit.add(list, "Take Out of the Room", "person.crop.circle.badge.xmark") { [weak self] in self?.app.call.remove(one.id) }
            }
        }
        sub(menu, "Move the Pill", "arrow.up.and.down.and.arrow.left.and.right") { fillPill($0, with: kit) }
        kit.add(menu, "Show Controls", "slider.horizontal.3") { [weak self] in self?.setOpen(.all) }
        menu.addItem(.separator())
        kit.add(menu, "Turn Off Presenter Mode", PresenterModeButton.icon, key: .presenter) { [weak self] in self?.back() }
    }

    /// With presenter mode off and several monitors: which to turn it on for, and how they show. From a right-click on the button, the menu bar and the Dock.
    func fillStart(_ menu: NSMenu, with kit: SnippetMenu) {
        let all = there()
        guard phase == .off else { return }
        // With one monitor there is nothing to pick.
        guard all.count > 1 else { return kit.add(menu, PresenterModeButton.name, PresenterModeButton.icon, key: .presenter) { [weak kit] in kit?.pressPresenter() } }
        sub(menu, PresenterModeButton.name, PresenterModeButton.icon) { list in
            if hasLastUsed(all) {
                kit.add(list, "Same as Last Time", nil, key: .presenter) { [weak kit] in kit?.pressPresenter() }
                list.addItem(.separator())
            }
            for one in all { kit.add(list, one.name, nil) { [weak self] in self?.start(on: one) } }
            kit.add(list, "All Monitors", nil) { [weak self] in self?.start(on: all) }
            list.addItem(.separator())
            for new in MonitorWay.allCases { kit.add(list, new.menuTitle, nil, checked: new == way) { [weak self] in self?.setWay(new) } }
        }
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
