import Assist
import CoreGraphics
import Document
import Foundation
import ImageIO
import Render

/// Makes a room: the camera frame goes into a bigger canvas with a mask that keeps the frame, KIE fills in the room around it twice at once, each answer is lined up with the frame and lit to match, and the two are offered to pick from.
/// Nothing is saved until one is kept. The picture work runs off the main thread.
@MainActor
final class RoomMaker: ObservableObject {
    enum State: Equatable { case idle, working(String), picking, failed(String) }

    /// One result to pick: the room lit to match with the frame in it, and the desk layer if a desk line was found.
    struct Choice: Identifiable {
        let id = UUID()
        let room: CGImage
        let desk: CGImage?
        /// Where the desk layer starts, as a fraction of the room's height, as `Room.desk`. nil: no desk layer.
        let deskLine: Double?
        /// Where the camera's picture shows over the room (`RoomCanvas.matte`). nil: it fades at its own edges.
        var matte: CGImage? = nil
        /// How much of the frame's edges the join gave up, 0...1: the answer that kept the frame best has the least.
        var given = 0.0
        /// How much of the frame's outline the answer drew as a line (`RoomCanvas.step`): the answer that carries the frame's walls and light on best has the least.
        var step = 0.0
        /// How the answer was lined up with the canvas. Kept for `--room-check`; nothing else reads it.
        var fit: RoomCanvas.Fit? = nil
    }

    @Published var state: State = .idle
    @Published var choices: [Choice] = []

    typealias Sleep = @Sendable (Duration) async throws -> Void

    private let send: KIE.Send
    private let key: () -> String?
    /// How waiting for KIE sleeps between asks. Tests pass one that returns at once.
    private let sleep: Sleep
    /// The picture of the standard room (`KIE.sheet`), as a JPEG. nil: it isn't in the app.
    private let things: @Sendable () -> Data?
    /// The picture of his microphone on its stand (`KIE.mic`), as a JPEG. nil: it isn't in the app.
    private let mic: @Sendable () -> Data?
    /// The image model picked in Settings, AI, Frame expansion, read at each make.
    private let model: () -> KIE.ImageModel
    /// The model the choices on offer were made with, saved with the one kept.
    private var madeWith = KIE.ImageModel.gptImage26

    init(send: @escaping KIE.Send = KIE.live, key: @escaping () -> String? = KIEKey.read, sleep: @escaping Sleep = { try await Task.sleep(for: $0) },
         things: @escaping @Sendable () -> Data? = RoomThings.sheet, mic: @escaping @Sendable () -> Data? = RoomThings.mic,
         model: @escaping () -> KIE.ImageModel = { .picked(.standard) }) {
        self.model = model
        self.things = things
        self.mic = mic
        self.send = send
        self.key = key
        self.sleep = sleep
    }

    nonisolated static let noKey = "Add your KIE key in Settings, AI."
    nonisolated static let offLine = "The expansion came back out of line with the frame. Try again."

    nonisolated static let noThings = "The pictures of your standard room are missing from the app. Install OpenCam again."

