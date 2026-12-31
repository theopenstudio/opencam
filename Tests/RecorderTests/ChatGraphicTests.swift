import AVFoundation
import Jobs
@testable import Recorder
import XCTest

final class ChatGraphicTests: XCTestCase {
    func testTransparentChatGraphicChangesOverTime() async throws {
        let assets = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: assets) }
        let graphic = try JSONDecoder().decode(OverlayPlanner.Graphic.self, from: Data("""
            {"duration":77,"messages":[
                {"at":0.25,"color":"red","text":"Can I help with the edit?"},
                {"at":68,"color":"blue","text":"Put the reply on the right."}
            ]}
            """.utf8))
        let filename = try await ChatGraphicRenderer.render(graphic, in: assets)
        XCTAssertTrue(filename.hasPrefix("chat-"))
        XCTAssertTrue(filename.hasSuffix(".mov"))
        let file = assets.appendingPathComponent(filename)
        let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        XCTAssertGreaterThan(size, 0)
        XCTAssertLessThan(size, 20 * 1024 * 1024)

        let movie = AVURLAsset(url: file)
        let duration = try await movie.load(.duration)
        XCTAssertEqual(duration.seconds, 77, accuracy: 0.1)
        let sound = try await movie.loadTracks(withMediaType: .audio)
        XCTAssertTrue(sound.isEmpty)

        let preview = AVAssetImageGenerator(asset: movie)
        preview.requestedTimeToleranceBefore = .zero
        preview.requestedTimeToleranceAfter = .zero
        let blank = try await preview.image(at: .zero).image
        let early = try await preview.image(at: CMTime(seconds: 4, preferredTimescale: 24)).image
        let late = try await preview.image(at: CMTime(seconds: 70, preferredTimescale: 24)).image
        XCTAssertEqual(blank.height, 960)
        XCTAssertEqual(blank.width, 540)
        let leftBefore = try pixel(in: blank, x: 60, y: 103)
        let left = try pixel(in: early, x: 60, y: 103)
        let rightBefore = try pixel(in: early, x: 477, y: 103)
        let right = try pixel(in: late, x: 477, y: 103)
        XCTAssertLessThan(leftBefore[3], 3)
        XCTAssertGreaterThan(left[3], 220)
        XCTAssertGreaterThan(left[0], left[2])
        XCTAssertLessThan(rightBefore[3], 3)
        XCTAssertGreaterThan(right[3], 220)
        XCTAssertGreaterThan(right[2], right[0])
    }

    func testNamedConversationRenders() async throws {
        let assets = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: assets) }
        let graphic = try JSONDecoder().decode(OverlayPlanner.Graphic.self, from: Data("""
            {"duration":2,"messages":[{"at":0,"color":"red","speaker":"Agent","text":"Ready?"},
            {"at":1,"color":"blue","speaker":"Host","text":"Yes."}]}
            """.utf8))
        let file = try await ChatGraphicRenderer.render(graphic, in: assets)
        let movie = AVURLAsset(url: assets.appendingPathComponent(file))
        let image = try await AVAssetImageGenerator(asset: movie).image(at: CMTime(seconds: 1.8, preferredTimescale: 24)).image
        XCTAssertGreaterThan(try pixel(in: image, x: 470, y: 94)[0], 220)
        let background = try pixel(in: image, x: 41, y: 222)
        XCTAssertGreaterThan(background[3], 220)
        XCTAssertLessThan(background[0], 40)
    }

    private func pixel(in image: CGImage, x: CGFloat, y: CGFloat) throws -> [UInt8] {
        var rgba = [UInt8](repeating: 0, count: 4)
        let drew = rgba.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8,
                                          bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
            else { return false }
            context.interpolationQuality = .none
            context.draw(image, in: CGRect(x: -x, y: -y, width: CGFloat(image.width), height: CGFloat(image.height)))
            return true
        }
        XCTAssertTrue(drew)
        return rgba
    }
}
