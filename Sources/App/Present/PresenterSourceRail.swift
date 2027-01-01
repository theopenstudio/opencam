import Document
import SwiftUI

/// The rail is a second nonactivating panel. Its width can change without moving the recording controls.
struct PresenterSourceRail: View {
    static let padding = 6.0
    static let spacing = 5.0
    static let header = 52.0

    let sources: [PresenterSource]
    let focused: CardSource?
    let activeSpeaker: Bool
    let canUseActiveSpeaker: Bool
    let expanded: Bool
    var collapsed = false
    let size: CGSize
    let focus: (CardSource) -> Void
    let showAll: () -> Void
    let showSpeaker: () -> Void
    let toggleExpanded: () -> Void
    var toggleCollapsed: () -> Void = {}
    let hover: () -> Void
    @ObservedObject var thumbnails: PresenterRailThumbnails
    var followingMe = false
    var followed: CardSource? = nil
    var pinned: CardSource? = nil
    var followMe: () -> Void = {}
    var pin: (CardSource) -> Void = { _ in }
    var stackFaces: (() -> Void)?
    var removable: Set<CardSource> = []
    var remove: (CardSource) -> Void = { _ in }


    static func width(expanded: Bool, collapsed: Bool = false) -> Double { collapsed ? 42 : expanded ? 166 : 118 }
    static func itemHeight(expanded: Bool) -> Double { expanded ? 101 : 82 }

    static func height(for count: Int, expanded: Bool, collapsed: Bool = false) -> Double {
        if collapsed { return 40 }
        return padding * 2 + header + Double(count) * (itemHeight(expanded: expanded) + spacing)
    }

    var body: some View {
        Group {
            if collapsed {
                Button(action: toggleCollapsed) {
                    Image(systemName: "chevron.left").font(.system(size: 12, weight: .semibold))
                        .frame(width: 28, height: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Show presenter sources")
                .help("Show presenter sources")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: Self.spacing) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 2) {
                Button(action: followMe) {
                    if expanded {
                        Label("Follow me", systemImage: "person.fill.viewfinder")
                    } else {
                        Text("Follow me")
                    }
                }
                .buttonStyle(.pill(on: followingMe))
                .controlSize(.small)
                .accessibilityValue(followingMe ? "On" : "Off")
                .help("Follow me")
                if let stackFaces {
                    control("rectangle.stack", "Show and stack all faces", action: stackFaces)
                }
                }
                HStack(spacing: 3) {
                    control("rectangle.on.rectangle", "Show all sources",
                            on: focused == nil && !activeSpeaker && !followingMe && pinned == nil, action: showAll)
                    if canUseActiveSpeaker || activeSpeaker {
                        control("person.wave.2", "Active speaker and screen", on: activeSpeaker, action: showSpeaker)
                    }
                    if expanded { Spacer(minLength: 0) }
                    control(expanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                            expanded ? "Use compact thumbnails" : "Enlarge thumbnails", action: toggleExpanded)
                    control("sidebar.right", "Collapse presenter sources", action: toggleCollapsed)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: Self.header)

            ScrollView {
                VStack(spacing: Self.spacing) {
                    ForEach(sources, id: \.source) { source in
                        tile(source)
                    }
                }
            }
            .scrollIndicators(.automatic)
                }
            }
        }
        .padding(Self.padding)
        .frame(width: size.width, height: size.height)
        .foregroundStyle(.white)
        .icy(Kit.Corner.card)
        .environment(\.colorScheme, .dark)
        .onHover { if $0 { hover() } }
        .padding(Icy.shadow)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Presenter sources")
    }

    private func control(_ icon: String, _ name: String, on: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon) }
            .buttonStyle(RoundStyle(size: 20, on: on))
            .accessibilityLabel(name)
            .help(name)
    }

    private func tile(_ item: PresenterSource) -> some View {
        let status = item.status.label
        let isPinned = item.source == pinned
        let selected = item.source == focused || item.source == followed || isPinned
        let unavailable = !item.status.isAvailable
        let dimmed = !item.shown || (focused != nil && !selected)
        let statusColor: Color = switch item.status {
        case .recording: Kit.red
        case .paused: Kit.amber
        case .live, .remote: Kit.green
        case .waiting, .offline: Kit.quiet
        }
        return Button { focus(item.source) } label: {
            VStack(alignment: .leading, spacing: 2) {
                ZStack {
                    Color.black.opacity(0.65)
                    if let image = thumbnails.images[item.source], !unavailable {
                        Image(decorative: image, scale: 1)
                            .resizable()
                            .aspectRatio(contentMode: expanded ? .fit : .fill)
                    } else {
                        Image(systemName: item.icon).font(.system(size: expanded ? 24 : 19)).foregroundStyle(.quiet)
                    }
                }
                .frame(width: size.width - Self.padding * 2 - 6, height: expanded ? 64 : 48)
                .clipShape(RoundedRectangle(cornerRadius: Kit.Corner.small))
                .opacity(dimmed ? 0.72 : 1)
                Text(item.name).font(.kit(.tag)).lineLimit(1).truncationMode(.tail)
                HStack(spacing: 4) {
                    Circle().fill(statusColor).frame(width: 5, height: 5)
                    Text(status).lineLimit(1)
                    if expanded, !item.shown, !unavailable { Text("· Hidden").lineLimit(1) }
                }
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.quiet)
            }
            .padding(3)
            .frame(height: Self.itemHeight(expanded: expanded), alignment: .top)
            .background(selected ? Kit.on : Kit.fill, in: RoundedRectangle(cornerRadius: Kit.Corner.small))
            .overlay {
                RoundedRectangle(cornerRadius: Kit.Corner.small)
                    .strokeBorder(selected ? Kit.presentWords : Kit.line, lineWidth: selected ? 2 : 1)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(unavailable)
        .accessibilityLabel("Focus \(item.name)")
        .accessibilityValue("\(status)\(item.shown || unavailable ? "" : ", hidden")\(isPinned ? ", pinned" : selected ? ", focused" : "")")
        .help("\(item.name) · \(status)\(item.shown || unavailable ? "" : " · Hidden")")
        .overlay(alignment: .topLeading) {
            if removable.contains(item.source) {
                control("xmark", "Stop sharing \(item.name)") { remove(item.source) }
                    .background(.black.opacity(0.72), in: Circle())
                    .padding(5)
            }
        }
        .overlay(alignment: .topTrailing) {
            if !unavailable {
                control(isPinned ? "pin.fill" : "pin", "\(isPinned ? "Unpin" : "Pin") \(item.name)", on: isPinned) {
                    pin(item.source)
                }
                .background(.black.opacity(0.72), in: Circle())
                .padding(5)
            }
        }
    }
}

