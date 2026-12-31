import AVFoundation
import CoreText
import Jobs

/// Renders a quiet, transparent video asset for an editable graphic layer.
enum ChatGraphicRenderer {
    private static let width = 540
    private static let height = 960
    private static let framesPerSecond: Int32 = 24
    private static let entrance: Double = 0.28
    private static let canvas = CGRect(x: 0, y: 0, width: width, height: height)
    private static let textWidth: CGFloat = 327
    private static let inset: CGFloat = 18

    private struct Bubble {
        let at: Double
        let red: Bool
        let named: Bool
        let frame: CTFramesetter
        let size: CGSize

        init(_ message: OverlayPlanner.Graphic.Message) {
            at = message.at
            red = message.color == "red"
            let label = message.speaker?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            named = !label.isEmpty
            let text = NSMutableAttributedString(string: message.text, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("HelveticaNeue-Medium" as CFString, 26, nil),
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: named && !red ? 0 : 1, alpha: 1),
            ])
            if named {
                let accent = red ? CGColor(red: 1, green: 0.38, blue: 0.40, alpha: 1)
                                 : CGColor(red: 0.04, green: 0.29, blue: 0.76, alpha: 1)
                text.insert(NSAttributedString(string: label + "\n", attributes: [
                    NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("HelveticaNeue-Bold" as CFString, 23, nil),
                    NSAttributedString.Key(kCTForegroundColorAttributeName as String): accent,
                ]), at: 0)
            }
            frame = CTFramesetterCreateWithAttributedString(text)
            let measured = CTFramesetterSuggestFrameSizeWithConstraints(
                frame, CFRange(), nil, CGSize(width: ChatGraphicRenderer.textWidth, height: .greatestFiniteMagnitude), nil
            )
            size = CGSize(width: ceil(measured.width) + 2, height: ceil(measured.height) + 3)
        }

        var height: CGFloat { size.height + ChatGraphicRenderer.inset * 2 }
    }

    static func render(_ graphic: OverlayPlanner.Graphic, in assets: URL) async throws -> String {
        try graphic.validate()
        try Task.checkCancellation()
        let bubbles = graphic.messages.enumerated().sorted {
            ($0.element.at, $0.offset) < ($1.element.at, $1.offset)
        }.map { Bubble($0.element) }
        guard bubbles.allSatisfy({ $0.height <= 300 }) else { throw JobTrouble("A chat message takes up too much space.") }

        let files = FileManager.default
        if !files.fileExists(atPath: assets.path) { try files.createDirectory(at: assets, withIntermediateDirectories: false) }
        let attributes = try assets.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
        guard attributes.isSymbolicLink == false, attributes.isDirectory == true else {
            throw JobTrouble("The job's assets folder isn't available.")
        }
        let id = "chat-" + UUID().uuidString.lowercased()
        let file = assets.appendingPathComponent(id + ".mov")
        let part = assets.appendingPathComponent("." + id + ".mov")
        defer { try? files.removeItem(at: part) }
        try await write(bubbles, duration: graphic.duration, to: part)
        try Task.checkCancellation()
        try files.moveItem(at: part, to: file)
        return file.lastPathComponent
    }

    private static func write(_ bubbles: [Bubble], duration: Double, to file: URL) async throws {
        let writer = try AVAssetWriter(outputURL: file, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.proRes4444, AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
        ])
        let pixels = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
        ])
        let failure = JobTrouble("OpenCam couldn't render the chat graphic.")
        guard writer.canAdd(input) else { throw failure }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? failure }
        defer { if writer.status == .writing { writer.cancelWriting() } }
        writer.startSession(atSourceTime: .zero)
        for frame in frames(bubbles.map(\.at), duration: duration) {
            try Task.checkCancellation()
            var waited = 0
            while !input.isReadyForMoreMediaData {
                guard writer.status == .writing, waited < 400 else { throw writer.error ?? failure }
                try await Task.sleep(for: .milliseconds(5))
                waited += 1
            }
            let stamp = CMTime(value: Int64(frame), timescale: framesPerSecond)
            guard let pool = pixels.pixelBufferPool,
                  let buffer = picture(bubbles, at: stamp.seconds, pool: pool),
                  pixels.append(buffer, withPresentationTime: stamp) else { throw writer.error ?? failure }
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(seconds: duration, preferredTimescale: 60_000))
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? failure }
    }

    /// Keep the last image on screen during pauses without encoding duplicate frames.
    private static func frames(_ arrivals: [Double], duration: Double) -> [Int64] {
        let rate = Double(framesPerSecond)
        let count = Int64(ceil(duration * rate))
        var timeline: Set<Int64> = [0, count - 1]
        for time in arrivals {
            let start = Int64(ceil(time * rate))
            let end = min(Int64(ceil((time + entrance) * rate)), count - 1)
            if start <= end { timeline.formUnion(start...end) }
        }
        return timeline.sorted()
    }

    private static func picture(_ bubbles: [Bubble], at time: Double, pool: CVPixelBufferPool) -> CVPixelBuffer? {
        var output: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &output) == kCVReturnSuccess, let buffer = output else { return nil }
        CVBufferSetAttachment(buffer, kCVImageBufferAlphaChannelModeKey, kCVImageBufferAlphaChannelMode_PremultipliedAlpha, .shouldPropagate)
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let space = CGColorSpace(name: CGColorSpace.itur_709),
              let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        context.clear(canvas)
        context.clip(to: CGRect(x: 0, y: 52, width: width, height: 850))
        var baseline: CGFloat = 82
        for bubble in bubbles.reversed() where bubble.at <= time {
            let fraction = CGFloat(min(1, (time - bubble.at) / entrance))
            let eased = 1 - (1 - fraction) * (1 - fraction) * (1 - fraction)
            draw(bubble, at: baseline - (1 - eased) * 18, opacity: eased, in: context)
            baseline += (bubble.height + 14) * eased
            if baseline > 910 { break }
        }
        return buffer
    }

    private static func draw(_ bubble: Bubble, at y: CGFloat, opacity: CGFloat, in context: CGContext) {
        let w = bubble.size.width + inset * 2
        let x = bubble.red ? 32 : CGFloat(width) - 32 - w
        let rect = CGRect(x: x, y: y, width: w, height: bubble.height)
        context.saveGState()
        defer { context.restoreGState() }
        context.setAlpha(opacity)
        context.setShadow(offset: CGSize(width: 0, height: -5), blur: 12, color: CGColor(gray: 0, alpha: 0.25))
        context.setFillColor(bubble.named ? CGColor(gray: bubble.red ? 0 : 1, alpha: 1) : bubble.red
            ? CGColor(red: 0.72, green: 0.14, blue: 0.25, alpha: 0.98)
            : CGColor(red: 0.12, green: 0.31, blue: 0.74, alpha: 0.98))
        context.addPath(CGPath(roundedRect: rect, cornerWidth: 22, cornerHeight: 22, transform: nil))
        context.fillPath()
        context.setShadow(offset: .zero, blur: 0, color: nil)
        context.textMatrix = .identity
        let path = CGPath(rect: rect.insetBy(dx: inset, dy: inset), transform: nil)
        CTFrameDraw(CTFramesetterCreateFrame(bubble.frame, CFRange(), path, nil), context)
    }
}
