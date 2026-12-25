import SwiftUI

/// How one layout becomes the next. For the whole take.
struct LayoutChangesPicker: View {
    @ObservedObject var edit: EditorModel

    var body: some View {
        Picker("Layout Changes", selection: Binding(get: { edit.smooth }, set: { edit.setSmooth($0) })) {
            Text("Cut").tag(false)
            Text("Smooth").tag(true)
        }
        .pickerStyle(.menu)
    }
}
