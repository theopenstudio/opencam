import Document
import Foundation
import Jobs
import Render

/// Real pictures of posts, and a look at what a job laid, before it may say it is done.
extension AgentServer {
    static let capturePost: [String: Any] = [
        "name": "capture_post",
        "description": "Takes a real, sharp picture of a post on X, TikTok or LinkedIn, or of another web page, and puts it in this job's assets folder. No account is needed. Use it whenever the person asks for a tweet, a post or a screenshot. For a page that isn't a post, only an address the person gave or your web search found. It says so when a post is gone or needs a login, and then makes no picture.",
        "inputSchema": ["type": "object", "properties": ["url": ["type": "string", "description": "The post's own whole address, like https://x.com/name/status/123."]] as [String: Any], "required": ["url"]] as [String: Any],
        "annotations": ["readOnlyHint": false, "destructiveHint": false, "openWorldHint": true],
    ]

    static let getGif: [String: Any] = [
        "name": "get_gif",
        "description": "Finds a real GIF, meme or reaction on the internet and puts it in this job's assets folder, so it plays on the video. Use it whenever the person asks for a GIF or a meme. First with words, which lists what GIPHY and Tenor have. Then with the url of the one that fits. A url may also be a page or a file that the person gave or your web search found, such as on gifdb.com.",
        "inputSchema": ["type": "object", "properties": ["words": ["type": "string", "description": "What to look for, like: shia labeouf just do it."], "url": ["type": "string", "description": "The one to fetch, exactly as a search gave it."]] as [String: Any]] as [String: Any],
        "annotations": ["readOnlyHint": false, "destructiveHint": false, "openWorldHint": true],
    ]

    static let download: [String: Any] = [
        "name": "download",
        "description": "Gets any public web page, picture, video, sound or other file from the internet into this job's folder. Use it whenever you need something from a site. A page comes back as its words, and whole in work/, with its links and the addresses of its pictures. A file goes into assets/. For the film of a post or a video on YouTube, X, TikTok, Instagram, Vimeo or Reddit, set video. OpenCam asks for it without the person's sign-ins, so a page behind a login can't be had, and it only downloads: nothing can be sent.",
        "inputSchema": ["type": "object", "properties": ["url": ["type": "string", "description": "The whole web address."], "video": ["type": "boolean", "description": "Take the film out of a post or a video page."]] as [String: Any], "required": ["url"]] as [String: Any],
        "annotations": ["readOnlyHint": false, "destructiveHint": false, "openWorldHint": true],
    ]

    static let findSound: [String: Any] = [
        "name": "find_sound",
        "description": "Finds a real sound on the internet, like a line someone is known for, a meme's sound or an effect, and puts it in this job's assets folder, ready to lay. Use it whenever the person asks for a sound, a voice or the audio of something. First with words, which lists short sounds and videos. Then with the url of the one that fits. Only the part you want is kept: give says for words that are spoken, or start and end. A url may also be a page, a sound file or a video on YouTube, X, TikTok or another site, that the person gave or your web search found. It checks by listening, and tells you what it heard.",
        "inputSchema": ["type": "object", "properties": [
            "words": ["type": "string", "description": "What to look for, like: shia labeouf just do it."], "url": ["type": "string", "description": "The one to fetch, exactly as a search gave it."],
            "says": ["type": "string", "description": "The exact words that have to be heard, like: just do it. Only they are kept."],
            "start": ["type": "number", "description": "Seconds into it where to start, or to start listening for says."], "end": ["type": "number", "description": "Seconds into it where to end."],
        ] as [String: Any]] as [String: Any],
        "annotations": ["readOnlyHint": false, "destructiveHint": false, "openWorldHint": true],
    ]

    static let checkLayers: [String: Any] = [
        "name": "check_layers",
        "description": "Shows you the finished video's own frames with your layers on them: for each layer its middle large, and its first and last moment small. Also lists what OpenCam found wrong by itself. Always after set_layers, and again after each change. You can't finish before you looked at all of them.",
        "inputSchema": ["type": "object", "properties": ["take": ["type": "string", "description": "The take's id."], "from": ["type": "integer", "description": "To go on with the next ones: the number the last answer gave."]] as [String: Any], "required": ["take"]] as [String: Any],
        "annotations": ["readOnlyHint": true, "destructiveHint": false, "openWorldHint": false],
    ]

    /// What fits in one answer.
    static let sheetsAtOnce = 6

    static func names(_ layers: [Layer]?) -> [(id: String, note: String?)] { (layers ?? []).map { ($0.id, $0.note?.uuidString) } }

    func capturePost(_ given: [String: Any]) async throws -> String {
        guard let desk, let posts else { throw Wrong(text: "Only a job that OpenCam runs can do that.") }
        do { return try await desk.capturePost(given["url"] as? String ?? "", with: posts) } catch let t as JobTrouble { throw Wrong(text: t.text) }
    }

    func getGif(_ given: [String: Any]) async throws -> String {
        guard let desk, let gifs else { throw Wrong(text: "Only a job that OpenCam runs can do that.") }
        do {
            if let url = given["url"] as? String, !url.isEmpty { return try await desk.getGif(url, with: gifs) }
            return try await desk.findGifs(given["words"] as? String ?? "", with: gifs)
        } catch let t as JobTrouble { throw Wrong(text: t.text) }
    }

    func download(_ given: [String: Any]) async throws -> String {
        guard let desk, let web else { throw Wrong(text: "Only a job that OpenCam runs can do that.") }
        do { return try await desk.download(given["url"] as? String ?? "", video: given["video"] as? Bool ?? false, with: web) } catch let t as JobTrouble { throw Wrong(text: t.text) }
    }

