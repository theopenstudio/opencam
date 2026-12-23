@testable import Ideas
import XCTest

final class IdeaTests: XCTestCase {
    private let fm = FileManager.default
    private var root = URL(fileURLWithPath: "/")
    private var store: IdeaStore { IdeaStore(folders: [.idea: at("new"), .inProgress: at("doing"), .published: at("out")]) }

    private func at(_ path: String) -> URL { root.appendingPathComponent(path) }
    private func put(_ path: String, _ text: String) throws {
        try fm.createDirectory(at: at(path).deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: at(path))
    }
    private func bytes(_ path: String) throws -> String { String(decoding: try Data(contentsOf: at(path)), as: UTF8.self) }
    /// What is left when the lines this app adds are taken out.
    private func without(_ text: String) -> String { text.replacingOccurrences(of: #"ftc_(schema|id): [^\n]*\n"#, with: "", options: .regularExpression) }

    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appendingPathComponent("ideas-" + UUID().uuidString)
        for f in ["new", "doing", "out"] { try fm.createDirectory(at: at(f), withIntermediateDirectories: true) }
    }
    override func tearDown() { try? fm.removeItem(at: root) }

    private func trouble(_ t: Idea.Trouble, _ body: () throws -> some Any, line: UInt = #line) {
        XCTAssertThrowsError(try body(), line: line) { XCTAssertEqual($0 as? Idea.Trouble, t, line: line) }
    }

    // MARK: As they are

    func testReadsWhatIsThere() throws {
        try put("new/plain.md", "Just a thought.\n")
        try put("new/heading.md", "# A big one\n\nWhy not.\n")
        try put("new/card/index.md", "---\ntype: idea\ntitle: \"Say \\\"no\\\" more\"\ncreated: 2026-02-03\nsource: 'It''s mine' # note\n---\n\nThe thought.\n\n## Script\n\nHello.\n\n## Posted\n\nNowhere.\n")
        try put("new/card/drafts/video-script-v2.md", "x")
        try put("new/named/index.md", "---\nname: Named: so\ndescription: >\n  long\n  text\n---\nBody\n")
        try put("new/README.md", "no")
        try put("new/index.md", "no")
        try put("new/history.md", "---\ntype: reference\n---\nno")
        try put("new/list/index.md", "---\ntype: index\n---\nno")
        try put("new/articles/one.md", "no card here")
        try put("doing/going.md", "x")
        let before = try snapshot()
        let all = try store.list()
        XCTAssertEqual(Set(all.ideas.map(\.title)), ["plain", "A big one", "Say \"no\" more", "Named: so", "going"])
        XCTAssertTrue(all.ideas.allSatisfy { $0.permanentID == nil && $0.id.hasPrefix("file:") })
        let card = try store.get("file:idea/card")
        XCTAssertEqual([card.thought, card.script, card.rest, card.source], ["The thought.", "Hello.", "## Posted\n\nNowhere.", "It's mine"])
        XCTAssertEqual(card.files, ["drafts/video-script-v2.md"])
        XCTAssertTrue(card.hasScript)
        XCTAssertEqual(Calendar.current.dateComponents([.year, .month, .day], from: card.added), DateComponents(year: 2026, month: 2, day: 3))
        XCTAssertEqual(try snapshot(), before, "Reading changes nothing, and leaves nothing")
    }

    private func snapshot() throws -> [String: Data] {
        try fm.subpathsOfDirectory(atPath: root.path).reduce(into: [:]) { $0[$1] = fm.contents(atPath: at($1).path) ?? Data() }
    }

    func testYAML() {
        func v(_ s: String) -> MarkdownFile.Value? { MarkdownFile(Data("---\nk: \(s)\nz: 1\n---\n".utf8)).value("k") }
        XCTAssertEqual(v(#""a é 😀 \\ \" b""#), .text("a é 😀 \\ \" b"))
        XCTAssertEqual(v("[a, 'b, c', \"d]\"]"), .list(["a", "b, c", "d]"]))
        XCTAssertEqual(v("\n  - one\n  - \"two\""), .list(["one", "two"]))
        XCTAssertEqual(v("\n- one\n- two"), .list(["one", "two"]))
        XCTAssertEqual(v("|\n  a\n   b\n\n  c"), .text("a\n b\n\nc"))
        XCTAssertEqual(v(">-\n  a\n  b\n\n  c"), .text("a b\nc"))
        XCTAssertEqual(v("plain words\n  go on # no"), .text("plain words go on"))
        XCTAssertNil(v("\n  inner: 1"))
        XCTAssertEqual(v("[]"), .list([]))
        for s in ["a", "q\"u\\o'te", "two\nlines\ttab", "é 😀 \u{2028} \u{7}", "- x: #", ""] { XCTAssertEqual(v(YAML.quoted(s)), .text(s)) }
    }

    // MARK: Nothing else moves

    func testEveryOtherByteStays() throws {
        let odd = "---  \ntitle:   Old   # why\nweird:\n  nested:\n    - {a: 1}\n\n# a comment\ntags: [x,   y]\n\"quoted key\": yes\nstatus: spark   \n---\n\n\n> [!nav] x   \n\ttabbed\n\nText with trailing   \n\n\n"
        for (n, text) in [odd, odd.replacingOccurrences(of: "\n", with: "\r\n"), "\u{FEFF}" + odd, String(odd.dropLast(3)), "No fields at all", "No fields\r\nwindows\r\n", "\u{FEFF}Mark first\n",
                          "---\nJust a line drawn.\n---\nAnd another.\n", "---\nnever closed: yes\n", "", "---\n---", "---\r\na: 1\r\n---"].enumerated() {
            let path = "new/f\(n).md"
            try put(path, text)
            let idea = try store.update("file:idea/f\(n).md", .init(add: [.clips: ["c1", "c2"]]))
            XCTAssertEqual(idea.linked[.clips], ["c1", "c2"])
            let id = try XCTUnwrap(idea.permanentID)
            XCTAssertTrue(id.hasPrefix("idea_"))
            let now = try bytes(path)
            // Take out the bytes that came in, and it is the file that was there.
            let e = text.contains("\r\n") ? "\r\n" : "\n"
            var back = now
            for l in ["ftc_clips:", "  - \"c1\"", "  - \"c2\"", "ftc_schema: \"freethecam.idea/1\"", "ftc_id: \"\(id)\""] {
                XCTAssertNotNil(back.range(of: l + e), "\(n): \(l)")
                if let r = back.range(of: l + e, options: .literal) { back.removeSubrange(r) }
            }
            if Array(back.utf8) != Array(text.utf8) { // fields were made where there were none
                let mark = text.hasPrefix("\u{FEFF}") ? "\u{FEFF}" : ""
                XCTAssertEqual(Array(back.utf8), Array((mark + "---\(e)---\(e)" + text.dropFirst(mark.isEmpty ? 0 : 1)).utf8), "\(n)")
            }
            // Taking the links away again leaves only the id.
            let two = try store.update(id, .init(remove: [.clips: ["c1", "c2"]]))
            XCTAssertEqual(two.linked, [:])
            XCTAssertEqual(two.permanentID, id)
            XCTAssertFalse(try bytes(path).contains("ftc_clips"))
        }
    }

    func testNotEvenText() throws {
        let raw = Data("---\ntitle: x\nk: ".utf8) + Data([0xFF, 0xFE, 0x80]) + Data("\n---\nbody ".utf8) + Data([0xC3, 0x28, 0x0A])
        try raw.write(to: at("new/raw.md"))
        let id = try store.update("file:idea/raw.md", .init()).permanentID!
        let now = try Data(contentsOf: at("new/raw.md")), added = Data("ftc_schema: \"freethecam.idea/1\"\nftc_id: \"\(id)\"\n".utf8)
        var back = now
        back.removeSubrange(try XCTUnwrap(now.range(of: added)))
        XCTAssertEqual(back, raw)
    }

    func testTitleAndScriptInAnOldFile() throws {
        let text = "---\ntitle: Old\nstatus: spark\n---\n\n# Old\n\nThe thought.  \n\n## Next steps\n\n- one\n"
        try put("new/a.md", text)
        let a = try store.get("file:idea/a.md")
        let b = try store.update(a.id, .init(title: "New: \"one\"", script: "Line one.\n\n# Part two\n\nMore.", seen: a.version))
        XCTAssertEqual([b.title, b.thought, b.script], ["New: \"one\"", a.thought, "Line one.\n\n# Part two\n\nMore."])
        let now = without(try bytes("new/a.md"))
        XCTAssertEqual(now, text.replacingOccurrences(of: "title: Old", with: #"title: "New: \"one\"""#).replacingOccurrences(of: "# Old", with: "# New: \"one\"") + "\n## Script\n\nLine one.\n\n# Part two\n\nMore.\n\(Idea.endOfScript)\n")
        // A shorter one, and text someone wrote after it stays.
        try Data((try bytes("new/a.md") + "\n## Posted\nno\n").utf8).write(to: at("new/a.md"))
        let c = try store.update(b.id, .init(script: "Short.", seen: b.version))
        XCTAssertEqual([c.script, c.rest], ["Short.", "## Posted\nno"])
        XCTAssertTrue(try bytes("new/a.md").hasSuffix("\n## Script\n\nShort.\n\(Idea.endOfScript)\n\n## Posted\nno\n"))
        // The script can be emptied, and the thought changed, around it.
        let d = try store.update(c.id, .init(thought: "Other.", script: "", seen: c.version))
        XCTAssertEqual([d.thought, d.script, d.rest], ["Other.", "", "## Posted\nno"])
    }

    /// The heading that is the title is the title, not a part of the thought.
    func testTitleFromAHeading() throws {
        for end in ["\n", "\r\n"] {
            func e(_ s: String) -> String { s.replacingOccurrences(of: "\n", with: end) }
            let cases: [(file: String, title: String, thought: String)] = [
                ("#  Old one #  \n\nWhy not.\n", "Old one", "Why not."),
                ("\u{FEFF}# Old one\nWhy not.", "Old one", "Why not."),
                ("---\nmine: x\n---\n\n# Old one\n\nWhy not.\n\n## More\n\n# Another\n", "Old one", "Why not.\n\n## More\n\n# Another"),
                ("---\ntitle: Old one\n---\n# Old one\n\nWhy not.\n", "Old one", "Why not."),
                ("---\nname: Old one\n---\n# old one\n\nWhy not.\n", "Old one", "Why not."),
                ("---\ntitle: Old one\n---\n# Another start\n\nWhy not.\n", "Old one", "# Another start\n\nWhy not."),
                ("Above.\n\n\n# Old one\n\nBelow.\n", "Old one", "Above.\n\nBelow."),
                ("```\n# not a title\n```\n\n# Old one\n", "Old one", "```\n# not a title\n```"),
                ("# Old one", "Old one", ""),
            ]
            for (n, c) in cases.enumerated() {
                let path = "new/h\(n).md", id = "file:idea/h\(n).md", heading = c.file.components(separatedBy: "\n").first { $0.contains("# ") && $0.lowercased().contains("old one") }
                func fresh() throws -> Idea { try put(path, e(c.file)); return try store.get(id) }
                let a = try fresh()
                XCTAssertEqual([a.title, a.thought], [c.title, c.thought], "\(n)")
                // Other words, or a script: the heading's bytes stay, and it is still the title.
                let b = try store.update(id, .init(thought: "New.\n\nTwo.", script: "Hello.", seen: a.version))
                XCTAssertEqual([b.title, b.thought, b.script], [c.title, "New.\n\nTwo.", "Hello."], "\(n)")
                if let heading { XCTAssertTrue(try bytes(path).contains(heading.replacingOccurrences(of: "\u{FEFF}", with: "")), "\(n)") }
                // Another title leaves one, and the thought where it was.
                let t = try store.update(id, .init(title: "Brand new", seen: try fresh().version)), now = try bytes(path)
                XCTAssertEqual([t.title, t.thought], ["Brand new", c.thought], "\(n)")
                XCTAssertFalse(now.lowercased().contains("old one"), "\(n): \(now)")
                XCTAssertEqual(now.contains("title: ") && !c.file.contains("title: "), false, "\(n): a heading is enough")
                // Both, and nothing.
                let both = try store.update(id, .init(title: "C#", thought: "", seen: try fresh().version))
                XCTAssertEqual([both.title, both.thought], ["C#", ""], "\(n)")
            }
        }
        // Only the heading's words change.
        try put("new/x.md", "Above.\n\n\n#  Old  \n\n\nBelow.   \n")
        let x = try store.update("file:idea/x.md", .init(title: "New", seen: try store.get("file:idea/x.md").version))
        XCTAssertTrue(try bytes("new/x.md").hasSuffix("---\nAbove.\n\n\n#  New\n\n\nBelow.   \n"))
        // What didn't change on one side of it stays there.
        try store.update(x.id, .init(thought: "Above.\n\nOther.", seen: x.version))
        XCTAssertTrue(try bytes("new/x.md").hasSuffix("---\nAbove.\n\n\n#  New\n\n\nOther.\n"))
        // A program that writes the title at the top of the thought again doesn't make two.
        let y = try store.update(x.id, .init(thought: "# New\n\nAll of it.", seen: try store.get(x.id).version))
        XCTAssertEqual([y.title, y.thought], ["New", "All of it."])
        XCTAssertEqual(try bytes("new/x.md").components(separatedBy: "New").count, 2)
        // A heading in the thought is not a new title for a file that is named by its name.
        try put("new/plain.md", "Words.\n")
        let p = try store.update("file:idea/plain.md", .init(thought: "# Big\n\nWords.", seen: try store.get("file:idea/plain.md").version))
        XCTAssertEqual([p.title, p.thought], ["plain", "# Big\n\nWords."])
        // A new one keeps no second title either.
        let made = try store.add(title: "Slow", thought: "# Slow\n\nMornings.")
        XCTAssertEqual([made.title, made.thought], ["Slow", "Mornings."])
    }

    /// Where it came from is the person's words too. What can't be read is never written over.
    func testSourceAndOddFields() throws {
        let a = try store.add(title: "A", source: "A walk")
        trouble(.needsVersion) { try store.update(a.id, .init(source: "Mine")) }
        let b = try store.update(a.id, .init(source: "Yours", seen: a.version))
        XCTAssertEqual(b.source, "Yours")
        trouble(.changed) { try store.update(a.id, .init(source: "Mine", seen: a.version)) }
        XCTAssertEqual(try store.get(a.id).source, "Yours")
        let c = try store.add(title: "C")
        XCTAssertEqual(try store.update(c.id, .init(source: "First")).source, "First", "The first needs nothing")

        for (n, field) in ["source:\n  - one\n  - two", "source: [one, two]", "source: [[A note]]", "source:\n  url: x\n  by: y", "source:\n  some key: x", "source: {url: x}", "source: []"].enumerated() {
            let text = "---\ntitle: T\n\(field)\n---\n\nWords.\n", path = "new/s\(n).md", id = "file:idea/s\(n).md"
            try put(path, text)
            let i = try store.get(id)
            XCTAssertNil(i.source)
            trouble(.odd("source")) { try store.update(id, .init(source: "Mine", seen: i.version)) }
            trouble(.odd("source")) { try store.update(id, .init(thought: "x", source: "", seen: i.version)) }
            XCTAssertEqual(try bytes(path), text)
            // Anything else still works around it.
            try store.update(id, .init(title: "U", thought: "More.", seen: i.version))
            XCTAssertTrue(try bytes(path).contains("\n\(field)\n"), field)
        }
        for (n, field) in ["title: [Draft] It", "title:\n  - a\n  - b", "title:\n  en: a"].enumerated() {
            for body in ["Words.\n", "# Heading\n\nWords.\n"] {
                let text = "---\n\(field)\n---\n\(body)", path = "new/t\(n).md", id = "file:idea/t\(n).md"
                try put(path, text)
                let i = try store.get(id)
                trouble(.odd("title")) { try store.update(id, .init(title: "Mine", seen: i.version)) }
                XCTAssertEqual(try bytes(path), text)
                try store.update(id, .init(thought: "Other.", seen: i.version))
                XCTAssertTrue(try bytes(path).contains("\(field)\n"), field)
            }
        }
        // The links are kept the same way.
        let text = "---\nftc_links:\n  a: b\n---\nx\n"
        try put("new/l.md", text)
        trouble(.odd("ftc_links")) { try store.update("file:idea/l.md", .init(add: [.links: ["https://example.com"]])) }
        XCTAssertEqual(try bytes("new/l.md"), text)
    }

    func testScriptBetweenHeadings() throws {
        for end in ["\n", "\r\n"] {
            let text = "Thought\n\n### Script ###\n\n\n## After\nx".replacingOccurrences(of: "\n", with: end)
            try put("new/s.md", text)
            let a = try store.update("file:idea/s.md", .init(script: "One\r\ntwo\n\n### Three"))
            XCTAssertEqual([a.thought, a.script, a.rest], ["Thought", "One\ntwo\n\n### Three", "## After\nx"])
            XCTAssertFalse(try Data(contentsOf: at("new/s.md")).split(separator: 10).dropLast().contains { ($0.last == 13) != (end == "\r\n") }, "One kind of line ending")
        }
    }

    // MARK: Nothing is lost

    func testOldWordsAreNotWrittenOver() throws {
        let a = try store.add(title: "T", thought: "One", script: "S")
        let b = try store.update(a.id, .init(thought: "Two", seen: a.version))
        trouble(.changed) { try store.update(a.id, .init(script: "Mine", seen: a.version)) }
        trouble(.needsVersion) { try store.update(a.id, .init(thought: "Mine")) }
        XCTAssertEqual(try store.get(a.id), b)
        // Links and stages don't get in the way of words.
        try store.update(a.id, .init(add: [.takes: ["t"]]))
        XCTAssertEqual(try store.update(a.id, .init(script: "Mine", seen: b.version)).script, "Mine")
        // First words need nothing.
        let c = try store.add(title: "Empty")
        XCTAssertEqual(try store.update(c.id, .init(thought: "x", script: "y")).script, "y")
        trouble(.words("An idea needs a title.")) { try store.add(title: "  \n ") }
        trouble(.words("An idea needs a title.")) { try store.update(a.id, .init(title: "", seen: try store.get(a.id).version)) }
        XCTAssertThrowsError(try store.update(c.id, .init(thought: "a\n## Script\nb", seen: try store.get(c.id).version)))
        XCTAssertThrowsError(try store.update(c.id, .init(script: "a\n\(Idea.endOfScript)\nb", seen: try store.get(c.id).version)))
    }

    /// An editor that knows nothing of the lock saves at the worst moment.
    func testAnEditorSavesMeanwhile() throws {
        try put("new/a.md", "First\n")
        let url = at("new/a.md"), once = Once()
        var s = store
        s.beforeReplacing = { once.run { try? Data("First, and more\n".utf8).write(to: url) } }
        let a = try s.update("file:idea/a.md", .init(add: [.links: ["https://example.com"]]))
        XCTAssertEqual(a.thought, "First, and more")
        XCTAssertEqual(a.linked[.links], ["https://example.com"])
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: at("new").path), ["a.md"], "Nothing is left over")
        // Words it changed under us are not written over either.
        let twice = Once()
        s.beforeReplacing = { twice.run { try? Data((try! String(contentsOf: url, encoding: .utf8)).replacingOccurrences(of: "more", with: "theirs").utf8).write(to: url) } }
        XCTAssertThrowsError(try s.update(a.id, .init(thought: "mine", seen: a.version))) { XCTAssertEqual($0 as? Idea.Trouble, .changed) }
        XCTAssertEqual(try store.get(a.id).thought, "First, and theirs")
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: at("new").path), ["a.md"])
    }

    private final class Once: @unchecked Sendable {
        private var done = false
        func run(_ body: () -> Void) { if !done { done = true; body() } }
    }

    func testManyThreads() throws {
        let a = try store.add(title: "T"), store = store
        DispatchQueue.concurrentPerform(iterations: 40) { n in
            do {
                if n % 10 == 0 { try store.update(a.id, .init(stage: [.idea, .inProgress, .published][n / 10 % 3])) }
                else if n % 2 == 0 { try store.update(a.id, .init(add: [.clips: ["c\(n)"]])) }
                else { _ = try store.add(title: "Same name", by: "T\(n)") }
            } catch { XCTFail("\(n): \(error)") }
        }
        XCTAssertEqual(Set(try store.get(a.id).linked[.clips] ?? []).count, 16)
        let all = try store.list().ideas
        XCTAssertEqual(all.count, 21)
        XCTAssertEqual(Set(all.compactMap(\.permanentID)).count, 21)
        XCTAssertEqual(Set(all.compactMap(\.addedBy)).count, 20)
    }

    // MARK: The id

    func testTheIDStays() throws {
        try put("new/card/index.md", "---\ntype: idea\ntitle: A\n---\nx\n")
        try put("new/card/notes.md", "n")
        try put("new/other/index.md", "---\ntype: idea\ntitle: B\n---\nx\n")
        let id = try store.update("file:idea/card", .init(stage: .inProgress)).id
        XCTAssertTrue(id.hasPrefix("idea_"))
        XCTAssertEqual(try bytes("doing/card/notes.md"), "n", "The whole folder goes along")
        XCTAssertFalse(fm.fileExists(atPath: at("new/card").path))
        try fm.moveItem(at: at("doing/card"), to: at("doing/renamed"))
        XCTAssertEqual(try store.get(id).folder?.lastPathComponent, "renamed")
        let out = try store.update(id, .init(title: "A2", stage: .published, seen: try store.get(id).version))
        XCTAssertEqual([out.id, out.title, out.stage.rawValue], [id, "A2", "published"])
        // Something with that name is there: nothing happens to either.
        try put("new/renamed/index.md", "mine")
        trouble(.taken) { try store.update(id, .init(stage: .idea, add: [.jobs: ["j"]])) }
        XCTAssertEqual(try bytes("new/renamed/index.md"), "mine")
        XCTAssertEqual(try store.get(id).linked, [:])
        // A copy in the Finder has the same id: neither is guessed at, and each can be asked for by its place.
        try fm.copyItem(at: at("out/renamed"), to: at("out/renamed copy"))
        trouble(.double(id)) { try store.update(id, .init(add: [.jobs: ["j"]])) }
        XCTAssertEqual(try store.list().ideas.filter(\.isDouble).map(\.id).sorted(), ["file:published/renamed", "file:published/renamed copy"])
        XCTAssertEqual(try store.get("file:published/renamed").title, "A2")
    }

    // MARK: Deleting

    /// Into a folder that stands in for the Trash.
    func testDeletingTakesTheWholeIdeaAndNothingElse() throws {
        let was = IdeaStore.toTrash, bin = at("bin")
        defer { IdeaStore.toTrash = was }
        try fm.createDirectory(at: bin, withIntermediateDirectories: true)
        IdeaStore.toTrash = { let to = bin.appendingPathComponent($0.lastPathComponent); try FileManager.default.moveItem(at: $0, to: to); return to }
        try put("new/card/index.md", "---\ntype: idea\ntitle: A\n---\nx\n")
        try put("new/card/notes.md", "n")
        try put("new/loose.md", "y\n")
        try put("doing/card/index.md", "other")
        let went = try store.trash("file:idea/card")
        XCTAssertEqual(went.from.lastPathComponent, "card")
        XCTAssertFalse(fm.fileExists(atPath: at("new/card").path))
        XCTAssertEqual(try bytes("bin/card/notes.md"), "n")
        XCTAssertEqual(try bytes("doing/card/index.md"), "other")
        // Back as it was, byte for byte.
        try fm.moveItem(at: try XCTUnwrap(went.to), to: went.from)
        XCTAssertEqual(try bytes("new/card/index.md"), "---\ntype: idea\ntitle: A\n---\nx\n")
        _ = try store.trash(try store.update("file:idea/loose.md", .init()).id)
        XCTAssertEqual(try store.list().ideas.map(\.title).sorted(), ["A", "card"])
        trouble(.none("file:idea/loose.md")) { try store.trash("file:idea/loose.md") }
        // It couldn't go: it is still there.
        IdeaStore.toTrash = { _ in throw Idea.Trouble.readOnly }
        XCTAssertThrowsError(try store.trash("file:idea/card"))
        XCTAssertEqual(try bytes("new/card/notes.md"), "n")
    }

    func testAnIDOfTheirOwnIsLeftAlone() throws {
        try put("new/a.md", "---\nid: 42\nclips: [theirs]\n---\nx\n")
        let a = try store.update("file:idea/a.md", .init(add: [.clips: ["c"]]))
        XCTAssertEqual(a.linked[.clips], ["c"])
        XCTAssertTrue(try bytes("new/a.md").hasPrefix("---\nid: 42\nclips: [theirs]\nftc_clips:\n"))
    }

    // MARK: New ones

    func testAdd() throws {
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        let a = try store.add(title: "Why \"fast\" wins: part 1", thought: "Because.\n\n- a\n", source: "https://example.com/x", by: "Claude", linked: [.links: ["https://example.com/y"]], now: now)
        XCTAssertEqual(a.file.lastPathComponent, "why-fast-wins-part-1.md")
        XCTAssertEqual([a.title, a.thought, a.source, a.addedBy], ["Why \"fast\" wins: part 1", "Because.\n\n- a", "https://example.com/x", "Claude"])
        XCTAssertEqual(a.added, now)
        XCTAssertEqual(a.stage, .idea)
        XCTAssertEqual(try store.add(title: "Why fast wins, part 1!").file.lastPathComponent, "why-fast-wins-part-1-2.md")
        XCTAssertEqual(try store.add(title: "README").file.lastPathComponent, "readme-idea.md")
        XCTAssertEqual(try store.add(title: "../../../etc").file.deletingLastPathComponent().lastPathComponent, "new")
        XCTAssertEqual(try store.add(title: "???").file.lastPathComponent, "idea.md")
        XCTAssertEqual(try store.add(title: "שלום עולם").file.lastPathComponent, "שלום-עולם.md")
        XCTAssertNil(try store.get(a.id).isDouble ? a : nil)
        // Where ideas are kept in folders, a new one gets its own too.
        for n in 0..<9 { try put("doing/f\(n)/index.md", "x") }
        let f = try store.add(title: "In a folder", by: "Claude")
        XCTAssertEqual(f.folder?.lastPathComponent, "in-a-folder")
        XCTAssertFalse(try fm.contentsOfDirectory(atPath: at("new").path).contains { $0.hasPrefix(".") })
        // A name that is taken in another stage isn't used again.
        XCTAssertEqual(try store.add(title: "F0").folder?.lastPathComponent, "f0-2")
    }

    // MARK: Staying inside

    func testLinksAreNotFollowed() throws {
        try put("elsewhere/secret.md", "---\ntitle: Secret\n---\n")
        try put("elsewhere/dir/index.md", "---\ntitle: Secret\n---\n")
        try put("new/own/notes.md", "n")
        try fm.createSymbolicLink(at: at("new/a.md"), withDestinationURL: at("elsewhere/secret.md"))
        try fm.createSymbolicLink(at: at("new/b"), withDestinationURL: at("elsewhere/dir"))
        try fm.createSymbolicLink(at: at("new/own/index.md"), withDestinationURL: at("elsewhere/secret.md"))
        XCTAssertEqual(try store.list().ideas, [])
        for id in ["file:idea/a.md", "file:idea/b", "file:idea/own", "file:idea/../elsewhere/secret.md", "file:idea/../elsewhere/dir"] { trouble(.none(id)) { try store.update(id, .init(add: [.links: ["x"]])) } }
        // Swapped for a link at the last moment: nothing outside changes.
        try put("new/c.md", "mine\n")
        let c = at("new/c.md"), secret = at("elsewhere/secret.md")
        var s = store
        s.beforeReplacing = { try? FileManager.default.removeItem(at: c); try? FileManager.default.createSymbolicLink(at: c, withDestinationURL: secret) }
        XCTAssertThrowsError(try s.update("file:idea/c.md", .init(add: [.links: ["x"]])))
        XCTAssertEqual(try bytes("elsewhere/secret.md"), "---\ntitle: Secret\n---\n")
        // Other files in an idea's folder that are links aren't listed.
        try put("new/d/index.md", "d")
        try fm.createSymbolicLink(at: at("new/d/out"), withDestinationURL: at("elsewhere"))
        XCTAssertEqual(try store.get("file:idea/d").files, [])
        // The folder the person picked may be a link.
        try fm.createSymbolicLink(at: at("picked"), withDestinationURL: at("new"))
        XCTAssertEqual(try IdeaStore(folders: [.idea: at("picked")]).get("file:idea/d").thought, "d")
    }

    // MARK: When it can't be saved

    func testRefusals() throws {
        try put("new/newer.md", "---\nftc_schema: freethecam.idea/2\nftc_id: idea_x\n---\nx\n")
        try put("new/toml.md", "+++\ntitle = 'x'\n+++\nx\n")
        try put("new/locked.md", "x\n")
        try put("new/ok.md", "x\n")
        try fm.setAttributes([.posixPermissions: 0o444], ofItemAtPath: at("new/locked.md").path)
        let before = try snapshot()
        trouble(.newer) { try store.update("idea_x", .init(add: [.links: ["x"]])) }
        trouble(.foreign) { try store.update("file:idea/toml.md", .init(add: [.links: ["x"]])) }
        trouble(.readOnly) { try store.update("file:idea/locked.md", .init(add: [.links: ["x"]])) }
        trouble(.none("idea_none")) { try store.update("idea_none", .init()) }
        let one = IdeaStore(folders: [.idea: at("new")]), gone = IdeaStore(folders: [.idea: at("new"), .published: at("unplugged")])
        trouble(.noFolder(.published)) { try one.update("file:idea/ok.md", .init(stage: .published)) }
        trouble(.folderGone(.published)) { try gone.update("file:idea/ok.md", .init(stage: .published)) }
        trouble(.folderGone(.published)) { try gone.get("idea_maybe_there") }
        XCTAssertEqual(try gone.list().gone, [.published])
        XCTAssertEqual(try snapshot(), before, "Nothing was changed on the way")
        XCTAssertFalse(fm.fileExists(atPath: at("unplugged").path), "A folder that isn't there is never made")
    }

    func testWaitsForTheLock() throws {
        let fd = open(at("new").path, O_RDONLY)
        defer { close(fd) }
        XCTAssertEqual(flock(fd, LOCK_EX), 0)
        var s = store
        s.patience = 0.1
        trouble(.busy) { try s.add(title: "x") }
        trouble(.busy) { try s.list() }
        flock(fd, LOCK_UN)
        XCTAssertNoThrow(try s.add(title: "x"))
    }

    func testTheFileKeepsItsTagsRightsAndBirthday() throws {
        try put("new/a.md", "x\n")
        let path = at("new/a.md").path, born = Date(timeIntervalSince1970: 1_600_000_000)
        try fm.setAttributes([.creationDate: born, .posixPermissions: 0o600], ofItemAtPath: path)
        XCTAssertEqual(setxattr(path, "com.example.tag", "red", 3, 0, 0), 0)
        let a = try store.update("file:idea/a.md", .init())
        let now = try fm.attributesOfItem(atPath: path)
        XCTAssertEqual(now[.creationDate] as? Date, born)
        XCTAssertEqual(a.added, born)
        XCTAssertEqual(now[.posixPermissions] as? Int, 0o600)
        XCTAssertEqual(getxattr(path, "com.example.tag", nil, 0, 0, 0), 3)
        XCTAssertGreaterThan(a.changed, born.addingTimeInterval(1000))
    }
}
