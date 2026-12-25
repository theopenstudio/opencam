import AppKit
import CryptoKit
import Network
import SwiftUI
import XCTest
@testable import Document
@testable import Recorder
@testable import Render
@testable import Transcription

/// Add-ons, against a stand-in server on this Mac. Nothing is downloaded from the internet, nothing is played, and only made-up takes are used.
final class AddOnTests: XCTestCase {
    private var dir: URL!
    private var server: StandInServer!
    private var wasRoot: URL!, wasTools: URL?

    /// Runs when asked for its version, and copies the sound when asked to clear it.
    private static let program = Data("#!/bin/sh\n[ \"$1\" = --version ] && exit 0\ncp \"$6\" \"$5/\"\n".utf8)
    private static let license = Data("Do what you like.".utf8)

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        (wasRoot, wasTools) = (AddOns.root, VoiceClear.tools)
        AddOns.root = dir.appendingPathComponent("Free the Cam")
        VoiceClear.tools = nil
        VoiceClear.programForTests = nil
        server = try await StandInServer()
        server.files = ["/deep-filter": Self.program, "/LICENSE-MIT": Self.license]
    }

    override func tearDown() async throws {
        server.stop()
        AddOns.freeForTests = nil
        (AddOns.root, VoiceClear.tools) = (wasRoot, wasTools)
        await MainActor.run {
            AddOnStore.shared = AddOnStore()
            AppModel.shared.leavingOut = nil
            AppModel.shared.problem = nil
            AppModel.shared.tell(nil)
        }
        SoundFixture.clearCaches(for: dir)
        try? FileManager.default.removeItem(at: dir)
    }

    private static func sum(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

    /// Clear voice, from the stand-in server.
    private func clearVoice(_ program: Data = program, sum: String? = nil) -> AddOn {
        var a = AddOn.clearVoice
        a.files = [
            .init(path: AddOn.deepFilterPath, address: server.address("/deep-filter"), version: "1", sha256: sum ?? Self.sum(program), bytes: Int64(program.count), inApp: "Contents/MacOS/deep-filter", runs: ["--version"]),
            .init(path: "LICENSE-MIT", address: server.address("/LICENSE-MIT"), version: "1", sha256: Self.sum(Self.license), bytes: Int64(Self.license.count), inApp: "Contents/Resources/Licenses/DeepFilterNet-LICENSE-MIT"),
        ]
        return a
    }

    /// Everything in OpenCam's folder, so a test can say nothing was left.
    private func left() -> [String] {
        ((FileManager.default.enumerator(at: AddOns.root, includingPropertiesForKeys: [.isRegularFileKey])?.allObjects as? [URL]) ?? [])
            .filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true || $0.lastPathComponent.hasPrefix(".working") }.map(\.lastPathComponent).sorted()
    }

    private func why(_ body: () async throws -> Void) async -> String {
        do { try await body(); return "" } catch { return error is CancellationError ? "cancelled" : error.localizedDescription }
    }

    // MARK: The list

    func testTheListIsWhole() throws {
        XCTAssertEqual(AddOn.all.map(\.id), AddOn.ID.allCases)
        for a in AddOn.all {
            XCTAssertFalse(a.name.isEmpty || a.does.isEmpty || a.maker.isEmpty)
            XCTAssertEqual(a.isInApp, a.license == nil && a.licenseLink == nil, "what is downloaded has a license")
            XCTAssertFalse((a.does + a.maker).contains("\u{2014}"))
            XCTAssertEqual(Set(a.files.map(\.path)).count, a.files.count)
            for f in a.files {
                XCTAssertEqual(f.address.scheme, "https")
                XCTAssertTrue(f.address.path.contains(f.version), "a fixed version: \(f.address)")
                XCTAssertEqual(f.sha256.count, 64)
                XCTAssertGreaterThan(f.bytes, 0)
            }
        }
        // The same program as the script for work from the source folder.
        let script = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../scripts/get-deep-filter.sh"), encoding: .utf8)
        XCTAssertTrue(script.contains(AddOn.clearVoice.files[0].sha256))
    }

    /// The list has room for one that only needs a key. It downloads nothing, so its files say nothing about it.
    func testOneThatOnlyNeedsAKeyFits() {
        var a = AddOn.clearVoice
        a.files = []
        a.needs.key = "Some key"
        XCTAssertEqual(a.bytes, 0)
        XCTAssertFalse(AddOns.isHere(a))
    }

    // MARK: Adding

    func testAddingPutsItInPlaceAndRemovingTakesOnlyItAway() async throws {
        let a = clearVoice(), far = Far()
        XCTAssertNil(VoiceClear.program)
        try await AddOns.add(a) { far.add($0) }
        XCTAssertEqual(left(), ["LICENSE-MIT", "deep-filter"])
        XCTAssertTrue(VoiceClear.isHere, "found without a restart")
        XCTAssertEqual(far.all.last, 1)
        XCTAssertEqual(far.all, far.all.sorted())
        XCTAssertGreaterThan(AddOns.space(a), 0)
        XCTAssertLessThan(getxattr(try XCTUnwrap(VoiceClear.program).path, "com.apple.quarantine", nil, 0, 0, 0), 0, "macOS marks nothing OpenCam downloads itself")
        let other = AddOns.root.appendingPathComponent("Sounds/mine.json")
        try FileManager.default.createDirectory(at: other.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: other)
        try AddOns.remove(a)
        XCTAssertEqual(left(), ["mine.json"])
        XCTAssertFalse(VoiceClear.isHere)
        try AddOns.remove(a)
    }

    func testWhatIsNotTheRightFileIsThrownAway() async throws {
        let wrong = await why { try await AddOns.add(self.clearVoice(sum: String(repeating: "0", count: 64))) }
        XCTAssertTrue(wrong.hasPrefix("What was downloaded is not the Clear voice OpenCam expects, so it was thrown away."), wrong)
        XCTAssertEqual(left(), [])
        // Longer than it should be, and cut short.
        for data in [Self.program + Data(count: 500_000), Data(Self.program.prefix(9))] {
            server.files["/deep-filter"] = data
            let why = await why { try await AddOns.add(self.clearVoice()) }
            XCTAssertTrue(why.contains("thrown away"), why)
            XCTAssertEqual(left(), [])
        }
        server.files["/deep-filter"] = nil
        let gone = await why { try await AddOns.add(self.clearVoice()) }
        XCTAssertTrue(gone.contains("(404)"), gone)
        XCTAssertEqual(left(), [])
    }

    func testAProgramMacOSWontRunIsNotAdded() async {
        let bad = Data("#!/bin/sh\nexit 3\n".utf8)
        server.files["/deep-filter"] = bad
        let why = await why { try await AddOns.add(self.clearVoice(bad)) }
        XCTAssertEqual(why, "macOS didn't let Clear voice run on this Mac, so it was not added.")
        XCTAssertEqual(left(), [])
    }

    func testNoInternetAndLosingIt() async {
        server.files["/deep-filter"] = nil
        server.dropsAfter = ("/deep-filter", Self.program, 20)
        let lost = await why { try await AddOns.add(self.clearVoice()) }
        XCTAssertTrue(lost.hasPrefix("OpenCam couldn't reach the internet, or lost it. Nothing was added."), lost)
        XCTAssertEqual(left(), [])
        let a = clearVoice()
        server.stop()
        let none = await why { try await AddOns.add(a) }
        XCTAssertEqual(none, lost)
        XCTAssertEqual(left(), [])
    }

    func testAFullDisk() async {
        AddOns.freeForTests = 10
        let before = await why { try await AddOns.add(self.clearVoice()) }
        XCTAssertTrue(before.hasPrefix("There isn't enough space on this Mac. Clear voice needs"), before)
        XCTAssertEqual(server.asked, [], "nothing was asked for")
        AddOns.freeForTests = nil
        // It fills up on the way.
        let during = await why {
            try await AddOns.add(self.clearVoice()) { _, work, _ in
                try Data(count: 1000).write(to: work.appendingPathComponent(AddOn.deepFilterPath))
                throw CocoaError(.fileWriteOutOfSpace)
            }
        }
        XCTAssertEqual(during, before)
        XCTAssertEqual(left(), [])
    }

    /// By hand: ADDONS_DISK is the folder of a small mounted disk image with less room than the download.
    func testARealFullDisk() async throws {
        guard let disk = ProcessInfo.processInfo.environment["ADDONS_DISK"] else { throw XCTSkip("no ADDONS_DISK") }
        AddOns.root = URL(fileURLWithPath: disk).appendingPathComponent("Free the Cam")
        AddOns.freeForTests = .max
        let big = Self.program + Data(count: 30_000_000)
        server.files["/deep-filter"] = big
        let why = await why { try await AddOns.add(self.clearVoice(big)) }
        XCTAssertTrue(why.hasPrefix("There isn't enough space on this Mac."), why)
        XCTAssertEqual(left(), [])
    }

    @MainActor func testCancelLeavesNothingAndCanBeAddedAgain() async throws {
        let store = AddOnStore([clearVoice()])
        server.waits = true
        let work = store.add(.clearVoice)
        XCTAssertEqual(store.add(.clearVoice), work, "not twice")
        for _ in 0..<200 where server.asked.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(store.adding[.clearVoice], 0)
        store.cancel(.clearVoice)
        let added = await work.value
        XCTAssertFalse(added)
        XCTAssertNil(store.adding[.clearVoice]); XCTAssertNil(store.problems[.clearVoice], "they cancelled it themselves")
        XCTAssertEqual(left(), [])
        server.waits = false
        let again = await store.add(.clearVoice).value
        XCTAssertTrue(again)
        XCTAssertTrue(store.isHere(.clearVoice))
    }

    @MainActor func testQuittingMidwayLeavesNothing() async throws {
        let store = AddOnStore([clearVoice()])
        server.waits = true
        let work = store.add(.clearVoice)
        for _ in 0..<200 where server.asked.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(left().isEmpty)
        store.quit()
        XCTAssertEqual(left(), [])
        _ = await work.value
        XCTAssertEqual(left(), [])
        // One that was ended by force is tidied the next time OpenCam opens. Another copy that is still open keeps its own.
        let folder = AddOns.root.appendingPathComponent("Add-ons"), mine = getppid()
        for pid in [999_999, mine] { try FileManager.default.createDirectory(at: folder.appendingPathComponent(".working-\(pid)-x/new"), withIntermediateDirectories: true) }
        AddOns.tidy()
        XCTAssertEqual(left(), [".working-\(mine)-x"])
    }

    @MainActor func testAProblemIsSaidAndGoesWhenItIsTriedAgain() async {
        let store = AddOnStore([clearVoice()])
        server.files["/deep-filter"] = nil
        let added = await store.add(.clearVoice).value
        XCTAssertFalse(added)
        XCTAssertNotNil(store.problems[.clearVoice])
        server.files["/deep-filter"] = Self.program
        let again = await store.add(.clearVoice).value
        XCTAssertTrue(again)
        XCTAssertNil(store.problems[.clearVoice])
    }

    @MainActor func testItIsNotRemovedWhileItWorks() async throws {
        let slow = Data("#!/bin/sh\n[ \"$1\" = --version ] && exit 0\nsleep 1\ncp \"$6\" \"$5/\"\n".utf8)
        server.files["/deep-filter"] = slow
        let store = AddOnStore([clearVoice(slow)])
        _ = await store.add(.clearVoice).value
        let wav = try SoundFixture.wav(Array(SoundFixture.speechLike().prefix(48000)), in: dir), out = dir.appendingPathComponent("out.wav")
        let work = Task.detached { try VoiceClear.clear(wav, to: out) }
        for _ in 0..<200 where !AddOns.inUse(.clearVoice) { try await Task.sleep(for: .milliseconds(5)) }
        store.remove(.clearVoice)
        XCTAssertEqual(store.problems[.clearVoice], "Clear voice is in use right now. Remove it when that's done.")
        XCTAssertTrue(store.isHere(.clearVoice))
        try await work.value
        XCTAssertTrue(FileManager.default.fileExists(atPath: out.path))
        store.remove(.clearVoice)
        XCTAssertNil(store.problems[.clearVoice])
        XCTAssertFalse(store.isHere(.clearVoice))
    }

    // MARK: From an app that had it inside

    private func run(_ tool: String, _ arguments: String...) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = arguments
        p.standardError = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        XCTAssertEqual(p.terminationStatus, 0, tool)
    }

    /// A small real program, and an app that has it inside, signed the way the build signs it.
    private func appWithItInside(_ at: URL) throws -> AddOn {
        let source = dir.appendingPathComponent("p.c"), made = dir.appendingPathComponent("p"), fm = FileManager.default
        try "int main(void) { return 0; }".write(to: source, atomically: true, encoding: .utf8)
        try run("/usr/bin/xcrun", "clang", "-o", made.path, source.path)
        let contents = at.appendingPathComponent("Contents")
        try fm.createDirectory(at: contents.appendingPathComponent("MacOS"), withIntermediateDirectories: true)
        try fm.createDirectory(at: contents.appendingPathComponent("Resources/Licenses"), withIntermediateDirectories: true)
        try fm.copyItem(at: made, to: contents.appendingPathComponent("MacOS/a"))
        try fm.copyItem(at: made, to: contents.appendingPathComponent("MacOS/deep-filter"))
        try Self.license.write(to: contents.appendingPathComponent("Resources/Licenses/DeepFilterNet-LICENSE-MIT"))
        try (["CFBundleIdentifier": "x.y", "CFBundleShortVersionString": "1.0", "CFBundleExecutable": "a", "CFBundlePackageType": "APPL"] as NSDictionary).write(to: contents.appendingPathComponent("Info.plist"))
        try run("/usr/bin/codesign", "--force", "--deep", "-s", "-", at.path)
        var a = clearVoice(try Data(contentsOf: made))
        a.files[0].code = try AddOns.sums(of: made).code
        XCTAssertNotNil(a.files[0].code)
        return a
    }

    func testItComesAlongFromAnOlderApp() throws {
        let app = dir.appendingPathComponent("OpenCam.app"), a = try appWithItInside(app), inside = app.appendingPathComponent("Contents/MacOS/deep-filter")
        let sums = try AddOns.sums(of: inside)
        XCTAssertNotEqual(sums.whole, a.files[0].sha256, "signed again with the app")
        XCTAssertEqual(sums.code, a.files[0].code, "and still the same program")
        XCTAssertTrue(AddOns.carryOver(from: app, [a]))
        XCTAssertEqual(left(), ["LICENSE-MIT", "deep-filter"])
        XCTAssertTrue(VoiceClear.isHere)
        XCTAssertTrue(Updater.isWhole(app), "the older app is only read")
        XCTAssertTrue(AddOns.carryOver(from: dir.appendingPathComponent("none.app"), [a]), "it is here already")
    }

    func testAnotherProgramOrOneMacOSMarkedIsLeft() throws {
        let app = dir.appendingPathComponent("OpenCam.app"), a = try appWithItInside(app), inside = app.appendingPathComponent("Contents/MacOS/deep-filter")
        XCTAssertEqual(setxattr(inside.path, "com.apple.quarantine", "0081;0;x;", 9, 0, 0), 0)
        XCTAssertFalse(AddOns.carryOver(from: app, [a]))
        XCTAssertGreaterThan(getxattr(inside.path, "com.apple.quarantine", nil, 0, 0, 0), 0, "the mark stays")
        XCTAssertEqual(removexattr(inside.path, "com.apple.quarantine", 0), 0)  // made up by this test
        var data = try Data(contentsOf: inside)
        let at = try XCTUnwrap(data.range(of: Data("__TEXT".utf8))).upperBound + 2
        data[at] ^= 1
        try data.write(to: inside)
        XCTAssertFalse(AddOns.carryOver(from: app, [a]))
        try Self.program.write(to: inside)
        XCTAssertFalse(AddOns.carryOver(from: app, [a]))
        XCTAssertFalse(AddOns.carryOver(from: dir.appendingPathComponent("none.app"), [a]))
        XCTAssertEqual(left(), [])
    }

    /// By hand, with the app that is installed: CARRY_APP is its path. It is only read.
    func testTheRealOneComesAlong() throws {
        guard let path = ProcessInfo.processInfo.environment["CARRY_APP"] else { throw XCTSkip("no CARRY_APP") }
        // Where a version before this one leaves itself when it switches to this one.
        let old = AddOns.root.appendingPathComponent("Update/Old/x.app")
        try FileManager.default.createDirectory(at: old.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: URL(fileURLWithPath: path), to: old)
        AddOns.carryOverAfterUpdate()
        XCTAssertTrue(AddOns.isHere(.clearVoice))
        let wav = try SoundFixture.wav(Array(SoundFixture.speechLike().prefix(48000 * 3)), in: dir)
        try VoiceClear.clear(wav, to: dir.appendingPathComponent("out.wav"))
    }

    @MainActor func testWhoeverUsedItIsToldOnce() async throws {
        let was = SoundDefaults.store
        SoundDefaults.store = SoundFixture.scratchDefaults()
        SoundDefaults.store.removeObject(forKey: AddOnStore.notLostKey)
        SoundDefaults.store.removeObject(forKey: SoundDefaults.clearKey)
        let caches = EditorModel.caches
        EditorModel.caches = dir.appendingPathComponent("caches")
        defer {
            for key in [AddOnStore.notLostKey, SoundDefaults.clearKey] { SoundDefaults.store.removeObject(forKey: key) }
            SoundFixture.dropScratchDefaults(); SoundDefaults.store = was; EditorModel.caches = caches
        }
        let store = AddOnStore([clearVoice()])
        store.lookForLost()
        XCTAssertFalse(store.lostClearVoice, "never used it")
        SoundDefaults.clear = true
        store.lookForLost()
        XCTAssertTrue(store.lostClearVoice)
        _ = await store.add(.clearVoice).value
        XCTAssertFalse(store.lostClearVoice)
        XCTAssertTrue(SoundDefaults.clear, "their choice for new takes was kept")
        store.remove(.clearVoice)
        store.lookForLost()
        XCTAssertFalse(store.lostClearVoice, "they removed it themselves")
        SoundDefaults.store.removeObject(forKey: AddOnStore.notLostKey)
        SoundDefaults.clear = false
        try FileManager.default.createDirectory(at: EditorModel.caches, withIntermediateDirectories: true)
        try Data().write(to: EditorModel.caches.appendingPathComponent("x-10-clear1.wav"))
        store.lookForLost()
        XCTAssertTrue(store.lostClearVoice, "a take was made with it")
        store.forgetLost()
        store.lookForLost()
        XCTAssertFalse(store.lostClearVoice)
    }

    // MARK: Takes

    @MainActor func testAnOpenTakePicksItUp() async throws {
        let edit = try await SoundFixture.editor(in: dir)
        defer { edit.close() }
        edit.change("Test") { $0.clean = true; $0.clearVoice = true }
        try await edit.voiceReady()
        XCTAssertTrue(edit.clearMissing); XCTAssertFalse(edit.canClear)
        XCTAssertTrue(edit.media!.voiceFiles[0].lastPathComponent.hasSuffix("-voice1.wav"))
        let undo = edit.undoName
        _ = await AddOnStore([clearVoice()]).add(.clearVoice).value
        XCTAssertFalse(edit.clearMissing)
        try await edit.voiceReady()
        XCTAssertTrue(edit.media!.voiceFiles[0].lastPathComponent.hasSuffix("-clear1-voice1.wav"), "\(edit.media!.voiceFiles)")
        XCTAssertEqual(edit.undoName, undo, "nothing to undo")
        XCTAssertNil(edit.problem)
    }

    /// Made before, a take plays, changes its sound and exports with Clear voice when the add-on is gone. One that wasn't doesn't, and still asks for it.
    @MainActor func testWhatWasMadeBeforeStillPlaysAndExports() async throws {
        let store = AddOnStore([clearVoice()]), edit = try await SoundFixture.editor(in: dir, withAddedPart: true)
        defer { edit.close() }
        _ = await store.add(.clearVoice).value
        edit.setClear(true)
        try await edit.voiceReady()
        store.remove(.clearVoice)
        XCTAssertNil(store.problems[.clearVoice])
        XCTAssertFalse(VoiceClear.isHere)
        XCTAssertFalse(edit.clearMissing); XCTAssertTrue(edit.canClear)
        edit.choose(sound: Sound.builtIn[0])
        try await edit.voiceReady()
        XCTAssertTrue(edit.media!.voiceFiles.allSatisfy { $0.lastPathComponent.contains("-clear1-sound1-") }, "\(edit.media!.voiceFiles)")
        XCTAssertFalse(EditorModel.isClearMissing(edit.take))
        let (media, _) = try await EditorModel.opened(edit.take)
        XCTAssertEqual(Set(media.voiceFiles), Set(edit.media!.voiceFiles))
        // The caches are emptied: it plays with Remove noise, and what the take asks for stays.
        for name in try FileManager.default.contentsOfDirectory(atPath: EditorModel.caches.path) where name.hasPrefix(SoundFixture.stem(dir)) && name.contains("-clear1") {
            try FileManager.default.removeItem(at: EditorModel.caches.appendingPathComponent(name))
        }
        XCTAssertTrue(EditorModel.isClearMissing(edit.take))
        edit.addOnsChanged()
        try await edit.voiceReady()
        XCTAssertTrue(edit.clearMissing)
        XCTAssertFalse(edit.media!.voiceFiles.contains { $0.lastPathComponent.contains("-clear1") })
        XCTAssertEqual(try Edit.load(for: edit.take.movie).timeline?.clearVoice, true)
        XCTAssertNil(edit.problem)
    }

    @MainActor private func wait(_ what: String, _ body: () -> Bool) async throws {
        for _ in 0..<600 { if body() { return }; try await Task.sleep(for: .milliseconds(25)) }
        XCTFail("waited for: \(what)")
    }

    /// Opens a take that asks for Clear voice in the window's model, without the add-on.
    @MainActor private func asking(_ model: AppModel) async throws -> EditorModel {
        let edit = try await SoundFixture.editor(in: dir)
        edit.change("Test") { $0.clean = true; $0.clearVoice = true }
        try await edit.voiceReady()
        model.edit = edit
        AddOnStore.shared = AddOnStore([clearVoice()])
        return edit
    }

    @MainActor func testAnExportAsksAndCanGoWithoutIt() async throws {
        let model = AppModel.shared, edit = try await asking(model)
        defer { model.export?.cancel(); model.export = nil; model.edit = nil; edit.close() }
        model.startExport(.mp4)
        let asked = try XCTUnwrap(model.leavingOut)
        XCTAssertNil(model.export, "nothing starts before the answer")
        XCTAssertEqual(asked.title, "Clear voice isn't added")
        XCTAssertEqual(asked.yes, "Export Without It")
        XCTAssertTrue(asked.details.contains("plain Remove noise"))
        model.leavingOut = nil
        asked.go()
        try await wait("the export") { model.export?.done != nil }
        XCTAssertNil(model.leavingOut)
        XCTAssertEqual(server.asked, [], "nothing was downloaded")
        XCTAssertEqual(edit.timeline.clearVoice, true)
        // The raw package has the voice as recorded, so there is nothing to ask.
        model.export = nil
        model.startRaw(elsewhere: false)
        XCTAssertNil(model.leavingOut)
        model.export?.cancel()
    }

    @MainActor func testAnExportCanAddItFirst() async throws {
        let model = AppModel.shared, edit = try await asking(model)
        defer { model.export?.cancel(); model.export = nil; model.edit = nil; edit.close() }
        model.startExport(.mp4)
        let more = try XCTUnwrap(model.leavingOut?.more)
        XCTAssertTrue(more.name.hasPrefix("Add Clear Voice (") && more.name.contains(AddOn.clearVoice.size), more.name)
        model.leavingOut = nil
        more.go()
        XCTAssertNotNil(model.overlayNotice)
        try await wait("the export") { model.export?.done != nil }
        XCTAssertTrue(edit.media!.voiceFiles[0].lastPathComponent.hasSuffix("-clear1-voice1.wav"))
        XCTAssertNil(model.overlayNotice); XCTAssertNil(model.problem)
    }

    @MainActor func testAnExportThatCantAddItSaysSoAndExportsNothing() async throws {
        let model = AppModel.shared, edit = try await asking(model)
        defer { model.export = nil; model.edit = nil; edit.close() }
        server.files["/deep-filter"] = nil
        model.startExport(.mp4)
        try XCTUnwrap(model.leavingOut?.more).go()
        try await wait("the problem") { model.problem != nil }
        XCTAssertTrue(model.problem!.hasPrefix("Nothing was exported."), model.problem!)
        XCTAssertNil(model.export)
    }

    @MainActor func testSavingTakesFromTheListAsksToo() async throws {
        let model = AppModel.shared, edit = try await asking(model), take = edit.take
        edit.close()
        model.edit = nil
        let out = dir.appendingPathComponent("saved")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        defer { model.saving = nil; model.export = nil }
        model.saveTo([take], folder: out, listed: false)
        let asked = try XCTUnwrap(model.leavingOut)
        XCTAssertTrue(asked.details.hasPrefix(take.title), asked.details)
        XCTAssertNil(model.saving)
        model.leavingOut = nil
        asked.go()
        try await wait("the video") { model.saving?.running == false }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: out.path).filter { $0.hasSuffix(".mp4") }.count, 1)
    }

    // MARK: Transcripts

    @MainActor func testAFirstTranscriptAsksBeforeItDownloads() async throws {
        let model = AppModel.shared, asked = Far()
        AddOnStore.shared = AddOnStore([.transcripts, clearVoice()]) { _, work, progress in
            asked.add(1)
            try Data(count: 100).write(to: work.appendingPathComponent("half"))
            progress(0.4)
            try await Task.sleep(for: .seconds(600))
        }
        let edit = try await SoundFixture.editor(in: dir)
        defer { edit.close() }
        try await wait("the offer") { edit.words == .ask }
        edit.transcribe()
        XCTAssertEqual(edit.words, .ask)
        let ask = try XCTUnwrap(model.leavingOut)
        XCTAssertTrue(ask.details.contains(AddOn.transcripts.size) && ask.yes.contains(AddOn.transcripts.size), ask.details)
        XCTAssertEqual(asked.all, [], "nothing is downloaded before the click")
        model.leavingOut = nil
        ask.go()
        XCTAssertEqual(edit.words, .working)
        try await wait("some of it") { edit.listening.step == .downloading(0.4) }
        AddOnStore.shared.cancel(.transcripts)
        try await wait("the offer again") { edit.words == .ask }
        XCTAssertEqual(left(), [])
        XCTAssertNil(AddOnStore.shared.problems[.transcripts])
    }

    /// Nothing else downloads the model by itself either.
    func testNothingElseDownloadsTheModel() async throws {
        let wav = try SoundFixture.wav(Array(SoundFixture.speechLike().prefix(48000)), in: dir)
        let heard = await why { _ = try await Transcriber.words(of: wav, with: .bark) }
        XCTAssertEqual(heard, Bark.missing)
        guard Transcriber.Ear.picked == .bark else { return }
        let reel = await why { _ = try await ReelWords.words(ofVideo: wav) }
        XCTAssertTrue(reel.contains("Add it in Settings, Add-ons"), reel)
        XCTAssertEqual(left(), [])
    }

    /// By hand: BARK_COPY is a folder with the model as it was downloaded. It is only read, and nothing is downloaded.
    @MainActor func testTheRealModelIsWhatTheListSays() async throws {
        guard let path = ProcessInfo.processInfo.environment["BARK_COPY"] else { throw XCTSkip("no BARK_COPY") }
        AddOnStore.shared = AddOnStore { _, work, _ in
            let from = URL(fileURLWithPath: path)
            for name in try FileManager.default.contentsOfDirectory(atPath: path) { try FileManager.default.copyItem(at: from.appendingPathComponent(name), to: work.appendingPathComponent(name)) }
        }
        let edit = try await SoundFixture.editor(in: dir)
        defer { edit.close() }
        try await wait("the offer") { edit.words == .ask }
        let added = await AddOnStore.shared.add(.transcripts).value
        XCTAssertTrue(added, AddOnStore.shared.problems[.transcripts] ?? "")
        XCTAssertTrue(Bark.isHere)
        // The open take listens by itself, as one that is opened does.
        for _ in 0..<1200 { if case .ready = edit.words { break }; try await Task.sleep(for: .milliseconds(100)) }
        guard case .ready = edit.words else { return XCTFail("\(edit.words)") }
    }

    /// By hand, with REAL_DOWNLOAD set: the published Transcripts, 436 MB, through what the page's buttons call. Into this test's own folder, which goes after.
    @MainActor func testTheRealDownloadOfTranscripts() async throws {
        guard ProcessInfo.processInfo.environment["REAL_DOWNLOAD"] != nil else { throw XCTSkip("no REAL_DOWNLOAD") }
        let store = AddOnStore()
        AddOnStore.shared = store
        let edit = try await SoundFixture.editor(in: dir)
        defer { edit.close() }
        try await wait("the offer") { edit.words == .ask }

        let first = store.add(.transcripts)
        for _ in 0..<3000 { if store.adding[.transcripts, default: 0] > 0.1 { break }; try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertGreaterThan(store.adding[.transcripts, default: 0], 0.1)
        let at = Date()
        store.cancel(.transcripts)
        let cancelled = await first.value
        print("REAL cancel took \(Date().timeIntervalSince(at)) s, left \(left())")
        XCTAssertFalse(cancelled)
        XCTAssertNil(store.problems[.transcripts])
        XCTAssertNil(store.adding[.transcripts])
        XCTAssertFalse(Bark.isHere)
        XCTAssertEqual(left(), [])

        let start = Date()
        let added = await store.add(.transcripts).value
        print("REAL add took \(Date().timeIntervalSince(start)) s, space \(AddOns.space(.transcripts)), left \(left())")
        XCTAssertTrue(added, store.problems[.transcripts] ?? "")
        XCTAssertTrue(store.isHere(.transcripts))
        for _ in 0..<1800 { if case .ready = edit.words { break }; try await Task.sleep(for: .milliseconds(100)) }
        guard case .ready = edit.words else { return XCTFail("\(edit.words)") }

        try await wait("it to be free") { !AddOns.inUse(.transcripts) }
        store.remove(.transcripts)
        XCTAssertNil(store.problems[.transcripts])
        XCTAssertFalse(store.isHere(.transcripts))
        XCTAssertEqual(left(), [])
    }

    // MARK: Pictures

    /// With RECORDER_SHOTS set, pictures of the page in each state, and of every place that offers an add-on.
    @MainActor func testShots() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        _ = NSApplication.shared
        let model = AppModel.shared, tab = UserDefaults.standard.string(forKey: SettingsTab.key), was = SoundDefaults.store, editTab = UserDefaults.standard.string(forKey: "editTab")
        SoundDefaults.store = SoundFixture.scratchDefaults()
        defer {
            SoundFixture.dropScratchDefaults(); SoundDefaults.store = was
            UserDefaults.standard.set(tab, forKey: SettingsTab.key)
            UserDefaults.standard.set(editTab, forKey: "editTab")
        }
        func shot(_ name: String, _ view: some View, _ size: CGSize? = nil) async throws {
            let host = NSHostingView(rootView: AnyView(view.preferredColorScheme(.dark)))
            host.frame.size = size ?? host.fittingSize
            let window = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            try await Task.sleep(for: .seconds(0.9))
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("\(name).png"))
            window.close()
        }
        func page(_ name: String, _ tab: SettingsTab = .addOns) async throws {
            tab.pick()
            try await shot(name, SettingsView(model: model, library: model.library, scripts: model.scripts))
        }
        func waiting(_ far: Double) -> AddOnStore {
            AddOnStore { _, _, progress in
                progress(far)
                try await Task.sleep(for: .seconds(600))
            }
        }
        AddOnStore.shared = AddOnStore()
        try await page("page-none")
        try await page("sound-settings-missing", .sound)
        AIPage.transcripts.pick()
        try await page("transcript-settings-missing", .ai)

        let edit = try await SoundFixture.editor(in: dir)
        defer { edit.close() }
        edit.change("Test") { $0.clean = true; $0.clearVoice = true }
        try await edit.voiceReady()
        try await wait("the offer") { edit.words == .ask }
        let panel = CGSize(width: 300, height: 420)
        func sound(_ name: String) async throws { try await shot(name, SoundPanel(edit: edit).padding(12).background(Color(white: 0.16)), panel) }
        try await sound("sound-tab-missing")
        try await shot("transcript-ask", TranscriptPanel(model: model, edit: edit).padding(12).background(Color(white: 0.16)), panel)

        AddOnStore.shared = waiting(0.42)
        let works = [AddOnStore.shared.add(.transcripts), AddOnStore.shared.add(.clearVoice)]
        try await Task.sleep(for: .milliseconds(200))
        try await page("page-adding")
        try await sound("sound-tab-adding")
        edit.transcribe()
        try await shot("transcript-adding", TranscriptPanel(model: model, edit: edit).padding(12).background(Color(white: 0.16)), panel)
        AddOnStore.shared.cancel(.transcripts); AddOnStore.shared.cancel(.clearVoice)
        for w in works { _ = await w.value }

        AddOnStore.shared = AddOnStore { _, _, _ in throw URLError(.notConnectedToInternet) }
        for id in AddOn.ID.allCases { _ = await AddOnStore.shared.add(id).value }
        try await page("page-no-internet")

        AddOnStore.shared = AddOnStore([.transcripts, clearVoice()])
        _ = await AddOnStore.shared.add(.clearVoice).value
        try await page("page-one-added")
        let done = AddOns.use(.clearVoice)
        AddOnStore.shared.remove(.clearVoice)
        try await page("page-in-use")
        done()
        AddOnStore.shared.remove(.clearVoice)

        // The notice after an update, in a small and a large window.
        SoundDefaults.store.removeObject(forKey: AddOnStore.notLostKey)
        SoundDefaults.store.set(true, forKey: SoundDefaults.clearKey)
        AddOnStore.shared = AddOnStore()
        AddOnStore.shared.lookForLost()
        XCTAssertTrue(AddOnStore.shared.lostClearVoice)
        for size in [Fit.smallest, CGSize(width: 1440, height: 900)] {
            try await shot("notice-\(Int(size.width))", MainView(model: model, prompter: model.prompter).environment(\.fit, Fit.of(size)).frame(width: size.width, height: size.height).ignoresSafeArea(), size)
        }
        for key in [AddOnStore.notLostKey, SoundDefaults.clearKey] { SoundDefaults.store.removeObject(forKey: key) }
    }
}