    func findSound(_ given: [String: Any]) async throws -> String {
        guard let desk, let sounds else { throw Wrong(text: "Only a job that OpenCam runs can do that.") }
        func number(_ key: String) -> Double? { (given[key] as? NSNumber)?.doubleValue ?? (given[key] as? String).flatMap(Double.init) }
        do {
            if let url = given["url"] as? String, !url.isEmpty { return try await desk.getSound(url, .init(says: given["says"] as? String, start: number("start"), end: number("end")), with: sounds) }
            return try await desk.findSounds(given["words"] as? String ?? "", with: sounds)
        } catch let t as JobTrouble { throw Wrong(text: t.text) }
    }

    /// A sound can't be seen, so it's measured.
    static func heard(_ level: LayerCheck.Level?) -> String {
        guard let level else { return "It is a sound, and nothing of it is heard there. Its file is silent, its volume is 0, or that part is cut." }
        guard let a = level.against else { return "It is a sound. Nothing else is heard there, so it stands alone." }
        let how = abs(a) < 1 ? "as loud as" : String(format: "%.0f dB %@ than", abs(a), a > 0 ? "louder" : "quieter")
        return "It is a sound, measured in the finished video: \(how) everything else that is heard there." + (a > 3 ? " They can hardly be understood over it. Lower its volume, unless the note wants that." : a < -18 ? " That can hardly be heard. Raise its volume." : "")
    }

    func checkLayers(_ given: [String: Any]) async throws -> [[String: Any]] {
        try mayUse("check_layers")
        _ = try jobs("check_layers", given)
        guard isInAJob, let desk, let job = desk.mine?.lastPathComponent, let opened else { throw Wrong(text: "Only a job that OpenCam runs can do that.") }
        let (_, take) = try find(given)
        guard onlyTakes?.contains(take.id) ?? true else { throw Wrong(text: "This job may only look at the takes it was given.") }
        do {
            let wanted = try desk.find(nil).job.overlays?.laid[take.id] ?? []
            var (media, t) = try await opened(take.movie)
            // The app may still be saving what was just laid.
            for _ in 0..<20 where !Set(wanted).isSubset(of: Set((t.layers ?? []).map(\.id))) {
                try await Task.sleep(for: .milliseconds(250))
                (media, t) = try await opened(take.movie)
            }
            // Not deleted, only not there yet: the app waits while it records, or while something is dragged.
            if !Set(wanted).isSubset(of: Set((t.layers ?? []).map(\.id))), AgentNote.waiting(in: folder).contains(where: { $0.note?.take == take.id && $0.note?.layers != nil }) {
                throw JobTrouble("OpenCam hasn't put your layers on the take yet. It does when the person is done recording or moving something. Wait a little, then call check_layers again.")
            }
            t = try visibleNotes(in: t)
            let mine = (t.layers ?? []).filter { $0.by == job && $0.isUsable }.sorted { ($0.start, $0.end, $0.id) < ($1.start, $1.end, $1.id) }
            // The person may have deleted one meanwhile. That is fine, and it can't be looked at.
            guard !mine.isEmpty else {
                _ = try desk.looked(at: wanted, on: take.id, problems: [])
                return [["type": "text", "text": "None of your layers are on this take."]]
            }
            let from = min(max(0, Self.int(given["from"]) ?? 0), mine.count - 1), some = mine[from..<min(from + Self.sheetsAtOnce, mine.count)]
            let check = try await LayerCheck.sheets(some.map(\.id), t, media), problems = LayerCheck.problems(Set(mine.map(\.id)), t, media) + check.failed
            let gone = wanted.filter { id in !mine.contains { $0.id == id } }, left = try desk.looked(at: some.map(\.id) + gone, on: take.id, problems: problems)
            func s(_ x: Double) -> String { String(format: "%.2f", x) }
            var head = "The finished frame is \(Int(check.frame.width)) by \(Int(check.frame.height)) pixels. Each picture: the layer's middle large, then its first and its last moment small."
            head += problems.isEmpty ? " OpenCam found nothing wrong by itself. It can't tell whether it is what they asked, so look." : "\n\nOpenCam found this wrong:\n" + problems.map { "- " + $0 }.joined(separator: "\n")
            var out: [[String: Any]] = [["type": "text", "text": head]]
            for (n, l) in some.enumerated() {
                var line = "\(from + n + 1) of \(mine.count): \(l.kind?.rawValue ?? "") \u{201C}\(l.label)\u{201D}, \(s(l.start)) to \(s(l.end)) seconds in the recording."
                if l.isHidden { line += " It is hidden, so the pictures are without it." }
                if let a = l.answered { line += "\nThe note it is for: \u{201C}\(a.text)\u{201D}" + (a.end.map { ", from \(s(a.start)) to \(s($0)) seconds" } ?? "") + ". Is this what that asks?" }
                if l.kind == .sound {
                    out.append(["type": "text", "text": line + "\n" + Self.heard(try await LayerCheck.level(l.id, t, media))])
                    continue
                }
                out.append(["type": "text", "text": line])
                if let sheet = check.sheets.first(where: { $0.layer.id == l.id }) { out.append(["type": "image", "data": sheet.jpeg.base64EncodedString(), "mimeType": "image/jpeg"]) } else { out.append(["type": "text", "text": "There is no picture of it. What OpenCam found wrong says why."]) }
            }
            let next = from + some.count
            out.append(["type": "text", "text": next < mine.count ? "Go on with check_layers from \(next)." : left > 0 ? "There are \(left) more you didn't look at. Start with from 0." : "That is all of them."])
            return out
        } catch let t as JobTrouble { throw Wrong(text: t.text) }
    }
}
