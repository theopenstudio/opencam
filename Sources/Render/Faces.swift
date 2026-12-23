import CoreGraphics
import CoreVideo
import Document
import Vision

/// Finds the face, so a picture cut to fit a card keeps it.
package enum Faces {
    /// The biggest face with its hair and chin, as fractions from the top left. nil: none found. Takes a moment, so never on the main thread.
    package static func find(_ image: CGImage) -> CGRect? { find(VNImageRequestHandler(cgImage: image)) }
    package static func find(_ image: CVPixelBuffer) -> CGRect? { find(VNImageRequestHandler(cvPixelBuffer: image)) }

    private static func find(_ handler: VNImageRequestHandler) -> CGRect? {
        let ask = VNDetectFaceRectanglesRequest()
        guard (try? handler.perform([ask])) != nil, let best = ask.results?.max(by: { $0.boundingBox.width < $1.boundingBox.width }) else { return nil }
        // Vision counts from the bottom left, and leaves out the hair.
        let b = best.boundingBox
        let face = CGRect(x: b.minX - b.width * 0.2, y: 1 - b.maxY - b.height * 0.35, width: b.width * 1.4, height: b.height * 1.5)
        return face.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
    }
}

extension EditMedia {
    /// Where the face is in camera 1 and camera 2 at a time of one of the take's recordings, as they were filmed.
    package func faces(_ t: Timeline, file: String, at time: Double) async -> [CardSource: CGRect] {
        var out: [CardSource: CGRect] = [:]
        for (source, camera) in [(CardSource.me, 1), (.camera2, 2)] {
            guard let image = await cameraFrame(t, file: file, at: time, camera: camera), var face = await Task.detached(operation: { Faces.find(image) }).value else { continue }
            // The frame was flipped for showing, the layout counts in the picture as filmed.
            if t.flipped == true { face.origin.x = 1 - face.maxX }
            out[source] = face
        }
        return out
    }
}
