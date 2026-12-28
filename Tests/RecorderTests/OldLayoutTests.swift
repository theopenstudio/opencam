import CoreImage
import CryptoKit
@testable import Document
@testable import Editing
@testable import Recorder
@testable import Render
import XCTest

/// Layouts as they were saved before anything could be moved by hand (1.99.21): the same places, and the same pixels.
final class OldLayoutTests: XCTestCase {
    static let cameras = [CGSize(width: 1920, height: 1080), CGSize(width: 1440, height: 1080), CGSize(width: 1080, height: 1920)]
    static let screens = [CGSize(width: 2880, height: 1800), CGSize(width: 3440, height: 1440), CGSize(width: 600, height: 1400)]
    static let frames = [(FrameShape.wide, CGSize(width: 1920, height: 1080)), (.tall, CGSize(width: 1080, height: 1920)), (.native, CGSize(width: 1080, height: 1080))]

    static func scenes(_ shape: FrameShape) -> [(String, SceneLayout)] {
        let has: [CardSource] = [.me, .screen(0)]
        var out: [(String, SceneLayout)] = []
        for a in Arrangement.allCases where a != .monitors && a != .staggered { for side in [nil, ScreenSide.first, .last] { for fill in [nil, true] {
            var s = SceneLayout().arranged(a, has: has, main: a == .solo ? .screen(0) : nil, shape).knowing(CGRect(x: 0.6, y: 0.2, width: 0.2, height: 0.3), in: .me)
            // From before there was space between the tiles.
            (s.screenSide, s.fill, s.gaps) = (side, fill, nil)
            out.append(("\(a.rawValue) \(side?.rawValue ?? "-") \(fill == true)", s))
        } } }
        for mode in SceneLayout.Mode.allCases { for fill in [nil, true] { for zoom in [nil, 1.7] { for stack in [nil, SceneLayout.Stack(), .init(height: 0.6, screenPan: CGPoint(x: 0.4, y: -1), cameraPan: CGPoint(x: -0.5, y: 0.3))] {
            out.append(("\(mode.rawValue) \(fill == true) \(zoom ?? 1) \(stack.map { "\($0.height ?? 0)" } ?? "-")", SceneLayout(mode: mode, box: SceneLayout.box(for: mode, shape), crop: fill == true ? CGRect(x: 0.1, y: 0, width: 0.6, height: 0.8) : nil,
                                                                                                                                                                  fill: fill, zoom: zoom, panX: zoom.map { _ in 0.6 }, panY: zoom.map { _ in -0.4 }, stack: stack)))
        } } } }
        return out
    }

    /// Every place of every old layout, in words. Made with 1.99.21 the number is the same.
    func testPlacesAreTheSame() {
        var all = ""
        func say(_ r: CGRect?) -> String { r.map { [$0.minX, $0.minY, $0.width, $0.height].map { String(format: "%.3f", Double($0) + 0.0) }.joined(separator: ",") } ?? "-" }
        for (shape, frame) in Self.frames { for (name, scene) in Self.scenes(shape) { for camera in Self.cameras { for screen in Self.screens {
            all += "\(shape.rawValue) \(name): "
            if scene.arrangement != nil {
                for p in scene.places(in: frame, mirrored: [.me], size: { $0 == .me ? camera : screen }) { all += "\(p.source.word) \(say(p.box)) \(say(p.picture)) \(String(format: "%.3f", Double(p.radius))) " }
            } else {
                let p = scene.place(in: frame, camera: camera, screen: screen)
                all += "\(say(p.camera)) \(say(p.screen)) \(say(p.cameraClip)) \(say(p.screenClip)) \(String(format: "%.3f", Double(p.radius)))"
            }
            all += "\n"
        } } } }
        all = all.replacingOccurrences(of: "-0.000", with: "0.000")
        let sum = SHA256.hash(data: Data(all.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        print("old places:", sum)
        XCTAssertEqual(sum, "197608149bb8c23f")
    }

    /// The pictures of all of them, for comparing two versions of the app: OLD_LAYOUTS names a file to write.
    func testPictures() throws {
        guard let out = ProcessInfo.processInfo.environment["OLD_LAYOUTS"] else { throw XCTSkip("no OLD_LAYOUTS") }
        let context = CIContext(options: [.cacheIntermediates: false])
        func picture(_ size: CGSize, _ color: CIColor) -> CIImage {
            CIFilter(name: "CICheckerboardGenerator", parameters: ["inputColor0": color, "inputColor1": CIColor.white, "inputWidth": 47, "inputSharpness": 1])!.outputImage!.cropped(to: CGRect(origin: .zero, size: size))
        }
        let camera = picture(CGSize(width: 1440, height: 1080), .red), screen = picture(CGSize(width: 1800, height: 1130), .blue)
        var lines = ""
        for (shape, frame) in Self.frames { for (name, scene) in Self.scenes(shape) { for shared in [screen, nil] {
            let image = SceneCompositor.draw(scene, size: frame, camera: camera, screen: shared), w = Int(frame.width), h = Int(frame.height)
            var bytes = Data(count: w * h * 4)
            bytes.withUnsafeMutableBytes { context.render(image, toBitmap: $0.baseAddress!, rowBytes: w * 4, bounds: CGRect(origin: .zero, size: frame), format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!) }
            lines += "\(shape.rawValue) \(name) \(shared != nil): \(SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined())\n"
        } } }
        try lines.write(toFile: out, atomically: true, encoding: .utf8)
    }
}
