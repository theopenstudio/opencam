import AppKit
import Capture
import Document
import SwiftUI

extension SceneModel {
    func pickScreens() {
        guard !SnippetWindows.isOff, !addingDisplays else { return }
        let displays = Monitor.all(first: NSApp.mainWindow)
        let host = SnippetHost(rootView: DisplayPicker(scene: self, displays: displays))
        let panel = SnippetPanel(host, level: .screenSaver, moves: true)
        panel.takesKeys = true
        panel.onKey = { [weak self] code in
            guard code == 53 else { return false }
            self?.closePicker()
            return true
        }
        displayPicker?.close()
        displayPicker = panel
        panel.center()
        panel.makeKeyAndOrderFront(nil)
    }

    func closePicker() {
        displayPicker?.close()
        displayPicker = nil
        desktopWindowPicker.forEach { $0.close() }
        desktopWindowPicker.removeAll()
    }

    func sharesDisplay(_ id: CGDirectDisplayID) -> Bool {
        (screen.monitorID == id && screen.region == nil) || monitors.values.contains { $0.monitorID == id && $0.region == nil }
    }

    func addDisplays(_ ids: [CGDirectDisplayID], skipShared: Bool = true, share: (ScreenCapture, CGDirectDisplayID) async throws -> Void = { try await $0.share($1) }) async {
        guard !addingDisplays else { return }
        addingDisplays = true
        defer { addingDisplays = false }
        var seen = Set<CGDirectDisplayID>()
        for id in ids where seen.insert(id).inserted {
            guard screenCount < Self.most else { break }
            if skipShared, sharesDisplay(id) { continue }
            var target: ScreenCapture?
            addScreen { target = $0 }
            guard let target else { break }
            do { try await share(target, id) }
            catch {
                target.onCancel?()
                expect(nil)
                onProblem?("Could not add a display. \(error.localizedDescription)")
                break
            }
        }
    }
}

struct DisplayPicker: View {
    @ObservedObject var scene: SceneModel
    let displays: [Monitor]
    @State private var picked: CGDirectDisplayID?
    @State private var areaDisplay: CGDirectDisplayID?
    @State private var area: CGRect?
    @State private var images: [CGDirectDisplayID: CGImage] = [:]
    private enum Peek: Equatable {
        case display(CGDirectDisplayID)
        case source(CardSource)
    }
    @State private var peek: Peek?
    @State private var peekImage: CGImage?

    private var previewsArePrivate: Bool {
        scene.shared.allSatisfy { scene.capture(of: $0)?.allowsPrivatePickerPreview == true }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add screen").font(.kit(.title))
            if scene.screenCount >= SceneModel.most {
                Text("Four screens are shared. Remove one to add another.").font(.kit(.small))
            }
            if previewsArePrivate, let id = areaDisplay, let image = images[id] {
                regionPicker(image, display: id)
            } else {
                displayChoices
            }
        }
        .padding(18).frame(width: 470, height: 462, alignment: .topLeading)
        .foregroundStyle(.white).icy(18).environment(\.colorScheme, .dark)
        .overlay {
            if previewsArePrivate, let peekImage {
                Image(decorative: peekImage, scale: 1)
                    .resizable().scaledToFit().frame(width: 310, height: 180)
                    .padding(5).background(.black, in: RoundedRectangle(cornerRadius: 9))
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .task(id: peek) {
            peekImage = nil
            let target = peek
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, previewsArePrivate else { return }
            switch target {
            case let .display(id):
                peekImage = images[id]
            case let .source(source):
                scene.capture(of: source)?.thumbnail { image in
                    Task { @MainActor in
                        guard peek == target else { return }
                        peekImage = image
                    }
                }
            case nil: break
            }
        }
    }

    private var displayChoices: some View {
        VStack(alignment: .leading, spacing: 14) {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 190))], spacing: 12) {
                    ForEach(displays) { display in
                        let shared = scene.sharesDisplay(display.id)
                        let on = picked == display.id
                        Button { picked = on ? nil : display.id } label: {
                            MonitorTile(monitor: display, picture: previewsArePrivate ? images[display.id] : nil, width: 190, on: shared || on)
                        }
                        .buttonStyle(.plain).accessibilityLabel(display.name)
                        .onHover { hover(.display(display.id), over: $0) }
                        .disabled(scene.screenCount >= SceneModel.most)
                        .task {
                            guard !SnippetWindows.isOff, CGPreflightScreenCaptureAccess() else { return }
                            images[display.id] = await ScreenCapture.still(of: display.id, width: 440)
                        }
                    }
                }
            }.frame(height: displays.count > 2 ? 218 : 156)
            if !scene.shared.isEmpty {
                Text("Currently sharing").font(.kit(.title))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 98))], spacing: 6) {
                    ForEach(scene.shared, id: \.self) { source in
                        let name = scene.screenName(source)
                        HStack(spacing: 4) {
                            Text(name).lineLimit(1)
                            Spacer(minLength: 0)
                            Button { scene.remove(source) } label: { Image(systemName: "xmark") }
                                .buttonStyle(.plain).accessibilityLabel("Stop sharing \(name)")
                        }
                        .font(.kit(.small)).padding(6)
                        .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
                        .onHover { hover(.source(source), over: $0) }
                    }
                }
            }
            HStack {
                Menu("Window or app") {
                    Button("Click a window on the desktop") { scene.pickDesktopWindow() }
                        .disabled(!CGPreflightScreenCaptureAccess())
                    Button("Open macOS picker…") {
                        scene.closePicker()
                        scene.addScreen { $0.choose(windowOrAppOnly: true) }
                    }
                }.disabled(scene.screenCount >= SceneModel.most)
                Button("Choose area…") {
                    area = nil
                    peek = nil
                    areaDisplay = picked
                }.buttonStyle(.pill).disabled(!previewsArePrivate || picked.flatMap { images[$0] } == nil)
                Spacer()
                Button("Cancel") { scene.closePicker() }.buttonStyle(.pill)
                Button("Add selected") {
                    guard let picked else { return }
                    scene.closePicker()
                    Task { await scene.addDisplays([picked]) }
                }.buttonStyle(.pillMain).disabled(picked.map(scene.sharesDisplay) ?? true)
            }
        }
    }

    private func hover(_ target: Peek, over: Bool) {
        if over { peek = target }
        else if peek == target { peek = nil }
    }

    private func regionPicker(_ image: CGImage, display: CGDirectDisplayID) -> some View {
        let ratio = Double(image.width) / Double(image.height)
        let width = min(434.0, 338 * ratio)
        let height = width / ratio
        return VStack(alignment: .leading, spacing: 12) {
            Text("Drag over the area you want to share.").font(.kit(.small))
            Image(decorative: image, scale: 1).resizable()
                .frame(width: width, height: height)
                .overlay(alignment: .topLeading) {
                    if let area {
                        Rectangle().strokeBorder(.white, lineWidth: 2)
                            .background(.purple.opacity(0.25))
                            .frame(width: area.width * width, height: area.height * height)
                            .offset(x: area.minX * width, y: area.minY * height)
                    }
                }
                .gesture(DragGesture(minimumDistance: 4).onChanged { drag in
                    let a = CGPoint(x: drag.startLocation.x / width, y: drag.startLocation.y / height)
                    let b = CGPoint(x: drag.location.x / width, y: drag.location.y / height)
                    area = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
                        .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
                })
            HStack {
                Button("Back") { areaDisplay = nil }.buttonStyle(.pill)
                Spacer()
                Button("Cancel") { scene.closePicker() }.buttonStyle(.pill)
                Button("Add area") {
                    guard let area, !area.isEmpty else { return }
                    scene.closePicker()
                    Task {
                        await scene.addDisplays([display], skipShared: false) { capture, id in
                            try await capture.share(id, region: area)
                        }
                    }
                }.buttonStyle(.pillMain).disabled(area?.isEmpty ?? true)
            }
        }
    }
}

