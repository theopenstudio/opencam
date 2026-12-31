import AppKit
import Assist
import Capture
import Combine
import Interop
import Network
import SwiftUI

/// The Mac's network route and AI clients configured to use OpenCam.
@MainActor
final class WindowStatusModel: ObservableObject {
    @Published private(set) var online: Bool?
    @Published private(set) var agents: [AgentClient] = []
    private let monitor = NWPathMonitor()
    private var activated: AnyCancellable?
    private var checking = false

    init() {
        guard NSClassFromString("XCTestCase") == nil else { online = true; return }
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor in if let self, self.online != online { self.online = online } }
        }
        monitor.start(queue: DispatchQueue(label: "OpenCam.network"))
        activated = NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in self?.refresh() }
        refresh()
    }

    deinit { monitor.cancel() }

    func refresh() {
        guard NSClassFromString("XCTestCase") == nil, !checking else { return }
        checking = true
        let program = AgentSettings.program
        Task {
            let connected = await Task.detached(priority: .utility) {
                AgentClient.allCases.filter { $0.connected == program }
            }.value
            if agents != connected { agents = connected }
            checking = false
        }
    }
}

/// Always in the upper right of the main window, above the current room.
struct WindowStatus: View {
    @ObservedObject var model: AppModel
    @ObservedObject var library: LibraryModel
    @ObservedObject var recordings: TakeLibrary
    @ObservedObject var jobs: JobCenter
    @ObservedObject var ai = AIConnections.shared
    @ObservedObject var storage = StorageRegistry.shared
    @StateObject private var system = WindowStatusModel()
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        HStack(spacing: 8) {
            if model.previewAtHome, model.edit == nil {
                TimelineView(.everyMinute) { context in
                    KitLabel(context.date.formatted(.dateTime.weekday(.wide).month(.wide).day().locale(Locale(identifier: "en_US"))))
                }
                .padding(.leading, 16)
            }
            Spacer(minLength: 0)
            HeaderRecordingControls(model: model)
            icons
        }
        .frame(height: 32)
        .overlayPreferenceValue(StatusTipKey.self) { tip in
            if let tip {
                GeometryReader { geometry in
                    StatusTipLayout(icon: geometry[tip.anchor]) { StatusTipPill(text: tip.text) }
                }
                .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .onReceive(Timer.publish(every: 5, on: .main, in: .common).autoconnect()) { _ in system.refresh() }
    }

    private var icons: some View {
        HStack(spacing: 8) {
            cameraStatus
            microphoneStatus
            status(system.online == false ? "wifi.slash" : "wifi",
                   system.online.map { $0 ? "Internet available" : "No internet connection" } ?? "Checking internet connection",
                   tint: system.online == true ? Kit.green : system.online == false ? Kit.amber : Kit.quiet) {
                systemSettings("com.apple.Network-Settings.extension")
            }
            AISettingsButton(page: .connections) {
                symbol(aiReady ? "circle.fill" : "circle", color: aiReady ? Kit.green : ai.connected == nil ? Kit.quiet : Kit.amber, title: aiReady || ai.connected == nil ? "AI" : "Connect AI")
            }
            .buttonStyle(.plain).focusable(false).modifier(StatusHover(text: aiDescription))
            if jobs.active > 0 {
                status("clock", "\(jobs.active) active \(jobs.active == 1 ? "job" : "jobs")", title: "Jobs \(jobs.active)", tint: Kit.green) {
                    if model.page == .jobs { jobs.close() } else { model.go(.jobs) }
                }
            }
            storageStatus
        }
        .padding(.horizontal, 8).readingGlass(16)
    }

    private var cameraConnected: Bool { model.cameraAllowed && !model.cameras.isEmpty && !model.noPicture }
    private var cameraDescription: String {
        if !model.cameraAllowed { return "Camera permission needed" }
        if !model.prepared { return "Checking cameras" }
        if model.cameras.isEmpty { return model.detectedCameras.isEmpty ? "No camera connected\n\(model.noCameraText)" : "No camera chosen\n\(model.noCameraText)" }
        let selected = model.cameras.filter { $0.id == model.cameraID || (!model.ownCard && $0.id == model.secondID) }
        let names = selected.isEmpty ? model.cameras.map(\.name) : selected.map(\.name)
        let others = model.cameras.filter { !selected.contains($0) }.map(\.name)
        var lines = ["\(model.noPicture ? "Camera unavailable" : "Camera connected"): \(names.joined(separator: ", "))"]
        if !model.cameraOn { lines.append("Preview off") }
        if !selected.isEmpty, !others.isEmpty { lines.append("Also available: \(others.joined(separator: ", "))") }
        return lines.joined(separator: "\n")
    }

    @ViewBuilder private var cameraStatus: some View {
        let icon = cameraConnected || !model.prepared ? "video" : "video.slash"
        let tint = cameraConnected ? Kit.green : model.prepared ? Kit.amber : Kit.quiet
        if model.cameraAllowed {
            Menu {
                if model.cameras.isEmpty {
                    if !model.prepared { Text("Checking cameras") } else if model.detectedCameras.isEmpty { Text("No camera connected") }
                    ForEach(model.detectedCameras) { camera in Button(camera.name) { model.useHiddenCamera(camera.id) }.disabled(model.state != .idle) }
                }
                else {
                    ForEach(model.cameras) { camera in
                        Button { chooseCamera(camera.id) } label: {
                            if model.cameraOn, model.cameraID == camera.id || (!model.ownCard && model.secondID == camera.id) { Label(camera.name, systemImage: "checkmark") }
                            else { Text(camera.name) }
                        }.disabled(model.state != .idle)
                    }
                    if let first = model.cameras.first(where: { $0.id == model.cameraID }) ?? model.cameras.first {
                        let others = model.cameras.filter { $0.id != first.id }
                        if others.count == 1, let second = others.first {
                            Button("Both") { chooseCamera(first.id, second: second.id) }.disabled(model.state != .idle)
                        } else if others.count > 1 {
                            Menu("Two cameras") {
                                ForEach(others) { second in Button("\(first.name) + \(second.name)") { chooseCamera(first.id, second: second.id) } }
                            }.disabled(model.state != .idle)
                        }
                    }
                }
                if model.cameraOn {
                    Divider()
                    Button("Turn camera off") { model.declinePreview() }.disabled(model.state != .idle || model.warming)
                }
                Divider()
                Button("Camera settings") { settings(.cameras) }
            } label: { symbol(icon, color: tint, title: "Camera") }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().focusable(false)
                .modifier(StatusHover(text: cameraDescription))
        } else {
            status(icon, cameraDescription, title: "Camera", tint: tint) { systemSettings("com.apple.preference.security?Privacy_Camera") }
        }
    }

    private func chooseCamera(_ first: String, second: String? = nil) {
        if model.cameraUnseen { model.go(.record) }
        guard !model.cameraUnseen else { return }
        model.choosePreviewCamera(first, second: second)
    }

    private var micConnected: Bool { model.micAllowed && !model.mics.isEmpty && !model.noSound }
    private var micDescription: String {
        if !model.micAllowed { return "Microphone permission needed" }
        if !model.prepared { return "Checking microphones" }
        if model.mics.isEmpty { return "No microphone connected" }
        if model.noSound { return "Microphone unavailable: \(model.micName ?? "No sound")" }
        var lines = ["Microphone connected: \(model.micName ?? model.mics.map(\.name).joined(separator: ", "))"]
        if let advice = model.micAdvice { lines.append(advice.text) } else if model.micLikeCamera { lines.append("This is the camera's own mic") }
        if model.muted { lines.append("Muted") }
        let others = model.mics.filter { $0.id != model.micID }.map(\.name)
        if !others.isEmpty, model.micName != nil { lines.append("Also available: \(others.joined(separator: ", "))") }
        return lines.joined(separator: "\n")
    }

    @ViewBuilder private var microphoneStatus: some View {
        let icon = !model.muted && (micConnected || !model.prepared) ? "mic" : "mic.slash"
        let tint = model.muted || model.micAdvice != nil ? Kit.amber : micConnected ? Kit.green : model.prepared ? Kit.amber : Kit.quiet
        if model.micAllowed {
            Menu {
                if !model.mics.isEmpty { MicrophonePicker(model: model); Divider() }
                else { Text(model.prepared ? "No microphone connected" : "Checking microphones") }
                Button(model.muted ? "Unmute microphone" : "Mute microphone") { model.toggleMute() }
                    .disabled(model.mics.isEmpty)
                Divider()
                Button("Sound Input Settings") { systemSettings("com.apple.Sound-Settings.extension?input") }
            } label: { symbol(icon, color: tint, title: "Mic") }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().focusable(false)
                .modifier(StatusHover(text: micDescription))
        } else {
            status(icon, micDescription, title: "Mic", tint: tint) { systemSettings("com.apple.preference.security?Privacy_Microphone") }
        }
    }

    private var aiReady: Bool { ai.connected?.isEmpty == false || ai.kieKey || !system.agents.isEmpty }
    private var aiDescription: String {
        let names = AIEngine.allCases.filter { ai.connected?.contains($0) == true }.map(\.label)
            + (ai.kieKey ? ["KIE key saved"] : []) + system.agents.map { "\($0.label) access" }
        if !names.isEmpty { return "AI: \(names.joined(separator: ", "))" }
        return ai.connected == nil ? "Checking AI connections" : "Connect AI"
    }

    private var storageStatus: some View {
        let drives = storage.drives(recordings: recordings.root, footage: library)
        let connected = drives.filter(\.connected).count
        let title = drives.isEmpty ? "Storage" : "Storage \(connected)/\(drives.count)"
        let description = (model.lowDisk ? ["Recording disk is low on space"] : []) + (drives.isEmpty ? ["Register your storage drives"] : drives.map(\.status))
        return status("externaldrive", description.joined(separator: "  ·  "), title: title, tint: model.lowDisk ? Kit.amber : drives.isEmpty ? Kit.quiet : connected == drives.count ? Kit.green : Kit.amber) { settings(.storage) }
    }

    private func settings(_ tab: SettingsTab) {
        tab.pick()
        NSApp.activate(ignoringOtherApps: true)
        openSettings()
    }

    private func systemSettings(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:" + pane) { NSWorkspace.shared.open(url) }
    }

    private func status(_ icon: String, _ description: String, title: String? = nil, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) { symbol(icon, color: tint, title: title) }
            .buttonStyle(.plain).focusable(false).modifier(StatusHover(text: description))
    }

