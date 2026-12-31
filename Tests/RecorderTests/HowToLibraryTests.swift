import AVFoundation
import AppKit
import SwiftUI
import XCTest
@testable import Recorder

/// The data behind the How to card: every how-to has its facts, every film is a small silent one.
final class HowToLibraryTests: XCTestCase {
    private let fix = "Run scripts/sync-help.sh, then use the add-to-how-to skill."
    private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private var folder: URL { root.appendingPathComponent("Resources/HowTo") }
    private var library: HowToLibrary { HowToLibrary(folder: folder) }

    private var catalog: [String] {
        HelpCatalog.sections.filter { $0.title != "What you can do" && $0.title != "What's new" }
            .flatMap { section in section.entries.map { "\(section.title) / \($0.name)" } }
    }

    func testEveryHowToHasOneRecord() {
        let told = library.howtos.map { "\($0.section) / \($0.entry)" }
        XCTAssertEqual(Set(catalog).subtracting(told).sorted(), [], "How-tos without a record. \(fix)")
        XCTAssertEqual(Set(told).subtracting(catalog).sorted(), [], "Records without a how-to. \(fix)")
        XCTAssertEqual(told.count, Set(told).count, "A how-to has two records. \(fix)")
    }

    func testFactsAreRight() throws {
        let library = library
        XCTAssertFalse(library.features.isEmpty, "No features in \(folder.path). \(fix)")
        let ids = library.features.map(\.id)
        XCTAssertEqual(ids.count, Set(ids).count, "Two features share an id. \(fix)")
        let info = try XCTUnwrap(NSDictionary(contentsOf: root.appendingPathComponent("scripts/Info.plist")))
        let now = try XCTUnwrap(info["CFBundleShortVersionString"] as? String)
        func before(_ a: String, _ b: String) -> Bool {
            a.split(separator: ".").map { Int($0) ?? .max }.lexicographicallyPrecedes(b.split(separator: ".").map { Int($0) ?? .max })
        }
        for told in library.howtos {
            let name = "\(told.section) / \(told.entry)"
            XCTAssertFalse(told.features.isEmpty, "\(name) has no feature. \(fix)")
            XCTAssertEqual(told.features.filter { library.feature($0) == nil }, [], "\(name) names a feature that isn't there. \(fix)")
            XCTAssertFalse(before(told.updated, told.added), "\(name) changed before it was added. \(fix)")
            XCTAssertFalse(before(now, told.updated), "\(name) says \(told.updated), and the app is \(now). \(fix)")
        }
    }

    /// The whole check, with its rule that everything new has a stop in a tour.
    func testTheCheckFindsNothing() throws {
        let check = Process(), said = Pipe()
        check.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        check.arguments = ["python3", root.appendingPathComponent("scripts/howto.py").path, "check"]
        check.standardOutput = said
        try check.run()
        let words = String(decoding: said.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        check.waitUntilExit()
        XCTAssertEqual(check.terminationStatus, 0, "\(words) \(fix)")
    }

    func testFeaturesAreTheRowsOfTheList() throws {
        let page = try String(contentsOf: root.appendingPathComponent("docs/FEATURES.md"), encoding: .utf8)
        let rows = page.split(separator: "\n").filter { $0.hasPrefix("| [") }.map { String($0.dropFirst(3).prefix { $0 != "]" }) }
        XCTAssertEqual(library.features.map(\.name), rows, "features.json and docs/FEATURES.md differ. \(fix)")
    }

    func testNamesAreInPlainPunctuation() {
        for feature in library.features {
            XCTAssertNil((feature.name + feature.what).rangeOfCharacter(from: CharacterSet(charactersIn: "\u{2014}\u{2013};")),
                         "\(feature.id) has a dash or a semicolon: change docs/FEATURES.md. \(fix)")
        }
    }

    func testFilms() async throws {
        let named = Set(library.howtos.compactMap(\.film))
        let films = folder.appendingPathComponent("Films")
        let there = Set(((try? FileManager.default.contentsOfDirectory(atPath: films.path)) ?? []).filter { $0.hasSuffix(".mp4") }.map { String($0.dropLast(4)) })
        XCTAssertEqual(named.subtracting(there).sorted(), [], "Films named and not in Films. \(fix)")
        XCTAssertEqual(there.subtracting(named).sorted(), [], "Films no how-to uses. \(fix)")
        for name in named.intersection(there) {
            let url = films.appendingPathComponent(name + ".mp4")
            let size = try XCTUnwrap(url.resourceValues(forKeys: [.fileSizeKey]).fileSize)
            XCTAssertLessThan(size, 6_000_000, "\(name).mp4 is too big. \(fix)")
            let asset = AVURLAsset(url: url)
            let video = try await asset.loadTracks(withMediaType: .video), audio = try await asset.loadTracks(withMediaType: .audio)
            XCTAssertFalse(video.isEmpty, "\(name).mp4 has no picture. \(fix)")
            XCTAssertTrue(audio.isEmpty, "\(name).mp4 has sound: films are silent. \(fix)")
        }
    }

    // MARK: With made-up files

    /// A folder with two features, one of them on two how-tos.
    private func made(features: String? = nil, howtos: String? = nil) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let a = features ?? #"{"features":[{"id":"zebra","name":"Zebra crossing","area":"Recording","what":"Made up.","status":"Built","page":"x.md"}]}"#
        let b = howtos ?? #"{"howtos":[{"id":"1","section":"Record","entry":"Record","features":["zebra"],"added":"1.0","updated":"1.0","words":"00000000","film":"gone"}]}"#
        try a.write(to: dir.appendingPathComponent("features.json"), atomically: true, encoding: .utf8)
        try b.write(to: dir.appendingPathComponent("howto.json"), atomically: true, encoding: .utf8)
        return dir
    }

