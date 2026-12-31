import SwiftUI
import XCTest
@testable import Document
@testable import Recorder

final class LibraryBackupTests: XCTestCase {
    private let fm = FileManager.default
    private let base = URL(fileURLWithPath: "/private/tmp", isDirectory: true).appendingPathComponent(UUID().uuidString)
    private var source: URL { base.appendingPathComponent("Recorder") }
    private var disk: URL { base.appendingPathComponent("Archive") }
    private var backups: URL { disk.appendingPathComponent("OpenCam Backups") }
    private let movie = "Day one.ftc/media/REC_001.MOV"
    private let version = "Day one.ftc/takes/REC_001/.versions/1.json"

    override func setUpWithError() throws {
        try fm.createDirectory(at: disk, withIntermediateDirectories: true)
        try Package.create(Package.url("Day one", in: source))
        try fm.createDirectory(at: source.appendingPathComponent(version).deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 7, count: 1_100_000).write(to: source.appendingPathComponent(movie))
        try Data(#"{"title":"Opening take"}"#.utf8).write(to: source.appendingPathComponent(version))
        try Data().write(to: source.appendingPathComponent(".hidden"))
    }

    override func tearDownWithError() throws { try fm.removeItem(at: base) }

    func testRestoreIntoNewFolderKeepsNamesVersionsAndOriginals() throws {
        let first = try LibraryBackup.run(source: source, target: .init(disk))
        let restored = base.appendingPathComponent("OpenCam")
        try fm.copyItem(at: first.folder, to: restored)
        XCTAssertEqual(TakeLibrary.root(in: restored), restored)
        XCTAssertEqual(TakeLibrary.project(of: restored.appendingPathComponent(movie)), "Day one")
        XCTAssertTrue(fm.contentsEqual(atPath: source.path, andPath: restored.path))
        try Data([1]).write(to: source.appendingPathComponent(movie))
        let next = try LibraryBackup.run(source: source, target: .init(disk))
        XCTAssertNotEqual(first.folder, next.folder)
        XCTAssertTrue(fm.contentsEqual(atPath: first.folder.path, andPath: restored.path))
        XCTAssertEqual(try Data(contentsOf: next.folder.appendingPathComponent(movie)), Data([1]))
    }

    func testRejectsNestedPathsLinksAndMissingDisk() throws {
        XCTAssertThrowsError(try LibraryBackup.run(source: source, target: .init(source)))
        XCTAssertThrowsError(try LibraryBackup.run(source: source, target: .init(source.appendingPathComponent("Day one.ftc"))))
        try fm.createSymbolicLink(at: backups, withDestinationURL: source)
        XCTAssertThrowsError(try LibraryBackup.run(source: source, target: .init(disk)))
        try fm.removeItem(at: backups)
        try fm.createSymbolicLink(at: source.appendingPathComponent(".loop"), withDestinationURL: source)
        let target = try LibraryBackup.Target(disk)
        XCTAssertThrowsError(try LibraryBackup.run(source: source, target: target))
        try fm.moveItem(at: disk, to: base.appendingPathComponent("Offline"))
        XCTAssertThrowsError(try LibraryBackup.run(source: source, target: target))
        XCTAssertFalse(fm.fileExists(atPath: disk.path))
    }

    func testCorruptionOrChangedSourceNeverPublishes() throws {
        for corruptDestination in [true, false] {
            var touched = false
            XCTAssertThrowsError(try LibraryBackup.run(source: source, target: .init(disk)) { phase in
                guard phase.hasPrefix("Verifying") else { return }
                do {
                    let folder = corruptDestination ? try XCTUnwrap(fm.contentsOfDirectory(at: backups, includingPropertiesForKeys: nil).first) : source
                    try Data([8]).write(to: folder.appendingPathComponent(movie))
                    touched = true
                } catch { XCTFail(error.localizedDescription) }
            })
            XCTAssertTrue(touched)
            XCTAssertTrue(try fm.contentsOfDirectory(atPath: backups.path).allSatisfy { $0.hasPrefix(".incomplete-") })
        }
    }

    func testCancellationBeforePublication() async throws {
        let source = source, target = try LibraryBackup.Target(disk)
        let job = Task.detached {
            try LibraryBackup.run(source: source, target: target) { phase in
                if phase.hasPrefix("Verifying") { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }
        do { _ = try await job.value; XCTFail("Published cancelled backup") } catch is CancellationError {}
        XCTAssertTrue(try fm.contentsOfDirectory(atPath: backups.path).isEmpty)
    }

    @MainActor
    func testAutomaticWaitsForSaveAndContinuesAfterFailure() async throws {
        let name = UUID().uuidString, store = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { store.removePersistentDomain(forName: name) }
        let model = BackupModel(defaults: store)
        XCTAssertFalse(model.automatic)
        model.set(.disk, disk)
        model.set(.custom, base)
        model.busy = { true }
        model.start(source)
        XCTAssertNil(model.status)
        XCTAssertFalse(fm.fileExists(atPath: backups.path))
        try fm.removeItem(at: disk)
        model.automatic = true
        model.saved(source)
        try await Task.sleep(for: .milliseconds(3200))
        XCTAssertEqual(model.log.count, 2)
        model.busy = { false }
        for _ in 0..<60 where model.log.count < 4 { try await Task.sleep(for: .milliseconds(100)) }
        let saved = BackupModel(defaults: store)
        XCTAssertEqual(saved.targets, model.targets)
        XCTAssertTrue(saved.log.first?.contains("Custom · Verified") == true, "\(saved.log)")
        XCTAssertTrue(saved.log.contains { $0.contains("External disk · Failed") })
    }

    @MainActor
    func testFilm() async throws {
        guard let out = ProcessInfo.processInfo.environment["BACKUP_SHOTS"] else { throw XCTSkip("Set BACKUP_SHOTS for pictures") }
        _ = NSApplication.shared
        let name = UUID().uuidString, store = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { store.removePersistentDomain(forName: name) }
        let model = BackupModel(defaults: store)
        func shoot(_ index: Int, _ caption: String) async throws {
            let view = VStack(spacing: 20) {
                Text("Settings  /  Storage").font(.title2)
                BackupSettings(backup: model, root: source).padding(24).frame(width: 640).settingsPanel()
                Text(caption).font(.title3.bold())
            }.frame(width: 900, height: 506.25).foregroundStyle(.white)
                .background(LinearGradient(colors: [Color(hex: 0x1d3b53), Color(hex: 0x402a4f)], startPoint: .top, endPoint: .bottom))
                .preferredColorScheme(.dark)
            let host = NSHostingView(rootView: view)
            let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 900, height: 506.25), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.contentView = nil; window.close() }
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(400))
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: out).appendingPathComponent("frame\(index).png"))
        }
        try await shoot(0, "Choose a folder for your library backup.")
        model.set(.disk, disk)
        try await shoot(1, "Click Back up to copy the entire recordings folder.")
        model.start(source)
        for _ in 0..<50 where model.status != nil { try await Task.sleep(for: .milliseconds(100)) }
        let snapshot = try XCTUnwrap(fm.contentsOfDirectory(at: backups, includingPropertiesForKeys: nil).first)
        XCTAssertTrue(snapshot.lastPathComponent.hasPrefix("Library "))
        XCTAssertTrue(fm.contentsEqual(atPath: source.path, andPath: snapshot.path))
        XCTAssertTrue(model.log.first?.contains("Verified") == true)
        try await shoot(2, "Check the backup log for Verified.")
        model.automatic = true
        try await shoot(3, "Turn on automatic copies after each saved recording.")
    }
}
