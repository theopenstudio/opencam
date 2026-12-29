import CryptoKit
import Foundation

/// An invite your guest page's site mails for you, at `<site>/api/invite` (`Web/src/server/invite-mail.ts`, README there).
/// The site makes the mail and its link itself. It gets the link's code, the addresses, and a pass signed with the API secret
/// that is good for this body only, for two minutes. The secret never leaves this Mac in it.
package enum InviteMail {
    package static let purpose = "opencam invite mail"
    package static let passLasts: TimeInterval = 120
    /// The most addresses in one ask.
    package static let most = 10
    /// The site gives up on Resend well before this.
    package static let waits: TimeInterval = 25

    /// The ask for this link. nil: the link isn't a short one on your own site, so the site can't mail it.
    /// `turns` goes with `people`, one each: which time round they are on the room's list, for the code in their mail.
    package static func request(link: String, to people: [String], turns: [Int] = [], reply: String, place: CallPlace, secret: String, now: Date = Date()) -> URLRequest? {
        guard !place.site.isEmpty, CallPlace.siteAllowed(place.site) else { return nil }
        let start = CallLink.short(site: place.site, code: "")
        guard link.hasPrefix(start), let url = URL(string: String(start.dropLast(3)) + "/api/invite") else { return nil }
        let code = String(link.dropFirst(start.count).prefix { $0 != "#" })
        guard RoomLink.Code(code: code, secret: secret) != nil else { return nil }
        var said: [String: Any] = ["c": code, "to": people]
        if let reply = GuestEmail.clean(reply) { said["reply"] = reply }
        if turns.count == people.count { said["n"] = turns }
        guard let body = try? JSONSerialization.data(withJSONObject: said, options: [.sortedKeys, .withoutEscapingSlashes]) else { return nil }
        var request = URLRequest(url: url, timeoutInterval: waits)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue("Bearer " + pass(body, key: place.key, secret: secret, now: now), forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return request
    }

    struct Claims: Encodable {
        var iss: String, oc: String, body: String
        var exp: Int
    }

    static func pass(_ body: Data, key: String, secret: String, now: Date) -> String {
        let hash = SHA256.hash(data: body).map { String(format: "%02x", $0) }.joined()
        return CallToken.sign(Claims(iss: key, oc: purpose, body: hash, exp: Int(now.timeIntervalSince1970 + passLasts)), secret: secret)
    }

    /// Why nothing was sent.
    package enum Problem: String, Equatable {
        case setup, link, expired, busy, refused, failed
        /// Nothing got to the site.
        case unreachable
    }

    package enum Outcome: Equatable {
        /// `failed` didn't go. `unsure` may have gone.
        case answered(sent: Int, failed: [String], unsure: [String])
        /// None went.
        case notSent(Problem)
        /// No clear answer: any of them may have gone.
        case unclear
    }

    package static func read(_ data: Data, status: Int) -> Outcome {
        struct Reply: Decodable { var sent: Int?, problem: String?, failed: [String]?, unsure: [String]? }
        let reply = try? JSONDecoder().decode(Reply.self, from: data)
        let failed = reply?.failed ?? [], unsure = reply?.unsure ?? []
        if status == 200, let sent = reply?.sent { return .answered(sent: sent, failed: failed, unsure: unsure) }
        if !unsure.isEmpty { return .answered(sent: 0, failed: failed, unsure: unsure) }
        if let problem = reply?.problem { return .notSent(Problem(rawValue: problem) ?? .failed) }
        // Not an answer of ours. A page that isn't there, or won't take it, sent nothing.
        return (400..<500).contains(status) ? .notSent(.setup) : .unclear
    }

    /// No answer at all.
    package static func read(_ error: Error) -> Outcome {
        switch (error as? URLError)?.code {
        case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .notConnectedToInternet, .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate:
            .notSent(.unreachable)
        // A timeout or a lost connection: the site may have had it.
        default: .unclear
        }
    }
}
