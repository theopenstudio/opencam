import SwiftUI

struct OverlayStyleFields: View {
    @ObservedObject var review: OverlaySuggestions

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Used for suggestions and chat across all takes on this Mac.").font(.caption).foregroundStyle(.quiet)
            field("Logos", "Use the official mark once", $review.style.logos)
            field("Type and colors", "White type with a blue accent", $review.style.type)
            field("Motion", "Short fades, no bouncing", $review.style.motion)
            field("Examples", "Show diagrams beside me", $review.style.examples)
        }.disabled(review.running || review.chatting)
    }

    private func field(_ label: String, _ example: String, _ value: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption)
            TextField(example, text: Binding(get: { value.wrappedValue }, set: { value.wrappedValue = String($0.prefix(1500)) }),
                      axis: .vertical).lineLimit(1...4).textFieldStyle(.kitBox)
        }
    }
}

