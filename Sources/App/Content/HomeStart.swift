import SwiftUI

extension AppModel {
    /// What Record's own button waits for, so Home's waits for it too.
    var homeRecordWaits: Bool { isTaking || looking != nil || !prepared || placing || state == .finishing || startingContinuation || count != nil || present.phase != .off }

    /// Record on Home: starts the take at once, and Home stays. A recording that was cut short is asked about in Record first.
    func recordFromHome() {
        go(.record)
        guard room == .record, !canRecoverTake else { return }
        startHomeTake()
    }
}

/// Above Home's picture, always there: what films and hears you on the left, the ways to start on the right.
struct HomeStart: View {
    @ObservedObject var model: AppModel
    @ObservedObject var scene: SceneModel
    @ObservedObject var present: PresentModel

    init(model: AppModel) {
        self.model = model
        scene = model.scene
        present = model.present
    }

    var body: some View {
        // In a small window the names go first, then it takes two lines.
        ViewThatFits(in: .horizontal) {
            row(names: true)
            row(names: false)
            VStack(alignment: .leading, spacing: Kit.Space.s) {
                devices(names: false)
                HStack(spacing: Kit.Space.s) {
                    Spacer(minLength: 0)
                    ViewThatFits(in: .horizontal) {
                        starts
                        buttons.controlSize(.regular).fixedSize()
                    }
                }
            }
        }
        .padding(Kit.Space.s).frame(maxWidth: .infinity, alignment: .leading)
        .glass()
        .focusable(false)
    }

    private func row(names: Bool) -> some View {
        HStack(spacing: 7) {
            devices(names: names)
            Spacer(minLength: Kit.Space.m)
            starts
        }
    }

    private func devices(names: Bool) -> some View {
        HStack(spacing: 7) {
            HStack(spacing: 7) {
                HomeCameraPill(model: model, words: names).howTo("Camera, mic and format", nativeTooltip: false).showsHow(.camera)
                MicMenu(model: model, name: names ? Self.short(model.micName ?? "No mic") : nil)
                    .howTo("Camera, mic and format", nativeTooltip: false).showsHow(.mic)
            }
            .tourStop(.pickers, when: model.previewAtHome)
            HStack(spacing: 4) {
                if scene.hasScreen {
                    ScreenMenu(scene: scene, compact: !names, tip: false).showsHow(.screen)
                    let several = scene.screenCount > 1, desk = scene.screenCount == 0 ? scene.filmed : nil
                    Button { if let desk { scene.remove(desk.source) } else { scene.removeScreens() } } label: { Image(systemName: "xmark") }
                        .buttonStyle(.round(22)).accessibilityLabel(desk.map { "Turn off \($0.kind.name.lowercased())" } ?? (several ? "Remove all screens" : "Remove screen"))
                        .howTo("Remove screen", desk != nil ? "Turns the second camera off." : several ? "Remove all screens." : nil)
                } else {
                    AddScreenButton(scene: scene, compact: !names, tip: false).showsHow(.screen)
                }
            }
            .tourStop(.screen, when: model.previewAtHome)
        }
        .fixedSize()
    }

    /// A very long name would push the others into icons.
    static func short(_ name: String) -> String { name.count > 24 ? name.prefix(23).trimmingCharacters(in: .whitespaces) + "..." : name }

    private var starts: some View { buttons.controlSize(.large).fixedSize().tourStop(.start, when: model.previewAtHome) }

    private var buttons: some View {
        HStack(spacing: Kit.Space.s) {
            Button { model.recordFromHome() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "record.circle")
                    Text("Record now")
                }
            }
            .buttonStyle(.pill(tint: Kit.stop)).disabled(model.homeRecordWaits)
            .accessibilityLabel("Record now").howTo("1. Record", nativeTooltip: false).showsHow(.record)
            Button("Enter studio") { model.go(.record) }
                .buttonStyle(.pill)
                .howTo("Studio", "The Studio: your camera, your script and everything a take needs. Nothing is recorded until you press Record.", nativeTooltip: false)
            Button(present.phase == .starting ? "Starting" : "Open a room") { model.invite.open() }
                .buttonStyle(.pill).disabled(model.homeRecordWaits)
                .howTo("Open a room", nativeTooltip: false).showsHow(.stream)
        }
    }
}
