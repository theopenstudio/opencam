import SwiftUI

/// What is typed in the card's search. Its own object, so typing measures only the card.
@MainActor
final class HelpSearch: ObservableObject {
    @Published var query = ""
}

/// Drawn over the window rather than as a sheet, so the hotkeys keep working.
struct HowToOverlay: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var search: HelpSearch
    @AppStorage("helpSection") private var picked = ""
    @Environment(\.fit) private var fit
    private let library: HowToLibrary
    /// Which tab, and where in Features. Not kept: a card opened anew shows How to.
    @State private var tab: HowToTab
    @State private var area: String?
    @State private var feature: String?

    init(model: AppModel, library: HowToLibrary = .shared, tab: HowToTab = .howTo, area: String? = nil) {
        self.model = model
        self.library = library
        search = model.helpSearch
        _tab = State(initialValue: tab)
        _area = State(initialValue: area)
    }

    private var searching: Bool { !search.query.trimmingCharacters(in: .whitespaces).isEmpty }
    private var onFeatures: Bool { tab == .features && !library.features.isEmpty }
    private var shownArea: String { area ?? library.areas.first ?? "" }
    private var shown: HelpSection { HelpCatalog.sections.first { $0.title == picked } ?? HelpCatalog.sections[0] }

    var body: some View {
        ZStack {
            Color.black.opacity(0.35).contentShape(Rectangle()).onTapGesture { model.showHelp = false }
            VStack(spacing: 0) {
                VStack(spacing: 10) {
                    HStack {
                        Text("How to use OpenCam").font(.system(size: 28 * fit, weight: .light))
                        Spacer()
                        Toggle("Show when OpenCam opens", isOn: $model.helpOnOpen).focusable(false).help("Turn this off once you know your way around.")
                        Button { model.showHelp = false } label: {
                            HStack(spacing: 6) { Text("Close"); KeyCap("Esc") }
                        }
                        .buttonStyle(.pill).focusable(false).help("Closes this card. The ? key opens it again.")
                    }
                    HStack(spacing: 10) {
                        if !library.features.isEmpty {
                            KitTabs(tabs: [(HowToTab.howTo, "How to", "questionmark.circle"), (.features, "Features", "square.grid.2x2")],
                                    picked: Binding(get: { tab }, set: { tab = $0; feature = nil; search.query = "" }))
                                .fixedSize()
                        }
                        HStack(spacing: 6) {
                            Image(systemName: "magnifyingglass").foregroundStyle(.quiet)
                            TextField("Search how to", text: $search.query)
                                .textFieldStyle(.plain)
                                .onExitCommand { if search.query.isEmpty { model.showHelp = false } else { search.query = "" } }
                                .help("Finds a feature by what it is called, what it does or its key. Esc clears it.")
                            if !search.query.isEmpty {
                                Button { search.query = "" } label: { Image(systemName: "xmark.circle.fill") }
                                    .buttonStyle(.plain).foregroundStyle(.quiet).focusable(false).help("Clears the search.")
                            }
                        }
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Kit.fill, in: Capsule()).overlay(Capsule().strokeBorder(Kit.line).allowsHitTesting(false))
                        Button("Show Tour") { model.showTour() }
                            .buttonStyle(.pill).focusable(false).help("A short walk around the window. It points at each part and says what it does.")
                    }
                }
                .padding(20)
                Rectangle().fill(.white.opacity(0.14)).frame(height: 1)
                HStack(alignment: .top, spacing: 0) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 2) {
                            if onFeatures {
                                ForEach(library.areas, id: \.self) { name in
                                    row(name, on: name == shownArea) { search.query = ""; area = name; feature = nil }
                                }
                            } else {
                                sections
                            }
                        }
                    }
                    .padding(12)
                    .frame(width: 200)
                    Rectangle().fill(.white.opacity(0.14)).frame(width: 1)
                    if searching {
                        ScrollView { HowToResults(query: search.query, library: library, pick: open).padding(24) }
                    } else if onFeatures {
                        ScrollViewReader { proxy in
                            ScrollView {
                                HowToFeatureList(area: shownArea, marked: feature, library: library, open: open).padding(24)
                            }
                            .onAppear { if let feature { DispatchQueue.main.async { proxy.scrollTo(feature, anchor: .center) } } }
                        }
                        // Another area starts at its top.
                        .id(shownArea)
                    } else {
                        ScrollViewReader { proxy in
                            ScrollView {
                                HowToSection(section: shown, marked: model.helpEntry, library: library, go: go, explain: explain,
                                             notesTour: { model.runTour(.notes) }, guide: { model.openWhatsNew() }).padding(24)
                            }
                            .onAppear { if let entry = model.helpEntry { DispatchQueue.main.async { proxy.scrollTo(entry, anchor: .center) } } }
                            .onChange(of: model.helpEntry) { _, entry in
                                if let entry { DispatchQueue.main.async { proxy.scrollTo(entry, anchor: .center) } }
                            }
                        }
                    }
                }
            }
            .floatingGlass()
            .frame(maxWidth: 860, maxHeight: 760)
            .padding(32 * fit * fit)
        }
        // Asked to show an entry or a section while the card is up.
        .onChange(of: model.helpEntry) { _, entry in if entry != nil { tab = .howTo } }
        .onChange(of: picked) { tab = .howTo }
    }

    @ViewBuilder private var sections: some View {
        ForEach(HelpCatalog.groups, id: \.self) { group in
            if group != HelpCatalog.groups.first {
                KitLabel(group)
                    .padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 2)
            }
            ForEach(HelpCatalog.sections.filter { $0.group == group }, id: \.title) { section in
                row(section.title, on: section.title == shown.title, film: library.hasFilm(section.title)) {
                    search.query = ""; picked = section.title; model.helpEntry = nil
                }
            }
        }
    }

    /// Opens an entry, or a section, and leaves the search.
    private func go(_ name: String) {
        guard let (section, entry) = HelpCatalog.target(name) else { return }
        show(section, entry)
    }

    /// Opens an entry where it is: the same name can be in two sections.
    private func open(_ section: String, _ entry: String) { show(section, entry) }

    private func show(_ section: String, _ entry: String?) {
        search.query = ""
        tab = .howTo
        picked = section
        model.helpEntry = entry
    }

    /// A feature clicked under a how-to.
    private func explain(_ found: HowToFeature) {
        tab = .features
        area = found.area
        feature = found.id
    }

    private func row(_ title: String, on: Bool, film: Bool = false, pick: @escaping () -> Void) -> some View {
        Button(action: pick) {
            HStack(spacing: 6) {
                Text(title).font(.system(size: 13.5, weight: .medium)).multilineTextAlignment(.leading)
                if film { FilmMark() }
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(on ? Color.white.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false)
    }
}

enum HowToTab { case howTo, features }

/// What the search found. A click opens it where it is explained.
private struct HowToResults: View {
    let query: String
    let library: HowToLibrary
    let pick: (_ section: String, _ entry: String) -> Void

    var body: some View {
        let found = HelpCatalog.search(query, library: library)
        VStack(alignment: .leading, spacing: 12) {
            Text(found.isEmpty ? "Nothing found for \u{201C}\(query)\u{201D}" : "\(found.count) found").font(.system(size: 14, weight: .semibold)).foregroundStyle(.quiet)
            ForEach(found, id: \.entry.name) { hit in
                Button { pick(hit.section, hit.entry.name) } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(hit.entry.name).font(.system(size: 15, weight: .semibold))
                            ForEach(hit.entry.keys, id: \.self) { KeyCap($0) }
                            if library.film(hit.section, hit.entry.name) != nil { FilmMark() }
                            Spacer(minLength: 6)
                            Text(hit.section).font(.system(size: 12)).foregroundStyle(.quiet)
                        }
                        Text(hit.entry.text).font(.system(size: 14)).foregroundStyle(.quiet).lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .plate(12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).focusable(false)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

struct HowToSection: View {
    @Environment(\.openSettings) private var openSettings
    let section: HelpSection
    let marked: String?
    let library: HowToLibrary
    let go: (String) -> Void
    let explain: (HowToFeature) -> Void
    let notesTour: () -> Void
    let guide: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(section.title).font(.system(size: 22, weight: .light))
            if let note = section.note { body(note) }
            if section.title == "What's new" {
                Button("Open the What's New Guide") { guide() }.buttonStyle(.pill).focusable(false).help("Pages with pictures: what changed, the new shape of the app, and how to plan and finish a video.")
            }
            if section.title == "Notes" {
                Button("Show Notes Tour") { notesTour() }.focusable(false).help("A short walk through notes: adding, tags, links and sending them to Claude.")
            }
            if section.title == "Library backups" {
                Button("Open Storage settings") { SettingsTab.storage.pick(); openSettings() }.buttonStyle(.pill)
            }
            if section.title == "Hide apps and windows" { HideSettingsButton() }
            if section.group == HelpCatalog.ai { AISettingsButton(page: .connections) { Text("Open AI settings") }.focusable(false).help("Opens the AI settings.") }
            ForEach(section.entries, id: \.name) { entry in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(entry.name).font(.system(size: 15, weight: .semibold))
                        ForEach(entry.keys, id: \.self) { KeyCap($0) }
                        if entry.go != nil { Spacer(minLength: 4); Image(systemName: "chevron.right").foregroundStyle(.quiet) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()).onTapGesture { follow(entry) }
                    if let film = library.film(section.title, entry.name) {
                        HowToFilm(url: film, name: entry.name).padding(.vertical, 4).id(film)
                    }
                    body(entry.text).contentShape(Rectangle()).onTapGesture { follow(entry) }
                    if let info = library.about(section.title, entry.name) {
                        HowToFacts(info: info, library: library, open: explain).padding(.top, 1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(entry.name == marked ? 10 : 0)
                .background(entry.name == marked ? Color.white.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .id(entry.name)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func follow(_ entry: HelpSection.Entry) { if let to = entry.go { go(to) } }

    private func body(_ text: String) -> some View {
        Text(text).font(.system(size: 15)).foregroundStyle(.quiet)
            .fixedSize(horizontal: false, vertical: true)
    }
}