extension SceneModel {
    func pickDesktopWindow() {
        closePicker()
        guard !SnippetWindows.isOff, CGPreflightScreenCaptureAccess(), screenCount < Self.most,
              let top = NSScreen.screens.first?.frame.maxY else { return }
        for display in NSScreen.screens {
            let picker = DesktopWindowTarget(top: top) { [weak self] id in
                guard let self else { return }
                closePicker()
                guard let id else { return }
                var capture: ScreenCapture?
                addScreen { capture = $0 }
                guard let capture else { return }
                Task {
                    do { try await capture.share(window: id) }
                    catch {
                        capture.onCancel?()
                        self.expect(nil)
                        self.onProblem?("Could not add the window. \(error.localizedDescription)")
                    }
                }
            }
            let panel = SnippetPanel(picker, level: .screenSaver)
            panel.takesKeys = true
            panel.onKey = { [weak self] (key: UInt16) in
                guard key == 53 else { return false }
                self?.closePicker()
                return true
            }
            panel.acceptsMouseMovedEvents = true
            panel.setFrame(display.frame, display: true)
            desktopWindowPicker.append(panel)
            panel.orderFrontRegardless()
        }
        desktopWindowPicker.first { $0.frame.contains(NSEvent.mouseLocation) }?.makeKey()
    }
}

private final class DesktopWindowTarget: NSView {
    let top: CGFloat
    let select: (CGWindowID?) -> Void
    private var outline = CGRect.zero

    init(top: CGFloat, select: @escaping (CGWindowID?) -> Void) {
        self.top = top
        self.select = select
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.inVisibleRect, .mouseMoved, .mouseEnteredAndExited, .activeAlways],
                                       owner: self, userInfo: nil))
    }

    override func mouseMoved(with event: NSEvent) {
        outline = target()?.box ?? .zero
        needsDisplay = true
    }

    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }

    override func mouseExited(with event: NSEvent) {
        outline = .zero
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        if let id = target()?.id { select(id) }
    }

    override func rightMouseDown(with event: NSEvent) { select(nil) }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.12).setFill()
        dirtyRect.fill()
        guard !outline.isEmpty else { return }
        NSColor.systemPurple.setStroke()
        let path = NSBezierPath(rect: outline.insetBy(dx: 2, dy: 2))
        path.lineWidth = 4
        path.stroke()
    }

    private func target() -> (id: CGWindowID, box: CGRect)? {
        let mouse = NSEvent.mouseLocation
        let point = CGPoint(x: mouse.x, y: top - mouse.y)
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        for info in windows {
            guard info[kCGWindowLayer as String] as? Int == 0,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary), rect.contains(point) else { continue }
            guard info[kCGWindowOwnerPID as String] as? Int32 != ProcessInfo.processInfo.processIdentifier,
                  let id = info[kCGWindowNumber as String] as? CGWindowID, let window else { return nil }
            let onScreen = CGRect(x: rect.minX, y: top - rect.maxY, width: rect.width, height: rect.height)
            return (id, convert(window.convertFromScreen(onScreen), from: nil))
        }
        return nil
    }
}
