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

    // MARK: A room's own link

    /// Whoever comes with a long link is this until OpenCam gives them a name of their own. Never let in, and never in the call.
    package static let anybody = "guest-door"

    /// A guest who came by a room's own link: `guest-` and 12 letters, 9 random bytes. OpenCam or the site makes it, never their page.
    package static func newVisitor() -> String { "guest-" + Base64URL.encode(random(9)) }

    package static func isVisitor(_ s: String) -> Bool { s.hasPrefix("guest-") && s.utf8.count == 18 && Base64URL.decode(String(s.dropFirst(6)))?.count == 9 }

    package static func newLink() -> String { Base64URL.encode(random(6)) }

    static func linkBytes(_ link: String) -> [UInt8]? { Base64URL.decode(link).flatMap { $0.count == 6 ? Array($0) : nil } }

    /// The waiting room of a link: a room of its own on the call server.
    package static func door(_ room: String, _ link: String) -> String { room + "-" + link }

    package static func isDoor(_ s: String) -> Bool {
        s.utf8.count == 28 && isRoom(String(s.prefix(19))) && s.dropFirst(19).first == "-" && linkBytes(String(s.dropFirst(20))) != nil
    }

    /// The most letters of a guest's name.
    package static let nameMost = 40

    /// What a guest calls themselves, safe to show: one line, nothing invisible, nothing that turns the writing around. Empty: nothing is left to see.
    package static func clean(_ name: String) -> String {
        var out = String.UnicodeScalarView(), marks = 0, seen = false
        // Far more than is ever kept, so a very long one costs nothing.
        for u in name.unicodeScalars.prefix(1_000) {
            let p = u.properties
            if p.isWhitespace || u.value == 0x2800 || [.control, .lineSeparator, .paragraphSeparator].contains(p.generalCategory) {
                if out.last != " " { out.append(" ") }
                marks = 0
                continue
            }
            // Two joiners and the emoji mark are part of real words and pictures.
            let joins = [0x200C, 0x200D, 0xFE0F].contains(u.value)
            guard joins || !(p.isDefaultIgnorableCodePoint || [.format, .surrogate, .privateUse, .unassigned].contains(p.generalCategory)) else { continue }
            let mark = joins || [.nonspacingMark, .enclosingMark].contains(p.generalCategory)
            // A pile of marks on one letter would cover the rows around it.
            marks = mark ? marks + 1 : 0
            guard marks <= 3 else { continue }
            if !mark { seen = true }
            out.append(u)
        }
        guard seen else { return "" }
        let words = String(out).trimmingCharacters(in: .whitespaces)
        return String(String.UnicodeScalarView(words.unicodeScalars.prefix(nameMost))).trimmingCharacters(in: .whitespaces)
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
