import Document
import SwiftUI

/// Beside Add screen, in Record. With more than one monitor it asks which.
struct PresentButton: View {
    @ObservedObject var present: PresentModel
    var compact = false

    var body: some View {
        Button { present.press() } label: {
            HStack(spacing: 5) {
                Image(systemName: "rectangle.inset.filled.and.person.filled")
                if !compact { Text(present.phase == .starting ? "Starting" : "Present") }
            }
        }
        .buttonStyle(.pill).disabled(present.phase != .off).accessibilityLabel("Present").howTo("Present")
        .popover(isPresented: $present.choosing, arrowEdge: .bottom) { PresentChoices(present: present) }
        .contextMenu {
            if present.phase == .off, present.there().count > 1 {
                ForEach(present.there()) { one in Button("Present \(one.name)") { present.start(on: one) } }
                Button("Present All Monitors") { present.start(on: present.there()) }
                Divider()
                ForEach(MonitorWay.allCases) { way in Toggle(way.menuTitle, isOn: Binding(get: { present.way == way }, set: { _ in present.setWay(way) })) }
            }
        }
    }
}

/// A picture and the name of each monitor. Tick one or more, then Present.
struct PresentChoices: View {
    @ObservedObject var present: PresentModel
    private static let width = 190.0

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Which monitors do you present?").font(.kit(.title))
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(Self.width), spacing: 12, alignment: .top), count: min(3, max(1, present.choices.count))), alignment: .leading, spacing: 12) {
                ForEach(present.choices) { one in
                    let on = present.ticked.contains(one.id)
                    Button { present.tick(one) } label: { MonitorTile(monitor: one, picture: present.pictures[one.id], width: Self.width, on: on) }
                        .buttonStyle(.plain).accessibilityLabel(one.name).accessibilityAddTraits(on ? .isSelected : [])
                        .accessibilityHint(on ? "Takes it out" : "Adds it")
                }
            }
            if present.ticked.count > 1 {
                HStack(spacing: 8) {
                    KitLabel("Show")
                    KitTabs(tabs: MonitorWay.allCases.map { (tag: $0, name: $0.label, icon: Self.icon($0)) }, picked: Binding(get: { present.way }, set: { present.setWay($0) }))
                        .accessibilityElement(children: .contain).accessibilityLabel("How the monitors show")
                }
            }
            HStack(spacing: 8) {
                Button("All monitors") { present.tickAll() }.buttonStyle(.pill(on: present.allTicked)).accessibilityAddTraits(present.allTicked ? .isSelected : [])
                Spacer(minLength: 12)
                Button("Present") { present.startTicked() }.buttonStyle(.pillMain).keyboardShortcut(.defaultAction).disabled(present.ticked.isEmpty)
            }
        }
        .padding(16).fixedSize(horizontal: false, vertical: true)
        .frame(width: CGFloat(min(3, max(1, present.choices.count))) * (Self.width + 12) + 20)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }

    private static func icon(_ way: MonitorWay) -> String {
        switch way {
        case .follow: "cursorarrow"
        case .side: "rectangle.split.2x1"
        case .staggered: "rectangle.on.rectangle"
        }
    }
}

private struct MonitorTile: View {
    let monitor: Monitor, picture: CGImage?, width: Double, on: Bool
    @State private var over = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ZStack {
                Kit.fill
                if let picture { Image(decorative: picture, scale: 1).resizable().scaledToFit() } else { Image(systemName: "display").font(.system(size: 26, weight: .light)).foregroundStyle(.quiet) }
            }
            .frame(width: width, height: width * 0.625)
            .clipShape(RoundedRectangle(cornerRadius: Kit.Corner.small, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Kit.Corner.small, style: .continuous).strokeBorder(on ? .white : over ? .white.opacity(0.6) : Kit.line, lineWidth: on || over ? 2 : 1))
            .overlay(alignment: .topTrailing) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 18, weight: .semibold))
                    .symbolRenderingMode(.palette).foregroundStyle(on ? .black : .white.opacity(0.85), on ? .white : .white.opacity(0.85))
                    .shadow(color: .black.opacity(0.5), radius: 2).padding(7)
            }
            Text(monitor.name).font(.kit(.small)).lineLimit(1).truncationMode(.middle).frame(width: width, alignment: .leading)
        }
        .contentShape(Rectangle())
        .onHover { over = $0 }
    }
}
