import AppKit
import AVFoundation
import Document
import Render

/// `--selftest layouts <folder>`: makes a take with two cameras and a screen, exports it in every layout and frame, and looks at the pixels.
/// Leaves a picture of each layout in the folder. No camera, no window and no sound.
enum LayoutCheck {
    static func run(_ args: [String]) -> Never {
        let folder = URL(fileURLWithPath: args.last ?? "/tmp/layouts", isDirectory: true)
        Task.detached {
            do {
                let wrong = try await check(folder)
                print(wrong.isEmpty ? "layouts: ok, pictures in \(folder.path)" : "layouts: \(wrong.count) wrong\n" + wrong.joined(separator: "\n"))
                exit(wrong.isEmpty ? 0 : 1)
            } catch {
                print("layouts: \(error)")
                exit(1)
            }
        }
        RunLoop.main.run()
        exit(1)
    }

    static let colors: [CardSource: (CGFloat, CGFloat, CGFloat)] = [.me: (0.85, 0.2, 0.2), .camera2: (0.2, 0.7, 0.25), .screen(0): (0.2, 0.35, 0.9)]
    static let sizes: [CardSource: CGSize] = [.me: CGSize(width: 1280, height: 720), .camera2: CGSize(width: 960, height: 720), .screen(0): CGSize(width: 1440, height: 900)]

    static func check(_ folder: URL) async throws -> [String] {
        let fm = FileManager.default, work = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }
        let movie = work.appendingPathComponent("REC_1.mov"), has: [CardSource] = [.me, .camera2, .screen(0)]
        let layouts: [(name: String, make: (FrameShape) -> SceneLayout)] = [
            ("just-me", { SceneLayout().inMode(.camera, $0) }), ("screen-over-me", { SceneLayout().inMode(.overlay, $0) }), ("me-over-screen", { SceneLayout().inMode(.background, $0) }),
            ("only-camera-2", { SceneLayout().arranged(.solo, has: has, main: .camera2, $0) }), ("only-screen", { SceneLayout().arranged(.solo, has: has, main: .screen(0), $0) }),
            ("side-by-side", { SceneLayout().arranged(.side, has: has, main: .camera2, $0) }), ("side-by-side-screen", { SceneLayout().arranged(.side, has: has, $0) }),
            ("stacked", { SceneLayout().arranged(.stack, has: has, main: .camera2, $0) }), ("speaker", { SceneLayout().arranged(.speaker, has: has, $0) }),
            ("speaker-screen", { SceneLayout().arranged(.speaker, has: has, main: .screen(0), $0) }), ("stage", { SceneLayout().arranged(.stage, has: has, $0) }),
            ("beside", { SceneLayout().arranged(.beside, has: has, $0) }), ("beside-right", { var s = SceneLayout().arranged(.beside, has: has, $0); s.screenSide = .last; return s }),
            ("stage-screen-on-top", { var s = SceneLayout().arranged(.stage, has: has, $0); s.screenSide = .first; return s }),
        ]
        let length = Double(layouts.count)
        try await write(movie, .me, seconds: length)
        try await write(work.appendingPathComponent("REC_2.mov"), .camera2, seconds: length)
        try await write(SceneFile.screenURL(for: movie), .screen(0), seconds: length)
        var media = try await EditMedia.open(movie: movie, wav: nil)
        media.fills["REC_2.mov"] = try await EditMedia.open(movie: work.appendingPathComponent("REC_2.mov"), wav: nil)

        var wrong: [String] = []
        for shape in FrameShape.allCases {
            var t = Timeline()
            t.frame = shape
            t.angles = ["REC_1.mov": [.init(file: "REC_2.mov", offset: 0)]]
            t.scenes = ["REC_1.mov": layouts.enumerated().map { .init(at: Double($0.offset), scene: $0.element.make(shape)) }]
            let session = try ExportKind.mp4.session(media, t)
            await session.export()
            guard session.status == .completed, let out = session.outputURL else { throw session.error ?? CocoaError(.fileWriteUnknown) }
            let frames = AVAssetImageGenerator(asset: AVURLAsset(url: out)), size = media.frameSize(t)
            frames.requestedTimeToleranceBefore = .zero
            frames.requestedTimeToleranceAfter = .zero
            for (i, layout) in layouts.enumerated() {
                let image = try await frames.image(at: CMTime(seconds: Double(i) + 0.5, preferredTimescale: 600)).image
                let picture = NSBitmapImageRep(cgImage: image), name = "\(shape.rawValue)-\(layout.name)"
                try picture.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("\(name).png"))
                let scene = layout.make(shape)
                var boxes: [(CardSource, CGRect)]
                if scene.arrangement != nil { boxes = scene.places(in: size) { sizes[$0] }.map { ($0.source, $0.box) } } else {
                    let p = scene.place(in: size, camera: sizes[.me]!, screen: sizes[.screen(0)])
                    boxes = [(.me, p.camera)]
                    if let r = p.screen { boxes.insert((.screen(0), r), at: scene.mode == .overlay ? 1 : 0) }
                }
                // Where only one card is, its color; where none is, the dark backdrop.
                for x in stride(from: 0.05, through: 0.95, by: 0.1) {
                    for y in stride(from: 0.05, through: 0.95, by: 0.1) {
                        let p = CGPoint(x: size.width * x, y: size.height * y)
                        let near = boxes.filter { $0.1.insetBy(dx: -8, dy: -8).contains(p) }, inside = boxes.last { $0.1.insetBy(dx: 8, dy: 8).contains(p) }
                        guard near.isEmpty || (inside != nil && near.last?.0 == inside?.0) else { continue }
                        let want = inside.flatMap { colors[$0.0] } ?? (scene.arrangement == nil ? (0, 0, 0) : (SceneLayout.backdrop.0, SceneLayout.backdrop.1, SceneLayout.backdrop.2))
                        guard let got = picture.colorAt(x: Int(p.x), y: Int(p.y)) else { continue }
                        if abs(got.redComponent - want.0) > 0.12 || abs(got.greenComponent - want.1) > 0.12 || abs(got.blueComponent - want.2) > 0.12 {
                            wrong.append("\(name) at \(Int(p.x)), \(Int(p.y)): \(got), not \(want)")
                        }
                    }
                }
            }
        }
        return wrong
    }

    private static func write(_ url: URL, _ source: CardSource, seconds: Double) async throws {
        let size = sizes[source]!, color = colors[source]!
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Int(size.width), AVVideoHeightKey: Int(size.height)])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input)
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, Int(size.width), Int(size.height), kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &made)
        guard let made else { throw CocoaError(.fileWriteUnknown) }
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        CIContext().render(CIImage(color: CIColor(red: color.0, green: color.1, blue: color.2, colorSpace: space)!).cropped(to: CGRect(origin: .zero, size: size)), to: made, bounds: CGRect(origin: .zero, size: size), colorSpace: space)
        for i in 0..<Int(seconds * 10) {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            adaptor.append(made, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 10))
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(seconds: seconds, preferredTimescale: 600))
        await writer.finishWriting()
        if writer.status != .completed { throw writer.error ?? CocoaError(.fileWriteUnknown) }
    }
}
