import CoreImage
import CoreImage.CIFilterBuiltins
import CoreMedia
@testable import Document
import Foundation

/// A made-up desk from above and a made-up whiteboard filmed at a slant. Nothing in them is real.
enum DrawnDesk {
    static let raw = CGSize(width: 1920, height: 1440)
    /// Like the width to height of a real board.
    static let boardRatio = 1.5

    private static func color(_ hex: UInt32) -> CGColor { CGColor(srgbRed: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: 1) }

    /// `hand`: 0 to 1, how far the line on the paper is drawn.
    static func desk(_ size: CGSize = raw, hand: Double = 1) -> CGImage {
        SizedTakes.picture(size) { c, s in
            let k = s.width / 1920
            c.scaleBy(x: k, y: k)
            let h = s.height / k
            c.setFillColor(color(0x9a6b43)); c.fill(CGRect(x: 0, y: 0, width: 1920, height: h))
            c.setFillColor(color(0x8d6039))
            for i in stride(from: 0.0, to: h, by: 90) { c.fill(CGRect(x: 0, y: i, width: 1920, height: 5)) }
            c.setShadow(offset: CGSize(width: 0, height: -8), blur: 24, color: CGColor(gray: 0, alpha: 0.45))
            c.setFillColor(color(0xf6f3ec)); c.fill(CGRect(x: 430, y: 170, width: 850, height: 1100))
            c.setFillColor(color(0xffffff)); c.fillEllipse(in: CGRect(x: 1450, y: 880, width: 330, height: 330))
            c.setShadow(offset: .zero, blur: 0)
            c.setFillColor(color(0x4a2c17)); c.fillEllipse(in: CGRect(x: 1490, y: 920, width: 250, height: 250))
            let ink = color(0x22304d)
            SizedTakes.write(c, "Plan for the week", "Helvetica-Bold", 76, CGPoint(x: 500, y: 1120), ink)
            for (i, words) in ["1. Film the desk", "2. Draw the map", "3. Cut it on Friday"].enumerated() { SizedTakes.write(c, words, "Helvetica", 58, CGPoint(x: 500, y: 980 - Double(i) * 100), ink) }
            c.setStrokeColor(color(0xd2452f)); c.setLineWidth(12); c.setLineCap(.round)
            let tip = CGPoint(x: 520 + 620 * hand, y: 560 + 130 * sin(hand * 7))
            c.move(to: CGPoint(x: 520, y: 560))
            for i in 0...40 where Double(i) / 40 <= hand { let x = Double(i) / 40; c.addLine(to: CGPoint(x: 520 + 620 * x, y: 560 + 130 * sin(x * 7))) }
            c.strokePath()
            // A pen and a hand.
            c.setStrokeColor(color(0x1d2b53)); c.setLineWidth(30)
            c.move(to: tip); c.addLine(to: CGPoint(x: tip.x + 210, y: tip.y - 230)); c.strokePath()
            c.setStrokeColor(color(0xe3b08a)); c.setLineWidth(150)
            c.move(to: CGPoint(x: tip.x + 190, y: tip.y - 200)); c.addLine(to: CGPoint(x: tip.x + 420, y: -200)); c.strokePath()
        }
    }

    /// What is on the board, straight.
    static func board(_ height: Double = 1000) -> CGImage {
        SizedTakes.picture(CGSize(width: height * boardRatio, height: height)) { c, s in
            c.setFillColor(color(0xf4f5f4)); c.fill(CGRect(origin: .zero, size: s))
            let blue = color(0x3563b8), red = color(0xc0463d), k = s.height / 1000
            c.scaleBy(x: k, y: k)
            SizedTakes.write(c, "How a video gets made", "Helvetica-Bold", 92, CGPoint(x: 90, y: 840), color(0x3b4048))
            for (i, word) in ["Idea", "Film", "Cut"].enumerated() {
                let x = 110 + Double(i) * 460
                c.setStrokeColor(blue); c.setLineWidth(9); c.stroke(CGRect(x: x, y: 440, width: 300, height: 220))
                SizedTakes.write(c, word, "Helvetica", 84, CGPoint(x: x + 62, y: 520), blue)
                if i < 2 {
                    c.setStrokeColor(red)
                    c.move(to: CGPoint(x: x + 325, y: 550)); c.addLine(to: CGPoint(x: x + 435, y: 550)); c.strokePath()
                    c.move(to: CGPoint(x: x + 400, y: 580)); c.addLine(to: CGPoint(x: x + 435, y: 550)); c.addLine(to: CGPoint(x: x + 400, y: 520)); c.strokePath()
                }
            }
            SizedTakes.write(c, "One take is enough. Fix it on the go.", "Helvetica", 60, CGPoint(x: 110, y: 230), red)
        }
    }

    /// Where the corners of a real board land in the picture of a camera that stands to its left and looks at it at a slant.
    static func corners(_ size: CGSize = raw, slant: Double = 0.45, tilt: Double = 0.12) -> [CGPoint] {
        let lens = 0.8 * Double(max(size.width, size.height)), w = boardRatio, h = 1.0, far = 1.85
        return [(-w / 2, h / 2), (w / 2, h / 2), (w / 2, -h / 2), (-w / 2, -h / 2)].map { x, y in
            // Turned around the upright, then a little forward.
            let x1 = x * cos(slant), z1 = x * sin(slant), y2 = y * cos(tilt) - z1 * sin(tilt), z2 = y * sin(tilt) + z1 * cos(tilt) + far
            return CGPoint(x: (Double(size.width) / 2 + lens * x1 / z2) / Double(size.width), y: (Double(size.height) / 2 - lens * y2 / z2) / Double(size.height))
        }
    }

    /// The board on a dull wall, darker toward one side, as a room makes it.
    static func filmedBoard(_ size: CGSize = raw, _ at: [CGPoint]? = nil) -> CGImage {
        let c = at ?? corners(size), whole = CGRect(origin: .zero, size: size), f = CIFilter.perspectiveTransform()
        f.inputImage = CIImage(cgImage: board())
        func p(_ q: CGPoint) -> CGPoint { CGPoint(x: q.x * size.width, y: (1 - q.y) * size.height) }
        (f.topLeft, f.topRight, f.bottomRight, f.bottomLeft) = (p(c[0]), p(c[1]), p(c[2]), p(c[3]))
        let wall = CIImage(color: CIColor(red: 0.42, green: 0.46, blue: 0.5)).cropped(to: whole)
        let light = CIFilter.linearGradient()
        (light.point0, light.point1) = (CGPoint(x: 0, y: size.height), CGPoint(x: size.width, y: 0))
        (light.color0, light.color1) = (CIColor(red: 0.92, green: 0.9, blue: 0.86), CIColor(red: 0.55, green: 0.55, blue: 0.56))
        let lit = CIFilter.multiplyCompositing()
        (lit.inputImage, lit.backgroundImage) = (light.outputImage!.cropped(to: whole), f.outputImage!.composited(over: wall).cropped(to: whole))
        return CIContext().createCGImage(lit.outputImage!, from: whole, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)!
    }

    static func sample(_ pixels: CVPixelBuffer, at t: CMTime) -> CMSampleBuffer {
        var format: CMVideoFormatDescription?, out: CMSampleBuffer?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: pixels, formatDescriptionOut: &format)
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: t, decodeTimeStamp: .invalid)
        CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: pixels, formatDescription: format!, sampleTiming: &timing, sampleBufferOut: &out)
        return out!
    }
}
