import Call
import SwiftUI

/// A notice by the pill while you present: who waits to come in, that the link is copied, what became of a take, why nobody can join, or a message.
/// The main window is hidden then, so this is where it is said. It makes no sound and never takes the front.
struct PresentDoor: View {
    let says: PresentModel.Door
    /// How whoever waits looks. nil: their page sent no picture.
    var face: NSImage?
    /// The color of whoever wrote.
    var tint = ChatTint.you
    var letIn: () -> Void = {}
    var deny: () -> Void = {}
    /// A click on a message.
    var read: () -> Void = {}
    /// The two answers about the recording.
    var keep: () -> Void = {}
    var end: () -> Void = {}
    var discard: (() -> Void)?
    var record: () -> Void = {}
    var pause: () -> Void = {}
    var close: () -> Void = {}

    var body: some View {
        card
            .padding(.horizontal, 14).padding(.vertical, 11)
            .foregroundStyle(.white)
            .icy(Kit.Corner.card)
            .fixedSize()
    }

    @ViewBuilder private var card: some View {
        switch says {
        case let .ending(question):
            EndCard(question: question, keep: keep, yes: end, discard: discard)
        case .copied:
            Label("Link copied. Send it to who should join.", systemImage: "link").font(.kit(.row))
        case let .done(words):
            Label(words, systemImage: "checkmark.circle.fill").font(.kit(.row))
        case .tip:
            Label("Drag this pill anywhere. Right-click it for a corner.", systemImage: "arrow.up.and.down.and.arrow.left.and.right").font(.kit(.row))
        case let .cant(why):
            Label(why, systemImage: "exclamationmark.triangle.fill").font(.kit(.row)).frame(width: 270, alignment: .leading).fixedSize(horizontal: false, vertical: true)
        case let .guest(said):
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 8) {
                    let kind = said.kind
                    Image(systemName: kind.icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(kind.color).padding(.top, 1).accessibilityHidden(true)
                    Text(said.words).font(.kit(.title)).lineLimit(8).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button(action: close) { Image(systemName: "xmark") }.buttonStyle(.round(22)).focusable(false).help("Hides this message.").accessibilityLabel("Close")
                }
                HStack {
                    Spacer()
                    if case .started = said { Button("Pause", action: pause).buttonStyle(.pill).focusable(false).help("Pauses the recording. It goes on when you press Continue.") } else { RecordNow(act: record) }
                }
            }
            .frame(width: 262)
        case let .message(_, name, text):
            Button(action: read) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Circle().fill(tint).frame(width: 8, height: 8).accessibilityHidden(true)
                        Text(verbatim: name).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                    }
                    Text(verbatim: text).font(.system(size: 13)).lineLimit(3).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                }
                .frame(width: 262, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain).focusable(false).help("Open the chat")
            .accessibilityLabel("Message from \(name): \(text)").accessibilityHint("Opens the chat")
        case let .knock(one, more, letting):
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    picture(one.name)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(one.name) wants to join").font(.kit(.title)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        if more > 0 { Text("and \(more) more").font(.kit(.small)) }
                    }
                    Spacer(minLength: 0)
                }
                HStack(spacing: 8) {
                    Spacer()
                    Button("Not now", action: deny).buttonStyle(.pill).focusable(false)
                    Button(letting ? "Letting in" : "Let in", action: letIn).buttonStyle(.pillMain).disabled(letting).focusable(false)
                }
            }
            .frame(width: 262)
        }
    }

    private func picture(_ name: String) -> some View {
        Group {
            if let face {
                Image(nsImage: face).resizable().scaledToFill()
            } else {
                Text(String(name.prefix(1)).uppercased()).font(.system(size: 17, weight: .semibold)).frame(maxWidth: .infinity, maxHeight: .infinity).background(Kit.on)
            }
        }
        .frame(width: 40, height: 40)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(Kit.line))
        .accessibilityHidden(true)
    }
}

extension NotRecording.Notice {
    var kind: NoticeKind { if case .started = self { .recording } else { .careful } }
}

/// Record in the notice that says you aren't: red and with its word, as everywhere.
struct RecordNow: View {
    let act: () -> Void

    var body: some View {
        Button(action: act) {
            Label("Record", systemImage: "record.circle.fill").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white)
                .padding(.horizontal, 12).frame(height: 28).background(Kit.stop, in: Capsule()).contentShape(Capsule())
        }
        .buttonStyle(.plain).focusable(false).howTo("Record")
    }
}