/// What progress was told, from any thread.
private final class Far: @unchecked Sendable {
    private let lock = NSLock()
    private var list: [Double] = []
    var all: [Double] { lock.withLock { list } }
    func add(_ x: Double) { lock.withLock { list.append(x) } }
}

/// A web server on this Mac, for one test.
private final class StandInServer: @unchecked Sendable {
    private let listener: NWListener, queue = DispatchQueue(label: "stand-in-server"), lock = NSLock()
    private var _files: [String: Data] = [:], _asked: [String] = [], _waits = false, _drops: (String, Data, Int)?
    private var open: [NWConnection] = []

    var files: [String: Data] { get { lock.withLock { _files } } set { lock.withLock { _files = newValue } } }
    var asked: [String] { lock.withLock { _asked } }
    /// Answers, and then sends nothing.
    var waits: Bool { get { lock.withLock { _waits } } set { lock.withLock { _waits = newValue } } }
    /// Sends so many bytes of this one, and hangs up.
    var dropsAfter: (String, Data, Int)? { get { lock.withLock { _drops } } set { lock.withLock { _drops = newValue } } }

    init() async throws {
        let setup = NWParameters.tcp
        setup.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: setup)
        listener.newConnectionHandler = { [weak self] in self?.take($0) }
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            listener.stateUpdateHandler = { [listener] state in
                guard case .ready = state else { return }
                listener.stateUpdateHandler = nil
                c.resume()
            }
            listener.start(queue: queue)
        }
    }

    func address(_ path: String) -> URL { URL(string: "http://127.0.0.1:\(listener.port!.rawValue)\(path)")! }

    func stop() {
        listener.cancel()
        queue.sync { for c in open { c.cancel() } }
    }

    private func take(_ c: NWConnection) {
        open.append(c)
        c.start(queue: queue)
        c.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, _, _ in
            guard let self, let data, let path = String(decoding: data, as: UTF8.self).split(separator: " ").dropFirst().first.map(String.init) else { return c.cancel() }
            lock.withLock { self._asked.append(path) }
            func head(_ status: String, _ length: Int) -> Data { Data("HTTP/1.1 \(status)\r\nContent-Length: \(length)\r\nConnection: close\r\n\r\n".utf8) }
            if waits { return c.send(content: head("200 OK", 100_000), completion: .idempotent) }
            var answer = head("404 Not Found", 0)
            if let (at, all, some) = dropsAfter, at == path { answer = head("200 OK", all.count) + all.prefix(some) } else if let file = files[path] { answer = head("200 OK", file.count) + file }
            c.send(content: answer, completion: .contentProcessed { _ in c.cancel() })
        }
    }
}