    /// Two calls at once, each made once more if its answer doesn't line up with the frame. Ends `.picking` with one or two choices, the one that kept the frame best first, or `.failed` with the first call's problem.
    /// `sent` is the copy of `frame` that goes to KIE, with the take's blurs on it (the frame itself when nil): the canvas is made from it and the answer lined up with it.
    /// The room keeps the real `frame`, since it stays on the Mac. `words` is the room wished for; the picture of the standard room goes with it (`KIE.sheet`), and the one of his microphone on its stand (`KIE.mic`).
    /// `prompt`, when not empty, is sent in place of the built words.
    /// `tall`: a vertical expansion, 9:16. `frame` and `sent` are then the camera cut in from its sides (`RoomCanvas.tallFrame`), and the picture spans the canvas's width.
    func make(frame: CGImage, sent: CGImage? = nil, size: RoomSize, words: String, prompt: String = "", tall: Bool = false, take: URL? = nil) async {
        if case .working = state { return }
        choices = []
        let model = model()
        let job = AIActivity("Frame expansion", take: take, tool: "KIE", location: "Third party · kie.ai", model: model.name)
        let credential = key()?.trimmingCharacters(in: .whitespacesAndNewlines)
        defer {
            switch state {
            case .failed(let why):
                let message = credential.flatMap { $0.isEmpty ? nil : why.replacingOccurrences(of: $0, with: "[removed]") }
                job.finish(message ?? why, failed: true)
            case .picking: job.finish("Made \(choices.count) of 2 room options.")
            default: job.finish("Stopped", stopped: true)
            }
        }
        guard let key = credential, !key.isEmpty else {
            state = .failed(Self.noKey)
            return
        }
        state = .working("Sending the frame")
        let own = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let send = send, sleep = sleep, prompt = own.isEmpty ? KIE.words(words, tall: tall) : own, sent = sent ?? frame
        madeWith = model
        do {
            // The pictures are made before anything is sent, so a room that can't be read sends nothing.
            let canvas = try await Task.detached { try Self.canvas(frame: sent, size: size, white: model.whiteMask, tall: tall) }.value
            guard let sheet = things(), let stand = mic() else { throw RecorderError(Self.noThings) }
            // One upload for both calls: the same pictures, sent once. The canvas, then its mask, then the picture of the standard room, then the one of his microphone on its stand.
            // Each under a name of this make's own: KIE keeps a file by its name, so two makes with one name (two takes at once, two Macs with one key) got each other's picture.
            let tag = "-" + UUID().uuidString.prefix(8).lowercased()
            var images = [try await KIE.upload(canvas.jpeg, name: "canvas\(tag).jpg", key: key, send: send)]
            let mask = try await KIE.upload(canvas.mask, name: "mask\(tag).png", key: key, send: send)
            images.append(try await KIE.upload(sheet, name: KIE.sheet + "\(tag).jpg", key: key, send: send))
            images.append(try await KIE.upload(stand, name: KIE.mic + "\(tag).jpg", key: key, send: send))
            // Stopped while sending, as when the take closes: no room is asked for.
            try Task.checkCancellation()
            state = .working("Making the expansion, about a minute")
            let lining: @Sendable () async -> Void = { [weak self] in await self?.liningUp() }
            let results = await withTaskGroup(of: (Int, Result<Choice, Error>).self) { group in
                for i in 0..<2 {
                    group.addTask {
                        do {
                            return (i, .success(try await Self.call(canvas: canvas.image, place: canvas.place, frame: frame, sent: sent, prompt: prompt, images: images, mask: mask, model: model, tall: tall, key: key, send: send, sleep: sleep, lining: lining)))
                        } catch {
                            return (i, .failure(error))
                        }
                    }
                }
                var out: [(Int, Result<Choice, Error>)] = []
                for await r in group { out.append(r) }
                return out.sorted { $0.0 < $1.0 }.map(\.1)
            }
            if Task.isCancelled { state = .idle; return }
            let made = results.compactMap { try? $0.get() }
            if made.isEmpty {
                let first = results.compactMap { r -> Error? in if case let .failure(e) = r { return e } else { return nil } }.first
                state = .failed(first.map(Self.words) ?? Self.offLine)
            } else {
                // The one that joins the frame best goes first: it is the one put on the take. The other can stop the frame's walls and light at its edge, so the frame looks pasted in.
                choices = made.enumerated().sorted { ($0.element.step, $0.offset) < ($1.element.step, $1.offset) }.map(\.element)
                state = .picking
            }
        } catch {
            state = Task.isCancelled ? .idle : .failed(Self.words(error))
        }
    }

    /// Saves the picked room, named `name` (made unique among the saved rooms), with the frame as its reference, off the main thread. Then there is nothing left to pick.
    /// `from`: the setting it was made again from, if it was.
    /// `tall`: made as a vertical expansion; `frame` is then the camera cut in.
    func keep(_ choice: Choice, frame: CGImage, size: RoomSize, words: String, name: String, from: UUID? = nil, tall: Bool = false) async throws -> Rooms.Saved {
        let c = RoomCanvas.size(tall: tall)
        let place = RoomCanvas.place(camera: CGSize(width: frame.width, height: frame.height), size: size, in: c)
        let room = Room(name: name, frame: .init(x: place.minX / c.width, y: place.minY / c.height, width: place.width / c.width, height: place.height / c.height),
                        desk: choice.deskLine, camera: .init(width: frame.width, height: frame.height), size: size, words: words, model: madeWith.rawValue, from: from, tall: tall)
        let image = choice.room, desk = choice.desk, matte = choice.matte
        let saved = try await Task.detached { try Rooms.save(room, image: image, desk: desk, matte: matte, reference: frame) }.value
        choices = []
        state = .idle
        return saved
    }

