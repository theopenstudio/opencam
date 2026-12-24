import CoreImage
import Document

extension Blur {
    static func draw(_ blurs: [Blur], at t: Double, on picture: CIImage, size: CGSize) -> CIImage {
        draw(blurs.map { ($0, nil) }, at: t, on: picture, size: size)
    }

    /// `parts`: where what a mask covers is now. nil: where the mask is.
    static func draw(_ masks: [(blur: Blur, parts: [MaskPart]?)], at t: Double, on picture: CIImage, size: CGSize) -> CIImage {
        masks.filter { $0.blur.covers(t) }.reduce(picture) { picture, m in
            guard let parts = m.parts else { return m.blur.draw(m.blur.path(at: t, in: size), on: picture, size: size) }
            var whole = CGAffineTransform(scaleX: size.width, y: size.height)
            return parts.reduce(picture) { p, part in part.path.copy(using: &whole).map { m.blur.draw($0, grown: part.grown, on: p, size: size) } ?? p }
        }
    }

    private func draw(_ path: CGPath, grown more: Double = 1, on picture: CIImage, size: CGSize) -> CIImage {
        let whole = CGRect(origin: .zero, size: size), short = min(size.width, size.height)
        let soft = feather * short * 0.04
        guard var mask = mask(path, size: size, around: soft * 4) else { return picture }
        if soft > 0.5 {
            // The soft edge is outside the shape. Inside, everything stays hidden.
            let edge = mask.applyingGaussianBlur(sigma: soft).applyingFilter("CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: 2)])
                .applyingFilter("CIColorClamp")
            mask = mask.composited(over: edge)
        }
        let all = picture.clampedToExtent(), k = more * (grown ?? 1)
        // What is bigger than it was needs more. Half the picture hides everything.
        func much(_ share: Double) -> CGFloat { k > 1 ? short * min(share * k, 0.5) : short * share }
        let hidden = pixels
            ? all.applyingFilter("CIPixellate", parameters: [kCIInputCenterKey: CIVector(x: 0, y: 0), kCIInputScaleKey: much(0.015 + 0.06 * strength)])
            : all.applyingGaussianBlur(sigma: much(0.012 + 0.05 * strength))
        return hidden.cropped(to: whole).applyingFilter("CIBlendWithAlphaMask", parameters: [
            kCIInputBackgroundImageKey: picture, kCIInputMaskImageKey: mask,
        ]).cropped(to: whole)
    }

    /// White where it hides, clear elsewhere.
    private func mask(_ path: CGPath, size: CGSize, around: CGFloat) -> CIImage? {
        var flip = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: size.height)
        guard let path = path.copy(using: &flip) else { return nil }
        let area = path.boundingBox.intersection(CGRect(origin: .zero, size: size).insetBy(dx: -around, dy: -around)).integral
        guard !area.isNull, area.width >= 1, area.height >= 1 else { return nil }
        let k = min(1, 1024 / max(area.width, area.height))
        let w = Int((area.width * k).rounded(.up)), h = Int((area.height * k).rounded(.up))
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.scaleBy(x: CGFloat(w) / area.width, y: CGFloat(h) / area.height)
        c.translateBy(x: -area.minX, y: -area.minY)
        c.addPath(path)
        c.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        c.fillPath()
        guard let image = c.makeImage() else { return nil }
        return CIImage(cgImage: image).transformed(by: CGAffineTransform(scaleX: area.width / CGFloat(w), y: area.height / CGFloat(h))
            .concatenating(CGAffineTransform(translationX: area.minX, y: area.minY)))
    }
}
