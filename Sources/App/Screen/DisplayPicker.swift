import Capture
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
    }

    func sharesDisplay(_ id: CGDirectDisplayID) -> Bool {
        screen.monitorID == id || monitors.values.contains { $0.monitorID == id }
    }

    func addDisplays(_ ids: [CGDirectDisplayID], share: (ScreenCapture, CGDirectDisplayID) async throws -> Void = { try await $0.share($1) }) async {
        guard !addingDisplays else { return }
        addingDisplays = true
        defer { addingDisplays = false }
        var seen = Set<CGDirectDisplayID>()
        for id in ids where seen.insert(id).inserted {
            guard screenCount < Self.most else { break }
            if sharesDisplay(id) { continue }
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
    @State private var picked: Set<CGDirectDisplayID> = []
    @State private var images: [CGDirectDisplayID: CGImage] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add screen").font(.kit(.title))
            if scene.screenCount >= SceneModel.most {
                Text("Four screens are shared. Remove one to add another.").font(.kit(.small))
            }
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 190))], spacing: 12) {
                    ForEach(displays) { display in
                        let shared = scene.sharesDisplay(display.id)
                        let on = picked.contains(display.id)
                        Button { picked.formSymmetricDifference([display.id]) } label: {
                            MonitorTile(monitor: display, picture: images[display.id], width: 190, on: shared || on)
                        }
                        .buttonStyle(.plain).accessibilityLabel(display.name)
                        .disabled(shared || !on && picked.count + scene.screenCount >= SceneModel.most)
                        .task {
                            guard !SnippetWindows.isOff, CGPreflightScreenCaptureAccess() else { return }
                            images[display.id] = await ScreenCapture.still(of: display.id, width: 440)
                        }
                    }
                }
            }.frame(height: displays.count > 2 ? 320 : 156)
            HStack {
                Button("App or window…") { scene.closePicker(); scene.addScreen() }.buttonStyle(.pill)
                    .disabled(scene.screenCount >= SceneModel.most)
                Spacer()
                Button("Cancel") { scene.closePicker() }.buttonStyle(.pill)
                Button("Add selected") {
                    let ids = displays.map(\.id).filter(picked.contains)
                    scene.closePicker()
                    Task { await scene.addDisplays(ids) }
                }.buttonStyle(.pillMain).disabled(picked.isEmpty)
            }
        }
        .padding(18).frame(width: 470).foregroundStyle(.white).icy(18).environment(\.colorScheme, .dark)
    }
}