    private func symbol(_ icon: String, color: Color, title: String? = nil) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 14, weight: .medium)).foregroundStyle(color)
            if let title { Text(title).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white) }
        }
        .padding(.horizontal, 3).frame(height: 26).contentShape(Rectangle()).fixedSize()
    }

}

/// The hovered symbol's label and its bounds, so the pill stays underneath it as the window changes size.
private struct StatusTip {
    let text: String
    let anchor: Anchor<CGRect>
}

private struct StatusTipKey: PreferenceKey {
    static let defaultValue: StatusTip? = nil

    static func reduce(value: inout StatusTip?, nextValue: () -> StatusTip?) {
        if let next = nextValue() { value = next }
    }
}

private struct StatusHover: ViewModifier {
    let text: String
    @State private var over = false

    func body(content: Content) -> some View {
        content
            .howTo("Window status", text, nativeTooltip: false)
            .accessibilityLabel(text)
            .onHover { over = $0 }
            .anchorPreference(key: StatusTipKey.self, value: .bounds) { over ? StatusTip(text: text, anchor: $0) : nil }
    }
}

/// An immediate, light pill with dark words. The symbol stays in place and the pill cannot catch the mouse.
struct StatusTipPill: View {
    let text: String

    var body: some View {
        Text(text).font(.system(size: 12, weight: .medium))
            .multilineTextAlignment(.center).foregroundStyle(Color(hex: 0x112233))
            .padding(.horizontal, 11).padding(.vertical, 6)
            .background(.white, in: Capsule())
    }
}

