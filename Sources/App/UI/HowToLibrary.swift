import SwiftUI

/// A feature of the app, from Resources/HowTo/features.json.
struct HowToFeature: Decodable, Identifiable, Sendable {
    let id, name, area, what: String
    /// For who makes the app. The card never shows it.
    let status, page: String?
}

/// What is known about one how-to, from Resources/HowTo/howto.json.
struct HowToInfo: Decodable, Sendable {
    let section, entry: String
    let features: [String]
    let added, updated: String
    let words, film: String?
}

/// The features and the facts about each how-to. Without both files it is empty, and the card is only the how-tos.
struct HowToLibrary: Sendable {
    let folder: URL?
    let features: [HowToFeature]
    let howtos: [HowToInfo]
    private let byEntry: [String: HowToInfo]
    private let byID: [String: HowToFeature]
    /// The how-tos of each feature, and the sections that have a film.
    private let ofFeature: [String: [HowToInfo]]
    private let filmed: Set<String>

    static let shared = HowToLibrary(folder: shipped)

    private static var shipped: URL? {
        var all = [Bundle.main.resourceURL?.appendingPathComponent("HowTo")].compactMap { $0 }
        #if DEBUG
        all.append(URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/HowTo"))
        #endif
        return all.first { FileManager.default.fileExists(atPath: $0.appendingPathComponent("features.json").path) }
    }

    init(folder: URL?) {
        struct Features: Decodable { let features: [HowToFeature] }
        struct HowTos: Decodable { let howtos: [HowToInfo] }
        func read<T: Decodable>(_ name: String) -> T? {
            guard let folder, let data = try? Data(contentsOf: folder.appendingPathComponent(name)) else { return nil }
            return try? JSONDecoder().decode(T.self, from: data)
        }
        let listed: Features? = read("features.json"), told: HowTos? = read("howto.json")
        let both = listed != nil && told != nil
        self.folder = folder
        features = both ? listed!.features : []
        howtos = both ? told!.howtos : []
        byEntry = Dictionary(howtos.map { (Self.key($0.section, $0.entry), $0) }, uniquingKeysWith: { first, _ in first })
        byID = Dictionary(features.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var of: [String: [HowToInfo]] = [:], films: Set<String> = []
        for info in howtos {
            for id in info.features { of[id, default: []].append(info) }
            if let folder, let film = info.film, FileManager.default.fileExists(atPath: Self.file(film, in: folder).path) { films.insert(info.section) }
        }
        ofFeature = of
        filmed = films
    }

    private static func key(_ section: String, _ entry: String) -> String { section + "\n" + entry }
    private static func file(_ name: String, in folder: URL) -> URL { folder.appendingPathComponent("Films/\(name).mp4") }

    func about(_ section: String, _ entry: String) -> HowToInfo? { byEntry[Self.key(section, entry)] }
    func feature(_ id: String) -> HowToFeature? { byID[id] }
    func features(of section: String, _ entry: String) -> [HowToFeature] { about(section, entry)?.features.compactMap(feature) ?? [] }
    func howTos(for feature: String) -> [(section: String, entry: String)] { (ofFeature[feature] ?? []).map { ($0.section, $0.entry) } }
    /// The areas, in the order the features come.
    var areas: [String] { features.map(\.area).reduce(into: []) { if !$0.contains($1) { $0.append($1) } } }

    /// The film of a how-to, if it has one and the file is there.
    func film(_ section: String, _ entry: String) -> URL? {
        guard let folder, let name = about(section, entry)?.film else { return nil }
        let url = Self.file(name, in: folder)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func hasFilm(_ section: String) -> Bool { filmed.contains(section) }
}

/// The small mark on a how-to, or a section, that has a film.
struct FilmMark: View {
    var body: some View {
        Image(systemName: "play.rectangle").font(.system(size: 11)).foregroundStyle(.quiet).accessibilityLabel("Has a film")
    }
}

/// Under a how-to: its features, each a click, and since which version. Small and faint: it is on every how-to.
struct HowToFacts: View {
    let info: HowToInfo
    let library: HowToLibrary
    let open: (HowToFeature) -> Void

    var body: some View {
        Text(line)
            .font(.system(size: 11)).foregroundStyle(.white.opacity(0.6)).tint(.white.opacity(0.85))
            .fixedSize(horizontal: false, vertical: true)
            .environment(\.openURL, OpenURLAction { url in
                if let found = library.feature(url.lastPathComponent) { open(found) }
                return .handled
            })
            .help("Click a feature to see all its how-tos.")
    }

    private var line: AttributedString {
        var line = AttributedString()
        for feature in info.features.compactMap(library.feature) {
            if !line.characters.isEmpty { line += AttributedString(", ") }
            var name = AttributedString(feature.name)
            name.link = URL(string: "howto:///")?.appendingPathComponent(feature.id)
            line += name
        }
        let dates = "Since \(info.added)" + (info.updated == info.added ? "" : ", changed in \(info.updated)")
        line += AttributedString((line.characters.isEmpty ? "" : "  \u{00B7}  ") + dates)
        return line
    }
}

/// The right side of the Features tab: what one area has, and where each is explained.
struct HowToFeatureList: View {
    let area: String
    let marked: String?
    let library: HowToLibrary
    let open: (_ section: String, _ entry: String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(area).font(.system(size: 22, weight: .light)).accessibilityAddTraits(.isHeader)
            ForEach(library.features.filter { $0.area == area }) { feature in
                VStack(alignment: .leading, spacing: 4) {
                    Text(feature.name).font(.system(size: 15, weight: .semibold))
                    Text(feature.what).font(.system(size: 14)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
                    VStack(spacing: 0) {
                        ForEach(library.howTos(for: feature.id), id: \.entry) { at in
                            HowToRow(name: at.entry, section: at.section, film: library.film(at.section, at.entry) != nil) { open(at.section, at.entry) }
                        }
                    }
                    .padding(.horizontal, -8)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .plate(12, on: feature.id == marked)
                .id(feature.id)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

private struct HowToRow: View {
    let name, section: String
    let film: Bool
    let open: () -> Void
    @State private var over = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 6) {
                Text(name).font(.system(size: 13, weight: .medium)).multilineTextAlignment(.leading)
                if film { FilmMark() }
                Spacer(minLength: 6)
                Text(section).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                Image(systemName: "chevron.right").font(.system(size: 10)).foregroundStyle(.white.opacity(0.6))
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(.white.opacity(over ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false).onHover { over = $0 }
        .help("Opens this how-to.")
    }
}
