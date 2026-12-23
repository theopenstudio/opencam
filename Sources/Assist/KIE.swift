import Foundation
import Security

/// Rooms, with KIE (kie.ai). The canvas and its mask go up, KIE fills in the room around the frame (clear in the mask), the picture comes back.
/// All network access goes through `Send`, so tests never touch the network.
package enum KIE {
    package typealias Send = @Sendable (URLRequest) async throws -> (Data, Int)

    /// GPT Image 2.6 with a mask. On the same frame of a night take, with the same words, Nano Banana 3 left a box, a second lamp and a new wall at the frame's edge,
    /// and was busy one time in three; this one carried the walls, the lamp's light and the mic on with no edge to see, and gave the same kind of room for two takes.
    package static let model = ImageModel.gptImage26.rawValue

    /// The models a room can be made with: only ones that paint through a mask, so the frame comes back as it was sent and the live video lines up with the room.
    /// Picked in Settings, AI, Frame expansion.
    package enum ImageModel: String, CaseIterable, Sendable {
        case gptImage26 = "gpt-image-2-6/sunburst-image-to-image"
        case nanoBanana3 = "nano-banana-3"

        package static let key = "roomModel"

        /// The one picked. Nothing picked, or a model no longer offered: GPT Image 2.6.
        package static func picked(_ d: UserDefaults) -> ImageModel { d.string(forKey: key).flatMap(ImageModel.init(rawValue:)) ?? .gptImage26 }

        package var name: String { self == .gptImage26 ? "GPT Image 2.6" : "Nano Banana 3" }

        /// GPT Image paints where the mask is clear; Nano Banana 3 where it is white. Both keep what is solid black.
        package var whiteMask: Bool { self == .nanoBanana3 }

        /// `tall`: a vertical canvas, 9:16, which comes back at 2160 x 3840.
        func input(prompt: String, images: [URL], mask: URL, tall: Bool = false) -> [String: Any] {
            switch self {
            case .gptImage26:
                return ["prompt": prompt, "input_urls": images.map(\.absoluteString), "mask_url": mask.absoluteString,
                        "aspect_ratio": tall ? "9:16" : "16:9", "resolution": "4K", "quality": "high", "output_format": "png"]
            case .nanoBanana3:
                // With a mask the shape must be "auto": it comes back the canvas's shape, a little bigger, and is lined up like any answer.
                return ["prompt": prompt, "image_input": images.map(\.absoluteString), "mask_url": mask.absoluteString,
                        "aspect_ratio": "auto", "resolution": "4K", "output_format": "png"]
            }
        }
    }

    package enum Problem: LocalizedError, Equatable {
        case key, credits, busy, failed(String), timedOut, unreadable

        package var errorDescription: String? {
            switch self {
            case .key: "KIE didn't accept your key. Check it in Settings, AI."
            case .credits: "Your KIE account is out of credits."
            case .busy: "KIE is busy. Try again in a minute."
            case .failed(let m): "KIE couldn't make it: \(m)"
            case .timedOut: "KIE took more than 5 minutes."
            case .unreadable: "KIE's answer couldn't be read."
            }
        }
    }

    private static let uploadURL = URL(string: "https://kieai.redpandaai.co/api/file-stream-upload")!
    private static let createURL = URL(string: "https://api.kie.ai/api/v1/jobs/createTask")!
    private static let infoURL = "https://api.kie.ai/api/v1/jobs/recordInfo"

    /// What every KIE answer looks like. The code can be 401, 402 or 429 even when the HTTP status is 200.
    private struct Answer: Decodable {
        struct Inner: Decodable {
            let downloadUrl: String?, taskId: String?, state: String?, resultJson: String?, failMsg: String?, creditsConsumed: Double?
        }
        let code: Int?
        let msg: String?
        let data: Inner?
    }

    /// Checks the status and the code inside, and gives back what came in the answer.
    private static func open(_ data: Data, status: Int) throws -> Answer.Inner {
        let answer = try? JSONDecoder().decode(Answer.self, from: data)
        if let problem = problem(status, msg: answer?.msg) { throw problem }
        if let code = answer?.code, let problem = problem(code, msg: answer?.msg) { throw problem }
        guard let inner = answer?.data else { throw Problem.unreadable }
        return inner
    }

    /// What a status or code means. Anything unusual says what KIE said, if it said anything.
    private static func problem(_ code: Int, msg: String? = nil) -> Problem? {
        switch code {
        case 401, 403: .key
        case 402: .credits
        case 429, 500...: .busy
        case 200..<300: nil
        default: .failed(msg.flatMap { $0.isEmpty ? nil : $0 } ?? "error \(code)")
        }
    }

    private static func bearer(_ request: inout URLRequest, _ key: String) {
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
    }

    /// Puts a picture (the canvas, its mask, a thing for the room) where KIE can read it, and gives back its address.
    package static func upload(_ data: Data, name: String, key: String, send: Send) async throws -> URL {
        let boundary = "kie-" + UUID().uuidString
        var body = Data()
        func field(_ n: String, _ v: String) {
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(n)\"\r\n\r\n\(v)\r\n".utf8))
        }
        let type = name.lowercased().hasSuffix(".png") ? "image/png" : "image/jpeg"
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(name)\"\r\nContent-Type: \(type)\r\n\r\n".utf8))
        body.append(data)
        body.append(Data("\r\n".utf8))
        field("uploadPath", "rooms")
        field("fileName", name)
        body.append(Data("--\(boundary)--\r\n".utf8))

        var request = URLRequest(url: uploadURL, timeoutInterval: 120)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        bearer(&request, key)
        request.httpBody = body
        let (answer, status) = try await send(request)
        guard let text = try open(answer, status: status).downloadUrl, let url = URL(string: text) else { throw Problem.unreadable }
        return url
    }

    /// Asks KIE to make the room. Gives back the task to wait for.
    /// `images[0]` is the canvas, the picture that is changed; the rest show KIE the room it is set in (`sheet`) and his microphone on its stand (`mic`). `mask` is the canvas's mask, the same size as it:
    /// clear is painted, solid is kept. The canvas is 16:9, and comes back at 3840 x 2160; with `tall` it is 9:16, and comes back at 2160 x 3840.
    package static func start(prompt: String, images: [URL], mask: URL, model: ImageModel = .gptImage26, tall: Bool = false, key: String, send: Send) async throws -> String {
        try await create(model: model.rawValue, input: model.input(prompt: prompt, images: images, mask: mask, tall: tall), key: key, send: send)
    }

    /// Asks KIE to make something. Gives back the task to wait for. From here on it costs credits.
    static func create(model: String, input: [String: Any], key: String, send: Send) async throws -> String {
        var request = URLRequest(url: createURL, timeoutInterval: 60)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        bearer(&request, key)
        request.httpBody = try JSONSerialization.data(withJSONObject: ["model": model, "input": input] as [String: Any])
        let (answer, status) = try await send(request)
        guard let task = try open(answer, status: status).taskId, !task.isEmpty else { throw Problem.unreadable }
        return task
    }

    private struct Bad: Error { let error: Error; init(_ error: Error) { self.error = error } }
    private struct Results: Decodable { let resultUrls: [String]? }

    /// Polls until the picture is ready. Time is counted from the sleeps, so a test with no sleep runs at once.
    /// The picture's address must be https: anything else is an answer that can't be read, and is never fetched.
    package static func wait(task: String, key: String, send: Send, every: Duration = .seconds(5), limit: Duration = .seconds(300),
                             sleep: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) async throws -> URL {
        try await result(task: task, key: key, send: send, every: every, limit: limit, sleep: sleep).url
    }

    /// The same, with the credits it did cost, if KIE says.
    static func result(task: String, key: String, send: Send, every: Duration, limit: Duration, sleep: @Sendable (Duration) async throws -> Void) async throws -> (url: URL, credits: Double?) {
        var elapsed = Duration.zero
        var bad = 0
        while elapsed < limit {
            try Task.checkCancellation()
            var components = URLComponents(string: infoURL)!
            components.queryItems = [URLQueryItem(name: "taskId", value: task)]
            var request = URLRequest(url: components.url!, timeoutInterval: 60)
            bearer(&request, key)
            // One bad moment must not end a job that is already paid for: a lost connection or a busy
            // answer is waited out, up to three in a row. Everything else ends it at once.
            let inner: Answer.Inner
            do {
                let reply: (Data, Int)
                do { reply = try await send(request) } catch is CancellationError { throw CancellationError() } catch { throw Bad(error) }
                do { inner = try open(reply.0, status: reply.1) } catch Problem.busy { throw Bad(Problem.busy) }
                bad = 0
            } catch let slip as Bad {
                bad += 1
                if bad > 3 { throw slip.error }
                try await sleep(every)
                elapsed += every
                continue
            }
            switch inner.state {
            case "success":
                guard let json = inner.resultJson, let results = try? JSONDecoder().decode(Results.self, from: Data(json.utf8)),
                      let first = results.resultUrls?.first, let url = URL(string: first), url.scheme?.lowercased() == "https", url.host != nil else { throw Problem.unreadable }
                return (url, inner.creditsConsumed)
            case "fail":
                throw Problem.failed(inner.failMsg.flatMap { $0.isEmpty ? nil : $0 } ?? "no reason given")
            default: break
            }
            try await sleep(every)
            elapsed += every
        }
        throw Problem.timedOut
    }

    /// Fetches the finished picture.
    package static func download(_ url: URL, send: Send) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 120)
        request.httpMethod = "GET"
        let (data, status) = try await send(request)
        if let problem = problem(status) { throw problem }
        return data
    }

    package static let live: Send = { request in
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch let error as URLError where error.code == .cancelled { throw CancellationError() } catch is URLError {
            throw Problem.failed("couldn't reach KIE. Check the internet connection.")
        }
    }

    /// The reference pictures suggest materials and hardware. Only the camera frame determines geometry.
    package static let guideIntro = """
    Extend the real photograph in image 1 beyond its edges. The camera frame is the source of truth. Image 2 suggests the room's style only. Image 3 shows microphone details only if a mic crosses the photo's bottom edge. Ignore the framing, scale and layout of both references.

    First locate the person in the real photo, even if off-center. Use their head width, shoulders and seated position to judge scale and distance. Read the camera height, tilt and vanishing points from the photo. Keep the person exactly where they are. Build outward from that view, preserving the apparent size of nearby objects and the depth of the room.
    """

    package static let guideCanvas = """
    In image 1 the real photo sits in the middle. Paint only the flat gray around it and the brown desk area below. The result is one continuous wide photograph from the same camera at the same moment.
    """

    package static let guideCanvasTall = """
    In image 1 the real photo spans its full width. Paint only the flat gray above it and the brown desk area below. The result is one continuous tall photograph from the same camera at the same moment.
    """

    package static let guideRules = """
    The photo and its edges
    - Leave every pixel of the photo as it is. Never move, resize, relight or redraw the photo. Keep new objects outside it. No extra people, hands, arms or sleeves.
    - Trace each cut object across the boundary from its exact position, following its contours, angle, depth, color and blur. Continue each object once, including dark or half-seen equipment. Never duplicate a lamp, door, plant, picture or microphone.
    - Continue the actual walls, doors, trim, furniture, shadows and light gradients seamlessly. Carry the wall at the top straight up. No rectangular patch, seam, new corner or change of brightness along the photo's edges. Ignore the gray opening in image 2 entirely.
    - Keep straight lines aimed at the photo's own vanishing points, with no fisheye, no warped walls. Match exposure, white balance, grain, depth of field and the falloff of the photo's light, including in dim or lamp-lit scenes.
    """

    /// The far edge hides the person below the moving video. The rest of the desk may stay clear.
    package static let guideDesk = """
    The desk
    - The brown shape marks the top of an ordinary home desk in front of the person. The desk's far edge is the top of the brown shape, level with the photo's bottom edge so the person's body is hidden below it. Follow the sloping sides toward the camera. Show the room and floor past the desk's ends.
    """

    package static let guideDeskTall = """
    The desk
    - The brown shape marks the top of an ordinary home desk in front of the person. Its far edge runs along the photo's bottom edge, hiding the person's body below it. The desk runs out of both sides and the bottom of the picture. No desk ends or floor beside it.
    """

    package static let guideFinish = """
    Finish
    - A real, lived-in room, natural and slightly imperfect. No extra text or logos, borders, vignettes, split screens or leftover flat gray or brown.
    """

    package static let guide = [guideIntro, guideCanvas, guideRules, guideDesk, guideFinish].joined(separator: "\n\n")
    package static let guideTall = [guideIntro, guideCanvasTall, guideRules, guideDeskTall, guideFinish].joined(separator: "\n\n")

    /// Image 2, the reference room. Fitting the whole open laptop under a shallow crop made it tiny.
    package static let sheet = "room"

    package static let reference = """
    Use the walnut finish and feel of image 2. Let the available space in image 1 decide what fits. A clear stretch of desk is natural. Props are optional.
    - A black MacBook Pro with the Cut The Edge sticker can sit to the left. A full-size laptop is roughly two head widths across before perspective, and looks larger closer to the lens. If the open lid would overlap the photo or crowd the shot, close the laptop, let the outer edge of the canvas crop it, or leave it out. Never shrink it to fit.
    - A notebook with a pen or a black Cut The Edge mug can sit to the right if there is room at natural scale. Move or omit anything that competes with the real scene. Keep the desk uncluttered, with no extra gadgets or cables.
    """

    /// Image 3 gives the design, never the amount of microphone to squeeze into the available height.
    package static let mic = "mic"

    package static let microphone = """
    - A photo with no microphone at its bottom edge gets no microphone, no stand and no cable.
    - If a mic crosses that edge, follow its exact crossing point, width, angle and silhouette without a step or pinch. Keep its foreground scale, lighting and blur. Never shift it to the center or align it to a prop.
    - If only the tip is visible, continue just the portion that would enter the extra view at that scale. The body can run out of the bottom of the canvas with the mount, stand, base and cable entirely out of shot. Never shrink, rotate or compress the mic to show it whole.
    - Use image 3 only for parts that naturally come into view. The mic has a short matte black body and a swing mount. If visible, the straight rod is about a fifth of the body width, the single thin cable about a tenth. No long tube, lettering or thick cable. No boom arm, no springs, no clamp, no gooseneck, no shock mount, no pop filter.
    """

    package static let defaultRoom = """
    Extend the photo's own room as far as the view allows. Where space and perspective allow, borrow a framed poster on the left, a plant or a walnut bookcase on the right, wood flooring or simple ceiling trim from image 2. Plain walls and empty space are fine. Preserve the real room wherever the two disagree.
    """

    package static let defaultRoomTall = """
    Continue the photo's own wall and light above it, up to a simple ceiling only if visible. Keep the narrow view. Leave side furnishings outside the shot and let the desk below stay clear where space is tight.
    """

    package static let ownRoom = "Use this description for the surroundings wherever it fits the real photo. Borrow only the desk style from image 2. Keep all props optional and at natural scale."

    // Older room.json files stored the built-in description verbatim. Match only those exact strings
    // so a remake uses today's guidance without discarding edits to a saved description.
    static let legacyRoom = """
    - The room is the reference room, with each thing where the reference has it in the picture, the same object in the same design at the same size: on the side wall at the left, the same framed poster; at the right, the same fiddle-leaf plant on its wooden stand, and at the right edge the same walnut bookcase with the same books and things on its shelves and the same small bronze statue on top; the same wood floor and white baseboards beside the desk; the same flat ceiling with its crown moulding and small recessed lights. Nothing else is added: no other furniture.
    - Where the reference is gray, the room is the photo's own room, carried on from the photo's four edges by the rules above: its walls, doors, door frames, lamps, furniture and light go on from exactly where the edges cut them, up to the ceiling, out to the two side walls and down behind the desk. Nothing from the reference is put there, and no door, wall corner or beam is invented there.
    - The walls are the photo's walls in the photo's own color, and the reference's side walls and ceiling take that color and the photo's light too.
    - Something the photo's edges cut through (a door, a bed, a lamp, a coat) carries on where it is, as far as it really goes. A reference thing that would stand in its way moves a little aside along the same wall, or is left out. It is never put in front of the photo.
    """

    static let legacyRoomTall = """
    - The view is tall and narrow: the photo spans the whole width of the picture, so the poster, the plant and the bookcase of the reference room are beside this view and are not added. Only what the photo itself already shows of them stays, finished where its edges cut it.
    - Above the photo, the wall its top edge shows goes straight up, in the photo's own wall color and light, to the same flat ceiling with its crown moulding and small recessed lights from the reference room. Nothing else hangs on it or stands against it, except what the photo's top edge cuts through, which carries on where it is, as far as it really goes.
    - Below the photo is the reference room's desk, with each thing where the reference has it: the open MacBook on the left, the notebook with its pen and the mug on the right, the microphone's stand in the middle. Nothing else is added: no other furniture.
    - Where the reference is gray, the room is the photo's own room, carried on from the photo's top edge by the rules above. No door, wall corner or beam is invented there.
    """

    package static func roomDescription(_ wish: String) -> String {
        let clean = wish.trimmingCharacters(in: .whitespacesAndNewlines)
        switch clean {
        case defaultRoom, defaultRoomTall, legacyRoom, legacyRoomTall: return ""
        default: return clean
        }
    }

    package static func words(_ wish: String, tall: Bool = false) -> String {
        let description = roomDescription(wish)
        let standard = tall ? defaultRoomTall : defaultRoom
        return (tall ? guideTall : guide) + "\n\nThe microphone\n" + microphone + "\n\nThe reference room\n" + reference + "\n\nThe room\n"
            + (description.isEmpty ? standard : description + "\n" + ownRoom)
    }
}

/// The KIE key, in the login keychain.
package enum KIEKey {
    private static let what: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "local.recorder.kie", kSecAttrAccount as String: "key"]

    package static func read() -> String? {
        var out: CFTypeRef?
        let ask = what.merging([kSecReturnData as String: true]) { $1 }
        guard SecItemCopyMatching(ask as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Whether there is one, without asking to see it.
    package static var there: Bool { SecItemCopyMatching(what as CFDictionary, nil) == errSecSuccess }

    /// Keeps `key`, or with only spaces takes the key out. A key already there is changed in place, so a save that fails never loses it.
    @discardableResult package static func save(_ key: String) -> Bool {
        let clean = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else {
            SecItemDelete(what as CFDictionary)
            return true
        }
        let data = Data(clean.utf8)
        let changed = SecItemUpdate(what as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        guard changed == errSecItemNotFound else { return changed == errSecSuccess }
        return SecItemAdd(what.merging([kSecValueData as String: data, kSecAttrLabel as String: "OpenCam, KIE"]) { $1 } as CFDictionary, nil) == errSecSuccess
    }
}