/// Center the pill under the symbol, except at the window edge where it must fit inside.
struct StatusTipLayout: Layout {
    let icon: CGRect

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let pill = subviews.first else { return }
        let width = min(420, bounds.width)
        let ideal = pill.sizeThatFits(.unspecified)
        let size = ideal.width > width ? pill.sizeThatFits(.init(width: width, height: nil)) : ideal
        let x = min(max(icon.midX - size.width / 2, 0), max(0, bounds.width - size.width))
        pill.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + icon.maxY + 6), anchor: .topLeading, proposal: .init(size))
    }
}


/// The window's recording controls, available from both Studio and the editor.
struct HeaderRecordingControls: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 5) {
            if model.isTaking, model.ending?.inHeader == true {
                Text("Are you sure?").font(.kit(.small)).fixedSize()
                Button("Save") { model.endAnyway() }
                    .buttonStyle(.pillMain).accessibilityLabel("Save recording")
                Button("Trash") { model.discardFromHeader() }
                    .buttonStyle(.pill).foregroundStyle(Kit.warn).accessibilityLabel("Trash recording")
                Button { model.keepRecording() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.pill).accessibilityLabel("Keep recording")
            } else if model.isTaking {
                let paused = model.state == .paused
                Button { model.pressPause() } label: {
                    Label(paused ? "Resume" : "Pause", systemImage: paused ? "play.fill" : "pause.fill")
                }
                .buttonStyle(.pill).disabled(model.placing)
                .howTo("Pause, Resume")
                Button("End") { model.askToEndFromHeader() }
                    .buttonStyle(.pill).accessibilityLabel("End recording").howTo("Stop")
                    .disabled(model.ending != nil || model.placing)
            } else if model.state == .finishing {
                Text("Saving…").font(.kit(.small)).foregroundStyle(.quiet)
            } else {
                let title = model.edit == nil ? "Record" : "New recording"
                Button { model.recordFromHeader() } label: {
                    Label(title, systemImage: "record.circle")
                }
                .buttonStyle(.pill).howTo("Record")
                .disabled(!model.canRecordFromHeader)
            }
        }
        .controlSize(.small).fixedSize().focusable(false)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("header-recording-controls")
    }
}