@MainActor
final class PresenterRailThumbnails: ObservableObject {
    @Published private(set) var images: [CardSource: CGImage] = [:]

    func put(_ image: CGImage, for source: CardSource) { images[source] = image }

    func keep(_ sources: Set<CardSource>) {
        if images.keys.contains(where: { !sources.contains($0) }) {
            images = images.filter { sources.contains($0.key) }
        }
    }
}

/// Follow the pill to its display and prefer its nearest edge. Keep the visible rail clear of other controls.
enum PresenterRailPosition {
    static func frame(by pill: CGRect, in room: CGRect, clearOf other: [CGRect], count: Int, expanded: Bool,
                      collapsed: Bool = false, preferred: CGRect? = nil) -> CGRect? {
        let safe = room.insetBy(dx: 12, dy: 12)
        let width = PresenterSourceRail.width(expanded: expanded, collapsed: collapsed)
        guard safe.width >= width else { return nil }
        let requested = PresenterSourceRail.height(for: count, expanded: expanded, collapsed: collapsed)
        let height = min(requested, safe.height)
        if let preferred {
            let x = preferred.midX < safe.midX ? safe.minX : safe.maxX - width
            let y = min(max(preferred.midY - height / 2, safe.minY), safe.maxY - height)
            let pinned = CGRect(x: x, y: y, width: width, height: height)
            let blockers = other + [pill]
            if blockers.allSatisfy({ !$0.insetBy(dx: -Icy.shadow * 2, dy: -Icy.shadow * 2).intersects(pinned) }) { return pinned }
        }
        let nearest = pill.midX >= safe.midX ? safe.maxX - width : safe.minX
        let opposite = nearest == safe.minX ? safe.maxX - width : safe.minX
        let placements = [nearest, opposite].compactMap { x -> CGRect? in
            let column = CGRect(x: x, y: safe.minY, width: width, height: safe.height)
            let gap = Icy.shadow * 2
            let blocked = (other + [pill]).map { column.intersection($0.insetBy(dx: -gap, dy: -gap)) }
                .filter { !$0.isNull }.sorted { $0.minY < $1.minY }
            var low = safe.minY
            var gaps: [CGRect] = []
            for obstacle in blocked {
                if obstacle.minY > low { gaps.append(CGRect(x: x, y: low, width: width, height: obstacle.minY - low)) }
                low = max(low, obstacle.maxY)
            }
            if safe.maxY > low { gaps.append(CGRect(x: x, y: low, width: width, height: safe.maxY - low)) }
            let viable = gaps.filter { $0.height >= (collapsed ? requested : min(requested, PresenterSourceRail.header + 48)) }
            let fitted = viable.map { gap -> CGRect in
                let height = min(gap.height, requested)
                let y = min(max(pill.midY - height / 2, gap.minY), gap.maxY - height)
                return CGRect(x: x, y: y, width: width, height: height)
            }
            return fitted.min {
                if $0.height != $1.height { return $0.height > $1.height }
                return abs($0.midY - pill.midY) < abs($1.midY - pill.midY)
            }
        }
        if let closest = placements.first, closest.height >= requested { return closest }
        return placements.max { $0.height < $1.height }
    }
}