    private func liningUp() {
        if case .working = state { state = .working("Lining it up") }
    }

    /// What people see for a problem.
    nonisolated static func words(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }

    // MARK: Off the main thread

    /// The canvas to send, as a picture and as a JPEG, where the frame is in it, and its mask as a PNG (clear where KIE paints, solid over the frame).
    /// `frame` is the copy that leaves the Mac. Not private so `--room-check` can write the exact pictures that were sent.
    nonisolated static func canvas(frame: CGImage, size: RoomSize, white: Bool = false, tall: Bool = false) throws -> (image: CGImage, place: CGRect, jpeg: Data, mask: Data) {
        let canvas = RoomCanvas.size(tall: tall)
        let place = RoomCanvas.place(camera: CGSize(width: frame.width, height: frame.height), size: size, in: canvas)
        let image = RoomCanvas.canvas(frame: frame, place: place, size: canvas)
        guard let sent = jpeg(image), let mask = png(RoomCanvas.mask(place: place, size: canvas, white: white)) else { throw RecorderError("The frame couldn't be made ready to send.") }
        return (image, place, sent, mask)
    }

    /// One call: start, wait, fetch, line up. Made once more when the answer doesn't line up. The answer is lined up with the canvas that was sent, made from `sent`.
    private nonisolated static func call(canvas: CGImage, place: CGRect, frame: CGImage, sent: CGImage, prompt: String, images: [URL], mask: URL, model: KIE.ImageModel, tall: Bool, key: String,
                                         send: KIE.Send, sleep: Sleep, lining: @Sendable () async -> Void) async throws -> Choice {
        for _ in 0..<2 {
            let task = try await KIE.start(prompt: prompt, images: images, mask: mask, model: model, tall: tall, key: key, send: send)
            let url = try await KIE.wait(task: task, key: key, send: send, sleep: sleep)
            let data = try await KIE.download(url, send: send)
            await lining()
            try Task.checkCancellation()
            guard let result = decode(data) else { throw KIE.Problem.unreadable }
            if let fit = RoomCanvas.register(canvas: canvas, result: result, place: place),
               RoomCanvas.acceptable(fit, canvas: CGSize(width: canvas.width, height: canvas.height), result: CGSize(width: result.width, height: result.height)) {
                return finish(canvas: canvas, result: result, fit: RoomCanvas.settled(fit, canvas: canvas, result: result, place: place), place: place, frame: frame, sent: sent)
            }
        }
        throw RecorderError(offLine)
    }

    /// The answer at the canvas's size, lit to the frame (`RoomCanvas.relight`), the desk line, what is left of the light matched, and the two layers.
    /// The desk line and the light compare the answer with what was sent, blurs and all; the layers hold the real frame.
    private nonisolated static func finish(canvas: CGImage, result: CGImage, fit: RoomCanvas.Fit, place: CGRect, frame: CGImage, sent: CGImage) -> Choice {
        // Lit to the frame from what the answer and the frame share, before anything is measured on it.
        let aligned = RoomCanvas.relight(aligned: RoomCanvas.aligned(result: result, fit: fit, size: CGSize(width: canvas.width, height: canvas.height)), real: sent, place: place)
        let line = RoomCanvas.deskLine(canvas: canvas, aligned: aligned, place: place)
        let model = aligned.cropping(to: place.integral) ?? aligned
        let light = RoomCanvas.lightCube(model: model, real: sent)
        var given = 0.0
        let made = RoomCanvas.layers(aligned: aligned, frame: frame, place: place, desk: line, light: light) { lit in
            let m = RoomCanvas.matte(lit: lit, real: sent, place: place)
            given = m.given
            return m.image
        }
        return Choice(room: made.room, desk: made.desk, deskLine: line.map { $0 / Double(aligned.height) }, matte: made.matte, given: given, step: RoomCanvas.step(answer: aligned, place: place), fit: fit)
    }

    private nonisolated static func jpeg(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let out = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(out, image, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
        return CGImageDestinationFinalize(out) ? data as Data : nil
    }

    private nonisolated static func png(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let out = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(out, image, nil)
        return CGImageDestinationFinalize(out) ? data as Data : nil
    }

    private nonisolated static func decode(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}
