import Interop
import SwiftUI

/// The archives and the drives that are out, each on a line of its own, apart from the clips. An archive opens with a click. One that isn't plugged in does nothing.
struct ApartDrives: View {
    @ObservedObject var library: LibraryModel
    let place: LibraryPlace
    /// In the Cutting room's panel.
    var small = false

    var body: some View {
        let all = library.apart(place)
        if !all.isEmpty { VStack(spacing: 6) { ForEach(all) { DriveRow(name: $0.name, kind: $0.kind, count: $0.count.map(count), icon: $0.isCard ? "sdcard" : $0.kind == "Archive" ? "archivebox" : "externaldrive", small: small, open: library.openArchive) } } }
    }

    private func count(_ n: Int) -> String { "\(n) \(place == .photos ? "photo" : "clip")\(n == 1 ? "" : "s")" }
}

struct DriveRow: View {
    let name: String, kind: String
    /// nil: it isn't plugged in.
    let count: String?
    var icon = "archivebox", small = false
    let open: (String) -> Void

    var body: some View {
        if let count {
            Button { open(name) } label: { row(count) }.buttonStyle(.plain).focusable(false)
                .howTo("Archives", "Opens \(name).").accessibilityLabel("\(title), \(count). Opens it.")
        } else {
            row(nil).howTo("Archives", "\(name) isn't connected, so it can't be opened. Plug it in and it can.")
                .accessibilityElement(children: .ignore).accessibilityLabel("\(title), not connected")
        }
    }

    /// The kind only when the name doesn't say it already.
    private var title: String { kind.lowercased() == name.lowercased() ? name : "\(name), \(kind.lowercased())" }

    private func row(_ count: String?) -> some View {
        HStack(spacing: small ? 8 : 11) {
            Image(systemName: icon).font(.system(size: small ? 13 : 17)).foregroundStyle(count == nil ? Kit.quiet : .white).frame(width: small ? 18 : 24)
            Text(title).font(small ? .kit(.small) : .kit(.row)).foregroundStyle(count == nil ? Kit.quiet : .white).lineLimit(1)
            Spacer(minLength: 6)
            if let count {
                Text(count).font(.kit(.small)).foregroundStyle(.quiet).lineLimit(1).fixedSize()
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(.quiet)
            } else {
                Circle().fill(Kit.amber).frame(width: 7, height: 7)
                Text("Not connected").font(.kit(.small)).foregroundStyle(Kit.amber).lineLimit(1).fixedSize()
            }
        }
        .padding(.horizontal, small ? 10 : 14).frame(height: small ? 32 : 44).plate(small ? Kit.Corner.small : Kit.Corner.card).contentShape(Rectangle())
    }
}

/// At the top while an archive is open: which one, and the way back.
struct ArchiveBar: View {
    @ObservedObject var library: LibraryModel
    var small = false

