import Foundation

/// Where a call happens, and how a guest gets in.
package struct CallPlace: Codable, Equatable {
    /// The call server: LiveKit Cloud's `wss://…`, or `ws://127.0.0.1:7880` on this Mac for trying.
    package var server: String
    /// Its API key. The secret is kept in the Keychain.
    package var key: String
    /// Your own guest page's site, for short links: `https://….vercel.app`. Empty: long links to the page everyone can use.
    package var site: String

    package init(server: String, key: String, site: String = "") {
        self.server = server
        self.key = key
        self.site = site
    }

    /// `livekit-server --dev` on this Mac. Only a guest on this same Mac can join it.
    package static let thisMac = CallPlace(server: "ws://127.0.0.1:7880", key: "devkey")
    package static let thisMacSecret = "secret"

    package var isThisMac: Bool { Self.isLocal(server) }

    /// What is wrong with it, in a few words. nil: it can be used.
    package var problem: String? {
        guard Self.serverAllowed(server) else { return "The call server's address starts with wss://" }
        guard !key.trimmingCharacters(in: .whitespaces).isEmpty else { return "The call server needs its API key" }
        guard site.isEmpty || Self.siteAllowed(site) else { return "The guest page's address starts with https://" }
        return nil
    }

    /// Only `wss://`, or `ws://` to this same Mac. The guest page takes nothing else either.
    package static func serverAllowed(_ url: String) -> Bool {
        guard let u = URLComponents(string: url), let host = u.host, !host.isEmpty else { return false }
        return u.scheme == "wss" || (u.scheme == "ws" && isLocal(url))
    }

    /// `https://`, or `http://` to this same Mac.
    package static func siteAllowed(_ url: String) -> Bool {
        guard let u = URLComponents(string: url), let host = u.host, !host.isEmpty, u.query == nil, u.fragment == nil else { return false }
        return u.scheme == "https" || (u.scheme == "http" && isLocal(url))
    }

    static func isLocal(_ url: String) -> Bool {
        let host = URLComponents(string: url)?.host
        return host == "127.0.0.1" || host == "localhost"
    }
}

/// A guest's link.
package enum CallLink {
    /// The guest page anyone who runs OpenCam can use. It is only the page: the pass is after the `#`, which a browser never sends.
    package static let publicPage = "https://opencam-studio.vercel.app/j/index.html"

    /// `https://<site>/j/<code>`: short, and it says nothing about the call until the site checks it.
    package static func short(site: String, code: String) -> String {
        var base = site.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        return base + "/j/" + code
    }

    /// `<page>#v=1&u=<server>&t=<token>&h=<name>`: what follows `#` never reaches a server. For whoever has no guest page of their own.
    /// Written as the page's `inviteFragment` writes it.
    /// `check`: the link is for one email, and the page asks for it (`GuestEmail.check`).
    package static func long(page: String, server: String, token: String, host: String, check: String? = nil) -> String {
        let name = shortName(host)
        var pairs = [("v", check == nil ? "1" : "2"), ("u", server), ("t", token)]
        if !name.isEmpty { pairs.append(("h", name)) }
        if let check { pairs.append(("c", check)) }
        return make(page, pairs)
    }

    /// A stream's link: the guest page then says "stream" where it says "call". Only a word. A page from before ignores it.
    /// A long link already has a `#`, so the mark is one more thing after it.
    package static func stream(_ link: String) -> String { link + (link.contains("#") ? "&w=stream" : "#stream") }

    package static func isStream(_ link: String) -> Bool { link.hasSuffix("#stream") || link.hasSuffix("&w=stream") }

    static func shortName(_ host: String) -> String { String(String.UnicodeScalarView(host.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.prefix(40))) }

    static func make(_ page: String, _ pairs: [(String, String)]) -> String {
        let fragment = pairs.map { formEncode($0.0) + "=" + formEncode($0.1) }.joined(separator: "&")
        return String(page.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)[0]) + "#" + fragment
    }

    /// application/x-www-form-urlencoded, as URLSearchParams writes it: letters, digits and `*-._` stay, a space is `+`.
    static func formEncode(_ text: String) -> String {
        var out = ""
        for byte in text.utf8 {
            switch byte {
            case 0x2A, 0x2D, 0x2E, 0x5F, 0x30...0x39, 0x41...0x5A, 0x61...0x7A: out.append(Character(Unicode.Scalar(byte)))
            case 0x20: out.append("+")
            default: out += String(format: "%%%02X", byte)
            }
        }
        return out
    }
}
