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

    init(model: AppModel) {
        self.model = model
        search = model.helpSearch
    }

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
                            ForEach(HelpCatalog.groups, id: \.self) { group in
                                if group != HelpCatalog.groups.first {
                                    KitLabel(group)
                                        .padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 2)
                                }
                                ForEach(HelpCatalog.sections.filter { $0.group == group }, id: \.title) { button($0) }
                            }
                        }
                    }
                    .padding(12)
                    .frame(width: 200)
                    Rectangle().fill(.white.opacity(0.14)).frame(width: 1)
                    if search.query.trimmingCharacters(in: .whitespaces).isEmpty {
                        ScrollViewReader { proxy in
                            ScrollView {
                                HowToSection(section: shown, marked: model.helpEntry, go: go, notesTour: { model.runTour(.notes) }, guide: { model.openWhatsNew() }).padding(24)
                            }
                            .onAppear { if let entry = model.helpEntry { DispatchQueue.main.async { proxy.scrollTo(entry, anchor: .center) } } }
                            .onChange(of: model.helpEntry) { _, entry in
                                if let entry { DispatchQueue.main.async { proxy.scrollTo(entry, anchor: .center) } }
                            }
                        }
                    } else {
                        ScrollView { HowToResults(query: search.query, pick: { go($0) }).padding(24) }
                    }
                }
            }
            .floatingGlass()
            .frame(maxWidth: 860, maxHeight: 760)
            .padding(32 * fit * fit)
        }
    }

    /// Opens an entry, or a section, and leaves the search.
    private func go(_ name: String) {
        guard let (section, entry) = HelpCatalog.target(name) else { return }
        search.query = ""
        picked = section
        model.helpEntry = entry
    }

    private func button(_ section: HelpSection) -> some View {
        Button { search.query = ""; picked = section.title; model.helpEntry = nil } label: {
            Text(section.title).font(.system(size: 13.5, weight: .medium))
                .padding(.horizontal, 12).padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(section.title == shown.title ? Color.white.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false)
    }
}

/// What the search found. A click opens it where it is explained.
private struct HowToResults: View {
    let query: String
    let pick: (String) -> Void

    var body: some View {
        let found = HelpCatalog.search(query)
        VStack(alignment: .leading, spacing: 12) {
            Text(found.isEmpty ? "Nothing found for \u{201C}\(query)\u{201D}" : "\(found.count) found").font(.system(size: 14, weight: .semibold)).foregroundStyle(.quiet)
            ForEach(found, id: \.entry.name) { hit in
                Button { pick(hit.entry.name) } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(hit.entry.name).font(.system(size: 15, weight: .semibold))
                            ForEach(hit.entry.keys, id: \.self) { KeyCap($0) }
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

private struct HowToSection: View {
    let section: HelpSection
    let marked: String?
    let go: (String) -> Void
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
            if section.title == "Hide apps and windows" { HideSettingsButton() }
            if section.group == HelpCatalog.ai { AISettingsButton(page: .connections) { Text("Open AI settings") }.focusable(false).help("Opens the AI settings.") }
            ForEach(section.entries, id: \.name) { entry in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(entry.name).font(.system(size: 15, weight: .semibold))
                        ForEach(entry.keys, id: \.self) { KeyCap($0) }
                        if entry.go != nil { Spacer(minLength: 4); Image(systemName: "chevron.right").foregroundStyle(.quiet) }
                    }
                    body(entry.text)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture { if let to = entry.go { go(to) } }
                .padding(entry.name == marked ? 10 : 0)
                .background(entry.name == marked ? Color.white.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .id(entry.name)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func body(_ text: String) -> some View {
        Text(text).font(.system(size: 15)).foregroundStyle(.quiet)
            .fixedSize(horizontal: false, vertical: true)
    }
}