    var body: some View {
        if let name = library.inside {
            HStack(spacing: 8) {
                Button { library.closeArchive() } label: { HStack(spacing: 5) { Image(systemName: "chevron.left").font(.system(size: 10, weight: .semibold)); Text(library.shown?.label ?? "All footage") } }
                    .buttonStyle(.pill).focusable(false).help("Leaves the archive.")
                Image(systemName: "archivebox").font(.system(size: small ? 12 : 14))
                Text(name).font(.kit(.row)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .contain)
        }
    }
}

/// Where a picture would be, when its drive isn't plugged in.
struct NotConnected: View {
    var body: some View {
        VStack(spacing: 3) {
            Image(systemName: "externaldrive").font(.system(size: 15))
            Text("Not connected").font(.system(size: 10.5, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .foregroundStyle(Kit.amber).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Every drive and card.
struct DrivesCard: View {
    @ObservedObject var library: LibraryModel

    private static func kind(_ r: LibraryDrive.Role) -> String {
        switch r {
        case .library: return "Footage library"
        case .archive: return "Archive"
        case .card: return "Camera card"
        case .drive: return "Drive"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Drives and cards").font(.system(size: 18, weight: .semibold))
                Spacer()
                Button { library.showsDrives = false } label: { Image(systemName: "xmark") }.buttonStyle(.round).help("Close. Or press Esc.").accessibilityLabel("Close")
            }
            if library.drives.isEmpty { Text("No drives yet.").font(.kit(.body)) }
            ForEach(library.drives) { d in
                HStack(spacing: 10) {
                    Circle().fill(d.mounted ? Kit.green : Kit.amber).frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(d.name).font(.kit(.row))
                        Text(about(d)).font(.kit(.small)).foregroundStyle(.quiet)
                    }
                    Spacer()
                    if d.role == .card, d.mounted, !library.choosable(d.name).isEmpty { Button("Choose Takes") { library.openCard(d.name) }.buttonStyle(.pill) }
                }
                .padding(12).plate()
            }
        }
        .padding(20).frame(width: 480).floatingGlass()
    }

    private func about(_ d: LibraryDrive) -> String {
        var out = [Self.kind(d.role), d.mounted ? "plugged in" : "not plugged in"]
        if d.role == .card { if d.mounted { out.append("\(d.takes.count) video\(d.takes.count == 1 ? "" : "s") on it") } } else if d.role != .drive, d.mounted { out.append("\(d.clips) clip\(d.clips == 1 ? "" : "s")") }
        if d.mounted, let free = d.free { out.append("\(sizeText(free)) free") }
        return out.joined(separator: ", ")
    }
}

/// Which takes on a card to keep. Nothing is imported or deleted until the button at the bottom is clicked.
struct CardTakes: View {
    @ObservedObject var library: LibraryModel
    let name: String

    var body: some View {
        let takes = library.choosable(name), left = takes.filter { library.choices[$0.key] == nil }, drop = takes.count { library.choices[$0.key] == false }, keep = takes.count - left.count - drop
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("What do you want to keep from \(name)?").font(.system(size: 18, weight: .semibold))
                Text("Kept takes are copied, checked and described. Click one to mark it, then press K to keep it or D to delete it.").font(.kit(.body)).foregroundStyle(.quiet)
            }
            if takes.isEmpty { Text("There is nothing left to choose on this card.").font(.kit(.body)).frame(maxWidth: .infinity, minHeight: 120) } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 190, maximum: 260), spacing: Kit.gap, alignment: .top)], spacing: 14) {
                        ForEach(takes) { CardTakeCell(library: library, take: $0) }
                    }
                }
                .scrollIndicators(.never).frame(minHeight: 200, maxHeight: 460)
            }
            LibraryNotes(library: library)
            HStack(spacing: 8) {
                Button("Not Now") { library.putOffTakes() }.buttonStyle(.pill)
                Spacer()
                if !left.isEmpty { Button("Keep the Rest") { for t in left { library.choices[t.key] = true } }.buttonStyle(.pill) }
                Button(action(keep, drop)) { library.decide(takes.filter { library.choices[$0.key] != nil }, delete: Set(takes.filter { library.choices[$0.key] == false }.map(\.key))) }
                    .buttonStyle(drop > 0 ? PillStyle(tint: Kit.stop) : PillStyle(on: true)).disabled(keep + drop == 0 || library.busy != nil)
            }
        }
        .padding(20).frame(maxWidth: 900).floatingGlass().padding(24)
        .howTo("Choose what to keep from a card", "Pick which takes are imported from the card.")
    }

    private func action(_ keep: Int, _ drop: Int) -> String {
        let parts = [keep > 0 ? "Import \(keep)" : "", drop > 0 ? "Delete \(drop)..." : ""].filter { !$0.isEmpty }
        return parts.isEmpty ? "Import" : parts.joined(separator: ", ")
    }
}

private struct CardTakeCell: View {
    @ObservedObject var library: LibraryModel
    let take: LibraryDrive.Take

    var body: some View {
        let choice = library.choices[take.key], on = library.choosing == take.key, shape = RoundedRectangle(cornerRadius: Kit.Corner.card, style: .continuous)
        VStack(alignment: .leading, spacing: 5) {
            Color.clear.aspectRatio(16 / 9, contentMode: .fit)
                .overlay { if on, take.plays != nil { CardPreview(url: take.plays!, length: take.length) } else { Thumb(url: take.thumbnail ?? take.plays) } }
                .overlay(alignment: .bottomTrailing) { if !on { CornerPill(clockText(take.length)).padding(7) } }
                .overlay(alignment: .topLeading) { if let choice { CornerPill(choice ? "Keep" : "Delete").padding(7) } }
                .clipShape(shape).overlay { shape.strokeBorder(choice == false ? Kit.red : .white.opacity(on ? 1 : 0.2), lineWidth: on || choice == false ? 2 : 1) }
                .contentShape(Rectangle()).onTapGesture { library.choosing = take.key }
            Text(take.title ?? take.filmed.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? take.name).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
            Text("\(sizeText(take.size))\(take.status == .waiting ? ", also on this Mac" : take.status == .queued ? ", picked to import" : "")").font(.system(size: 11.5)).foregroundStyle(.quiet)
            HStack(spacing: 6) {
                Button("Keep") { library.choices[take.key] = true }.buttonStyle(.pill(on: choice == true))
                Button("Delete") { library.choices[take.key] = false }.buttonStyle(.pill(on: choice == false))
            }
        }
    }
}

/// Plays a take straight from the card, muted until it is clicked.
private struct CardPreview: View {
    let url: URL, length: Double
    @StateObject private var player = LibraryPlayer()

    var body: some View {
        PlayerView(player: player.player)
            .overlay(alignment: .bottomTrailing) { Image(systemName: player.playing ? "pause.fill" : "play.fill").font(.system(size: 11)).padding(7).background(.black.opacity(0.58), in: Circle()).padding(6) }
            .contentShape(Rectangle()).onTapGesture { player.toggle() }
            .onAppear { player.load(url, length: length, play: false) }.onDisappear { player.close() }
    }
}
