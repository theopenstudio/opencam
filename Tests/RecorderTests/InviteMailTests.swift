import Call
import CryptoKit
import Foundation
@testable import Recorder
import XCTest

/// The ask to your guest page's site to mail an invite, and what its answers mean. Nothing goes out.
final class InviteMailTests: XCTestCase {
    private let place = CallPlace(server: "wss://calls.example.com", key: "APIkey", site: "https://guests.example.com/")
    private let now = Date(timeIntervalSince1970: 1_790_000_000)

    private func link(host: String = "Sam", stream: Bool = false) throws -> (link: String, code: String) {
        let code = try RoomLink.Code(room: "oc-00112233445566ff", link: "AQIDBAUG", expires: 1_790_086_400, host: host).code(secret: "hush")
        let link = CallLink.short(site: place.site, code: code)
        return (stream ? CallLink.stream(link) : link, code)
    }

    private func said(_ request: URLRequest) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
    }

    func testTheAskHasTheCodeAndTheAddressesAndNoSecret() throws {
        let (link, code) = try link(stream: true)
        let request = try XCTUnwrap(InviteMail.request(link: link, to: ["a@example.com", "b@example.com"], reply: " Me@Example.com ", place: place, secret: "hush", now: now))
        XCTAssertEqual(request.url?.absoluteString, "https://guests.example.com/api/invite")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
        let body = try said(request)
        XCTAssertEqual(body.keys.sorted(), ["c", "reply", "to", "w"])
        XCTAssertEqual(body["c"] as? String, code)
        XCTAssertEqual(body["to"] as? [String], ["a@example.com", "b@example.com"])
        XCTAssertEqual(body["reply"] as? String, "me@example.com")
        XCTAssertEqual(body["w"] as? String, "stream")
        XCTAssertFalse(String(decoding: try XCTUnwrap(request.httpBody), as: UTF8.self).contains("hush"))
        XCTAssertFalse(String(describing: request.allHTTPHeaderFields).contains("hush"))
    }

    /// What the site checks: signed with the secret, for this and nothing else, for exactly this body, and not for long.
    func testThePassIsSignedForThisBodyOnly() throws {
        let request = try XCTUnwrap(InviteMail.request(link: try link().link, to: ["a@example.com"], reply: "", place: place, secret: "hush", now: now))
        let token = try XCTUnwrap(request.value(forHTTPHeaderField: "Authorization")?.dropFirst("Bearer ".count))
        let parts = token.split(separator: ".").map(String.init)
        XCTAssertEqual(parts.count, 3)
        XCTAssertTrue(CallToken.isSigned(String(token), secret: "hush"))
        XCTAssertFalse(CallToken.isSigned(String(token), secret: "other"))
        var base64 = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        let claims = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(Data(base64Encoded: base64))) as? [String: Any])
        XCTAssertEqual(claims.keys.sorted(), ["body", "exp", "iss", "oc"])
        XCTAssertEqual(claims["iss"] as? String, "APIkey")
        XCTAssertEqual(claims["oc"] as? String, "opencam invite mail")
        XCTAssertEqual(claims["exp"] as? Int, 1_790_000_120)
        XCTAssertEqual(claims["body"] as? String, SHA256.hash(data: try XCTUnwrap(request.httpBody)).map { String(format: "%02x", $0) }.joined())
    }

    func testOnlyALinkOnYourOwnSiteCanGoThatWay() throws {
        let (link, code) = try link()
        func ask(_ link: String, _ place: CallPlace, _ secret: String = "hush") -> URLRequest? {
            InviteMail.request(link: link, to: ["a@example.com"], reply: "not one", place: place, secret: secret, now: now)
        }
        XCTAssertNil(try said(XCTUnwrap(ask(link, place)))["reply"], "A bad reply address is left out")
        XCTAssertNil(try said(XCTUnwrap(ask(link, place)))["w"], "A room's link says nothing")
        XCTAssertNil(ask(link, CallPlace(server: place.server, key: place.key)), "No guest page of your own")
        XCTAssertNil(ask("https://other.example.com/j/\(code)", place))
        XCTAssertNil(ask(CallLink.publicPage + "#v=3", place))
        XCTAssertNil(ask(link, place, "another secret"), "Not a link of ours")
    }

    func testWhatTheAnswersMean() {
        func read(_ json: String, _ status: Int) -> InviteMail.Outcome { InviteMail.read(Data(json.utf8), status: status) }
        XCTAssertEqual(read(#"{"sent":2}"#, 200), .answered(sent: 2, failed: [], unsure: []))
        XCTAssertEqual(read(#"{"sent":1,"failed":["b@example.com"],"unsure":["c@example.com"]}"#, 200), .answered(sent: 1, failed: ["b@example.com"], unsure: ["c@example.com"]))
        XCTAssertEqual(read(#"{"problem":"failed","unsure":["a@example.com"]}"#, 502), .answered(sent: 0, failed: [], unsure: ["a@example.com"]))
        XCTAssertEqual(read(#"{"problem":"setup"}"#, 503), .notSent(.setup))
        XCTAssertEqual(read(#"{"problem":"refused"}"#, 401), .notSent(.refused))
        XCTAssertEqual(read("<html>Not found</html>", 404), .notSent(.setup), "A site without the function")
        XCTAssertEqual(read("", 405), .notSent(.setup))
        XCTAssertEqual(read("Gateway timeout", 504), .unclear)
        XCTAssertEqual(read("<html></html>", 200), .unclear)
        XCTAssertEqual(InviteMail.read(URLError(.cannotFindHost)), .notSent(.unreachable))
        XCTAssertEqual(InviteMail.read(URLError(.notConnectedToInternet)), .notSent(.unreachable))
        XCTAssertEqual(InviteMail.read(URLError(.timedOut)), .unclear)
        XCTAssertEqual(InviteMail.read(URLError(.networkConnectionLost)), .unclear)
    }

    /// Nothing that may have gone is ever mailed a second time by itself.
    func testWhatComesNext() {
        let people = ["a@example.com", "b@example.com"]
        func next(_ outcome: InviteMail.Outcome) -> InviteNext { InviteNext(outcome, people: people) }
        XCTAssertEqual(next(.answered(sent: 2, failed: [], unsure: [])), .sent)
        XCTAssertEqual(next(.answered(sent: 1, failed: ["b@example.com"], unsure: [])), .missed(["b@example.com"]))
        XCTAssertEqual(next(.answered(sent: 0, failed: people, unsure: [])), .mailApp("The mail couldn't be sent, so your mail app has it ready."))
        XCTAssertEqual(next(.answered(sent: 1, failed: [], unsure: ["b@example.com"])), .unsure(["b@example.com"]))
        XCTAssertEqual(next(.unclear), .unsure(people))
        XCTAssertEqual(next(.notSent(.setup)), .mailApp("Your site isn't set up to send mail yet, so your mail app has it ready."))
        XCTAssertEqual(next(.notSent(.unreachable)), .mailApp("Your site couldn't be reached, so your mail app has it ready."))
    }
}
