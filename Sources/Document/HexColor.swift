import Foundation

/// A color as it is saved: `#RRGGBB`, in sRGB.
package enum HexColor {
    /// nil: not six hex digits, with or without the #.
    package static func read(_ text: String?) -> Int? {
        guard var t = text else { return nil }
        if t.hasPrefix("#") { t.removeFirst() }
        guard t.utf8.count == 6, t.allSatisfy(\.isHexDigit) else { return nil }
        return Int(t, radix: 16)
    }

    package static func write(_ rgb: Int) -> String { String(format: "#%06X", rgb & 0xFFFFFF) }

    /// Each from 0 to 1. Colors outside sRGB get the nearest one in it.
    package static func write(red: Double, green: Double, blue: Double) -> String {
        func part(_ x: Double) -> Int { Int((min(max(x, 0), 1) * 255).rounded()) }
        return write(part(red) << 16 | part(green) << 8 | part(blue))
    }
}
