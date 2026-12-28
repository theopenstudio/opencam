@testable import Assist
@testable import Ideas
@testable import Recorder
import XCTest

/// The script generator's model, with every outside thing stubbed: no model, no network, no yt-dlp, no real folders.
@MainActor
final class ScriptMakerTests: XCTestCase {
    private var dir = URL(fileURLWithPath: "/")
    private var library = URL(fileURLWithPath: "/")
    private var scripts = URL(fileURLWithPath: "/")
    private var suite = ""
    /// Where the generation log goes: in the temp folder, removed with `dir`.
    private var logFolder = URL(fileURLWithPath: "/")
    private var log: GenerationLog { GenerationLog(folder: logFolder) }
    /// Where Good and Bad go: in the temp folder too, never the library.
    private var ratingsFile: URL { dir.appendingPathComponent("training/scripts/ratings.md") }
    private var defaults = UserDefaults(suiteName: "ftc-maker-unset")!

    /// What the stubs were asked.
    private final class Calls: @unchecked Sendable {
        private let lock = NSLock()
        private var _systems: [String] = [], _texts: [String] = [], _fetched: [URL] = [], _links: [String] = [], _videos: [URL] = [], _answer = ""
        var systems: [String] { lock.withLock { _systems } }
        var texts: [String] { lock.withLock { _texts } }
        var fetched: [URL] { lock.withLock { _fetched } }
        var links: [String] { lock.withLock { _links } }
        var videos: [URL] { lock.withLock { _videos } }
        func video(_ url: URL) { lock.withLock { _videos.append(url) } }
        var answer: String {
            get { lock.withLock { _answer } }
            set { lock.withLock { _answer = newValue } }
        }
        func ran(_ system: String, _ text: String) { lock.withLock { _systems.append(system); _texts.append(text) } }
        func fetch(_ url: URL) { lock.withLock { _fetched.append(url) } }
        func link(_ link: String) { lock.withLock { _links.append(link) } }
    }

