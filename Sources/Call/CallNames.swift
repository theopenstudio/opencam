import Foundation

/// The names in a call. OpenCam makes folders from guests and takes, so anything else is refused.
/// The same rules as `Web/src/core/protocol.ts` and `Web/src/server/invite.ts`.
package enum CallNames {
    /// The host page joins as this, and guest pages only take orders from it.
    package static let host = "host"

    /// `oc-` and 16 hex digits, one room per call.
    package static func newRoom() -> String { "oc-" + random(8).map { String(format: "%02x", $0) }.joined() }

    /// `guest-` and 8 letters: 6 random bytes, as a short link carries them. New for each link.
    package static func newGuest() -> String { "guest-" + Base64URL.encode(random(6)) }

    package static func isRoom(_ s: String) -> Bool {
        s.hasPrefix("oc-") && s.utf8.count == 19 && s.utf8.dropFirst(3).allSatisfy { ($0 >= 48 && $0 <= 57) || ($0 >= 97 && $0 <= 102) }
    }

    /// Any guest the host page counts: `guest-` and 1 to 40 letters, digits, `-` or `_`.
    package static func isGuest(_ s: String) -> Bool {
        guard s.hasPrefix("guest-") else { return false }
        let rest = s.utf8.dropFirst(6)
        return (1...40).contains(rest.count) && rest.allSatisfy(Base64URL.isLetter)
    }

    /// A guest a short link can carry: `guest-` and exactly 6 bytes as base64url.
    package static func isShortGuest(_ s: String) -> Bool {
        guard isGuest(s) else { return false }
        return Base64URL.decode(String(s.dropFirst(6)))?.count == 6
    }

    /// A take, as the call names it: its file name without the extension.
    package static func isTake(_ s: String) -> Bool {
        (1...120).contains(s.utf8.count) && s != "." && s != ".." && s.utf8.allSatisfy { Base64URL.isLetter($0) || $0 == 46 }
    }

    static func random(_ n: Int) -> [UInt8] {
        var g = SystemRandomNumberGenerator()
        return (0..<n).map { _ in UInt8.random(in: 0...255, using: &g) }
    }
}
