import Foundation

/// The one home of everything the AI features learn from the person, kept on this Mac and never sent anywhere:
/// `~/Library/Application Support/Free the Cam/Training/`, one folder for each AI feature. See Training data in docs/FORMAT.md.
///
///     Training/
///       README.md                   what everything here is (the app keeps it up to date)
///       scripts/runs/               one file for each script the app wrote
///       scripts/ratings.md          Good and Bad, and why
///       clean-up/learning.jsonl     what was decided about Clean up's finds
///       clean-up/older.jsonl        decisions past the size limit, never dropped
///       frame-expansion/            what was said is off with a room, one folder each
///       overlays/instructions.md    how the person wants overlays made, theirs to edit
///       overlays/lessons.md         every note on an overlays result, added by Claude
///       jobs/<skill>.md             what the person asked to change in a job made with that skill
///
/// Every writer gets its place from here. It lives in `Document` because both `Assist` and `Render` write in it.
package struct TrainingFolder: Sendable {
    package let root: URL
    /// How a file or folder is moved out of the way. Tests remove it, so nothing lands in the person's Trash.
    package var trash: @Sendable (URL) throws -> Void

    package init(root: URL, trash: @escaping @Sendable (URL) throws -> Void = TrainingFolder.toTrash) {
        self.root = root
        self.trash = trash
    }

    /// Tests never touch the person's own folder.
    package static let standard = TrainingFolder(
        root: NSClassFromString("XCTestCase") == nil
            ? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Free the Cam/Training", isDirectory: true)
            : FileManager.default.temporaryDirectory.appendingPathComponent("ftc-test-training", isDirectory: true))

    /// The macOS Trash, so there is a way back. Under tests the file is removed, so a test never fills the person's Trash.
    @Sendable package static func toTrash(_ url: URL) throws {
        if NSClassFromString("XCTestCase") != nil { try FileManager.default.removeItem(at: url) }
        else { try FileManager.default.trashItem(at: url, resultingItemURL: nil) }
    }

    // MARK: Where things are

    package var readme: URL { root.appendingPathComponent("README.md") }
    package var scripts: URL { root.appendingPathComponent("scripts", isDirectory: true) }
    /// One JSON file for each generated script.
    package var runs: URL { scripts.appendingPathComponent("runs", isDirectory: true) }
    package var ratings: URL { scripts.appendingPathComponent("ratings.md") }
    package var cleanUp: URL { root.appendingPathComponent("clean-up", isDirectory: true) }
    package var learning: URL { cleanUp.appendingPathComponent("learning.jsonl") }
    package var older: URL { cleanUp.appendingPathComponent("older.jsonl") }
    package var frameExpansion: URL { root.appendingPathComponent("frame-expansion", isDirectory: true) }
    package var overlays: URL { root.appendingPathComponent("overlays", isDirectory: true) }
    package var overlayInstructions: URL { overlays.appendingPathComponent("instructions.md") }
    package var overlayLessons: URL { overlays.appendingPathComponent("lessons.md") }

    package var jobFeedback: URL { jobs.appendingPathComponent("feedback", isDirectory: true) }
    package var jobs: URL { root.appendingPathComponent("jobs", isDirectory: true) }

    // MARK: Jobs

    /// What the person asked to change before, when this skill was used. A name can't lead anywhere else.
    package func jobLessonsFile(_ skill: String) -> URL {
        let name = String(skill.lowercased().map { $0.isASCII && ($0.isLetter || $0.isNumber) || $0 == "-" || $0 == "_" ? $0 : "-" }.prefix(60))
        return jobs.appendingPathComponent((name.isEmpty ? "no-skill" : name) + ".md")
    }

    /// Newest first.
    package func jobLessons(_ skill: String) -> [String] {
        ((try? String(contentsOf: jobLessonsFile(skill), encoding: .utf8)) ?? "").split(separator: "\n").filter { $0.hasPrefix("- ") }.map { String($0.dropFirst(2)) }
    }

    /// On top of the others. A line the person took out or changed stays that way.
    package func addJobLesson(_ text: String, skill: String, day: Date = Date()) {
        let words = text.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        guard !words.isEmpty else { return }
        let url = jobLessonsFile(skill), f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        let old = try? String(contentsOf: url, encoding: .utf8)
        // It's there, but can't be read: it isn't written over.
        guard old != nil || !FileManager.default.fileExists(atPath: url.path) else { return }
        let start = "# Lessons for \(skill)\n\nWhat you asked to change in a job is added here, newest first. Claude reads it before the next job with this skill. You can edit or delete any line.\n\n"
        var all = old ?? start
        let line = "- \(f.string(from: day)): \(words)\n"
        if let first = all.range(of: "\n- ") { all.insert(contentsOf: line, at: all.index(after: first.lowerBound)) } else { all += (all.hasSuffix("\n") ? "" : "\n") + line }
        try? FileManager.default.createDirectory(at: jobs, withIntermediateDirectories: true)
        try? Data(all.utf8).write(to: url, options: .atomic)
    }

    // MARK: Overlays

    /// Makes the two overlays files when they are not there. Never changes one that is: they are the person's, and Claude's.
    @discardableResult
    package func ensureOverlays() -> Bool {
        let fm = FileManager.default
        try? fm.createDirectory(at: overlays, withIntermediateDirectories: true)
        for (url, text) in [(overlayInstructions, Self.instructionsText), (overlayLessons, Self.lessonsText)] where !fm.fileExists(atPath: url.path) {
            try? Data(text.utf8).write(to: url, options: .withoutOverwriting)
        }
        return fm.fileExists(atPath: overlayInstructions.path) && fm.fileExists(atPath: overlayLessons.path)
    }

    package static let instructionsText = """
    # How I want overlays made

    Claude reads this before it adds overlays to a finished video. Change it any way you like. The app never writes over it.

    - Keep my cuts, color and timing exactly as they are. Only add on top.
    - Captions: short, a few words at a time, easy to read on a phone.
    - Every product, app or company I name gets its logo when I say it.
    - One graphic per idea, and only when it makes the point clearer.
    - Add only what my notes ask for. No extra cards, quotes or people.
    - When I ask for a tweet or a post, show the real one, sharp. Never a rebuilt one.
    - A note about how the film looks is an effect on the whole picture, never a title about it.
    - If you can't do something, say so and leave my note.
    - Sound effects quiet, under my voice.
    - Nothing over my face.
    - End with a caption for posting, in my words, saved beside the video.
    """

    package static let lessonsText = """
    # Lessons

    Every note you give Claude on an overlays result is added here, newest first, so the next video never needs the same note twice. Claude reads this before it starts. You can edit or delete any line.

    """


    // MARK: The README

    /// Written when it is not there or says something else, so a new app version can change it. Never throws: a README that can't be written costs nothing.
    package func writeReadme() {
        let fm = FileManager.default
        if let have = try? String(contentsOf: readme, encoding: .utf8), have == Self.readmeText { return }
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)
        try? Data(Self.readmeText.utf8).write(to: readme, options: .atomic)
    }

    package static let readmeText = """
    # OpenCam training data

    Everything the app's AI features learn from you is kept in this one folder, grouped by feature. It stays on this Mac and is never sent anywhere by the app. It is yours: read it, copy it, move it. Settings, AI, Learning, under Training data can show it in Finder, export a copy of it, or clear it. The app rewrites this README when a new version changes it, so keep your own notes elsewhere.

    ## scripts/

    What Generate Script wrote and what you said about it.

    ### scripts/runs/

    One `.json` file for every script the app has written. The name is the time, the first 8 characters of its id, and a short form of the title: `2026-12-12-101500-1a2b3c4d-my-title.json`. The app adds to a file when you rate or train a script. It never deletes one.

    - `id`, `kind` (`script`), `at` (when), `app` (the app version and build that wrote it), `version` (always 1), `again` (the id of the run Generate Again started from).
    - `input`: what you chose. `about`, `type`, `style`, `audience`, `length`, `seconds`, `styleSource` (`none`, `saved`, `pasted`, `link` or `video`), `links`.
    - `pulled`: each piece that went into the prompt, with its length in characters. Roles: `playbook`, `type`, `style`, `audience`, `feedback`, `examples`, `page`, `reel`.
    - `sent`: the system text, once, and the user text before the angle line was added, and `reader` (`plan` or `key`).
    - `drafts`: the three versions written at the same time. Each has its `angle` (`Story`, `Cost` or `Claim`), `title`, `text`, the `user` text sent for that call, and the `seconds` the call took. For a long script a draft is only the opening.
    - `failed`: calls that did not come back, with the `message` and `seconds`. An angle of `Rest` is the second call of a long script.
    - `picked`: the angle of the version you used. `output`: the script as it was first written (`title`, `file`, `text`, `seconds`). It is empty until you pick one.
    - `rest`: for a long script, the second call: the user `text` sent (with your chosen opening) and its `seconds`.
    - `feedback`: every Good or Bad: `at`, `good`, `why`, and `edited` (the script's text then, only if you had changed it).
    - `trained`: every Train on this: `at`, `final` (the script as you left it), `changed` (whether it differs from `output.text`), `removed` and `added` (the lines that went and the lines that came), and `why`.

    ### scripts/ratings.md

    Every Good or Bad you gave a script, newest first, under `# Script feedback`. Each entry is three lines:

    - `## date | Good or Bad | type | style | length`, with ` | audience` after the length when the script had one.
    - `Script: file name`
    - `Why: one line`

    You can read and edit this file. Anything in it that is not an entry stays where it is. The newest entries for the same type, style and audience go into the next prompt.

    ## clean-up/

    What you decided about what Clean up, Repeats and Fillers found, and the words you add to Words to get right.

    ### clean-up/learning.jsonl

    One JSON object on each line:

    - `at` (time), `action` (`cleanUp`, `repeats`, `fillers` or `words`), `choice` (`kept`, `declined`, `byHand`, `swapped` or `word`).
    - `take` (its name), `start` and `end` (seconds, when there are any), `words` (up to 200 characters).
    - `other` (the other try of a swap, or what the transcript writes instead of a word), `by` (which AI found it, when one did).
    - `key` (what a new decision about the same thing replaces).

    It never has video or sound. A few of the newest go to the AI as examples. When it is past 400,000 bytes, the oldest lines move to `older.jsonl` and are never dropped. Prompts read only `learning.jsonl`.

    ## frame-expansion/

    One folder for each time you used Give feedback... on a room: `2026-12-13 10.15.00 Office/`. It holds:

    - `feedback.json`: `schema` (`freethecam.roomfeedback/1`), `note` (your words), `date`, `take` (the take's movie file name), `time` (the playhead, in seconds), `room` (`id`, `name`, `size`, `words`, `model`, `camera`), `prompt` (what the AI was told for this room), `app` (the app version).
    - `room.png`, `frame.jpg`, `desk.png`, `matte.png`, `room.json`: copies of the room's files as they were.

    Nothing reads this folder back. It is there for whoever fixes how rooms are made next.

    ## overlays/

    What Claude reads before it adds overlays (captions, logos, graphics, b-roll, sound effects) to a finished video.

    - `instructions.md`: how you want overlays made. Yours to edit. The app makes it once and never writes over it.
    - `lessons.md`: every note you gave Claude on a result, one dated line each, newest first. Claude adds them. Edit or delete any line.

    ## jobs/

    One `.md` file for each skill a background job used, like `short-form-cut.md`. Every time you say what to change on a job's page, your words are added as a dated line, newest first. Claude reads them before the next job with that skill. Edit or delete any line.

    ### jobs/feedback/

    Every Good or Bad saved on a job is a separate JSON file. The folder gives its stage (pending, current or past), then its process or skill. The stage menu on the job moves it. No rating here is sent to a model or starts a run.

    Each file holds id, at (time), job (id), process, title, state, version when present, model, result and primary skill when known, usage (tool or skill, name, location, whether reported), good and note. Clearing training data removes the ratings. Job history stays separate.
    """

    // MARK: Moving the old places in

    /// Where things were before 1.50.
    package struct Old: Sendable {
        /// `Free the Cam/Generations`.
        package var generations: URL
        /// `Recorder/script-feedback.md`, then the content library's `_Playbook/script-feedback.md` if there is a library folder.
        package var ratings: [URL]
        /// `Logs/Recorder/learning.jsonl`.
        package var learning: URL
        /// `Free the Cam/Room feedback`.
        package var roomFeedback: URL

        package init(generations: URL, ratings: [URL], learning: URL, roomFeedback: URL) {
            self.generations = generations
            self.ratings = ratings
            self.learning = learning
            self.roomFeedback = roomFeedback
        }

        /// The real places. `library` is the content library folder, if one is set.
        package static func standard(library: URL?) -> Old {
            let home = FileManager.default.homeDirectoryForCurrentUser
            let support = home.appendingPathComponent("Library/Application Support", isDirectory: true)
            return Old(generations: support.appendingPathComponent("Free the Cam/Generations", isDirectory: true),
                       ratings: [support.appendingPathComponent("Recorder/script-feedback.md")]
                           + (library.map { [$0.appendingPathComponent("_Playbook/script-feedback.md")] } ?? []),
                       learning: home.appendingPathComponent("Library/Logs/Recorder/learning.jsonl"),
                       roomFeedback: support.appendingPathComponent("Free the Cam/Room feedback", isDirectory: true))
        }
    }

    /// A name that is free in a folder: the name, or with " 2", " 3" before the extension.
    package static func free(_ name: String, in folder: URL) -> URL {
        let fm = FileManager.default
        let plain = folder.appendingPathComponent(name)
        guard fm.fileExists(atPath: plain.path) else { return plain }
        let ext = (name as NSString).pathExtension
        let stem = ext.isEmpty ? name : String(name.dropLast(ext.count + 1))
        var n = 2
        while true {
            let candidate = folder.appendingPathComponent(ext.isEmpty ? "\(stem) \(n)" : "\(stem) \(n).\(ext)")
            if !fm.fileExists(atPath: candidate.path) { return candidate }
            n += 1
        }
    }

    /// Moves what the old places held in, once, and does nothing when none of them is there. A move that fails leaves the old thing where it is
    /// and is tried again next time; nothing here throws or stops the app. `mergeRatings(old, into)` adds one old ratings file to the new one
    /// (the Markdown format belongs to `Assist`), and throws if it could not, which keeps the old file. Returns what it could not move, for a log.
    @discardableResult
    package func migrate(from old: Old, mergeRatings: (_ old: URL, _ into: URL) throws -> Void) -> [String] {
        let fm = FileManager.default
        var failed: [String] = []
        func attempt(_ what: String, _ body: () throws -> Void) {
            do { try body() } catch { failed.append("\(what): \(error.localizedDescription)") }
        }
        func exists(_ url: URL) -> Bool { fm.fileExists(atPath: url.path) }
        func isEmpty(_ folder: URL) -> Bool { ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? ["."]).isEmpty }

        // The runs.
        if exists(old.generations) {
            attempt("Generations") {
                let names = try fm.contentsOfDirectory(atPath: old.generations.path).sorted()
                try fm.createDirectory(at: runs, withIntermediateDirectories: true)
                for name in names where name.hasSuffix(".json") {
                    let from = old.generations.appendingPathComponent(name)
                    attempt(name) { try fm.moveItem(at: from, to: Self.free(name, in: runs)) }
                }
                // The README there is replaced by the one at the top.
                if names.contains("README.md") { try? trash(old.generations.appendingPathComponent("README.md")) }
                if isEmpty(old.generations) { try fm.removeItem(at: old.generations) }
            }
        }

        // The ratings.
        for file in old.ratings where exists(file) {
            attempt(file.path) {
                try mergeRatings(file, ratings)
                try trash(file)
            }
        }

        // What was decided about Clean up.
        if exists(old.learning) {
            attempt("learning.jsonl") {
                try fm.createDirectory(at: cleanUp, withIntermediateDirectories: true)
                if exists(learning) {
                    // The old lines are older: they go first.
                    // A line already in the new file is not added again, so a retry after a failed remove adds nothing twice.
                    let now = try String(contentsOf: learning, encoding: .utf8)
                    let have = Set(now.split(separator: "\n").map(String.init))
                    let text = try String(contentsOf: old.learning, encoding: .utf8).split(separator: "\n").map(String.init).filter { !have.contains($0) }
                        .map { $0 + "\n" }.joined()
                    try Data((text + now).utf8).write(to: learning, options: .atomic)
                    try fm.removeItem(at: old.learning)
                } else {
                    try fm.moveItem(at: old.learning, to: learning)
                }
            }
        }

        // What was said is off with a room.
        if exists(old.roomFeedback) {
            attempt("Room feedback") {
                let folders = try fm.contentsOfDirectory(at: old.roomFeedback, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
                try fm.createDirectory(at: frameExpansion, withIntermediateDirectories: true)
                for folder in folders {
                    attempt(folder.lastPathComponent) { try fm.moveItem(at: folder, to: Self.free(folder.lastPathComponent, in: frameExpansion)) }
                }
                try? fm.removeItem(at: old.roomFeedback.appendingPathComponent(".DS_Store"))
                if isEmpty(old.roomFeedback) { try fm.removeItem(at: old.roomFeedback) }
            }
        }

        writeReadme()
        return failed
    }

    // MARK: Export and clear

    /// `opencam-training-yyyy-MM-dd`
    package static func exportName(_ day: Date) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd"
        return "opencam-training-\(format.string(from: day))"
    }

    /// Copies the whole folder into `parent` as `opencam-training-yyyy-MM-dd`, or with " 2", " 3" when that is taken, and puts `runsLines`
    /// (one script run on each line) in it as `scripts/runs.jsonl`. This folder is only read. A failed export leaves no half folder.
    @discardableResult
    package func export(to parent: URL, runsLines: String, day: Date = Date()) throws -> URL {
        let fm = FileManager.default
        let inside = parent.standardizedFileURL.resolvingSymlinksInPath().path + "/"
        if inside.hasPrefix(root.standardizedFileURL.resolvingSymlinksInPath().path + "/") {
            throw RecorderError("Pick a place outside the Training folder.")
        }
        writeReadme()
        let copy = Self.free(Self.exportName(day), in: parent)
        do {
            try fm.copyItem(at: root, to: copy)
            try fm.createDirectory(at: copy.appendingPathComponent("scripts"), withIntermediateDirectories: true)
            try Data(runsLines.utf8).write(to: copy.appendingPathComponent("scripts/runs.jsonl"), options: .atomic)
        } catch {
            try? fm.removeItem(at: copy)
            throw error
        }
        return copy
    }

    /// Everything but the README goes to the Trash. The writers make their folders again when they next write.
    /// Returns what could not be moved; the rest has gone.
    @discardableResult
    package func clear() -> [URL] {
        let fm = FileManager.default
        let items = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        var left: [URL] = []
        for item in items where item.lastPathComponent != "README.md" {
            do { try trash(item) } catch { left.append(item) }
        }
        return left
    }

    /// Is there anything here besides the README?
    package var isEmpty: Bool {
        ((try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []).allSatisfy { $0 == "README.md" || $0 == ".DS_Store" }
    }
}