    func testLookUps() throws {
        let library = HowToLibrary(folder: try made())
        XCTAssertEqual(library.areas, ["Recording"])
        XCTAssertEqual(library.features(of: "Record", "Record").map(\.name), ["Zebra crossing"])
        XCTAssertEqual(library.howTos(for: "zebra").map(\.entry), ["Record"])
        XCTAssertNil(library.film("Record", "Record"), "A film that isn't there is no film")
        XCTAssertFalse(library.hasFilm("Record"))
    }

    func testSearchFindsByTheNameOfAFeature() throws {
        let library = HowToLibrary(folder: try made())
        XCTAssertEqual(HelpCatalog.search("zebra crossing", library: library).map(\.entry.name), ["Record"])
        let plain = HelpCatalog.search("zebra crossing", library: HowToLibrary(folder: nil))
        XCTAssertTrue(plain.isEmpty)
        // Hits by name, text or key come first.
        let both = HowToLibrary(folder: try made(features: #"{"features":[{"id":"zebra","name":"Scrap","area":"Recording","what":"Made up."}]}"#))
        let found = HelpCatalog.search("scrap", library: both).map(\.entry.name)
        let without = HelpCatalog.search("scrap", library: HowToLibrary(folder: nil)).map(\.entry.name)
        XCTAssertEqual(Array(found.prefix(without.count)), without)
    }

    func testMissingOrBrokenFilesGiveAnEmptyLibrary() throws {
        for folder in [nil, FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),
                       try made(features: "{"), try made(howtos: #"{"howtos":[{}]}"#)] {
            let library = HowToLibrary(folder: folder)
            XCTAssertTrue(library.features.isEmpty && library.howtos.isEmpty)
            XCTAssertNil(library.about("Record", "Record"))
        }
    }

    // MARK: Pictures

    private final class Sharp: NSWindow { override var backingScaleFactor: CGFloat { 2 } }

    @MainActor
    private func shot(_ view: some View, _ size: CGSize, _ name: String, _ out: String) async throws {
        let ground = LinearGradient(colors: [Color(hex: 0x1d3b53), Color(hex: 0x402a4f)], startPoint: .top, endPoint: .bottom)
        let host = NSHostingView(rootView: view.environment(\.fit, Fit.of(size)).foregroundStyle(.white).background(ground)
            .frame(width: size.width, height: size.height).preferredColorScheme(.dark))
        host.frame = CGRect(origin: .zero, size: size)
        let window = Sharp(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        defer { window.contentView = nil; window.close() }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .seconds(1.5))
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: out).appendingPathComponent(name + ".png"))
    }