    private let script = #"{"title":"My Title","parts":[{"heading":"H","lines":["a"]}]}"#
    private var calls = Calls()
    private var pull = true
    private var useLibrary = true
    private var slow = false
    private var trashFails = false
    /// A call whose user text contains this fails.
    private var failOn: String?
    /// Each of the three answers with its own angle in the title and the line; a rest call answers with `restAnswer`.
    private var distinct = false
    private var slowRest = false
    private var restAnswer = #"{"title":"Rest","parts":[{"heading":"R","lines":["rest"]}]}"#
    /// Stands in for the macOS Trash.
    private var trash: URL { dir.appendingPathComponent("trash") }

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("ftc-maker-\(UUID().uuidString)")
        library = dir.appendingPathComponent("library")
        scripts = dir.appendingPathComponent("scripts")
        logFolder = dir.appendingPathComponent("generations")
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
        suite = "ftc-maker-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
        calls = Calls()
        calls.answer = script
        pull = true
        useLibrary = true
        slow = false
        trashFails = false
        failOn = nil
        distinct = false
        slowRest = false
    }

    override func tearDownWithError() throws {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: dir)
    }

    private func write(_ path: String, _ text: String) throws {
        let file = library.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }

    private func read(_ file: URL) -> String? { try? String(contentsOf: file, encoding: .utf8) }

    private func maker(fetch: (@Sendable (URL) async throws -> String)? = nil, reel: String = "REEL", reelFails: Bool = false) -> ScriptMaker {
        let calls = calls, library = library, scripts = scripts, useLibrary = useLibrary, pull = pull, slow = slow, trash = trash, trashFails = trashFails
        let failOn = failOn, slowRest = slowRest, distinct = distinct, restAnswer = restAnswer
        let source = ScriptMaker.Source(
            run: { { system, text, _ in
                calls.ran(system, text)
                if slow { try await Task.sleep(for: .seconds(30)) }
                if let failOn, text.contains(failOn) { throw Trouble("No answer for \(failOn)") }
                if slowRest, text.contains("<chosen_opening>") { try await Task.sleep(for: .seconds(30)) }
                if text.contains("<chosen_opening>") { return Data(restAnswer.utf8) }
                if distinct {
                    let angle = text.contains("specific moment") ? "Story" : text.contains("costs the viewer") ? "Cost" : "Claim"
                    return Data(#"{"title":"T-\#(angle)","parts":[{"heading":"H","lines":["line-\#(angle)"]}]}"#.utf8)
                }
                return Data(calls.answer.utf8)
            } },
            fetch: fetch ?? { url in calls.fetch(url); return "<p>PAGE</p>" },
            reelLink: { link in
                calls.link(link)
                if reelFails { throw Trouble("no") }
                return reel
            },
            reelVideo: { url in
                calls.video(url)
                return reel
            },
            canPullLinks: { pull },
            library: { ContentLibrary(folder: useLibrary ? library : nil) },
            folder: { scripts },
            defaults: defaults,
            today: { Date(timeIntervalSince1970: 1_800_000_000) },
            log: GenerationLog(folder: logFolder), ratings: ScriptFeedback(file: ratingsFile), reader: { "plan" },
            trash: { file in
                if trashFails { throw CocoaError(.fileWriteNoPermission) }
                try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
                try FileManager.default.moveItem(at: file, to: trash.appendingPathComponent(file.lastPathComponent))
            })
        return ScriptMaker(source: source)
    }

    /// What is in the stand-in Trash.
    private func trashed(_ name: String) -> String? { read(trash.appendingPathComponent(name)) }

    /// Generate, then use the Story version: the way one script used to be made.
    private func one(_ m: ScriptMaker) async -> URL? {
        await m.generate()
        guard m.choices != nil else { return nil }
        return await m.use(.story)
    }

    private func oneAgain(_ m: ScriptMaker, _ script: URL) async -> URL? {
        await m.again(script)
        guard m.choices != nil else { return nil }
        return await m.use(.story)
    }

    /// A script made from a reel whose link is "https://x" and whose words are "REEL".
    private func copied(_ m: ScriptMaker) async throws -> URL {
        m.about = "notes"
        m.style = .copy
        m.copyLink = "https://x"
        let made = await one(m)
        return try XCTUnwrap(made)
    }

    func testGenerateMakesANewFile() async throws {
        let m = maker()
        XCTAssertEqual(m.type, "Educational")
        m.about = "notes"
        let url = await one(m)
        XCTAssertEqual(url?.lastPathComponent, "My Title.md")
        XCTAssertEqual(url.flatMap(read), "a\n")
        XCTAssertEqual(url.flatMap(m.made)?.type, "Educational")
        XCTAssertNil(m.problem)
        XCTAssertNil(m.working)
    }

    func testNeverOverwrites() async throws {
        let m = maker()
        m.about = "notes"
        let first = await one(m)
        let second = await one(m)
        XCTAssertEqual(second?.lastPathComponent, "My Title 2.md")
        XCTAssertEqual(first.flatMap(read), "a\n")
    }

    func testNothingToSay() async throws {
        let m = maker()
        let url = await one(m)
        XCTAssertNil(url)
        XCTAssertEqual(m.problem, "Say what the script is about.")
        XCTAssertTrue(calls.systems.isEmpty)
    }

    func testLinkIsFetchedAndSent() async throws {
        let m = maker()
        m.about = "https://a.com/x"
        _ = await one(m)
        XCTAssertEqual(calls.fetched.map(\.absoluteString), ["https://a.com/x"])
        XCTAssertTrue(calls.texts.first?.contains("PAGE") ?? false)
        XCTAssertTrue(calls.texts.first?.contains("https://a.com/x") ?? false)
    }

    func testFailedLinkKeepsWhatWasTyped() async throws {
        let m = maker(fetch: { _ in throw URLError(.timedOut) })
        m.about = "https://a.com/x"
        let url = await one(m)
        XCTAssertNil(url)
        XCTAssertEqual(m.problem, "That link couldn't be read.")
        XCTAssertEqual(m.about, "https://a.com/x")
        XCTAssertTrue(calls.systems.isEmpty)
    }

    func testPageWithNoTextSaysSo() async throws {
        let m = maker(fetch: { _ in "<script>x()</script>" })
        m.about = "https://a.com/x"
        let url = await one(m)
        XCTAssertNil(url)
        XCTAssertEqual(m.problem, "That link has no text the app can read. Paste the text in instead.")
        XCTAssertTrue(calls.systems.isEmpty)
    }

    /// The live fetch refuses a link that isn't a web page; its words reach the person as they are.
    func testLinkThatIsNotAPageSaysWhy() async throws {
        let why = Trouble("That link isn't a web page the app can read. Paste the text in instead.")
        let m = maker(fetch: { _ in throw why })
        m.about = "https://arxiv.org/pdf/1.pdf"
        let url = await one(m)
        XCTAssertNil(url)
        XCTAssertEqual(m.problem, why.errorDescription)
        XCTAssertTrue(calls.systems.isEmpty)
    }

    func testPastedWordsAreTheStyleSource() async throws {
        pull = false
        let m = maker()
        m.about = "notes"
        m.style = .copy
        m.copyWords = "PASTED"
        m.copyLink = "https://x"
        m.copyVideo = URL(fileURLWithPath: "/tmp/reel.mov")
        let url = await one(m)
        XCTAssertNil(m.problem)
        XCTAssertTrue(calls.texts.first?.contains("<copy_this_style>\nPASTED\n</copy_this_style>") ?? false)
        XCTAssertTrue(calls.links.isEmpty)
        XCTAssertTrue(calls.videos.isEmpty)
        XCTAssertEqual(url.flatMap(m.made)?.copy, "PASTED")
        XCTAssertEqual(url.flatMap(m.made)?.links, [])
    }

    func testPastedWordsAlone() async throws {
        let m = maker()
        m.style = .copy
        m.copyWords = "PASTED"
        let url = await one(m)
        XCTAssertNotNil(url)
        XCTAssertTrue(calls.links.isEmpty)
    }

    func testPastedWordsAreIgnoredWithoutCopy() async throws {
        let m = maker()
        m.about = "notes"
        m.copyWords = "PASTED"
        _ = await one(m)
        XCTAssertFalse(calls.texts.first?.contains("PASTED") ?? true)
    }

    func testCopyFromLinkWithoutProgram() async throws {
        pull = false
        let m = maker()
        m.about = "notes"
        m.style = .copy
        m.copyLink = "https://x"
        let url = await one(m)
        XCTAssertNil(url)
        XCTAssertTrue(m.problem?.hasPrefix("Getting a reel from a link needs yt-dlp.") ?? false)
        XCTAssertTrue(calls.links.isEmpty)
    }

    func testCopySendsTheReelsWords() async throws {
        let m = maker()
        m.about = "notes"
        m.style = .copy
        m.copyLink = "https://x"
        let url = await one(m)
        XCTAssertTrue(calls.texts.first?.contains("REEL") ?? false)
        XCTAssertEqual(url.flatMap(m.made)?.copy, "REEL")
        XCTAssertEqual(url.flatMap(m.made)?.style, "Copied")
        XCTAssertEqual(url.flatMap(m.made)?.links, ["https://x"])
    }

    func testReelWordsAndAboutAreCappedWhenKept() async throws {
        let long = String(repeating: "w", count: ScriptMaker.longestKept + 500)
        let m = maker(reel: long)
        m.about = long
        m.style = .copy
        m.copyLink = "https://x"
        let url = await one(m)
        let made = try XCTUnwrap(url.flatMap(m.made))
        XCTAssertEqual(ScriptMaker.longestKept, 20_000)
        XCTAssertEqual(made.copy?.count, 20_000)
        XCTAssertEqual(made.about.count, 20_000)
        let text = try XCTUnwrap(calls.texts.first)
        // The reel's words are cut before they are sent; what was typed is sent whole.
        XCTAssertTrue(text.contains("<copy_this_style>\n" + String(long.prefix(20_000)) + "\n</copy_this_style>"))
        XCTAssertTrue(text.contains("<about>\n" + long + "\n</about>"))
    }

    func testCopyThatFailsSaysSo() async throws {
        let m = maker(reelFails: true)
        m.style = .copy
        m.copyLink = "https://x"
        let url = await one(m)
        XCTAssertNil(url)
        XCTAssertEqual(m.problem, "That reel couldn't be fetched. Save the video and drop it in instead.")
    }

    func testSavedStyleIsSent() async throws {
        try write("_Playbook/script-styles/Punchy.md", "FAST")
        let m = maker()
        XCTAssertEqual(m.styles.map(\.name), ["Punchy"])
        m.about = "notes"
        m.style = .saved("Punchy")
        _ = await one(m)
        XCTAssertTrue(calls.systems.first?.contains("FAST") ?? false)
    }

    func testRateWritesAndReplaces() async throws {
        let m = maker()
        m.about = "notes"
        let made = await one(m)
        let url = try XCTUnwrap(made)
        try m.rate(url, good: false, why: "slow")
        try m.rate(url, good: true, why: "fixed")
        XCTAssertEqual(m.rating(url)?.good, true)
        XCTAssertEqual(m.rating(url)?.why, "fixed")
        XCTAssertEqual(m.rating(url)?.date, "2027-01-15")
        let text = try XCTUnwrap(read(ratingsFile))
        XCTAssertEqual(text.components(separatedBy: "Script: My Title.md").count - 1, 1)
    }

    func testRateNeedsAScriptMadeHere() throws {
        let m = maker()
        XCTAssertThrowsError(try m.rate(scripts.appendingPathComponent("x.md"), good: true, why: "")) {
            XCTAssertEqual($0 as? Trouble, Trouble("This script wasn't written here."))
        }
    }

    func testFeedbackReachesTheNextScript() async throws {
        let m = maker()
        m.about = "notes"
        let made = await one(m)
        let url = try XCTUnwrap(made)
        try m.rate(url, good: false, why: "slow hook")
        _ = await one(m)
        XCTAssertTrue(calls.systems.last?.contains("slow hook") ?? false)
    }

    func testLearningOffSendsNoRatings() async throws {
        let m = maker()
        m.about = "notes"
        let made = await one(m)
        let url = try XCTUnwrap(made)
        try m.rate(url, good: false, why: "slow hook")
        defaults.set(false, forKey: ScriptMaker.learningKey)
        _ = await one(m)
        XCTAssertFalse(calls.systems.last?.contains("slow hook") ?? true, "Learn from my scripts is off")
        XCTAssertFalse(calls.systems.last?.contains("<approved_examples>") ?? true)
    }

    @MainActor func testScriptsAskTheRoute() throws {
        let d = UserDefaults(suiteName: "scripts-" + UUID().uuidString)!
        d.set("ollama", forKey: AIRoute.defaultKey)
        XCTAssertThrowsError(try ScriptMaker.Source.routed(d, connected: [.ollama, .claude], key: { "k" })) {
            XCTAssertTrue(($0 as? Trouble)?.errorDescription?.contains("Connect one in Settings") ?? false, "\($0)")
        }
        XCTAssertEqual(try ScriptMaker.Source.routed(d, connected: [.ollama, .chatgpt], key: { nil }).engine, .chatgpt)
        d.set("claude", forKey: AIRoute.engineKey(.scripts))
        XCTAssertThrowsError(try ScriptMaker.Source.routed(d, connected: [.claude], key: { nil }), "no key saved")
        XCTAssertEqual(try ScriptMaker.Source.routed(d, connected: [.claude], key: { "k" }).engine, .claude)
        XCTAssertEqual(ScriptMaker.Source.name(.claude), "key")
        XCTAssertThrowsError(try ScriptMaker.Source.routed(UserDefaults(suiteName: "scripts-" + UUID().uuidString)!, connected: nil, key: { nil })) {
            XCTAssertTrue(($0 as? Trouble)?.errorDescription?.contains("Still checking") ?? false, "\($0)")
        }
        XCTAssertEqual(ScriptMaker.Source.name(.plan), "plan")
    }

    func testAgainUsesTheSameChoices() async throws {
        let m = maker()
        m.about = "notes"
        m.type = "Story"
        m.length = ScriptLength(seconds: 90)
        let made = await one(m)
        let url = try XCTUnwrap(made)
        m.length = .standard
        m.type = "Educational"
        let next = await oneAgain(m, url)
        XCTAssertEqual(next?.lastPathComponent, "My Title 2.md")
        XCTAssertTrue(calls.systems.last?.contains("225 words") ?? false)
        XCTAssertTrue(calls.systems.last?.contains("Tells one thing that happened") ?? false)
        XCTAssertEqual(next.flatMap(m.made)?.type, "Story")
    }

    // MARK: The generation log

    func testGenerateWritesOneRecordOfWhatWasSent() async throws {
        let m = maker()
        m.about = "notes about cats"
        m.type = "Story"
        m.length = ScriptLength(seconds: 90)
        let made = await one(m)
        let url = try XCTUnwrap(made)
        let records = log.all()
        XCTAssertEqual(records.count, 1)
        let one = try XCTUnwrap(records.first)
        XCTAssertEqual(one.kind, "script")
        XCTAssertEqual(one.sent.system, calls.systems.first)
        XCTAssertTrue(calls.texts.allSatisfy { $0.hasPrefix(one.sent.text) })
        XCTAssertEqual(one.sent.reader, "plan")
        XCTAssertEqual(one.output.file, url.lastPathComponent)
        XCTAssertEqual(one.output.title, "My Title")
        XCTAssertEqual(one.output.text, read(url))
        XCTAssertEqual(one.input["about"], "notes about cats")
        XCTAssertEqual(one.input["type"], "Story")
        XCTAssertEqual(one.input["seconds"], "90")
        XCTAssertEqual(one.input["length"], "90 seconds")
        XCTAssertEqual(one.input["styleSource"], "none")
        XCTAssertEqual(one.at, Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertTrue(one.pulled.contains { $0.role == "type" && $0.name == "Story" })
        XCTAssertNil(one.again)
        XCTAssertEqual(m.made(url)?.log, one.id)
        XCTAssertNil(m.problem)
    }

    func testTheRecordSaysWhereTheStyleCameFrom() async throws {
        try write("_Playbook/script-styles/Punchy.md", "FAST")
        // The stub clock is fixed, so records are told apart by what was typed.
        func record(_ about: String) -> GenerationLog.Record? { log.all().first { $0.input["about"] == about } }
        let m = maker()
        m.about = "one"
        m.style = .saved("Punchy")
        _ = await one(m)
        XCTAssertEqual(record("one")?.input["styleSource"], "saved")
        XCTAssertEqual(record("one")?.pulled.first { $0.role == "style" }?.name, "Punchy")
        m.about = "two"
        m.style = .copy
        m.copyLink = "https://x"
        _ = await one(m)
        XCTAssertEqual(record("two")?.input["styleSource"], "link")
        XCTAssertEqual(record("two")?.input["links"], "https://x")
        XCTAssertTrue(record("two")?.pulled.contains { $0.role == "reel" } ?? false)
        m.about = "three"
        m.copyWords = "PASTED"
        _ = await one(m)
        XCTAssertEqual(record("three")?.input["styleSource"], "pasted")
        m.about = "four"
        m.style = .none
        _ = await one(m)
        XCTAssertEqual(record("four")?.input["styleSource"], "none")
    }

    func testAgainWritesASecondRecordPointingAtTheFirst() async throws {
        let m = maker()
        m.about = "notes"
        let made = await one(m)
        let url = try XCTUnwrap(made)
        let next = await oneAgain(m, url)
        let records = log.all()
        XCTAssertEqual(records.count, 2)
        let first = try XCTUnwrap(m.made(url)?.log), second = try XCTUnwrap(next.flatMap { m.made($0)?.log })
        XCTAssertNotEqual(first, second)
        XCTAssertNil(log.record(first)?.again)
        XCTAssertEqual(log.record(second)?.again, first)
        XCTAssertEqual(log.record(second)?.output.file, next?.lastPathComponent)
    }

    func testRatingAppendsFeedbackToTheRecord() async throws {
        let m = maker()
        m.about = "notes"
        let made = await one(m)
        let url = try XCTUnwrap(made)
        try m.rate(url, good: false, why: "slow")
        try m.rate(url, good: true, why: "fixed")
        let feedback = try XCTUnwrap(log.all().first?.feedback)
        XCTAssertEqual(feedback.map(\.good), [false, true])
        XCTAssertEqual(feedback.map(\.why), ["slow", "fixed"])
        XCTAssertEqual(feedback.first?.at, Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertEqual(feedback.map(\.edited), [nil, nil])
    }

    func testRatingAfterEditingKeepsTheEditedText() async throws {
        let m = maker()
        m.about = "notes"
        let made = await one(m)
        let url = try XCTUnwrap(made)
        try Data("my own words\n".utf8).write(to: url)
        try m.rate(url, good: true, why: "close")
        let one = try XCTUnwrap(log.all().first)
        XCTAssertEqual(one.output.text, "a\n")
        XCTAssertEqual(one.feedback.first?.edited, "my own words\n")
    }

    func testALogThatCantBeWrittenNeverFailsTheScript() async throws {
        let blocker = dir.appendingPathComponent("blocker")
        try Data("x".utf8).write(to: blocker)
        logFolder = blocker.appendingPathComponent("generations")
        let m = maker()
        m.about = "notes"
        let made = await one(m)
        let url = try XCTUnwrap(made)
        XCTAssertEqual(read(url), "a\n")
        XCTAssertNil(m.problem)
        XCTAssertNil(m.made(url)?.log)
        try m.rate(url, good: true, why: "fine")
        XCTAssertEqual(m.rating(url)?.good, true)
    }

    func testAStoredMadeWithoutALogStillDecodes() throws {
        let old = #"{"type":"Educational","style":"None","length":"60 seconds","seconds":60,"about":"x","links":[]}"#
        let made = try JSONDecoder().decode(ScriptMaker.Made.self, from: Data(old.utf8))
        XCTAssertNil(made.log)
        XCTAssertEqual(made.about, "x")
    }

    func testSaveStyle() async throws {
        let m = maker()
        m.about = "notes"
        m.style = .copy
        m.copyLink = "https://x"
        let made = await one(m)
        let url = try XCTUnwrap(made)
        calls.answer = #"{"manifest":"M"}"#
        try await m.saveStyle(from: url, name: "Punchy")
        let file = library.appendingPathComponent("_Playbook/script-styles/Punchy.md")
        XCTAssertEqual(read(file), "M")
        XCTAssertTrue(m.styles.map(\.name).contains("Punchy"))
        do {
            try await m.saveStyle(from: url, name: "Punchy")
            XCTFail("should refuse")
        } catch {
            XCTAssertEqual(error as? Trouble, Trouble("There is already a style with that name."))
        }
        XCTAssertEqual(read(file), "M")
    }

    func testATextStyleBlocksTheSameName() async throws {
        try write("_Playbook/script-styles/Punchy.txt", "T")
        let m = maker()
        m.about = "notes"
        m.style = .copy
        m.copyLink = "https://x"
        let made = await one(m)
        let url = try XCTUnwrap(made)
        calls.answer = #"{"manifest":"M"}"#
        do {
            try await m.saveStyle(from: url, name: "punchy")
            XCTFail("should refuse")
        } catch {
            XCTAssertEqual(error as? Trouble, Trouble("There is already a style with that name."))
        }
        XCTAssertEqual(m.styles.map(\.name), ["Punchy"])
    }

    func testAddToStyle() async throws {
        let old = "---\nsource: vault\n---\nOLD BODY from (https://old.com/a). Also https://x, and https://x.\n"
        try write("_Playbook/script-styles/Punchy.md", old)
        let m = maker()
        let url = try await copied(m)
        calls.answer = #"{"manifest":"M2"}"#
        let done = try await m.addToStyle("  Punchy ", from: url)
        XCTAssertTrue(done)
        // The front matter stays on top; the old file is in the Trash, whole.
        XCTAssertEqual(read(library.appendingPathComponent("_Playbook/script-styles/Punchy.md")), "---\nsource: vault\n---\nM2")
        XCTAssertEqual(trashed("Punchy.md"), old)
        // The old style goes as the current style, without its front matter; only the new reel goes as a reel.
        let text = try XCTUnwrap(calls.texts.last)
        XCTAssertTrue(text.hasPrefix("<current_style>\nOLD BODY"))
        XCTAssertFalse(text.contains("source: vault"))
        XCTAssertTrue(text.contains("<reel>\nREEL\n</reel>"))
        XCTAssertEqual(text.components(separatedBy: "<reel>").count, 2)
        // Links without trailing punctuation, each once.
        XCTAssertTrue(calls.systems.last?.contains("these links:\nhttps://old.com/a\nhttps://x\n## Hook") ?? false)
    }

    func testAddToAStyleThatIsGone() async throws {
        let m = maker()
        let url = try await copied(m)
        do {
            try await m.addToStyle("Gone", from: url)
            XCTFail("should refuse")
        } catch {
            XCTAssertEqual(error as? Trouble, Trouble("That style isn't there any more."))
        }
    }

    func testAddToAStyleThatCantBeRead() async throws {
        let file = library.appendingPathComponent("_Playbook/script-styles/Punchy.md")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let bytes = Data([0xFF, 0xFE, 0x80, 0x81])
        try bytes.write(to: file)
        let m = maker()
        let url = try await copied(m)
        do {
            try await m.addToStyle("Punchy", from: url)
            XCTFail("should refuse")
        } catch {
            XCTAssertEqual(error as? Trouble, Trouble("That style can't be read."))
        }
        XCTAssertEqual(try Data(contentsOf: file), bytes)
    }

    func testAddToStyleWritesNothingWhenTheTrashRefuses() async throws {
        try write("_Playbook/script-styles/Punchy.md", "OLD")
        trashFails = true
        let m = maker()
        let url = try await copied(m)
        calls.answer = #"{"manifest":"M2"}"#
        do {
            try await m.addToStyle("Punchy", from: url)
            XCTFail("should refuse")
        } catch {}
        XCTAssertEqual(read(library.appendingPathComponent("_Playbook/script-styles/Punchy.md")), "OLD")
    }

    func testSaveStyleNeedsALibrary() async throws {
        useLibrary = false
        let m = maker()
        do {
            try await m.saveStyle(from: scripts.appendingPathComponent("x.md"), name: "Punchy")
            XCTFail("should refuse")
        } catch {
            XCTAssertEqual(error as? Trouble, Trouble("Pick a content library folder in Settings first."))
        }
    }

    private static let gone = Trouble("Your content library folder can't be found. Pick it again in Settings.")

    /// A script made from a reel, then the library folder renamed away.
    private func madeThenLibraryGone() async throws -> (ScriptMaker, URL) {
        let m = maker()
        m.about = "notes"
        m.style = .copy
        m.copyLink = "https://x"
        let made = await one(m)
        let url = try XCTUnwrap(made)
        try FileManager.default.removeItem(at: library)
        calls.answer = #"{"manifest":"M"}"#
        return (m, url)
    }

    /// Ratings are in the Training folder, so a library that is gone does not stop one, and nothing is made at the old library path.
    func testRatingWithTheLibraryGoneStillWorksAndWritesNothingInTheLibrary() async throws {
        let (m, url) = try await madeThenLibraryGone()
        try m.rate(url, good: true, why: "x")
        XCTAssertEqual(m.rating(url)?.why, "x")
        XCTAssertTrue(FileManager.default.fileExists(atPath: ratingsFile.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: library.path))
    }

    func testRatingsAreNeverWrittenInTheLibrary() async throws {
        let m = maker()
        m.about = "notes"
        let made = await one(m)
        try m.rate(try XCTUnwrap(made), good: true, why: "nice")
        XCTAssertFalse(FileManager.default.fileExists(atPath: library.appendingPathComponent("_Playbook/script-feedback.md").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: library.appendingPathComponent("_Playbook").path))
    }

    func testSaveStyleWithTheLibraryGoneWritesNothing() async throws {
        let (m, url) = try await madeThenLibraryGone()
        do {
            try await m.saveStyle(from: url, name: "Punchy")
            XCTFail("should refuse")
        } catch {
            XCTAssertEqual(error as? Trouble, Self.gone)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: library.path))
    }

    func testAddToStyleWithTheLibraryGoneWritesNothing() async throws {
        let (m, url) = try await madeThenLibraryGone()
        do {
            try await m.addToStyle("Punchy", from: url)
            XCTFail("should refuse")
        } catch {
            XCTAssertEqual(error as? Trouble, Self.gone)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: library.path))
    }

    func testMissingLibraryStillGenerates() async throws {
        defaults.set(dir.appendingPathComponent("gone").path, forKey: ContentLibrary.key)
        let answer = script, defaults = defaults, scripts = scripts
        let source = ScriptMaker.Source(
            run: { { _, _, _ in Data(answer.utf8) } }, fetch: { _ in "" }, reelLink: { _ in "" }, reelVideo: { _ in "" },
            canPullLinks: { false }, library: { ContentLibrary.picked(defaults) }, folder: { scripts }, defaults: defaults, today: { Date() },
            log: GenerationLog(folder: logFolder), ratings: ScriptFeedback(file: dir.appendingPathComponent("training/scripts/ratings.md")), reader: { "plan" },
            trash: { _ in XCTFail("nothing is trashed") })
        let m = ScriptMaker(source: source)
        m.refresh()
        XCTAssertTrue(m.libraryMissing)
        m.about = "notes"
        let url = await one(m)
        XCTAssertNotNil(url)
    }

    /// Which folder the writer reads, and that the settings say it and why.
    func testTheStudioFolderIsReadAndSettingsSaysSo() throws {
        let studio = dir.appendingPathComponent("My Studio"), types = studio.appendingPathComponent("_Playbook/script-types")
        XCTAssertTrue(ScriptSettings.why(.now(defaults)).contains("built-in"))
        try FileManager.default.createDirectory(at: types, withIntermediateDirectories: true)
        try Data("RANT".utf8).write(to: types.appendingPathComponent("Rant.md"))
        defaults.set(studio.path, forKey: Studio.key)
        XCTAssertEqual(ContentLibrary.now(defaults).types().map(\.name), ["Rant"])
        XCTAssertTrue(ScriptSettings.why(.now(defaults)).contains("your studio folder"), ScriptSettings.why(.now(defaults)))
        defaults.set(dir.appendingPathComponent("gone").path, forKey: ContentLibrary.key)
        XCTAssertTrue(ScriptSettings.why(.now(defaults)).contains("can't be found"))
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("gone"), withIntermediateDirectories: true)
        XCTAssertTrue(ScriptSettings.why(.now(defaults)).contains("you picked"))
        // Old ratings are only moved out of a library the person picked.
        defaults.removeObject(forKey: ContentLibrary.key)
        XCTAssertNil(ContentLibrary.picked(defaults).folder)
    }

    func testCancel() async throws {
        slow = true
        let m = maker()
        m.about = "notes"
        let task = Task { await one(m) }
        while calls.systems.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        m.cancel()
        let url = await task.value
        XCTAssertNil(url)
        XCTAssertNil(m.problem)
        XCTAssertNil(m.working)
        XCTAssertFalse(FileManager.default.fileExists(atPath: scripts.path))
    }

    func testASecondGenerateWhileOneRunsDoesNothing() async throws {
        slow = true
        let m = maker()
        m.about = "notes"
        let task = Task { await one(m) }
        while calls.systems.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        let second = await one(m)
        XCTAssertNil(second)
        XCTAssertNil(m.problem)
        XCTAssertEqual(calls.systems.count, 3)
        m.cancel()
        _ = await task.value
    }

    /// A take starting stops Save This Style: no file, and the work is over.
    func testCancelSaveStyle() async throws {
        let first = try await copied(maker())
        slow = true
        let s = maker()
        let task = Task { try await s.saveStyle(from: first, name: "Punchy") }
        while calls.systems.count < 4 { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(s.working, "Reading the style...")
        // One at a time: neither a second style nor a script starts.
        let again = try await s.saveStyle(from: first, name: "Other")
        XCTAssertFalse(again)
        let script = await one(s)
        XCTAssertNil(script)
        XCTAssertEqual(calls.systems.count, 4)
        s.cancel()
        let done = try await task.value
        XCTAssertFalse(done)
        XCTAssertNil(s.working)
        XCTAssertFalse(FileManager.default.fileExists(atPath: library.appendingPathComponent("_Playbook/script-styles").path))
    }

    /// A cancelled Add to Style trashes nothing and writes nothing.
    func testCancelAddToStyle() async throws {
        try write("_Playbook/script-styles/Punchy.md", "OLD")
        let first = try await copied(maker())
        slow = true
        let s = maker()
        let task = Task { try await s.addToStyle("Punchy", from: first) }
        while calls.systems.count < 4 { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(s.working, "Reading the style...")
        s.cancel()
        let done = try await task.value
        XCTAssertFalse(done)
        XCTAssertEqual(read(library.appendingPathComponent("_Playbook/script-styles/Punchy.md")), "OLD")
        XCTAssertFalse(FileManager.default.fileExists(atPath: trash.path))
    }

    func testOnlyTheNewestHundredAreKept() async throws {
        let m = maker()
        m.about = "notes"
        var urls: [URL] = []
        for _ in 0..<102 { if let u = await one(m) { urls.append(u) } }
        XCTAssertEqual(urls.count, 102)
        XCTAssertNil(m.made(urls[0]))
        XCTAssertNil(m.made(urls[1]))
        XCTAssertNotNil(m.made(urls[101]))
    }

    func testCantGenerateDuringATakeOrWhileWriting() {
        XCTAssertEqual(AppModel.cantGenerate(idle: false, writing: false), "Stop the take first")
        XCTAssertEqual(AppModel.cantGenerate(idle: false, writing: true), "Stop the take first")
        XCTAssertEqual(AppModel.cantGenerate(idle: true, writing: true), "Still writing a script")
        XCTAssertNil(AppModel.cantGenerate(idle: true, writing: false))
    }

    /// A take starting cancels Generate Again: no file, no problem.
    func testCancelAgain() async throws {
        let m = maker()
        m.about = "notes"
        let made = await one(m)
        let first = try XCTUnwrap(made)
        slow = true
        let s = maker()
        let task = Task { await oneAgain(s, first) }
        while calls.systems.count < 4 { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertNotNil(s.working)
        s.cancel()
        let url = await task.value
        XCTAssertNil(url)
        XCTAssertNil(s.problem)
        XCTAssertNil(s.working)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: scripts.path), [first.lastPathComponent])
    }

    // MARK: Starting in the background

    func testCantStartSaysWhatIsMissing() {
        let m = maker()
        XCTAssertEqual(m.cantStart(), "Say what the script is about.")
        m.about = "notes"
        XCTAssertNil(m.cantStart())
        m.style = .copy
        XCTAssertEqual(m.cantStart(), "Add a link to a reel, drop its video in, or paste its words.")
        m.copyLink = "https://x"
        XCTAssertNil(m.cantStart())
        m.copyLink = ""
        m.copyWords = "the reel's words"
        XCTAssertNil(m.cantStart())
    }

    /// A reel alone is enough to start, with nothing typed.
    func testCantStartAllowsAReelWithNothingTyped() {
        let m = maker()
        m.style = .copy
        m.copyWords = "words"
        XCTAssertNil(m.cantStart())
    }

    func testCantStartNeedsYtDlpForALinkOnly() {
        pull = false
        let m = maker()
        m.about = "notes"
        m.style = .copy
        m.copyLink = "https://x"
        XCTAssertEqual(m.cantStart(), "Getting a reel from a link needs yt-dlp. Drop the video in instead, or install it with: brew install yt-dlp")
        m.copyWords = "words"
        XCTAssertNil(m.cantStart())
    }

    /// `make` says the same words as `cantStart`.
    func testGenerateSaysWhatCantStartSays() async {
        let m = maker()
        m.style = .copy
        m.about = "notes"
        let says = m.cantStart()
        let url = await one(m)
        XCTAssertNil(url)
        XCTAssertEqual(m.problem, says)
    }

    func testWritingScriptIsTrueWhileGeneratingAndFalseAfter() async throws {
        slow = true
        let m = maker()
        m.about = "notes"
        XCTAssertFalse(m.writingScript)
        let task = Task { await one(m) }
        while calls.systems.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(m.writingScript)
        XCTAssertNotNil(m.working)
        m.cancel()
        _ = await task.value
        XCTAssertFalse(m.writingScript)
    }

    func testWritingScriptIsFalseAfterFinishing() async {
        let m = maker()
        m.about = "notes"
        let url = await one(m)
        XCTAssertNotNil(url)
        XCTAssertFalse(m.writingScript)
    }

    func testWritingScriptIsTrueDuringAgain() async throws {
        let m = maker()
        m.about = "notes"
        let made = await one(m)
        let first = try XCTUnwrap(made)
        slow = true
        let s = maker()
        let task = Task { await oneAgain(s, first) }
        while calls.systems.count < 4 { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(s.writingScript)
        s.cancel()
        _ = await task.value
        XCTAssertFalse(s.writingScript)
    }

    /// Reading a style is not writing a script.
    func testWritingScriptIsFalseDuringSaveStyle() async throws {
        let first = try await copied(maker())
        slow = true
        let s = maker()
        let task = Task { try await s.saveStyle(from: first, name: "Punchy") }
        while calls.systems.count < 4 { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(s.working, "Reading the style...")
        XCTAssertFalse(s.writingScript)
        s.cancel()
        _ = try await task.value
    }

    func testWritingScriptIsFalseAfterAFailure() async {
        let m = maker(fetch: { _ in throw Trouble("down") })
        m.about = "see https://a.com/x"
        let url = await one(m)
        XCTAssertNil(url)
        XCTAssertFalse(m.writingScript)
        XCTAssertNotNil(m.problem)
    }

    func testAFailedWriteLeavesTheProblemAndACancelledOneDoesNot() async throws {
        let failing = maker(fetch: { _ in throw Trouble("down") })
        failing.about = "https://a.com/x"
        _ = await one(failing)
        XCTAssertEqual(failing.problem, "down")
        XCTAssertNil(failing.working)

        slow = true
        let m = maker()
        m.about = "notes"
        let task = Task { await one(m) }
        while calls.systems.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        m.cancel()
        _ = await task.value
        XCTAssertNil(m.problem)
    }

    /// The next write clears the last one's problem.
    func testTheNextWriteClearsTheProblem() async {
        let m = maker()
        _ = await one(m)
        XCTAssertNotNil(m.problem)
        m.about = "notes"
        let url = await one(m)
        XCTAssertNotNil(url)
        XCTAssertNil(m.problem)
    }

    func testALinkInsideAboutIsFetched() async throws {
        let m = maker()
        m.about = "Make a video about https://a.com/x. Keep it short."
        let url = await one(m)
        XCTAssertNotNil(url)
        XCTAssertEqual(calls.fetched.map(\.absoluteString), ["https://a.com/x"])
        XCTAssertTrue(calls.texts[0].contains("<page link=\"https://a.com/x\">"))
    }

    /// Generate Again does not count a link in a sentence twice.
    func testAgainDoesNotDoubleCountALinkInASentence() async throws {
        let m = maker()
        m.about = "Make a video about https://a.com/x."
        let made = await one(m)
        let first = try XCTUnwrap(made)
        let again = await oneAgain(m, first)
        let second = try XCTUnwrap(again)
        XCTAssertEqual(m.made(second)?.links, ["https://a.com/x"])
    }

    // MARK: A sheet that closes

    /// A message the sheet showed, with nothing started, is gone when the sheet closes by any route.
    func testClosingTheSheetWithoutWritingClearsTheProblem() {
        let m = maker()
        m.problem = "Say what the script is about."
        m.sheetClosed()
        XCTAssertNil(m.problem)
    }

    /// Generate closes the sheet too: a problem from the write that follows is kept, once.
    func testClosingTheSheetForAWriteKeepsTheProblem() {
        let m = maker()
        m.problem = "down"
        m.startedFromSheet()
        m.sheetClosed()
        XCTAssertEqual(m.problem, "down")
        // Only that one close. The next sheet closing with nothing started clears it.
        m.sheetClosed()
        XCTAssertNil(m.problem)
    }

    func testClosingTheSheetNeverTouchesAWriteThatRuns() async throws {
        slow = true
        let m = maker()
        m.about = "notes"
        let task = Task { await one(m) }
        while calls.systems.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        m.sheetClosed()
        XCTAssertTrue(m.writingScript)
        m.cancel()
        _ = await task.value
    }

    func testAWriteThatFailedAfterTheSheetClosedKeepsItsProblem() async {
        let m = maker(fetch: { _ in throw Trouble("down") })
        m.about = "https://a.com/x"
        m.startedFromSheet()
        m.sheetClosed()
        _ = await one(m)
        XCTAssertEqual(m.problem, "down")
    }

    // MARK: The window's words

    private static let entries = ["Generate Script", "Rate a script", "Train on this", "Copy a style", "Content library folder"]

    private var scriptHelp: [HelpSection.Entry] { HelpCatalog.sections.first { $0.title == "Script" }?.entries ?? [] }

    func testHelpHasTheEntries() {
        let names = scriptHelp.map(\.name)
        for name in Self.entries { XCTAssertTrue(names.contains(name), name) }
    }

    func testNoEmDashes() {
        let found = scriptHelp.filter { Self.entries.contains($0.name) }
        XCTAssertEqual(found.count, Self.entries.count)
        for entry in found { XCTAssertFalse(entry.text.contains("\u{2014}"), entry.name) }
    }

    func testRefreshKeepsAPickThatStillExists() throws {
        try write("_Playbook/script-types/Apple.md", "A")
        try write("_Playbook/script-types/Rant.md", "R")
        let m = maker()
        m.type = "Rant"
        m.refresh()
        XCTAssertEqual(m.type, "Rant")
        try FileManager.default.removeItem(at: library.appendingPathComponent("_Playbook/script-types/Rant.md"))
        m.refresh()
        XCTAssertEqual(m.type, m.types[0].name)
        XCTAssertEqual(m.type, "Apple")
    }

    // MARK: Audience

    func testAudiencesAreListedAndNoneIsTheDefault() throws {
        try write("_Playbook/script-audiences/Founders.md", "Busy. Never say synergy.")
        let m = maker()
        XCTAssertEqual(m.audiences.map(\.name), ["Founders"])
        XCTAssertEqual(m.audience, "")
    }

    func testNoAudiencesWithoutFilesAndNoneAddsNothingToThePrompt() async throws {
        let m = maker()
        XCTAssertTrue(m.audiences.isEmpty)
        m.about = "notes"
        let made = await one(m)
        let url = try XCTUnwrap(made)
        XCTAssertFalse(calls.systems.last?.contains("audience") ?? true)
        XCTAssertEqual(log.all().first?.input["audience"], "None")
        XCTAssertFalse(log.all().first?.pulled.contains { $0.role == "audience" } ?? true)
        XCTAssertNil(m.made(url)?.audience)
    }

    func testAPickedAudienceGoesToTheWriterTheLogAndThePulledList() async throws {
        try write("_Playbook/script-audiences/Founders.md", "Busy. Never say synergy.")
        let m = maker()
        m.about = "notes"
        m.audience = "Founders"
        let made = await one(m)
        let url = try XCTUnwrap(made)
        XCTAssertTrue(calls.systems.last?.contains("<audience name=\"Founders\">\nBusy. Never say synergy.\n</audience>") ?? false)
        let one = try XCTUnwrap(log.all().first)
        XCTAssertEqual(one.input["audience"], "Founders")
        XCTAssertTrue(one.pulled.contains(.init(role: "audience", name: "Founders", characters: 24)))
        XCTAssertEqual(m.made(url)?.audience, "Founders")
    }

    func testAnAudienceThatIsGoneFallsBackToNone() throws {
        try write("_Playbook/script-audiences/Founders.md", "F")
        let m = maker()
        m.audience = "Founders"
        m.refresh()
        XCTAssertEqual(m.audience, "Founders")
        try FileManager.default.removeItem(at: library.appendingPathComponent("_Playbook/script-audiences/Founders.md"))
        m.refresh()
        XCTAssertEqual(m.audience, "")
        XCTAssertTrue(m.audiences.isEmpty)
    }

    func testAgainKeepsTheAudience() async throws {
        try write("_Playbook/script-audiences/Founders.md", "Busy. Never say synergy.")
        let m = maker()
        m.about = "notes"
        m.audience = "Founders"
        let made = await one(m)
        let url = try XCTUnwrap(made)
        m.audience = ""
        let next = await oneAgain(m, url)
        XCTAssertEqual(next.flatMap(m.made)?.audience, "Founders")
        XCTAssertTrue(calls.systems.last?.contains("<audience name=\"Founders\">") ?? false)
        XCTAssertEqual(log.all().last?.input["audience"], "Founders")
    }

    func testAScriptSavedBeforeAudiencesReadsAsNone() throws {
        let old = #"{"made":{"type":"Story","style":"None","length":"60 seconds","seconds":60,"about":"x","links":[]},"order":0}"#
        defaults.set(["/tmp/old.md": Data(old.utf8)], forKey: "generatedScripts")
        let m = maker()
        let made = try XCTUnwrap(m.made(URL(fileURLWithPath: "/tmp/old.md")))
        XCTAssertNil(made.audience)
    }

    func testARatingCarriesTheAudienceAndIsReadBackWithIt() async throws {
        try write("_Playbook/script-audiences/Founders.md", "F")
        let m = maker()
        m.about = "notes"
        m.audience = "Founders"
        let made = await one(m)
        let url = try XCTUnwrap(made)
        try m.rate(url, good: true, why: "nice")
        XCTAssertEqual(m.rating(url)?.audience, "Founders")
        XCTAssertTrue((read(ratingsFile) ?? "").contains("| 60 seconds | Founders"))
    }

    // MARK: Three versions, pick one, train on this

    private func scriptFiles() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: scripts.path)) ?? []).sorted()
    }

    func testThreeCallsRunWithTheThreeAngleLines() async throws {
        let m = maker()
        m.about = "notes"
        await m.generate()
        XCTAssertEqual(calls.texts.count, 3)
        for angle in ScriptAngle.allCases {
            XCTAssertEqual(calls.texts.filter { $0.hasSuffix("\n\n" + angle.line) }.count, 1, angle.label)
        }
        XCTAssertEqual(Set(calls.systems).count, 1)
        XCTAssertEqual(m.choices?.items.map(\.angle), [.story, .cost, .claim])
        XCTAssertEqual(m.choices?.missed, 0)
        XCTAssertEqual(m.choices?.long, false)
        XCTAssertNil(m.problem)
        XCTAssertFalse(m.writingScript)
    }

    func testNothingIsWrittenToTheScriptsFolderBeforeUseThis() async throws {
        distinct = true
        let m = maker()
        m.about = "notes"
        await m.generate()
        XCTAssertEqual(scriptFiles(), [])
        let record = try XCTUnwrap(log.all().first)
        XCTAssertEqual(record.drafts?.map(\.angle), ["Story", "Cost", "Claim"])
        XCTAssertEqual(record.drafts?.map(\.title), ["T-Story", "T-Cost", "T-Claim"])
        XCTAssertTrue(record.drafts?.allSatisfy { $0.user.hasPrefix(record.sent.text) } ?? false)
        XCTAssertNil(record.picked)
        XCTAssertEqual(record.output.file, "")
        XCTAssertEqual(record.output.text, "")
        XCTAssertEqual(record.app, "test")
        XCTAssertNil(record.failed)
    }

    func testUseThisMakesOneFileAndSetsPickedAndOutput() async throws {
        distinct = true
        let m = maker()
        m.about = "notes"
        await m.generate()
        let made = await m.use(.cost)
        let url = try XCTUnwrap(made)
        XCTAssertEqual(scriptFiles(), ["T-Cost.md"])
        XCTAssertEqual(read(url), "line-Cost\n")
        let record = try XCTUnwrap(log.all().first)
        XCTAssertEqual(log.all().count, 1)
        XCTAssertEqual(record.picked, "Cost")
        XCTAssertEqual(record.output.title, "T-Cost")
        XCTAssertEqual(record.output.file, "T-Cost.md")
        XCTAssertEqual(record.output.text, "line-Cost\n")
        XCTAssertEqual(m.made(url)?.log, record.id)
        XCTAssertNil(m.choices)
        XCTAssertNil(m.problem)
        // The other two stay in the log only.
        XCTAssertEqual(record.drafts?.count, 3)
    }

    func testDiscardDropsThemAndTheyStayInTheLog() async throws {
        let m = maker()
        m.about = "notes"
        await m.generate()
        m.discard()
        XCTAssertNil(m.choices)
        let used = await m.use(.story)
        XCTAssertNil(used)
        XCTAssertEqual(scriptFiles(), [])
        XCTAssertEqual(log.all().first?.drafts?.count, 3)
    }

    func testOneFailingStillOffersTwo() async throws {
        failOn = "costs the viewer"
        let m = maker()
        m.about = "notes"
        await m.generate()
        XCTAssertEqual(m.choices?.items.map(\.angle), [.story, .claim])
        XCTAssertEqual(m.choices?.missed, 1)
        XCTAssertNil(m.problem)
        let record = try XCTUnwrap(log.all().first)
        XCTAssertEqual(record.failed?.map(\.angle), ["Cost"])
        XCTAssertEqual(record.failed?.first?.message, "No answer for costs the viewer")
        XCTAssertEqual(record.failed?.first?.text, record.sent.text + "\n\n" + ScriptAngle.cost.line)
        XCTAssertEqual(record.drafts?.map(\.angle), ["Story", "Claim"])
    }

    func testAllFailingSetsTheProblem() async throws {
        failOn = "<about>"
        let m = maker()
        m.about = "notes"
        await m.generate()
        XCTAssertNil(m.choices)
        XCTAssertEqual(m.problem, "No answer for <about>")
        XCTAssertEqual(scriptFiles(), [])
        XCTAssertEqual(log.all(), [])
        XCTAssertFalse(m.writingScript)
    }

    func testCancelCancelsAllAndLeavesNothing() async throws {
        slow = true
        let m = maker()
        m.about = "notes"
        let task = Task { await m.generate() }
        while calls.systems.count < 3 { try await Task.sleep(for: .milliseconds(10)) }
        m.cancel()
        await task.value
        XCTAssertNil(m.choices)
        XCTAssertNil(m.problem)
        XCTAssertNil(m.working)
        XCTAssertFalse(m.writingScript)
        XCTAssertEqual(scriptFiles(), [])
        XCTAssertEqual(log.all(), [])
    }

    func testAgainAlsoMakesThree() async throws {
        let m = maker()
        m.about = "notes"
        let made = await one(m)
        let url = try XCTUnwrap(made)
        await m.again(url)
        XCTAssertEqual(calls.texts.count, 6)
        XCTAssertEqual(m.choices?.items.count, 3)
        XCTAssertEqual(scriptFiles(), ["My Title.md"])
        XCTAssertEqual(log.all().compactMap(\.again), [try XCTUnwrap(m.made(url)?.log)])
    }

    func testPickOneSurvivesATakeStarting() async throws {
        let m = maker()
        m.about = "notes"
        await m.generate()
        // A take starting calls cancel(): nothing is running, so the three stay.
        m.cancel()
        XCTAssertEqual(m.choices?.items.count, 3)
        let used = await m.use(.claim)
        XCTAssertNotNil(used)
    }

    func testLongScriptsAreOpeningsAndUseThisWritesTheRest() async throws {
        distinct = true
        let m = maker()
        m.about = "notes"
        m.length = ScriptLength(seconds: 180)
        await m.generate()
        XCTAssertEqual(calls.texts.count, 3)
        XCTAssertTrue(calls.texts.allSatisfy { $0.contains("Write only the first part.") })
        XCTAssertEqual(m.choices?.long, true)
        XCTAssertEqual(m.choices?.items.first?.text, "## H\n\nline-Story\n")
        XCTAssertEqual(scriptFiles(), [])
        let made = await m.use(.story)
        let url = try XCTUnwrap(made)
        XCTAssertEqual(calls.texts.count, 4)
        let last = try XCTUnwrap(calls.texts.last)
        XCTAssertTrue(last.contains("<chosen_opening>\n## H\n\nline-Story\n\n</chosen_opening>"))
        XCTAssertTrue(last.contains("Keep this part word for word as the first part and write the remaining parts after it."))
        XCTAssertFalse(last.contains("Angle:"))
        let text = try XCTUnwrap(read(url))
        XCTAssertTrue(text.hasPrefix("## H\n\nline-Story\n"))
        XCTAssertEqual(text, "## H\n\nline-Story\n\n## R\n\nrest\n")
        XCTAssertEqual(scriptFiles(), ["T-Story.md"])
        let record = try XCTUnwrap(log.all().first)
        XCTAssertEqual(record.picked, "Story")
        XCTAssertEqual(record.output.text, text)
        XCTAssertEqual(record.rest?.text, last)
        XCTAssertNil(m.choices)
    }

    func testAFailingRestBringsTheOpeningsBack() async throws {
        failOn = "<chosen_opening>"
        let m = maker()
        m.about = "notes"
        m.length = ScriptLength(seconds: 180)
        await m.generate()
        let made = await m.use(.cost)
        XCTAssertNil(made)
        XCTAssertEqual(m.problem, "No answer for <chosen_opening>")
        XCTAssertEqual(m.choices?.items.count, 3)
        XCTAssertFalse(m.writingScript)
        XCTAssertNil(m.working)
        XCTAssertEqual(scriptFiles(), [])
        XCTAssertEqual(log.all().first?.failed?.map(\.angle), ["Rest"])
        XCTAssertTrue(log.all().first?.failed?.first?.text?.contains("<chosen_opening>") ?? false)
        XCTAssertNil(log.all().first?.picked)
    }

    func testCancellingTheRestLeavesTheOpeningsAndNoFile() async throws {
        slowRest = true
        let m = maker()
        m.about = "notes"
        m.length = ScriptLength(seconds: 180)
        await m.generate()
        let task = Task { await m.use(.story) }
        while calls.texts.count < 4 { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(m.working, "Writing the rest...")
        XCTAssertTrue(m.writingScript)
        m.cancel()
        let url = await task.value
        XCTAssertNil(url)
        XCTAssertNil(m.problem)
        XCTAssertEqual(m.choices?.items.count, 3)
        XCTAssertEqual(scriptFiles(), [])
    }

    func testTrainOnThisKeepsTheFinalTheDiffAndWhy() async throws {
        distinct = true
        let m = maker()
        m.about = "notes"
        await m.generate()
        let made = await m.use(.claim)
        let url = try XCTUnwrap(made)
        try m.train(url, why: "  keeps it plain ")
        var trained = try XCTUnwrap(log.all().first?.trained)
        XCTAssertEqual(trained.count, 1)
        XCTAssertEqual(trained[0].final, "line-Claim\n")
        XCTAssertFalse(trained[0].changed)
        XCTAssertEqual(trained[0].removed, [])
        XCTAssertEqual(trained[0].added, [])
        XCTAssertEqual(trained[0].why, "keeps it plain")
        XCTAssertEqual(trained[0].at, Date(timeIntervalSince1970: 1_800_000_000))
        try Data("line-Claim\n\nA new line.\n".utf8).write(to: url)
        try m.train(url, why: "added")
        trained = try XCTUnwrap(log.all().first?.trained)
        XCTAssertEqual(trained.count, 2)
        XCTAssertTrue(trained[1].changed)
        XCTAssertEqual(trained[1].added, ["A new line."])
        XCTAssertEqual(trained[1].removed, [])
        XCTAssertEqual(trained[1].final, "line-Claim\n\nA new line.\n")
        XCTAssertEqual(trained[1].why, "added")
    }

    func testTrainOnThisNeedsAScriptWrittenHere() throws {
        let m = maker()
        XCTAssertThrowsError(try m.train(scripts.appendingPathComponent("x.md"), why: ""))
    }

    func testTrainedScriptsReachTheNextWriteAsExamples() async throws {
        distinct = true
        let m = maker()
        m.about = "notes"
        await m.generate()
        XCTAssertFalse(calls.systems.last?.contains("approved_examples") ?? true)
        XCTAssertFalse(log.all().first?.pulled.contains { $0.role == "examples" } ?? true)
        let made = await m.use(.story)
        let url = try XCTUnwrap(made)
        try Data("My approved script.\n".utf8).write(to: url)
        try m.train(url, why: "")
        let next = maker()
        next.about = "again"
        await next.generate()
        let system = try XCTUnwrap(calls.systems.last)
        XCTAssertTrue(system.contains("<approved_examples>\n<example>\nMy approved script."))
        XCTAssertTrue(system.contains("<openings_passed_over>\nline-Cost\nline-Claim\n</openings_passed_over>"))
        XCTAssertTrue(log.all().contains { $0.input["about"] == "again" && $0.pulled.contains { $0.role == "examples" && $0.name == "Approved scripts" } })
    }

    func testARestThatRepeatsTheOpeningNeverDoublesPartOne() async throws {
        distinct = true
        // The model gives the opening again as its first part, then one more part with no heading.
        restAnswer = #"{"title":"Rest","parts":[{"heading":"H","lines":["line-Story"]},{"heading":"","lines":["more"]}]}"#
        let m = maker()
        m.about = "notes"
        m.length = ScriptLength(seconds: 180)
        await m.generate()
        let made = await m.use(.story)
        let text = try XCTUnwrap(read(try XCTUnwrap(made)))
        XCTAssertEqual(text, "## H\n\nline-Story\n\n## Part 2\n\nmore\n")
        XCTAssertEqual(text.components(separatedBy: "line-Story").count, 2)
    }

    func testARestThatRepeatsTheOpeningWithOtherWordsIsAlsoDroppedByHeading() async throws {
        distinct = true
        restAnswer = #"{"title":"Rest","parts":[{"heading":" h ","lines":["a slightly different opening"]},{"heading":"R","lines":["rest"]}]}"#
        let m = maker()
        m.about = "notes"
        m.length = ScriptLength(seconds: 180)
        await m.generate()
        let made = await m.use(.story)
        XCTAssertEqual(read(try XCTUnwrap(made)), "## H\n\nline-Story\n\n## R\n\nrest\n")
    }

    func testARestThatIsOnlyTheOpeningFailsAndBringsTheOpeningsBack() async throws {
        distinct = true
        restAnswer = #"{"title":"Rest","parts":[{"heading":"H","lines":["line-Story"]}]}"#
        let m = maker()
        m.about = "notes"
        m.length = ScriptLength(seconds: 180)
        await m.generate()
        let made = await m.use(.story)
        XCTAssertNil(made)
        XCTAssertEqual(m.problem, "The rest came back empty. Try again.")
        XCTAssertEqual(m.choices?.items.count, 3)
        XCTAssertEqual(scriptFiles(), [])
        XCTAssertEqual(log.all().first?.failed?.map(\.angle), ["Rest"])
    }

    func testPickOneShowsInTheSidePanelNeverTheOverlay() {
        XCTAssertEqual(PrompterLayout.overlay.forPicking, .side)
        XCTAssertEqual(PrompterLayout.hidden.forPicking, .side)
        XCTAssertEqual(PrompterLayout.side.forPicking, .side)
    }

    func testThePanelMovesOnlyWhenIdleAndUntouched() {
        XCTAssertEqual(PrompterLayout.whenPicking(now: .overlay, atStart: .overlay, idle: true), .side)
        XCTAssertEqual(PrompterLayout.whenPicking(now: .hidden, atStart: .hidden, idle: true), .side)
        XCTAssertEqual(PrompterLayout.whenPicking(now: .overlay, atStart: .overlay, idle: false), .overlay)
        XCTAssertEqual(PrompterLayout.whenPicking(now: .hidden, atStart: .overlay, idle: true), .hidden)
        XCTAssertEqual(PrompterLayout.whenPicking(now: .overlay, atStart: .side, idle: true), .overlay)
        XCTAssertEqual(PrompterLayout.whenPicking(now: .side, atStart: .side, idle: true), .side)
    }

    func testTrainWithTheRunRecordGoneSaysSo() async throws {
        let m = maker()
        m.about = "notes"
        let made = await one(m)
        let url = try XCTUnwrap(made)
        try FileManager.default.removeItem(at: logFolder)
        XCTAssertThrowsError(try m.train(url, why: "")) { XCTAssertEqual($0.localizedDescription, "This script's run record can't be found.") }
        XCTAssertThrowsError(try m.train(scripts.appendingPathComponent("other.md"), why: "")) { XCTAssertEqual($0.localizedDescription, "This script wasn't written here.") }
    }
}
