import AVFoundation
import ImageIO
import Jobs
import XCTest
@testable import Assist
@testable import Capture
@testable import Document
@testable import Recorder
@testable import Render

@MainActor
final class RoomFlowTests: XCTestCase {
    // MARK: Pictures

    private struct Seeded: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    nonisolated private static func context(_ w: Int, _ h: Int) -> CGContext {
        let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.interpolationQuality = .high
        return c
    }

    /// Seeded blocks of color at three sizes, so lining up has something to hold on to.
    nonisolated private static func noise(_ w: Int, _ h: Int, seed: UInt64) -> CGImage {
        var rng = Seeded(state: seed)
        let c = context(w, h)
        for (cell, alpha) in [(64, 1.0), (16, 0.55), (5, 0.35)] {
            let cw = w / cell + 3, ch = h / cell + 3, small = context(cw, ch)
            for y in 0..<ch { for x in 0..<cw {
                small.setFillColor(red: .random(in: 0.08...0.95, using: &rng), green: .random(in: 0.08...0.95, using: &rng), blue: .random(in: 0.08...0.95, using: &rng), alpha: 1)
                small.fill(CGRect(x: x, y: y, width: 1, height: 1))
            } }
            c.setAlpha(alpha)
            c.interpolationQuality = .none
            c.draw(small.makeImage()!, in: CGRect(x: -cell, y: -cell, width: cw * cell, height: ch * cell))
        }
        return c.makeImage()!
    }

    /// The camera frame a room is made from.
    nonisolated private static let frame = noise(960, 540, seed: 7)
    nonisolated private static let place = RoomCanvas.place(camera: CGSize(width: 960, height: 540), size: .medium)
    /// The canvas RoomMaker sends for `frame` at Medium.
    nonisolated private static let canvas = RoomCanvas.canvas(frame: frame, place: place)
    /// How many rows at the frame's bottom the model draws its desk over, at the canvas's size.
    nonisolated private static let deskRows = 30.0

    /// A 4:3 camera frame for a vertical expansion at Medium, and where it sits on the vertical canvas.
    nonisolated private static let tallFrame = noise(960, 720, seed: 11)
    nonisolated private static let tallPlace = RoomCanvas.place(camera: CGSize(width: 960, height: 720), size: .medium, in: RoomCanvas.tallSize)