    /// Pictures when HOWTO_SHOTS names a folder. Drawn in memory.
    @MainActor
    func testShots() async throws {
        guard let out = ProcessInfo.processInfo.environment["HOWTO_SHOTS"] else { throw XCTSkip("no HOWTO_SHOTS") }
        _ = NSApplication.shared
        let model = AppModel(engine: PretendEngine())
        let suite = UUID().uuidString, help = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { help.removePersistentDomain(forName: suite); model.helpSearch.query = "" }
        help.set("Hide apps and windows", forKey: "helpSection")
        let size = CGSize(width: 1100, height: 800)
        func card(_ tab: HowToTab = .howTo, _ area: String? = nil) -> some View {
            HowToOverlay(model: model, library: library, tab: tab, area: area).defaultAppStorage(help)
        }
        try await shot(WhatsNewOverlay(model: model), size, "whats-new", out)
        try await shot(WhatsNewOverlay(model: model).environment(\.fit, 0.6), CGSize(width: 800, height: 600), "whats-new-small", out)
        help.set("Takes", forKey: "helpSection")
        try await shot(card(), size, "howto-takes", out)
        help.set("Set up AI", forKey: "helpSection")
        try await shot(card(), size, "howto-models", out)
        help.set("Hide apps and windows", forKey: "helpSection")
        try await shot(card(), size, "howto-section", out)
        help.set("Versions", forKey: "helpSection")
        try await shot(card(), size, "howto-versions", out)
        model.helpSearch.query = "Live overlays, step by step"
        try await shot(card(), size, "howto-live-overlays", out)
        model.helpSearch.query = "After you stop"
        try await shot(card(), size, "howto-record", out)
        model.helpSearch.query = ""
        help.set("Presenter mode", forKey: "helpSection")
        try await shot(card(), size, "howto-presenter", out)
        help.set("Presenting with people", forKey: "helpSection")
        try await shot(card(), size, "howto-people", out)
        help.set("Library backups", forKey: "helpSection")
        try await shot(card(), size, "howto-backups", out)
        let storageSize = CGSize(width: 700, height: 620)
        func storage() -> some View {
            StorageSettings(recordings: TakeLibrary(root: URL(fileURLWithPath: "/LibraryDemo/Recorder")),
                            library: model.footageRoom, backup: BackupModel(defaults: help), tour: TourModel(defaults: help))
                .settingsPanel()
        }
        try await shot(storage(), storageSize, "storage-tour", out)
        help.set(["storage-backups"], forKey: "tour.new.seen")
        try await shot(storage(), storageSize, "storage-backups", out)
        help.set("Cut", forKey: "helpSection")
        try await shot(card(), size, "howto-edit-with-skill", out)
        help.set("Items", forKey: "helpSection")
        model.helpSearch.query = "Editor panel, step by step"
        try await shot(card(), size, "howto-editor-panel", out)
        help.set("Notes", forKey: "helpSection")
        model.helpSearch.query = "Suggest Notes, step by step"
        try await shot(card(), size, "howto-suggest-notes", out)
        model.helpSearch.query = "Add Another Note Here"
        try await shot(card(), size, "howto-overlapping-notes", out)
        model.helpSearch.query = ""
        help.set("Meetings", forKey: "helpSection")
        try await shot(card(), size, "howto-meetings", out)
        help.set("Jobs", forKey: "helpSection")
        try await shot(card(), size, "howto-jobs", out)
        help.set("Hide apps and windows", forKey: "helpSection")
        try await shot(card(.features, "Recording"), size, "howto-features", out)
        model.helpSearch.query = "Arrange faces and screens"
        try await shot(card(), size, "howto-room-faces", out)
        model.helpSearch.query = "Discard Recording and Close"
        try await shot(card(), size, "howto-discard", out)
        model.helpSearch.query = "hide"
        try await shot(card(), size, "howto-search", out)
    }

    /// Every section of the card, one picture each with every how-to in it, to check off one by one. HOWTO_ALL names a folder.
    @MainActor
    func testEverySection() async throws {
        guard let out = ProcessInfo.processInfo.environment["HOWTO_ALL"] else { throw XCTSkip("no HOWTO_ALL") }
        _ = NSApplication.shared
        for (n, section) in HelpCatalog.sections.enumerated() where section.title != "What's new" {
            let view = HowToSection(section: section, marked: nil, library: library, go: { _ in }, explain: { _ in }, notesTour: {}, guide: {})
                .padding(24).frame(width: 640)
            let tall = NSHostingView(rootView: view.environment(\.fit, Fit.of(CGSize(width: 1100, height: 800)))).fittingSize.height
            let name = section.title.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: "-")
            try await shot(view, CGSize(width: 640, height: min(tall.rounded(.up), 7000)), String(format: "%02d-", n) + name, out)
        }
    }
}
