import Document
import SwiftUI

/// What the bottom row keeps out of the way: marks with keys of their own, the script's place, and starting over.
struct StudioMore: View {
    @ObservedObject var model: AppModel
    @ObservedObject var prompter: PrompterModel
    @ObservedObject var call: CallModel
    @State private var panel = MarkSettings.Panel.cutIn
    @State private var shown = false

    var body: some View {
        Menu {
            Button("Cut In  (I)") { model.markIn() }.disabled(!model.isTaking)
            Button("Cut Out  (O)") { model.markOut() }.disabled(!model.isTaking || !model.cutting)
            Button("Back Line  (B)") { model.back() }.disabled(prompter.script == nil)
            Menu("How Far They Go") {
                Button("Cut In...") { open(.cutIn) }
                Button("Cut Out...") { open(.cutOut) }
                Button("Back Line...") { open(.back) }
                Button("Scrap...") { open(.scrap) }
            }
            Divider()
            Button("Script: Beside, Over or Off  (T)") { model.nextLayout() }
            if model.isTaking, model.over == nil {
                Divider()
                Button("Restart...  (Cmd R)") { model.end(.restart) }
                Button("Cancel Recording...  (Cmd Delete)", role: .destructive) { model.end(.cancel) }
            }
            if model.rooms.here != nil {
                Divider()
                Button("Leave Room") { model.askLeave() }.disabled(model.leaving != nil || model.state == .finishing)
            }
        } label: { ControlFace(title: "More", key: "", icon: "ellipsis") }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).focusable(false)
            .endTarget(.cancel)
            .howTo("The Control bar in the Studio")
            .popover(isPresented: $shown, arrowEdge: .top) { MarkSettingsView(settings: model.markSettings, panel: panel).kitSheet() }
    }

    private func open(_ one: MarkSettings.Panel) {
        panel = one
        shown = true
    }
}