    /// What KIE sends back: the canvas scaled by `scale` (about 5504 wide for 3840) and shifted, new noise around the frame, a desk over the frame's bottom.
    /// A canvas taller than wide is a vertical expansion's: its answer is 9:16 the same way.
    nonisolated private static func answer(scale: Double, seed: UInt64, canvas: CGImage = canvas) -> Data {
        let full = RoomCanvas.size(of: CGSize(width: canvas.width, height: canvas.height)), place = full == RoomCanvas.tallSize ? tallPlace : place
        let size = CGSize(width: (full.width * 1.433).rounded(), height: (full.height * 1.433).rounded())
        let c = context(Int(size.width), Int(size.height))
        c.draw(noise(Int(size.width) / 4, Int(size.height) / 4, seed: seed), in: CGRect(origin: .zero, size: size))
        // From the top left: result = canvas * scale + (3, -2); drawn y up.
        c.saveGState()
        c.concatenate(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: size.height))
        c.concatenate(CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: 3, ty: -2))
        c.clip(to: place)
        c.concatenate(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: full.height))
        c.draw(canvas, in: CGRect(origin: .zero, size: full))
        c.restoreGState()
        // The desk, from `deskRows` above the frame's bottom down, full width. Its top in the answer, from the top, through the same move.
        let top = (place.maxY - deskRows) * scale - 2
        c.setFillColor(red: 0.36, green: 0.22, blue: 0.12, alpha: 1)
        c.fill(CGRect(x: 0, y: 0, width: size.width, height: size.height - top))
        let data = NSMutableData()
        let out = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil)!
        CGImageDestinationAddImage(out, c.makeImage()!, [kCGImageDestinationLossyCompressionQuality: 0.95] as CFDictionary)
        CGImageDestinationFinalize(out)
        return data as Data
    }

    // MARK: A pretend KIE

    /// Answers like KIE, counts what was asked, and serves the room per download: the first `off` downloads are scaled 1.05 times too big.
    final class FakeKIE: @unchecked Sendable {
        private let lock = NSLock()
        private var requests: [URLRequest] = []
        private var tasks = 0, downloads = 0
        let off: Int
        /// Downloads are bytes that are no picture.
        let junk: Bool
        init(off: Int = 0, junk: Bool = false) {
            self.off = off
            self.junk = junk
        }

        var started: Int { lock.withLock { tasks } }
        var count: Int { lock.withLock { requests.count } }
        var uploads: Int { lock.withLock { requests.filter { $0.url?.path == "/api/file-stream-upload" }.count } }
        /// What each upload sent, in order.
        var uploaded: [Data] { lock.withLock { requests.filter { $0.url?.path == "/api/file-stream-upload" }.compactMap(\.httpBody) } }
        var prompts: [String] { lock.withLock { requests.compactMap { r in r.url?.path == "/api/v1/jobs/createTask" ? r.httpBody.flatMap { String(data: $0, encoding: .utf8) } : nil } } }

        var send: KIE.Send {
            { [self] request in
                let path = request.url!.path
                let (n, wrong): (Int, Bool) = lock.withLock {
                    requests.append(request)
                    if path == "/api/v1/jobs/createTask" { tasks += 1; return (tasks, false) }
                    if request.url!.host == "f.example" { downloads += 1; return (downloads, downloads <= off) }
                    return (0, false)
                }
                func json(_ o: Any) -> (Data, Int) { (try! JSONSerialization.data(withJSONObject: o), 200) }
                switch path {
                case "/api/file-stream-upload": return json(["code": 200, "data": ["downloadUrl": "https://up.example/\(UUID().uuidString).jpg"]])
                case "/api/v1/jobs/createTask": return json(["code": 200, "data": ["taskId": "t\(n)"]])
                case "/api/v1/jobs/recordInfo":
                    let task = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!.first!.value!
                    return json(["code": 200, "data": ["state": "success", "resultJson": #"{"resultUrls":["https://f.example/\#(task).png"]}"#]])
                default:
                    if junk { return (Data("not a picture".utf8), 200) }
                    let sent = lock.withLock { requests.last { $0.url?.path == "/api/file-stream-upload" && $0.httpBody.map { String(decoding: $0, as: UTF8.self).contains(#"filename="canvas-"#) } == true } }
                    let canvas = sent?.httpBody.flatMap(RoomFlowTests.picture(in:)) ?? RoomFlowTests.canvas
                    return (RoomFlowTests.answer(scale: 1.433 * (wrong ? 1.05 : 1), seed: UInt64(n), canvas: canvas), 200)
                }
            }
        }
    }

    /// What stands in for the sheet of things in these tests.
    nonisolated private static let sheet = Data("a sheet of things".utf8)
    /// What stands in for the picture of his microphone on its stand.
    nonisolated private static let mic = Data("a mic on its stand".utf8)

    private func maker(_ fake: FakeKIE, key: String? = "k") -> RoomMaker {
        RoomMaker(send: fake.send, key: { key }, sleep: { _ in }, things: { Self.sheet }, mic: { Self.mic })
    }

    /// Never the real rooms folder, and never the real Trash.
    private var library: (temp: URL, real: URL, trash: (URL) throws -> Void)?

    override func setUp() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("rooms-" + UUID().uuidString)
        library = (dir, Rooms.folder, Rooms.trashItem)
        Rooms.folder = dir
        let trash = dir.deletingLastPathComponent().appendingPathComponent(dir.lastPathComponent + "-trash")
        Rooms.trashItem = { url in
            try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: url, to: trash.appendingPathComponent(url.lastPathComponent))
        }
    }

    override func tearDown() async throws {
        guard let library else { return }
        Rooms.folder = library.real
        Rooms.trashItem = library.trash
        try? FileManager.default.removeItem(at: library.temp)
        try? FileManager.default.removeItem(at: library.temp.deletingLastPathComponent().appendingPathComponent(library.temp.lastPathComponent + "-trash"))
    }

    // MARK: Making a room

    func testMakeOffersTwoChoices() async throws {
        let fake = FakeKIE(), maker = maker(fake)
        let root = try XCTUnwrap(library?.temp).appendingPathComponent("test-jobs")
        await AIActivity.$root.withValue(root) {
            await maker.make(frame: Self.frame, size: .medium, words: "a library", take: root.appendingPathComponent("take.mov"))
        }
        let jobs = JobHistory(directory: root).read(JobStore(root: root))
        XCTAssertEqual(jobs.count, 1)
        let recorded = try XCTUnwrap(jobs.first?.job)
        XCTAssertEqual(recorded.process, "Frame expansion")
        XCTAssertEqual(recorded.state, .done)
        XCTAssertTrue(JobRow.Filter(take: "take.mov", process: "Frame expansion", tool: "KIE").fits(recorded))
        XCTAssertEqual(maker.state, .picking)
        XCTAssertEqual(maker.choices.count, 2)
        XCTAssertEqual(fake.started, 2, "two calls at once")
        XCTAssertEqual(fake.uploads, 4, "the frame, its mask, the sheet of things and the microphone go up once")
        XCTAssertTrue(fake.prompts.allSatisfy { $0.contains("a library") })
        for choice in maker.choices {
            XCTAssertEqual(choice.room.width, 3840)
            XCTAssertEqual(choice.room.height, 2160)
            let line = try XCTUnwrap(choice.deskLine, "the desk is found")
            XCTAssertEqual(line * 2160, Double(Self.place.maxY) - Self.deskRows, accuracy: 3)
            let desk = try XCTUnwrap(choice.desk)
            XCTAssertEqual(desk.width, 3840)
        }
        XCTAssertNotEqual(maker.choices[0].id, maker.choices[1].id)
    }

    /// What goes up: the canvas as a JPEG, then its mask as a PNG of the same size, solid over the frame and clear around it, then the sheet of things, then his microphone on its stand; each call names the mask and the three pictures.
    func testMaskAndThingsGoWithTheCanvas() async throws {
        let fake = FakeKIE(), maker = maker(fake)
        await maker.make(frame: Self.frame, size: .medium, words: "")
        XCTAssertEqual(maker.state, .picking)
        let bodies = fake.uploaded
        XCTAssertEqual(bodies.count, 4)
        XCTAssertTrue(String(decoding: bodies[0], as: UTF8.self).contains(#"filename="canvas-"#))
        let second = String(decoding: bodies[1], as: UTF8.self)
        XCTAssertTrue(second.contains(#"filename="mask-"#) && second.contains(#".png""#) && second.contains("Content-Type: image/png"))
        let png = Data([0x89, 0x50, 0x4E, 0x47])
        let start = try XCTUnwrap(bodies[1].firstRange(of: png)?.lowerBound)
        let end = try XCTUnwrap(bodies[1].firstRange(of: Data("\r\n--kie-".utf8), in: start..<bodies[1].endIndex)?.lowerBound)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(bodies[1].subdata(in: start..<end) as CFData, nil))
        let mask = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertEqual(mask.width, 3840)
        XCTAssertEqual(mask.height, 2160)
        let m = RoomCanvas.rgba(mask), p = Self.place
        /// How solid the mask is: 255 is kept, 0 is painted.
        func at(_ x: CGFloat, _ y: CGFloat) -> UInt8 { m[(Int(y) * 3840 + Int(x)) * 4 + 3] }
        XCTAssertEqual(at(p.midX, p.midY), 255)
        XCTAssertEqual(at(p.minX, p.minY), 255)
        XCTAssertEqual(at(p.minX - 1, p.midY), 0)
        XCTAssertEqual(at(p.midX, p.maxY), 0)
        XCTAssertEqual(at(0, 0), 0)
        XCTAssertTrue(bodies[2].firstRange(of: Data(#"filename="room-"#.utf8)) != nil)
        XCTAssertTrue(bodies[3].firstRange(of: Data(#"filename="mic-"#.utf8)) != nil)
        // Each make names its files its own way, so two makes never share a file at KIE.
        func name(_ body: Data) -> String? {
            let text = String(decoding: body.prefix(400), as: UTF8.self)
            guard let from = text.range(of: #"filename=""#)?.upperBound, let to = text[from...].firstIndex(of: "\"") else { return nil }
            return String(text[from..<to])
        }
        let first = try XCTUnwrap(name(bodies[0]))
        await maker.make(frame: Self.frame, size: .medium, words: "")
        XCTAssertNotEqual(name(fake.uploaded[4]), first)
        XCTAssertNotNil(bodies[2].firstRange(of: Self.sheet), "the sheet goes up as it is")
        XCTAssertNotNil(bodies[3].firstRange(of: Self.mic), "then his microphone on its stand")
        for body in fake.prompts {
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any])
            let input = try XCTUnwrap(json["input"] as? [String: Any])
            XCTAssertEqual(json["model"] as? String, "gpt-image-2-6/sunburst-image-to-image")
            XCTAssertNotNil(input["mask_url"] as? String)
            XCTAssertEqual(input["aspect_ratio"] as? String, "16:9")
            XCTAssertEqual((input["input_urls"] as? [String])?.count, 3, "the canvas, then the sheet, then the microphone")
            XCTAssertEqual(input["prompt"] as? String, KIE.words(""))
        }
    }

    /// Nano Banana 3 picked: its mask is white where it paints and black over the frame, it is asked for by name, and the room it made says so.
    func testNanoBananaGetsAWhiteMaskAndItsName() async throws {
        let fake = FakeKIE()
        let maker = RoomMaker(send: fake.send, key: { "k" }, sleep: { _ in }, things: { Self.sheet }, mic: { Self.mic }, model: { .nanoBanana3 })
        await maker.make(frame: Self.frame, size: .medium, words: "")
        XCTAssertEqual(maker.state, .picking)
        let body = fake.uploaded[1], png = Data([0x89, 0x50, 0x4E, 0x47])
        let start = try XCTUnwrap(body.firstRange(of: png)?.lowerBound)
        let end = try XCTUnwrap(body.firstRange(of: Data("\r\n--kie-".utf8), in: start..<body.endIndex)?.lowerBound)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(body.subdata(in: start..<end) as CFData, nil))
        let mask = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let m = RoomCanvas.rgba(mask), p = Self.place
        func at(_ x: CGFloat, _ y: CGFloat) -> [UInt8] { let i = (Int(y) * 3840 + Int(x)) * 4; return Array(m[i..<i + 4]) }
        XCTAssertEqual(at(0, 0), [255, 255, 255, 255], "white where it paints")
        XCTAssertEqual(at(p.minX - 1, p.midY), [255, 255, 255, 255])
        XCTAssertEqual(at(p.midX, p.midY), [0, 0, 0, 255], "black over the frame, which it keeps")
        for text in fake.prompts {
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
            XCTAssertEqual(json["model"] as? String, "nano-banana-3")
            XCTAssertEqual((json["input"] as? [String: Any])?["prompt"] as? String, KIE.words(""))
            XCTAssertEqual(((json["input"] as? [String: Any])?["image_input"] as? [String])?.count, 3)
        }
        let saved = try await maker.keep(try XCTUnwrap(maker.choices.first), frame: Self.frame, size: .medium, words: "", name: "Banana")
        XCTAssertEqual(saved.room.model, "nano-banana-3")
    }

    /// His own prompt goes as it is, in place of the built words.
    func testOwnPromptIsSentAsItIs() async throws {
        let fake = FakeKIE(), maker = maker(fake)
        await maker.make(frame: Self.frame, size: .medium, words: "a loft", prompt: "  Just widen it.  ")
        XCTAssertEqual(maker.state, .picking)
        for body in fake.prompts {
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any])
            XCTAssertEqual((json["input"] as? [String: Any])?["prompt"] as? String, "Just widen it.")
        }
        XCTAssertEqual(fake.uploads, 4, "the sheet and the microphone go with it")
    }

    /// The sheet isn't in the app: nothing is sent, and the problem says so.
    func testNoSheetSendsNothing() async {
        let fake = FakeKIE()
        let maker = RoomMaker(send: fake.send, key: { "k" }, sleep: { _ in }, things: { nil }, mic: { Self.mic })
        await maker.make(frame: Self.frame, size: .medium, words: "")
        XCTAssertEqual(maker.state, .failed(RoomMaker.noThings))
        XCTAssertEqual(fake.count, 0)
        // The same without the picture of his microphone.
        let other = RoomMaker(send: fake.send, key: { "k" }, sleep: { _ in }, things: { Self.sheet }, mic: { nil })
        await other.make(frame: Self.frame, size: .medium, words: "")
        XCTAssertEqual(other.state, .failed(RoomMaker.noThings))
        XCTAssertEqual(fake.count, 0)
    }

    /// The picture of his microphone on its stand is in the repo: upright, taller than wide.
    func testTheMicSheetIsInTheRepo() throws {
        let data = try XCTUnwrap(RoomThings.mic())
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        let mic = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertEqual(Double(mic.width) / Double(mic.height), 3.0 / 4, accuracy: 0.01)
        XCTAssertGreaterThanOrEqual(mic.height, 1024)
    }

    /// The reference room in the repo is there: a wide picture, gray in its middle, where the frame and the frame's own walls go.
    func testTheSheetIsInTheRepo() throws {
        let data = try XCTUnwrap(RoomThings.sheet())
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        let sheet = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertEqual(Double(sheet.width) / Double(sheet.height), 16.0 / 9, accuracy: 0.01, "the shape of the picture it is the reference for")
        let p = RoomCanvas.rgba(sheet), at = (sheet.height / 2 * sheet.width + sheet.width / 2) * 4
        for c in 0..<3 { XCTAssertEqual(Int(p[at + c]), 128, accuracy: 6, "gray in the middle") }
    }

    func testRetryOnceWhenOff() async throws {
        let fake = FakeKIE(off: 1), maker = maker(fake)
        await maker.make(frame: Self.frame, size: .medium, words: "")
        XCTAssertEqual(maker.state, .picking)
        XCTAssertEqual(maker.choices.count, 2, "the call that came back off is made once more")
        XCTAssertEqual(fake.started, 3)
    }

    func testOneCallOffTwiceOffersTheOther() async throws {
        // The first three answers off: one call gives up after its second try, the other's second try is right.
        let fake = FakeKIE(off: 3), maker = maker(fake)
        await maker.make(frame: Self.frame, size: .medium, words: "")
        XCTAssertEqual(fake.started, 4, "each call tries at most twice")
        XCTAssertEqual(maker.state, .picking)
        XCTAssertEqual(maker.choices.count, 1)
    }

    func testAllOffFails() async throws {
        let fake = FakeKIE(off: 4), maker = maker(fake)
        await maker.make(frame: Self.frame, size: .medium, words: "")
        XCTAssertEqual(fake.started, 4)
        XCTAssertEqual(maker.state, .failed(RoomMaker.offLine))
        XCTAssertTrue(maker.choices.isEmpty)
    }

    func testNoKeySendsNothing() async {
        let fake = FakeKIE()
        for key in [nil, "  "] {
            let maker = maker(fake, key: key)
            await maker.make(frame: Self.frame, size: .medium, words: "")
            XCTAssertEqual(maker.state, .failed("Add your KIE key in Settings, AI."))
        }
        XCTAssertEqual(fake.count, 0)
    }

    func testKIEProblemIsShown() async {
        let send: KIE.Send = { _ in (Data(#"{"code":402,"msg":"no"}"#.utf8), 200) }
        let maker = RoomMaker(send: send, key: { "k" }, sleep: { _ in }, things: { Self.sheet }, mic: { Self.mic })
        await maker.make(frame: Self.frame, size: .medium, words: "")
        XCTAssertEqual(maker.state, .failed(KIE.Problem.credits.errorDescription!))
    }

    func testKeepSavesAndNames() async throws {
        let fake = FakeKIE(), maker = maker(fake)
        await maker.make(frame: Self.frame, size: .medium, words: "a loft")
        let picked = try XCTUnwrap(maker.choices.first), other = try XCTUnwrap(maker.choices.last)
        let saved = try await maker.keep(picked, frame: Self.frame, size: .medium, words: "a loft", name: "Office")
        XCTAssertEqual(maker.state, .idle)
        XCTAssertTrue(maker.choices.isEmpty)
        XCTAssertEqual(saved.room.name, "Office")
        XCTAssertEqual(saved.room.words, "a loft")
        XCTAssertEqual(saved.room.size, .medium)
        XCTAssertEqual(saved.room.model, "gpt-image-2-6/sunburst-image-to-image")
        XCTAssertEqual(saved.room.camera, .init(width: 960, height: 540))
        XCTAssertEqual(saved.room.desk, picked.deskLine)
        let place = Self.place
        XCTAssertEqual(saved.room.frame, .init(x: place.minX / 3840, y: place.minY / 2160, width: place.width / 3840, height: place.height / 2160))
        var found = try XCTUnwrap(Rooms.find(saved.id)?.room)
        XCTAssertEqual(found.made.timeIntervalSince(saved.room.made), 0, accuracy: 1, "whole seconds in the file")
        found.made = saved.room.made
        XCTAssertEqual(found, saved.room)
        XCTAssertNotNil(Rooms.image(saved.image))
        XCTAssertNotNil(saved.desk)
        XCTAssertEqual(Rooms.image(saved.reference)?.width, 960)
        let second = try await maker.keep(other, frame: Self.frame, size: .medium, words: "a loft", name: "Office")
        XCTAssertEqual(second.room.name, "Office 2")
        XCTAssertNotEqual(second.id, saved.id)
    }

    /// KIE's answer is no picture: the problem is said in KIE's unreadable words.
    func testAnswerThatIsNoPicture() async {
        let fake = FakeKIE(junk: true), maker = maker(fake)
        await maker.make(frame: Self.frame, size: .medium, words: "")
        XCTAssertEqual(maker.state, .failed(KIE.Problem.unreadable.errorDescription!))
        XCTAssertEqual(maker.state, .failed("KIE's answer couldn't be read."))
        XCTAssertTrue(maker.choices.isEmpty)
        XCTAssertEqual(fake.started, 2, "not made again: only an answer out of line is")
    }

    // MARK: On a take

    /// Three seconds of a still made-up picture, 640x360, as the app records it.
    private func movie(_ url: URL, seed: UInt64) async throws {
        var out: CVPixelBuffer?
        CVPixelBufferCreate(nil, 640, 360, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &out)
        let buffer = try XCTUnwrap(out)
        CVPixelBufferLockBaseAddress(buffer, [])
        let c = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: 640, height: 360, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        c.draw(Self.noise(640, 360, seed: seed), in: CGRect(x: 0, y: 0, width: 640, height: 360))
        CVPixelBufferUnlockBaseAddress(buffer, [])
        let w = ScreenWriter(url: url)
        for i in 0..<90 {
            w.append(buffer, at: CMTime(seconds: Double(i) / 30, preferredTimescale: 600))
            try await Task.sleep(for: .milliseconds(5))
        }
        let problem: String? = await withCheckedContinuation { c in w.finish(at: 3) { c.resume(returning: $0) } }
        XCTAssertNil(problem)
    }

    /// A short take of a made-up scene, open in the editor, as ColorPanelTests opens one.
    private func open(rooming: RoomJob? = nil, _ prepare: (URL) async throws -> Void = { _ in }) async throws -> (EditorModel, URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let url = dir.appendingPathComponent("Test.ftc/media/REC_1.mov")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try await movie(url, seed: 3)
        try Package.create(dir.appendingPathComponent("Test.ftc"))
        try await prepare(url)
        let edit = EditorModel(await TakeLibrary.item(url), rooming: rooming)
        XCTAssertTrue(edit.player.isMuted, "tests make no sound")
        for _ in 0..<100 where edit.media == nil { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertNotNil(edit.media)
        return (edit, dir)
    }

    /// Waits up to 5 seconds for what the editor does by itself.
    private func until(_ ok: () -> Bool) async throws {
        for _ in 0..<100 where !ok() { try await Task.sleep(for: .milliseconds(50)) }
    }

    /// Waits up to 60 seconds for a room to be made and saved: lining up two 4K answers takes a while.
    private func made(_ job: RoomJob) async throws {
        for _ in 0..<1200 where job.busy { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertFalse(job.busy, "the make ended")
        XCTAssertNil(job.problem)
        XCTAssertEqual(job.maker.state, .idle)
    }

    private func done(_ edit: EditorModel, _ dir: URL) { edit.close(); try? FileManager.default.removeItem(at: dir) }

    /// A saved room for a 640x360 camera at Medium, its reference the take's own frame.
    private func savedRoom(reference: CGImage, words: String = "") throws -> Rooms.Saved {
        let place = RoomCanvas.place(camera: CGSize(width: 640, height: 360), size: .medium)
        let room = Room(name: "Office", frame: .init(x: place.minX / 3840, y: place.minY / 2160, width: place.width / 3840, height: place.height / 2160),
                        camera: .init(width: 640, height: 360), size: .medium, words: words, model: KIE.model)
        return try Rooms.save(room, image: Self.noise(384, 216, seed: 9), desk: nil, reference: reference)
    }

    func testSetRoomUndoRedo() async throws {
        let (edit, dir) = try await open()
        defer { done(edit, dir) }
        XCTAssertEqual(edit.frameSize, CGSize(width: 640, height: 360))
        let frame = await edit.cameraStill()
        let still = try XCTUnwrap(frame)
        XCTAssertEqual(still.width, 640, "as recorded, never scaled up")
        let saved = try savedRoom(reference: still)
        let fits = await edit.roomFits(saved)
        XCTAssertTrue(fits, "the same frame fits")
        edit.change("Blur") { $0.blurs = [Blur(.box, box: .init(x: 0.1, y: 0.1, width: 0.2, height: 0.2), from: 0, to: 2)] }

        edit.setRoom(saved)
        XCTAssertEqual(edit.undoName, "Frame expansion")
        XCTAssertEqual(edit.timeline.room, .init(id: saved.id, name: "Office", at: edit.head.recorded))
        XCTAssertEqual(edit.told, "New frame. Check that your blurs still cover things.")
        XCTAssertEqual(edit.room?.id, saved.id)
        XCTAssertFalse(edit.roomMissing)
        try await until { edit.media?.room?.id == saved.id }
        XCTAssertEqual(edit.media?.room?.id, saved.id, "made ready by itself")
        XCTAssertEqual(edit.frameSize, CGSize(width: 3840, height: 2160))
        let f = saved.room.frame
        XCTAssertEqual(edit.blurArea, CGRect(x: f.x, y: f.y, width: f.width, height: f.height), "blurs live in the camera box")
        let (exported, t) = try await EditorModel.opened(edit.take)
        XCTAssertEqual(exported.room?.id, saved.id, "a take saved without being open keeps its room")
        XCTAssertEqual(exported.frameSize(t), CGSize(width: 3840, height: 2160))
        let (timing, _) = try await EditorModel.opened(edit.take, room: false)
        XCTAssertNil(timing.room, "the check of what is left out does not make the room ready")
        XCTAssertEqual(AppModel.leftOut(t, timing), AppModel.leftOut(t, exported), "and finds the same")

        edit.undo()
        XCTAssertNil(edit.timeline.room)
        XCTAssertNil(edit.room)
        XCTAssertEqual(edit.frameSize, CGSize(width: 640, height: 360))
        XCTAssertEqual(edit.blurArea, CGRect(x: 0, y: 0, width: 1, height: 1))
        XCTAssertEqual(edit.timeline.hidden.count, 1, "the blur stays")
        try await until { edit.media?.room == nil }
        XCTAssertNil(edit.media?.room, "the look is let go by itself")

        edit.redo()
        XCTAssertEqual(edit.timeline.room?.id, saved.id)
        XCTAssertEqual(edit.room?.id, saved.id, "known from before, without the disk")
        try await until { edit.media?.room?.id == saved.id }
        XCTAssertEqual(edit.media?.room?.id, saved.id, "made ready again by itself")
        XCTAssertEqual(edit.frameSize, CGSize(width: 3840, height: 2160))

        edit.setRoom(nil)
        XCTAssertEqual(edit.undoName, "Frame expansion")
        XCTAssertNil(edit.timeline.room)
        try await until { edit.media?.room == nil }
        XCTAssertNil(edit.media?.room)
        XCTAssertEqual(edit.frameSize, CGSize(width: 640, height: 360))
    }

    func testOpenedWithRoomGetsItsLook() async throws {
        let saved = try savedRoom(reference: Self.noise(640, 360, seed: 3))
        let (edit, dir) = try await open { url in
            var file = try Edit.load(for: url), t = Timeline()
            t.room = .init(id: saved.id, name: "Office", at: 1)
            file.timeline = t
            try file.save(for: url)
        }
        defer { done(edit, dir) }
        try await until { edit.media?.room?.id == saved.id }
        XCTAssertEqual(edit.media?.room?.id, saved.id, "made ready when the take opens")
        XCTAssertEqual(edit.room?.id, saved.id)
        XCTAssertFalse(edit.roomMissing)
        XCTAssertEqual(edit.frameSize, CGSize(width: 3840, height: 2160))
    }

    func testShiftedFrameDoesNotFit() async throws {
        let (edit, dir) = try await open()
        defer { done(edit, dir) }
        // The take's own picture moved 12 pixels of 640 (about 1.9%) to the right: the camera was framed differently.
        let c = Self.context(640, 360)
        c.draw(Self.noise(640, 360, seed: 3), in: CGRect(x: 12, y: 0, width: 640, height: 360))
        let moved = try savedRoom(reference: c.makeImage()!)
        let fits = await edit.roomFits(moved)
        XCTAssertFalse(fits)
    }

    func testMissingRoomPlaysAsBefore() async throws {
        let gone = UUID()
        let (edit, dir) = try await open { url in
            var saved = try Edit.load(for: url), t = Timeline()
            t.room = .init(id: gone, name: "Gone", at: 0)
            saved.timeline = t
            try saved.save(for: url)
        }
        defer { done(edit, dir) }
        try await until { edit.roomMissing }
        XCTAssertEqual(edit.timeline.room?.name, "Gone", "kept, so it comes back if the folder does")
        XCTAssertTrue(edit.roomMissing)
        XCTAssertNil(edit.room)
        XCTAssertNil(edit.media?.room)
        XCTAssertEqual(edit.frameSize, CGSize(width: 640, height: 360))
        XCTAssertEqual(edit.blurArea, CGRect(x: 0, y: 0, width: 1, height: 1))
        let (exported, t) = try await EditorModel.opened(edit.take)
        XCTAssertNil(exported.room)
        XCTAssertEqual(exported.frameSize(t), CGSize(width: 640, height: 360))
    }

    /// A room whose picture can't be read plays as a room that is gone, and the tab says so.
    func testUnreadableRoomIsSaidToBeGone() async throws {
        let id = UUID()
        let (edit, dir) = try await open { url in
            let room = Room(id: id, name: "Broken", frame: .init(x: 0.2, y: 0.2, width: 0.6, height: 0.6), camera: .init(width: 640, height: 360), size: .medium, words: "", model: KIE.model)
            let saved = try Rooms.save(room, image: Self.noise(384, 216, seed: 3), desk: nil, reference: Self.noise(64, 36, seed: 4))
            try Data("not a picture".utf8).write(to: saved.image)
            var file = try Edit.load(for: url), t = Timeline()
            t.room = .init(id: saved.id, name: "Broken", at: 0)
            file.timeline = t
            try file.save(for: url)
        }
        defer { done(edit, dir) }
        try await until { edit.roomMissing }
        XCTAssertTrue(edit.roomMissing, "the tab's line shows")
        XCTAssertNil(edit.room)
        XCTAssertNil(edit.media?.room)
        XCTAssertEqual(edit.frameSize, CGSize(width: 640, height: 360), "plays as without a room")
    }

    /// Opening the media again (a cleaned voice, a part that turns up) keeps the room made ready.
    func testOpeningTheMediaAgainKeepsTheRoom() async throws {
        let (edit, dir) = try await open()
        defer { done(edit, dir) }
        let still = await edit.cameraStill()
        let saved = try savedRoom(reference: try XCTUnwrap(still))
        edit.setRoom(saved)
        await edit.roomReady()
        XCTAssertEqual(edit.media?.room?.id, saved.id)
        let again = try await EditMedia.open(movie: edit.take.movie, wav: edit.take.wav)
        XCTAssertNil(again.room)
        edit.replaceMedia(again)
        XCTAssertEqual(edit.media?.room?.id, saved.id)
        XCTAssertEqual(edit.frameSize, CGSize(width: 3840, height: 2160))
    }

    /// An export started the moment a room goes on waits for it, so the video has the room.
    func testRoomReadyWaitsForTheRoom() async throws {
        let (edit, dir) = try await open()
        defer { done(edit, dir) }
        let still = await edit.cameraStill()
        let saved = try savedRoom(reference: try XCTUnwrap(still))
        edit.setRoom(saved)
        XCTAssertNotNil(edit.roomTask, "being made ready")
        XCTAssertNil(edit.media?.room, "not ready yet")
        await edit.roomReady()
        XCTAssertNil(edit.roomTask)
        XCTAssertEqual(edit.media?.room?.id, saved.id)
        // Taken off and put on again quickly: it waits for the last one.
        edit.setRoom(nil)
        edit.setRoom(saved)
        await edit.roomReady()
        XCTAssertEqual(edit.media?.room?.id, saved.id)
        XCTAssertNil(edit.roomTask)
    }

    // MARK: The Room panel and the Frame menu

    func testTileDrawsTheCameraInTheBox() {
        let box = Room.Box(x: 0.25, y: 0.17, width: 0.5, height: 0.6)
        let tile = CGSize(width: 160, height: 90), pixel = 160.0 / 3840  // one pixel of the picture, on the tile
        // The same shape as the box: the box, to the picture's whole pixels.
        let same = RoomJob.cameraRect(box, camera: CGSize(width: 1920, height: 1296), in: tile)
        XCTAssertEqual(same.minX, 40, accuracy: pixel)
        XCTAssertEqual(same.minY, 15.3, accuracy: pixel)
        XCTAssertEqual(same.width, 80, accuracy: pixel)
        XCTAssertEqual(same.height, 54, accuracy: pixel)
        // A wider camera fits the box's width and is centered up and down, as the picture is made.
        let wide = RoomJob.cameraRect(box, camera: CGSize(width: 1600, height: 900), in: tile)
        XCTAssertEqual(wide.width, 80, accuracy: pixel)
        XCTAssertEqual(wide.height, 45, accuracy: pixel)
        XCTAssertEqual(wide.midX, same.midX, accuracy: pixel)
        XCTAssertEqual(wide.midY, same.midY, accuracy: pixel)
        // The same numbers the picture uses.
        let a = SceneCompositor.roomArea(camera: CGSize(width: 1600, height: 900), place: CGRect(x: 0.25, y: 0.17, width: 0.5, height: 0.6), size: RoomCanvas.size)
        XCTAssertEqual(wide, CGRect(x: a.minX * 160, y: a.minY * 90, width: a.width * 160, height: a.height * 90))
        let none = RoomJob.cameraRect(box, camera: .zero, in: tile)
        XCTAssertEqual(none.minX, 40, accuracy: pixel, "no camera: the box")
        XCTAssertEqual(none.height, 54, accuracy: pixel)
    }

    func testBlursOnScreenFollowTheCameraBox() {
        let shown = CGRect(x: 12.5, y: 7.25, width: 801.3, height: 450.7)
        XCTAssertEqual(BlurLayer.inside(CGRect(x: 0, y: 0, width: 1, height: 1), of: shown), shown, "no room: exactly as before")
        let box = BlurLayer.inside(CGRect(x: 0.25, y: 0.17, width: 0.5, height: 0.6), of: shown)
        XCTAssertEqual(box.minX, 12.5 + 0.25 * 801.3, accuracy: 1e-9)
        XCTAssertEqual(box.minY, 7.25 + 0.17 * 450.7, accuracy: 1e-9)
        XCTAssertEqual(box.width, 0.5 * 801.3, accuracy: 1e-9)
        XCTAssertEqual(box.height, 0.6 * 450.7, accuracy: 1e-9)
    }

    func testLiveBlurKeepsOnlyTheBox() {
        XCTAssertEqual(StillFrame.pixels(CGRect(x: 0, y: 0, width: 1, height: 1), width: 1600, height: 900), CGRect(x: 0, y: 0, width: 1600, height: 900))
        XCTAssertEqual(StillFrame.pixels(CGRect(x: 0.25, y: 0.17, width: 0.5, height: 0.6), width: 1600, height: 900), CGRect(x: 400, y: 153, width: 800, height: 540))
        XCTAssertEqual(StillFrame.pixels(CGRect(x: -0.1, y: 0.9, width: 0.3, height: 0.3), width: 100, height: 100), CGRect(x: 0, y: 90, width: 20, height: 10), "never outside the picture")
    }

    func testPickingAShapeTakesTheRoomOffInOneStep() async throws {
        let (edit, dir) = try await open()
        defer { done(edit, dir) }
        let still = await edit.cameraStill()
        let saved = try savedRoom(reference: try XCTUnwrap(still))
        edit.setRoom(saved)
        try await until { edit.media?.room?.id == saved.id }
        let before = edit.frame
        edit.pickFrame(.wide)
        XCTAssertEqual(edit.undoName, "Frame")
        XCTAssertNil(edit.timeline.room)
        XCTAssertEqual(edit.frame, .wide)
        try await until { edit.media?.room == nil }
        XCTAssertNil(edit.media?.room)
        edit.undo()
        XCTAssertEqual(edit.timeline.room?.id, saved.id, "one undo puts the room back")
        XCTAssertEqual(edit.frame, before)
        XCTAssertEqual(edit.undoName, "Frame expansion")
    }

    func testRenameAndTrashUpdateTheOpenTake() async throws {
        let (edit, dir) = try await open()
        defer { done(edit, dir) }
        let still = await edit.cameraStill()
        let saved = try savedRoom(reference: try XCTUnwrap(still))
        edit.setRoom(saved)
        try await until { edit.media?.room?.id == saved.id }

        edit.roomRenamed(try Rooms.rename(saved.id, to: "Studio"))
        XCTAssertEqual(edit.room?.room.name, "Studio")
        XCTAssertEqual(edit.undoName, "Frame expansion", "a rename is not a step to undo")
        XCTAssertEqual(edit.media?.room?.id, saved.id, "the picture stays")
        edit.roomRenamed(Room(name: "Other", frame: saved.room.frame, camera: saved.room.camera, size: .medium, words: "", model: KIE.model))
        XCTAssertEqual(edit.room?.room.name, "Studio", "another room changes nothing")

        try Rooms.trash(saved.id)
        edit.roomGone(saved.id)
        XCTAssertTrue(edit.roomMissing, "plays without it, and the panel says so")
        XCTAssertNil(edit.room)
        XCTAssertNil(edit.media?.room)
        XCTAssertEqual(edit.frameSize, CGSize(width: 640, height: 360))
        XCTAssertEqual(edit.timeline.room?.id, saved.id, "kept, so it comes back if the room is put back")
        XCTAssertEqual(edit.undoName, "Frame expansion")
    }

    /// Give feedback, in the Room panel: his words are kept with the take's file name, the playhead, what KIE would be told for this room, and the room's files. Nothing is sent.
    func testFeedbackIsKeptWithTheTakeAndThePlayhead() async throws {
        let kept = FileManager.default.temporaryDirectory.appendingPathComponent("room-feedback-" + UUID().uuidString)
        let real = RoomFeedback.folder
        RoomFeedback.folder = kept
        defer { RoomFeedback.folder = real; try? FileManager.default.removeItem(at: kept) }
        let fake = FakeKIE(), job = RoomJob(maker: maker(fake))
        let (edit, dir) = try await open(rooming: job)
        defer { done(edit, dir) }

        // No room on the take: there is nothing to say it about.
        do {
            _ = try await job.feedback("The mic is too thick.", on: edit)
            XCTFail("refused without a room")
        } catch {
            XCTAssertEqual(RoomMaker.words(error), RoomJob.noRoom)
        }
        XCTAssertEqual(RoomFeedback.all().count, 0)

        let still = await edit.cameraStill()
        let saved = try savedRoom(reference: try XCTUnwrap(still))
        edit.setRoom(saved)
        edit.head.time = 1.5
        let one = try await job.feedback("The mic is too thick.", on: edit)
        XCTAssertEqual(one.note.note, "The mic is too thick.")
        XCTAssertEqual(one.note.take, "REC_1.mov")
        XCTAssertEqual(one.note.time, 1.5)
        XCTAssertEqual(one.note.room.id, saved.id)
        XCTAssertEqual(one.note.room.name, "Office")
        XCTAssertEqual(one.note.prompt, RoomJob.sent(words: saved.room.words, prompt: job.prompt))
        XCTAssertEqual(try Data(contentsOf: one.folder.appendingPathComponent("room.png")), try Data(contentsOf: saved.image))
        XCTAssertEqual(try Data(contentsOf: one.folder.appendingPathComponent("frame.jpg")), try Data(contentsOf: saved.reference))
        XCTAssertEqual(RoomFeedback.all().map(\.folder.lastPathComponent), [one.folder.lastPathComponent])

        // An empty note is refused, and what was kept stays.
        do {
            _ = try await job.feedback("  \n", on: edit)
            XCTFail("an empty note is refused")
        } catch {
            XCTAssertEqual(RoomMaker.words(error), RoomFeedback.empty)
        }
        XCTAssertEqual(RoomFeedback.all().count, 1)
        XCTAssertEqual(fake.count, 0, "nothing goes to KIE")
        XCTAssertEqual(edit.timeline.room?.id, saved.id, "the take keeps its room")
    }

    /// Expand the Room with no rooms: one make, the first version saved and put on at once, no name or Save step. Other version saves the second and swaps to it, then back for free.
    func testExpandPutsTheFirstVersionOnAndOtherVersionSwaps() async throws {
        let fake = FakeKIE(), job = RoomJob(maker: maker(fake))
        let (edit, dir) = try await open(rooming: job)
        defer { done(edit, dir) }
        job.words = "  "
        job.start(edit, size: .medium)
        job.start(edit, size: .medium)
        try await made(job)
        XCTAssertEqual(fake.uploads, 4, "one make for two clicks: the frame, its mask, the sheet and the microphone")
        XCTAssertEqual(fake.started, 2)
        XCTAssertTrue(fake.prompts.allSatisfy { $0.contains(KIE.defaultRoom) }, "empty words use the current default")
        XCTAssertEqual(Rooms.all().count, 1, "only the first version is saved")
        let first = try XCTUnwrap(Rooms.all().first)
        XCTAssertEqual(first.room.name, "Expansion")
        XCTAssertEqual(first.room.words, "", "do not freeze the built-in prompt in a saved setting")
        XCTAssertNil(first.room.from)
        XCTAssertEqual(edit.timeline.room?.id, first.id, "put on the take")
        XCTAssertEqual(job.shown?.id, first.id)
        XCTAssertEqual(job.maker.state, .idle)
        XCTAssertNotNil(job.other)

        await job.swap(edit)
        XCTAssertEqual(Rooms.all().count, 2, "the other version is saved when it is picked")
        let second = try XCTUnwrap(edit.room)
        XCTAssertNotEqual(second.id, first.id)
        XCTAssertEqual(second.room.name, "Expansion 2")
        XCTAssertEqual(job.shown?.id, second.id)
        await job.swap(edit)
        XCTAssertEqual(edit.timeline.room?.id, first.id, "and back")
        XCTAssertEqual(Rooms.all().count, 2, "nothing more saved")
        XCTAssertEqual(fake.started, 2, "nothing more sent")
    }

    /// A setting that fits this take's framing: put on, nothing sent.
    func testSettingThatFitsIsAppliedFree() async throws {
        let fake = FakeKIE(), job = RoomJob(maker: maker(fake))
        let (edit, dir) = try await open(rooming: job)
        defer { done(edit, dir) }
        let still = await edit.cameraStill()
        let setting = try savedRoom(reference: try XCTUnwrap(still))
        await job.pick(setting, on: edit)
        XCTAssertEqual(edit.timeline.room?.id, setting.id)
        XCTAssertFalse(job.busy)
        XCTAssertEqual(fake.count, 0)
        await job.pick(setting, on: edit)
        XCTAssertEqual(fake.count, 0, "in use: nothing")
    }

    /// A setting that doesn't fit is made again for this take, with its words, saved with `from` and kept off the tiles. A second click puts that one on, free.
    func testSettingThatDoesNotFitIsMadeAgainOnce() async throws {
        let fake = FakeKIE(), job = RoomJob(maker: maker(fake))
        let (edit, dir) = try await open(rooming: job)
        defer { done(edit, dir) }
        // The setting was made with the camera 12 pixels of 640 to the right: framed differently.
        let c = Self.context(640, 360)
        c.draw(Self.noise(640, 360, seed: 3), in: CGRect(x: 12, y: 0, width: 640, height: 360))
        let setting = try savedRoom(reference: c.makeImage()!, words: KIE.legacyRoom)
        await job.pick(setting, on: edit)
        try await made(job)
        XCTAssertEqual(fake.uploads, 4, "the frame, its mask, the sheet and the microphone")
        XCTAssertEqual(fake.prompts.count, 2)
        for body in fake.prompts {
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any])
            XCTAssertEqual((json["input"] as? [String: Any])?["prompt"] as? String, KIE.words(""))
        }
        let remake = try XCTUnwrap(edit.room)
        XCTAssertEqual(remake.room.words, "")
        XCTAssertNotEqual(remake.id, setting.id)
        XCTAssertEqual(remake.room.from, setting.id)
        XCTAssertEqual(remake.room.name, "Office 2", "the setting's name, made unique")
        XCTAssertEqual(remake.room.size, setting.room.size)
        XCTAssertTrue(RoomJob.uses(edit, setting), "the tile shows as in use")
        XCTAssertEqual(Rooms.all().filter { $0.room.from == nil }.map(\.id), [setting.id], "the tiles show only the setting")

        // Off, then the same tile again on the same take: the remake goes back on, nothing sent.
        edit.setRoom(nil)
        let sent = fake.count
        await job.pick(setting, on: edit)
        XCTAssertEqual(edit.timeline.room?.id, remake.id)
        XCTAssertEqual(fake.count, sent)
        XCTAssertFalse(job.busy)

        // A setting deleted: its remake keeps working for the take that uses it.
        try Rooms.trash(setting.id)
        edit.roomGone(setting.id)
        XCTAssertEqual(edit.room?.id, remake.id)
        XCTAssertFalse(edit.roomMissing)
    }

    /// `from` is saved in room.json; a file without it reads as nil.
    func testRoomFileKeepsFrom() throws {
        let original = UUID()
        let room = Room(name: "Again", frame: .init(x: 0.2, y: 0.2, width: 0.6, height: 0.6), camera: .init(width: 640, height: 360), size: .medium, words: "", model: KIE.model, from: original)
        let saved = try Rooms.save(room, image: Self.noise(384, 216, seed: 3), desk: nil, reference: Self.noise(64, 36, seed: 4))
        XCTAssertEqual(Rooms.find(saved.id)?.room.from, original)
        let json = saved.folder.appendingPathComponent("room.json")
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: json)) as? [String: Any])
        XCTAssertEqual(object["from"] as? String, original.uuidString)
        object["from"] = nil
        try JSONSerialization.data(withJSONObject: object).write(to: json)
        let old = try XCTUnwrap(Rooms.find(saved.id), "a file from before still reads")
        XCTAssertNil(old.room.from)
        let plain = try Rooms.save(Room(name: "New", frame: room.frame, camera: room.camera, size: .medium, words: "", model: KIE.model), image: Self.noise(384, 216, seed: 3), desk: nil, reference: Self.noise(64, 36, seed: 4))
        let text = try String(contentsOf: plain.folder.appendingPathComponent("room.json"), encoding: .utf8)
        XCTAssertFalse(text.contains("\"from\""), "a setting's file has no from")
    }

    func testBlurAreaIsWhereTheExportPutsTheCamera() async throws {
        let (edit, dir) = try await open()
        defer { done(edit, dir) }
        // A room made for a 4:3 camera, on this 16:9 take: the picture fills the box's width only, with room above and below.
        let place = RoomCanvas.place(camera: CGSize(width: 480, height: 360), size: .medium)
        let room = Room(name: "Square", frame: .init(x: place.minX / 3840, y: place.minY / 2160, width: place.width / 3840, height: place.height / 2160),
                        camera: .init(width: 480, height: 360), size: .medium, words: "", model: KIE.model)
        let saved = try Rooms.save(room, image: Self.noise(384, 216, seed: 9), desk: nil, reference: Self.noise(480, 360, seed: 3))
        edit.setRoom(saved)
        try await until { edit.media?.room?.id == saved.id }
        let look = try XCTUnwrap(edit.media?.room)
        let area = edit.blurArea
        XCTAssertLessThan(area.height, look.place.height - 0.01, "not the whole box")
        XCTAssertEqual(area.width, look.place.width, accuracy: 1 / 3840.0)

        // The take's own picture with a red mark at (0.3, 0.6) from its top left, where a blur drawn there would be. Black elsewhere.
        let mark = (x: 0.3, y: 0.6)
        let c = Self.context(640, 360)
        c.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
        c.fill(CGRect(x: 0, y: 0, width: 640, height: 360))
        c.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        c.fill(CGRect(x: mark.x * 640 - 4, y: (1 - mark.y) * 360 - 4, width: 8, height: 8))
        let camera = CIImage(cgImage: c.makeImage()!)
        let size = RoomCanvas.size
        let frame = SceneCompositor.frame(SceneLayout(), size: size, camera: camera, screen: nil, cube: nil, blurs: [], at: 0, room: SceneCompositor.gradedRoom(look, cube: nil))

        // Where the editor says the mark is, in pixels from the top left, and where the exported frame has it.
        let want = CGPoint(x: (area.minX + mark.x * area.width) * size.width, y: (area.minY + mark.y * area.height) * size.height)
        let window = CGRect(x: want.x - 40, y: size.height - want.y - 40, width: 80, height: 80)
        let out = try XCTUnwrap(CIContext().createCGImage(frame, from: window, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!))
        let px = Self.context(80, 80)
        px.draw(out, in: CGRect(x: 0, y: 0, width: 80, height: 80))
        let bytes = px.data!.assumingMemoryBound(to: UInt8.self), row = px.bytesPerRow
        var sum = CGPoint.zero, n = 0.0
        for y in 0..<80 { for x in 0..<80 {
            let p = bytes + y * row + x * 4
            if p[0] > 200, p[1] < 60, p[2] < 60 { sum.x += Double(x) + 0.5; sum.y += Double(y) + 0.5; n += 1 }
        } }
        XCTAssertGreaterThan(n, 10, "the mark is near where the editor puts it")
        let got = CGPoint(x: window.minX + sum.x / n, y: size.height - window.maxY + sum.y / n)
        XCTAssertEqual(got.x, want.x, accuracy: 2)
        XCTAssertEqual(got.y, want.y, accuracy: 2)
    }

    /// Holds every send until it is let go.
    final class Gate: @unchecked Sendable {
        private let lock = NSLock()
        private var open = false
        private var waiting: [CheckedContinuation<Void, Never>] = []

        func wait() async {
            await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
                let now = lock.withLock { () -> Bool in
                    if !open { waiting.append(c) }
                    return open
                }
                if now { c.resume() }
            }
        }

        func release() {
            let all = lock.withLock { () -> [CheckedContinuation<Void, Never>] in
                open = true
                defer { waiting = [] }
                return waiting
            }
            all.forEach { $0.resume() }
        }
    }

    func testMakeWhileMakingChangesNothing() async throws {
        let (edit, dir) = try await open()
        defer { done(edit, dir) }
        let fake = FakeKIE(), gate = Gate()
        let send: KIE.Send = { request in
            await gate.wait()
            return try await fake.send(request)
        }
        let job = RoomJob(maker: RoomMaker(send: send, key: { "k" }, sleep: { _ in }))
        job.words = "a first room"
        let first = Task { await job.make(Self.frame, size: .medium, into: edit) }
        try await until { job.busy }
        XCTAssertTrue(job.busy)

        // Make it again, while the first one runs: nothing changes.
        let still = await edit.cameraStill()
        let other = try savedRoom(reference: try XCTUnwrap(still))
        job.words = "a second room"
        await job.make(Self.noise(640, 360, seed: 5), size: .large, again: other, into: edit)
        await job.pick(other, on: edit)
        job.start(edit, size: .large)
        XCTAssertTrue(job.busy, "the first make goes on")
        XCTAssertNil(job.problem)

        gate.release()
        await first.value
        XCTAssertEqual(fake.uploads, 4, "only the first make sent anything")
        XCTAssertTrue(fake.prompts.allSatisfy { $0.contains("a first room") && !$0.contains("a second room") })
        let made = try XCTUnwrap(edit.room)
        XCTAssertEqual(made.room.name, "Expansion", "a new room, as the first make was")
        XCTAssertNil(made.room.from)
        XCTAssertNotEqual(made.id, other.id)
        XCTAssertEqual(made.room.camera, .init(width: 960, height: 540), "the first make's frame")
        XCTAssertEqual(made.room.size, .medium)
        XCTAssertEqual(made.room.words, "a first room")
        XCTAssertEqual(Rooms.image(made.reference)?.width, 960)
    }

    func testRoomComingOffWarnsAboutBlurs() async throws {
        let (edit, dir) = try await open()
        defer { done(edit, dir) }
        var said: [String] = []
        edit.onSay = { said.append($0) }
        let still = await edit.cameraStill()
        let saved = try savedRoom(reference: try XCTUnwrap(still))

        edit.setRoom(saved)
        edit.setRoom(nil)
        XCTAssertEqual(said, [], "no blurs, nothing to say")

        edit.change("Blur") { $0.blurs = [Blur(.box, box: .init(x: 0.1, y: 0.1, width: 0.2, height: 0.2), from: 0, to: 2)] }
        edit.setRoom(saved)
        XCTAssertEqual(said, [EditorModel.blursMoved], "on")
        edit.setRoom(nil)
        XCTAssertEqual(said.count, 2, "Remove room")
        edit.setRoom(saved)
        edit.pickFrame(.wide)
        XCTAssertEqual(said.count, 4, "a shape from the Frame menu")
        edit.pickFrame(.wide)
        XCTAssertEqual(said.count, 4, "the same shape again changes nothing")
        edit.setRoom(saved)
        try Rooms.trash(saved.id)
        edit.roomGone(saved.id)
        XCTAssertEqual(said.count, 6, "the room in use deleted")
        XCTAssertTrue(said.allSatisfy { $0 == "New frame. Check that your blurs still cover things." })
    }

    func testBlurAreaIsTheWholeFrameInBackground() async throws {
        let (edit, dir) = try await open { url in
            try await self.movie(SceneFile.screenURL(for: url), seed: 11)
            try SceneFile(changes: [.init(at: 0, scene: SceneLayout(mode: .background))]).save(for: url)
        }
        defer { done(edit, dir) }
        XCTAssertTrue(edit.hasScreen)
        let still = await edit.cameraStill()
        let saved = try savedRoom(reference: try XCTUnwrap(still))
        edit.setRoom(saved)
        try await until { edit.media?.room?.id == saved.id }
        XCTAssertEqual(edit.frameSize, CGSize(width: 3840, height: 2160), "the room is on")
        XCTAssertEqual(edit.blurArea, CGRect(x: 0, y: 0, width: 1, height: 1), "Background: the screen fills the picture, without the room")
        edit.change("Layout") { $0.scenes = ["REC_1.mov": [.init(at: 0, scene: SceneLayout())]] }
        XCTAssertNotEqual(edit.blurArea, CGRect(x: 0, y: 0, width: 1, height: 1), "Camera: the camera box")
    }

    func testBlurAreaIsTheWholeFrameOnCameraTwo() async throws {
        let (edit, dir) = try await open { url in
            try await self.movie(url.deletingLastPathComponent().appendingPathComponent("REC_2.mov"), seed: 12)
            var file = try Edit.load(for: url), t = Timeline()
            t.angles = ["REC_1.mov": [.init(file: "REC_2.mov", offset: 0)]]
            t.angleRanges = ["REC_1.mov": [.init(start: 1, end: 3)]]
            file.timeline = t
            try file.save(for: url)
        }
        defer { done(edit, dir) }
        let still = await edit.cameraStill()
        let saved = try savedRoom(reference: try XCTUnwrap(still))
        edit.setRoom(saved)
        try await until { edit.media?.room?.id == saved.id }
        XCTAssertEqual(edit.cameraAtHead, 1)
        XCTAssertNotEqual(edit.blurArea, CGRect(x: 0, y: 0, width: 1, height: 1), "camera 1: the camera box")
        edit.head.time = 1.5
        XCTAssertEqual(edit.cameraAtHead, 2)
        XCTAssertEqual(edit.blurArea, CGRect(x: 0, y: 0, width: 1, height: 1), "camera 2 fills the picture, without the room")
    }

    // MARK: What leaves the Mac, and when

    /// The spread of brightness over `r` (pixels from the top left) of `image`, in 8-bit levels.
    private static func spread(_ image: CGImage, _ r: CGRect) -> Double {
        let px = RoomCanvas.rgba(image), w = image.width
        var s = 0.0, ss = 0.0, n = 0.0
        for y in Int(r.minY)..<Int(r.maxY) { for x in Int(r.minX)..<Int(r.maxX) {
            let i = (y * w + x) * 4, v = 0.2126 * Double(px[i]) + 0.7152 * Double(px[i + 1]) + 0.0722 * Double(px[i + 2])
            s += v; ss += v * v; n += 1
        } }
        return (ss / n - (s / n) * (s / n)).squareRoot()
    }

    /// The picture in a multipart upload's body.
    nonisolated static func picture(in body: Data) -> CGImage? {
        guard let start = body.firstRange(of: Data([0xFF, 0xD8]))?.lowerBound else { return nil }
        let end = body.firstRange(of: Data("\r\n--kie-".utf8), in: start..<body.endIndex)?.lowerBound ?? body.endIndex
        guard let source = CGImageSourceCreateWithData(body.subdata(in: start..<end) as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    func testSentFrameCarriesTheBlurs() async throws {
        let fake = FakeKIE()
        let (edit, dir) = try await open(rooming: RoomJob(maker: maker(fake)))
        defer { done(edit, dir) }
        var blur = Blur(.box, box: .init(x: 0.25, y: 0.25, width: 0.5, height: 0.5), from: 0, to: 3)
        blur.strength = 1
        edit.change("Blur") { $0.blurs = [blur] }

        // The frame itself stays as recorded; the copy that goes has the blur.
        let got = await edit.roomFrame()
        let frame = try XCTUnwrap(got)
        let w = Double(frame.real.width), h = Double(frame.real.height)
        let hidden = CGRect(x: 0.35 * w, y: 0.35 * h, width: 0.3 * w, height: 0.3 * h)
        XCTAssertEqual(frame.at, edit.head.recorded)
        XCTAssertEqual(frame.sent.width, frame.real.width)
        XCTAssertLessThan(Self.spread(frame.sent, hidden), 0.35 * Self.spread(frame.real, hidden), "the blur is on the copy")
        XCTAssertGreaterThan(Self.spread(frame.real, hidden), 20, "the frame has detail there")

        // What the pretend KIE gets is the canvas of the blurred copy.
        edit.rooming.start(edit, size: .medium)
        try await until { fake.uploads > 0 }
        let body = try XCTUnwrap(fake.uploaded.first)
        let sent = try XCTUnwrap(Self.picture(in: body), "a picture went up")
        XCTAssertEqual(sent.width, 3840)
        let place = RoomCanvas.place(camera: CGSize(width: w, height: h), size: .medium)
        let plain = RoomCanvas.canvas(frame: frame.real, place: place)
        let inBlur = CGRect(x: place.minX + 0.35 * place.width, y: place.minY + 0.35 * place.height, width: 0.3 * place.width, height: 0.3 * place.height)
        let outside = CGRect(x: place.minX + 0.04 * place.width, y: place.minY + 0.04 * place.height, width: 0.15 * place.width, height: 0.15 * place.height)
        XCTAssertLessThan(Self.spread(sent, inBlur), 0.35 * Self.spread(plain, inBlur), "the blur's fill went, not what it hid")
        XCTAssertGreaterThan(Self.spread(sent, outside), 0.7 * Self.spread(plain, outside), "the rest of the frame as it is")
    }

    /// Without a room, blurs are fractions of the shown frame. Framed vertical, the frame is a middle crop of the camera, so a blur near its left edge covers a spot near the camera's middle.
    func testTallFramedBlurLandsWhereItCoversTheCamera() async throws {
        let fake = FakeKIE()
        let (edit, dir) = try await open(rooming: RoomJob(maker: maker(fake)))
        defer { done(edit, dir) }
        var blur = Blur(.box, box: .init(x: 0.05, y: 0.3, width: 0.2, height: 0.4), from: 0, to: 3)
        blur.strength = 1
        edit.change("Blur") {
            $0.frame = .tall
            $0.blurs = [blur]
        }
        let frame = edit.frameSize
        XCTAssertGreaterThan(frame.height, frame.width, "framed vertical")
        // Where the camera sits in that frame: covering it, centered.
        let k = max(frame.width / 640, frame.height / 360), camera = CGRect(x: (frame.width - 640 * k) / 2, y: (frame.height - 360 * k) / 2, width: 640 * k, height: 360 * k)
        let spot = CGRect(x: (0.05 * frame.width - camera.minX) / camera.width, y: (0.3 * frame.height - camera.minY) / camera.height,
                          width: 0.2 * frame.width / camera.width, height: 0.4 * frame.height / camera.height)
        XCTAssertGreaterThan(spot.minX, 0.3, "near the camera's middle, not its left edge")

        edit.rooming.start(edit, size: .medium)
        try await until { fake.uploads > 0 }
        let sent = try XCTUnwrap(Self.picture(in: try XCTUnwrap(fake.uploaded.first)), "a picture went up")
        let still = await edit.cameraStill()
        let real = try XCTUnwrap(still)
        // A vertical take's expansion is vertical: only the middle of the camera goes up (Medium: its middle 4:3), spanning the canvas's width.
        let cut = RoomCanvas.tallCrop(camera: CGSize(width: real.width, height: real.height), size: .medium)
        let tall = RoomCanvas.tallSize
        XCTAssertEqual(sent.width, Int(tall.width))
        XCTAssertEqual(sent.height, Int(tall.height))
        let place = RoomCanvas.place(camera: cut.size, size: .medium, in: tall)
        let plain = RoomCanvas.canvas(frame: RoomCanvas.tallFrame(real, size: .medium), place: place, size: tall)
        func onCanvas(_ r: CGRect) -> CGRect { CGRect(x: place.minX + r.minX * place.width, y: place.minY + r.minY * place.height, width: r.width * place.width, height: r.height * place.height) }
        // The spot, from the whole camera's fractions to the cut part's.
        let inCut = CGRect(x: (spot.minX * Double(real.width) - cut.minX) / cut.width, y: (spot.minY * Double(real.height) - cut.minY) / cut.height,
                           width: spot.width * Double(real.width) / cut.width, height: spot.height * Double(real.height) / cut.height)
        let inBlur = onCanvas(inCut.insetBy(dx: inCut.width * 0.2, dy: inCut.height * 0.2))
        let leftEdge = onCanvas(CGRect(x: 0.07, y: 0.38, width: 0.12, height: 0.24))
        XCTAssertLessThan(Self.spread(sent, inBlur), 0.35 * Self.spread(plain, inBlur), "the blur's fill, where it covers the camera")
        XCTAssertGreaterThan(Self.spread(sent, leftEdge), 0.7 * Self.spread(plain, leftEdge), "not at the camera's own left edge, which the frame crops off")
    }

    func testShapeFixedFrameIsSentInItsTrueShape() async throws {
        let (edit, dir) = try await open { url in
            var file = try Edit.load(for: url), t = Timeline()
            t.fixShape("REC_1.mov", from: 0, width: 4, height: 3)
            file.timeline = t
            try file.save(for: url)
        }
        defer { done(edit, dir) }
        let still = await edit.cameraStill()
        let image = try XCTUnwrap(still)
        XCTAssertEqual(image.width, 480, "640x360 stretched from 4:3, back to 480x360")
        XCTAssertEqual(image.height, 360)
        let frame = await edit.roomFrame()
        XCTAssertEqual(frame?.sent.width, 480, "the copy that goes, too")
        XCTAssertEqual(frame?.real.width, 480, "and the one the room keeps")
    }

    func testClosingTheTakeStopsTheMake() async throws {
        let fake = FakeKIE(), gate = Gate()
        let send: KIE.Send = { request in
            await gate.wait()
            return try await fake.send(request)
        }
        let job = RoomJob(maker: RoomMaker(send: send, key: { "k" }, sleep: { _ in }))
        let (edit, dir) = try await open(rooming: job)
        defer { try? FileManager.default.removeItem(at: dir) }
        job.start(edit, size: .medium)
        try await until { job.busy }
        XCTAssertTrue(job.busy, "sending")
        edit.close()
        gate.release()
        try await until { !job.busy }
        XCTAssertEqual(job.maker.state, .idle)
        XCTAssertTrue(job.maker.choices.isEmpty)
        XCTAssertEqual(fake.started, 0, "no room is asked for once the take is closed")
        XCTAssertNil(job.problem)
    }

    func testRoomJustMadeIsLitFromItsOwnMoment() async throws {
        let (edit, dir) = try await open()
        defer { done(edit, dir) }
        let fake = FakeKIE(), job = RoomJob(maker: maker(fake))
        await job.make(Self.frame, size: .medium, at: 1.25, into: edit)
        XCTAssertNotEqual(edit.head.recorded, 1.25, "the playhead is elsewhere")
        XCTAssertEqual(edit.timeline.room?.at, 1.25, "the moment it was made from")
        // A saved room picked from the tiles: the playhead.
        let saved = try XCTUnwrap(edit.room)
        edit.setRoom(nil)
        edit.setRoom(saved)
        XCTAssertEqual(edit.timeline.room?.at, edit.head.recorded)
    }

    func testRoomCheckRefusesAFolderWithAnEarlierRun() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data().write(to: dir.appendingPathComponent("notes.txt"))
        XCTAssertEqual(RoomCheck.taken(in: dir), [], "free to use")
        XCTAssertEqual(RoomCheck.taken(in: dir.appendingPathComponent("not-yet")), [], "a folder not made yet")
        for name in ["choice-2-desk.png", "choice-1.png"] {
            try Data().write(to: dir.appendingPathComponent(name))
        }
        XCTAssertEqual(RoomCheck.taken(in: dir), ["choice-1.png", "choice-2-desk.png"], "choices are never written over")
        try Data().write(to: dir.appendingPathComponent("room-check.mp4"))
        XCTAssertEqual(RoomCheck.taken(in: dir).count, 3)
    }

    // MARK: A vertical expansion

    func testVerticalPlacementSpansTheWidth() {
        let tall = RoomCanvas.tallSize
        // Medium: a 4:3 part of the camera, the canvas's whole width, a little above the middle.
        let medium = RoomCanvas.place(camera: CGSize(width: 1440, height: 1080), size: .medium, in: tall)
        XCTAssertEqual(medium, CGRect(x: 0, y: 999, width: 2160, height: 1620))
        // Small: the whole 16:9 camera.
        let small = RoomCanvas.place(camera: CGSize(width: 1920, height: 1080), size: .small, in: tall)
        XCTAssertEqual(small, CGRect(x: 0, y: 1181, width: 2160, height: 1215))
        // Large: a square.
        let large = RoomCanvas.place(camera: CGSize(width: 1080, height: 1080), size: .large, in: tall)
        XCTAssertEqual(large, CGRect(x: 0, y: 756, width: 2160, height: 2160))
        // A camera that is tall already is held to 70% of the height, centered, so there is still room above and below.
        let portrait = RoomCanvas.place(camera: CGSize(width: 1080, height: 1920), size: .medium, in: tall)
        XCTAssertEqual(portrait.height, 2688)
        XCTAssertEqual(portrait.midX, 1080, accuracy: 1)
        // The horizontal canvas is as it was.
        XCTAssertEqual(RoomCanvas.place(camera: CGSize(width: 1920, height: 1080), size: .medium), CGRect(x: 0, y: 367, width: 2304, height: 1296).offsetBy(dx: 768, dy: 0))
    }

    func testVerticalCropIsTheMiddleOfTheCamera() {
        let camera = CGSize(width: 1920, height: 1080)
        XCTAssertEqual(RoomCanvas.tallCrop(camera: camera, size: .small), CGRect(x: 0, y: 0, width: 1920, height: 1080), "the whole camera")
        XCTAssertEqual(RoomCanvas.tallCrop(camera: camera, size: .medium), CGRect(x: 240, y: 0, width: 1440, height: 1080))
        XCTAssertEqual(RoomCanvas.tallCrop(camera: camera, size: .large), CGRect(x: 420, y: 0, width: 1080, height: 1080))
        XCTAssertEqual(RoomCanvas.tallCrop(camera: CGSize(width: 800, height: 1080), size: .medium), CGRect(x: 0, y: 0, width: 800, height: 1080), "never wider than the camera")
        let cut = RoomCanvas.tallFrame(Self.noise(1920, 1080, seed: 2), size: .medium)
        XCTAssertEqual(cut.width, 1440)
        XCTAssertEqual(cut.height, 1080)
        XCTAssertEqual(RoomCanvas.shape(of: camera, tall: false, size: .large), camera, "a horizontal expansion keeps the camera as it is")
        XCTAssertEqual(RoomCanvas.shape(of: camera, tall: true, size: .large), CGSize(width: 1080, height: 1080))
    }

    func testVerticalDeskIsAFullWidthBandUnderTheFrame() {
        let shape = RoomCanvas.deskShape(place: Self.tallPlace, size: RoomCanvas.tallSize)
        let b = Self.tallPlace.maxY
        XCTAssertEqual(shape.map(\.x).min(), 0)
        XCTAssertEqual(shape.map(\.x).max(), 2160)
        XCTAssertEqual(shape.map(\.y).min(), b)
        XCTAssertEqual(shape.map(\.y).max(), 3840)
        XCTAssertEqual(Set(shape.filter { $0.y == b }.map(\.x)), [0, 2160], "the far edge runs the whole width, its sides straight down")
    }

    func testVerticalMaskKeepsTheFrameAndPaintsAboveAndBelow() throws {
        let made = try RoomMaker.canvas(frame: Self.tallFrame, size: .medium, tall: true)
        XCTAssertEqual(made.image.width, 2160)
        XCTAssertEqual(made.image.height, 3840)
        XCTAssertEqual(made.place, Self.tallPlace)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(made.mask as CFData, nil))
        let mask = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertEqual(mask.width, 2160)
        XCTAssertEqual(mask.height, 3840)
        let m = RoomCanvas.rgba(mask), p = Self.tallPlace
        func at(_ x: CGFloat, _ y: CGFloat) -> UInt8 { m[(Int(y) * 2160 + Int(x)) * 4 + 3] }
        XCTAssertEqual(at(0, p.minY), 255, "the frame reaches the left side")
        XCTAssertEqual(at(2159, p.maxY - 1), 255, "and the right")
        XCTAssertEqual(at(1000, p.minY - 1), 0, "above it is painted")
        XCTAssertEqual(at(1000, p.maxY), 0, "and below it")
    }

    /// A vertical expansion is asked for 9:16 and told the vertical words; what comes back is lined up and saved as vertical.
    func testVerticalMakeAsksForNineBySixteen() async throws {
        let fake = FakeKIE(), maker = maker(fake)
        await maker.make(frame: Self.tallFrame, size: .medium, words: "", tall: true)
        XCTAssertEqual(maker.state, .picking)
        XCTAssertEqual(maker.choices.count, 2)
        for body in fake.prompts {
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any])
            let input = try XCTUnwrap(json["input"] as? [String: Any])
            XCTAssertEqual(input["aspect_ratio"] as? String, "9:16")
            XCTAssertEqual(input["resolution"] as? String, "4K")
            XCTAssertEqual(input["prompt"] as? String, KIE.words("", tall: true))
        }
        for choice in maker.choices {
            XCTAssertEqual(choice.room.width, 2160)
            XCTAssertEqual(choice.room.height, 3840)
            XCTAssertEqual(try XCTUnwrap(choice.deskLine) * 3840, Double(Self.tallPlace.maxY) - Self.deskRows, accuracy: 3)
            let matte = try XCTUnwrap(choice.matte)
            XCTAssertEqual(matte.width, 2160)
            // The frame reaches both sides of the canvas: nothing is faded there.
            let m = RoomCanvas.rgba(matte), row = Int(Self.tallPlace.midY)
            XCTAssertGreaterThan(m[(row * 2160) * 4], 250, "the left edge shows the camera")
            XCTAssertGreaterThan(m[(row * 2160 + 2159) * 4], 250, "and the right")
            XCTAssertEqual(choice.step, 0, accuracy: 40, "the top edge is measured, the canvas's sides are not")
        }
        let saved = try await maker.keep(try XCTUnwrap(maker.choices.first), frame: Self.tallFrame, size: .medium, words: "", name: "Tall", tall: true)
        XCTAssertTrue(saved.room.isTall)
        XCTAssertEqual(saved.room.frame, .init(x: 0, y: Self.tallPlace.minY / 3840, width: 1, height: Self.tallPlace.height / 3840))
        XCTAssertEqual(saved.room.camera, .init(width: 960, height: 720))
        let text = try String(contentsOf: saved.folder.appendingPathComponent("room.json"), encoding: .utf8)
        XCTAssertTrue(text.contains("\"tall\" : true") || text.contains("\"tall\":true"), "a vertical room says so in its file")
        let look = try XCTUnwrap(RoomLook.make(saved, take: nil))
        XCTAssertEqual(look.size, RoomCanvas.tallSize)
        XCTAssertTrue(look.tall)
        XCTAssertEqual(look.keep, .medium)
        XCTAssertEqual(look.image.extent.size, RoomCanvas.tallSize)
    }

    func testAHorizontalRoomsFileHasNoTall() throws {
        let plain = try Rooms.save(Room(name: "Wide", frame: .init(x: 0.2, y: 0.2, width: 0.6, height: 0.6), camera: .init(width: 640, height: 360), size: .medium, words: "", model: KIE.model),
                                   image: Self.noise(384, 216, seed: 3), desk: nil, reference: Self.noise(64, 36, seed: 4))
        let text = try String(contentsOf: plain.folder.appendingPathComponent("room.json"), encoding: .utf8)
        XCTAssertFalse(text.contains("\"tall\""))
        XCTAssertFalse(try XCTUnwrap(Rooms.find(plain.id)).room.isTall)
        XCTAssertEqual(RoomLook.make(plain, take: nil)?.size, RoomCanvas.size)
    }

    func testVerticalWordsDifferFromHorizontalOnes() {
        let wide = KIE.words(""), tall = KIE.words("", tall: true)
        XCTAssertNotEqual(wide, tall)
        XCTAssertTrue(tall.contains("spans its full width"))
        XCTAssertFalse(wide.contains("spans its full width"))
        XCTAssertTrue(tall.contains(KIE.defaultRoomTall))
        XCTAssertTrue(tall.contains(KIE.reference) && tall.contains(KIE.microphone), "both shapes share the scale and microphone rules")
        XCTAssertEqual(KIE.words(KIE.defaultRoomTall, tall: true), tall)
        XCTAssertEqual(KIE.words(KIE.defaultRoom, tall: true), tall, "a saved room's own default words give the default for the shape")
        XCTAssertTrue(KIE.words("a loft", tall: true).contains("a loft"))
        XCTAssertEqual(KIE.words("", tall: false), wide, "a horizontal room is told what it always was")
    }

    /// On a take framed vertical a new expansion is vertical, the frame is the camera cut in, and a room of the other shape doesn't fit.
    func testVerticalTakeGetsAVerticalExpansion() async throws {
        let fake = FakeKIE(), job = RoomJob(maker: maker(fake))
        let (edit, dir) = try await open(rooming: job) { url in
            var file = try Edit.load(for: url), t = Timeline()
            t.frame = .tall
            file.timeline = t
            try file.save(for: url)
        }
        defer { done(edit, dir) }
        XCTAssertTrue(edit.roomTall)
        XCTAssertEqual(edit.frameSize, CGSize(width: 1080, height: 1920), "framed vertical, as it plays without an expansion")
        let still = await edit.cameraStill()
        let wide = try savedRoom(reference: try XCTUnwrap(still))
        let wideFits = await edit.roomFits(wide)
        XCTAssertFalse(wideFits, "a horizontal expansion is not for a vertical take")

        job.start(edit, size: .medium)
        try await made(job)
        let made = try XCTUnwrap(edit.room)
        XCTAssertTrue(made.room.isTall)
        XCTAssertEqual(made.room.size, .medium)
        XCTAssertEqual(made.room.camera, .init(width: 480, height: 360), "the camera cut in to its middle 4:3")
        XCTAssertEqual(made.room.frame.width, 1, accuracy: 1e-9)
        try await until { edit.media?.room?.id == made.id }
        XCTAssertEqual(edit.frameSize, RoomCanvas.tallSize, "the video stays vertical")
        XCTAssertEqual(edit.frame, .tall)
        let f = made.room.frame
        let area = edit.blurArea
        XCTAssertEqual(area, CGRect(x: f.x, y: f.y, width: f.width, height: f.height), "the cut-in camera fills the box exactly")
        let tallFits = await edit.roomFits(made)
        XCTAssertTrue(tallFits, "the expansion just made fits this take")
        let (exported, t) = try await EditorModel.opened(edit.take)
        XCTAssertEqual(exported.frameSize(t), RoomCanvas.tallSize, "and exports vertical")
        XCTAssertEqual(exported.frameSize(t, room: false), CGSize(width: 1080, height: 1920), "the camera's own frame without the expansion is as it was")

        // Another shape takes it off.
        edit.pickFrame(.wide)
        XCTAssertNil(edit.timeline.room)
        XCTAssertEqual(edit.frame, .wide)
    }

}
