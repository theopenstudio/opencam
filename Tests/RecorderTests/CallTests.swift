import CryptoKit
import Foundation
import SwiftUI
import XCTest
@testable import Recorder
@testable import Call
@testable import Capture
@testable import Document

/// The guest link's Mac side, without a call: links, tokens, what the host page says, the guest's pieces on disk, and lining them up.
/// The same examples as `Web/test/unit`, so OpenCam and the site make the same bytes.
final class CallTests: XCTestCase {
    private let ariel = InviteCode(room: "oc-0123456789abcdef", guest: "guest-AbCd-_12", expires: 1_800_000_000, host: "Ariel")

    // MARK: Short links

    func testCodeIsTheSameAsTheSitesForTheSameInput() throws {
        XCTAssertEqual(InviteCode.key("secret").withUnsafeBytes { Data($0) }.map { String(format: "%02x", $0) }.joined(),
                       "33895d38f08c72b076af979c69d87fc2e4cee592fb678c789178bdc67a19d108")
        XCTAssertEqual(try ariel.code(secret: "secret"), "AQEjRWeJq83vAbCd-_12a0nSAAVBcmllbMJyYh42-9ZSCU_x_A")
        var nameless = ariel
        nameless.host = ""
        XCTAssertEqual(try nameless.code(secret: "secret"), "AQEjRWeJq83vAbCd-_12a0nSAABb0FiCT1KV0P-jvhM")
    }

    func testCodeReadsBackAsWhatMadeIt() throws {
        XCTAssertEqual(InviteCode(code: try ariel.code(secret: "secret"), secret: "secret"), ariel)
        let other = InviteCode(room: "oc-ffffffffffffffff", guest: "guest-________", expires: .max, host: "Zoë")
        XCTAssertEqual(InviteCode(code: try other.code(secret: "s3"), secret: "s3"), other)
        let made = InviteCode(room: CallNames.newRoom(), guest: CallNames.newGuest(), expires: 1, host: "")
        XCTAssertEqual(InviteCode(code: try made.code(secret: "k"), secret: "k"), made)
    }

    func testOnlyTheRightSecretReadsACode() throws {
        XCTAssertNil(InviteCode(code: try ariel.code(secret: "secret"), secret: "another"))
    }

    func testACodeChangedAnywhereIsRefused() throws {
        let code = Array(try ariel.code(secret: "secret"))
        for i in code.indices {
            var changed = code
            changed[i] = code[i] == "A" ? "B" : "A"
            XCTAssertNil(InviteCode(code: String(changed), secret: "secret"), "changed at \(i)")
        }
        XCTAssertNil(InviteCode(code: String(code.dropLast()), secret: "secret"))
        XCTAssertNil(InviteCode(code: String(code) + "A", secret: "secret"))
    }

    func testThingsThatAreNotCodesAreRefused() {
        for bad in ["", "short", String(repeating: "!", count: 30), String(repeating: "A", count: 201), String(repeating: "AAAA", count: 10)] {
            XCTAssertNil(InviteCode(code: bad, secret: "secret"), bad)
        }
    }

    func testTheHostNameIsCutTo40BytesBetweenLetters() throws {
        XCTAssertEqual(InviteCode.nameBytes("  Ariel  "), Array("Ariel".utf8))
        XCTAssertEqual(InviteCode.nameBytes(String(repeating: "a", count: 50)).count, 40)
        let cut = InviteCode.nameBytes(String(repeating: "😀", count: 11))
        XCTAssertEqual(cut.count, 40)
        XCTAssertEqual(String(decoding: cut, as: UTF8.self), String(repeating: "😀", count: 10))
        var long = ariel
        long.host = String(repeating: "é", count: 30)
        XCTAssertEqual(InviteCode(code: try long.code(secret: "k"), secret: "k")?.host, String(repeating: "é", count: 20))
    }

    func testOnlyRealRoomsAndGuestsGoInACode() {
        for room in ["oc-test", "oc-0123456789ABCDEF", "0123456789abcdef", "oc-0123456789abcdef0"] {
            var bad = ariel
            bad.room = room
            XCTAssertThrowsError(try bad.code(secret: "k"), room)
        }
        for guest in ["guest-1", "host", "guest-AbCd-_123", "guest-AbCd-_1=", "guest-AbCd+/12"] {
            var bad = ariel
            bad.guest = guest
            XCTAssertThrowsError(try bad.code(secret: "k"), guest)
        }
    }

    // MARK: Names

    func testNewRoomsAndGuestsAreWhatTheCallTakes() {
        for _ in 0..<50 {
            let room = CallNames.newRoom(), guest = CallNames.newGuest()
            XCTAssertTrue(CallNames.isRoom(room), room)
            XCTAssertTrue(CallNames.isShortGuest(guest), guest)
            XCTAssertTrue(CallNames.isGuest(guest), guest)
        }
        XCTAssertNotEqual(CallNames.newRoom(), CallNames.newRoom())
    }

    func testOnlyNamesThatCanBeFilesPass() {
        XCTAssertTrue(CallNames.isTake("REC_20261217_100405"))
        XCTAssertTrue(CallNames.isTake("REC_20261217_100405_2"))
        for bad in ["", ".", "..", "a b", "a/b", "../x", String(repeating: "a", count: 121), "é"] { XCTAssertFalse(CallNames.isTake(bad), bad) }
        XCTAssertTrue(CallNames.isGuest("guest-a"))
        for bad in ["guest-", "host", "guest-a/b", "guest-..", "Guest-abc", "guest-" + String(repeating: "a", count: 41)] { XCTAssertFalse(CallNames.isGuest(bad), bad) }
    }

    // MARK: Tokens

    func testTokensAreSignedTheWayLiveKitChecksThem() {
        // The example in the guest link's plan: HMAC-SHA256 with the secret `secret`.
        let data = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiJob3N0In0"
        let mac = Data(HMAC<SHA256>.authenticationCode(for: Data(data.utf8), using: SymmetricKey(data: Data("secret".utf8))))
        XCTAssertEqual(Base64URL.encode(mac), "j3Rs1fffip4upFtNU1STYoeER21v2SIfzBbdiA-kYgY")

        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let host = CallToken.host(key: "devkey", secret: "secret", room: "oc-0123456789abcdef", name: "Ariel", now: now)
        XCTAssertTrue(host.hasPrefix(Base64URL.encode(Data(#"{"alg":"HS256","typ":"JWT"}"#.utf8)) + "."))
        XCTAssertTrue(CallToken.isSigned(host, secret: "secret"))
        XCTAssertFalse(CallToken.isSigned(host, secret: "Secret"))
        XCTAssertEqual(CallToken.read(host), .init(identity: "host", room: "oc-0123456789abcdef", name: "Ariel", expires: now.addingTimeInterval(6 * 3600)))
        let body = try! JSONSerialization.jsonObject(with: Base64URL.decode(String(host.split(separator: ".")[1]))!) as! [String: Any]
        XCTAssertEqual(body["iss"] as? String, "devkey")
        XCTAssertEqual(body["nbf"] as? Int, 1_800_000_000 - 10)
        let video = body["video"] as! [String: Any]
        XCTAssertEqual(video["roomJoin"] as? Bool, true)
        XCTAssertEqual(video["canPublishData"] as? Bool, true)
        XCTAssertNil(video["canUpdateOwnMetadata"])

        let guest = CallToken.guest(key: "k", secret: "s", room: "oc-0123456789abcdef", identity: "guest-AbCd-_12", now: now)
        XCTAssertTrue(CallToken.isSigned(guest, secret: "s"))
        XCTAssertEqual(CallToken.read(guest), .init(identity: "guest-AbCd-_12", room: "oc-0123456789abcdef", name: nil, expires: now.addingTimeInterval(14 * 86_400)))
        let gv = (try! JSONSerialization.jsonObject(with: Base64URL.decode(String(guest.split(separator: ".")[1]))!) as! [String: Any])["video"] as! [String: Any]
        XCTAssertEqual(gv["canUpdateOwnMetadata"] as? Bool, true)
        XCTAssertEqual(gv["canPublishSources"] as? [String], ["camera", "microphone"])
        XCTAssertNil(CallToken.read("not.a.token"))
    }

    func testBase64URLHasOneWayToWriteEachThing() {
        XCTAssertEqual(Base64URL.encode(Data([0xfb, 0xff])), "-_8")
        XCTAssertEqual(Base64URL.decode("-_8"), Data([0xfb, 0xff]))
        for bad in ["-_9", "+/8", "-_8=", "A", "AB C"] { XCTAssertNil(Base64URL.decode(bad), bad) }
        XCTAssertEqual(Base64URL.decode(""), Data())
    }

    // MARK: Links

    func testLongLinksAreWrittenAsThePageWritesThem() {
        XCTAssertEqual(CallLink.long(page: "http://127.0.0.1:9000/", server: "wss://opencam-test.livekit.cloud", token: "aaa.bbb.ccc", host: " Ariel & Zoë +1 "),
                       "http://127.0.0.1:9000/#v=1&u=wss%3A%2F%2Fopencam-test.livekit.cloud&t=aaa.bbb.ccc&h=Ariel+%26+Zo%C3%AB+%2B1")
        XCTAssertEqual(CallLink.long(page: "http://127.0.0.1:9000/#old", server: "ws://127.0.0.1:7880", token: "x.y.z", host: ""),
                       "http://127.0.0.1:9000/#v=1&u=ws%3A%2F%2F127.0.0.1%3A7880&t=x.y.z")
        XCTAssertEqual(CallLink.short(site: "https://opencam-studio.vercel.app//", code: "abc"), "https://opencam-studio.vercel.app/j/abc")
    }

    /// What a guest writes to everyone goes on to the others, and what is only for you goes nowhere.
    @MainActor func testChatGoesWhereItShould() throws {
        let chat = ChatModel()
        var sent: [FromApp] = []
        chat.send = { sent.append($0) }
        chat.got("Hello", from: "guest-a", name: "Sam", only: false)
        chat.got("Just you", from: "guest-a", name: "Sam", only: true)
        XCTAssertEqual(sent, [.chat(to: nil, but: "guest-a", name: "Sam", text: "Hello")])
        XCTAssertEqual(chat.unread, 2)
        chat.isShown = true
        XCTAssertEqual(chat.unread, 0)
        XCTAssertTrue(chat.say(" Hi\u{202E} ", to: "guest-b", as: "Ariel"))
        XCTAssertFalse(chat.say(" \n ", as: "Ariel"))
        XCTAssertEqual(sent.last, .chat(to: "guest-b", but: nil, name: "Ariel", text: "Hi"))
        XCTAssertEqual(chat.lines.map(\.only), [false, true, true])
        // From the page: it is checked again, and private unless it says everyone.
        func read(_ s: String) -> ToApp? { ToApp.read(json: Data(s.utf8)) }
        XCTAssertEqual(read(#"{"type":"chat","guest":"guest-a","to":"all","text":"Hi"}"#), .chat(guest: "guest-a", text: "Hi", only: false))
        XCTAssertEqual(read(#"{"type":"chat","guest":"guest-a","text":"Hi"}"#), .chat(guest: "guest-a", text: "Hi", only: true))
        XCTAssertNil(read(#"{"type":"chat","guest":"host","to":"all","text":"Hi"}"#))
        XCTAssertNil(read(#"{"type":"chat","guest":"guest-a","to":"all","text":"  "}"#))
    }

    /// The mail has the whole link and address, also with signs a web address uses itself.
    @MainActor func testMailHasTheLink() throws {
        let link = "https://a.example/j/index.html#t=a+b&h=Sam%20B", url = try XCTUnwrap(CallModel.mail(link, to: "sam+b@example.com", host: "Ariel"))
        let parts = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(parts.scheme, "mailto")
        XCTAssertEqual(parts.path, "sam+b@example.com")
        XCTAssertTrue(try XCTUnwrap(parts.queryItems?.first { $0.name == "body" }?.value).contains("\n\(link)\n"))
        XCTAssertFalse(url.absoluteString.contains("+"), "Some mail apps read it as a space")
        // Several people don't see each other's address.
        let all = try XCTUnwrap(URLComponents(url: XCTUnwrap(CallModel.mail(link, to: ["sam@example.com", "kim@example.com"], host: "Ariel")), resolvingAgainstBaseURL: false))
        XCTAssertEqual(all.path, "")
        XCTAssertEqual(all.queryItems?.first { $0.name == "bcc" }?.value, "sam@example.com,kim@example.com")
        XCTAssertTrue(try XCTUnwrap(all.queryItems?.first { $0.name == "body" }?.value).contains("\n\(link)\n"))
    }

    func testLevelsAreChecked() {
        XCTAssertEqual(ToApp.read(json: Data(#"{"type":"levels","levels":{"guest-a":0.5,"guest-b":7,"host":1}}"#.utf8)), .levels(["guest-a": 0.5, "guest-b": 1]))
    }

    /// Saved with the take, then one picture layer each, in place and in time. The recording isn't touched, and a second go adds nothing.
    @MainActor func testReactionsBecomeLayers() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("react-" + UUID().uuidString).resolvingSymlinksInPath()
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let movie = root.appendingPathComponent("a.mov")
        try Data([1, 2, 3]).write(to: movie)
        let info = TakeSession.Info(startedAt: Date(timeIntervalSince1970: 0), movieFile: "a.mov", wavFile: "a.wav", width: 1920, height: 1080, fps: 30, codec: "hevc", droppedFrames: 0, camera: "C", mic: "M", sampleRate: 48000)
        let s = TakeSession(info: info, script: nil)
        XCTAssertFalse(String(decoding: try s.take(at: 9).jsonData(), as: UTF8.self).contains("reactions"))
        s.react("👍", from: nil, at: 1)
        s.react("🎉", from: "Sam", at: 8)
        s.react("<b>", from: "Sam", at: 3)
        let take = try JSONDecoder().decode(Take.self, from: s.take(at: 9).jsonData())
        XCTAssertEqual(take.reactions, [.init(at: 1, emoji: "👍"), .init(at: 8, emoji: "🎉", from: "Sam")])
        for _ in 0..<2 { try ReactionModel.attach(to: movie, take) }
        let layers = try XCTUnwrap(Edit.load(for: movie).timeline?.layers)
        XCTAssertEqual(layers.map(\.label), ["👍", "🎉 Sam"])
        XCTAssertEqual(layers.map(\.kind), [.picture, .picture])
        XCTAssertEqual(layers.map(\.start), [1, 8])
        XCTAssertEqual(layers.map(\.end), [3.5, 9], "It ends with the take")
        for l in layers {
            let file = try XCTUnwrap(Layer.find(XCTUnwrap(l.asset), near: movie)), rep = try XCTUnwrap(NSBitmapImageRep(data: Data(contentsOf: file)))
            XCTAssertEqual(rep.colorAt(x: 2, y: 2)?.alphaComponent ?? 1, 0, accuracy: 0.01, "See-through around it")
            XCTAssertGreaterThan(rep.colorAt(x: 256, y: 256)?.alphaComponent ?? 0, 0.9)
        }
        XCTAssertEqual(try Data(contentsOf: movie), Data([1, 2, 3]))
        XCTAssertEqual(ToApp.read(json: Data(#"{"type":"react","guest":"guest-a","emoji":"👍"}"#.utf8)), .react(guest: "guest-a", emoji: "👍"))
    }

    /// A picture of the chat, when RECORDER_SHOTS names a folder.
    @MainActor func testChatPicture() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        let call = CallModel(), chat = call.chat, size = CGSize(width: 420, height: 520)
        chat.got("Can you hear the fan?", from: "guest-a", name: "Sam", only: true)
        _ = chat.say("No, you sound great. Two more questions, then we stop for a break.", as: "Ariel")
        chat.got("Perfect", from: "guest-a", name: "Sam", only: false)
        _ = chat.say("Look at the camera", to: "guest-a", as: "Ariel")
        let host = NSHostingView(rootView: ChatView(call: call, chat: chat).glass().padding(10).frame(width: size.width, height: size.height).background(Color(red: 0.05, green: 0.37, blue: 0.58)).environment(\.colorScheme, .dark).foregroundStyle(.white))
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.contentView = nil; window.close() }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(400))
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: out).appendingPathComponent("chat.png"))
    }

    @MainActor func testPeoplePicture() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        let model = AppModel.shared, call = model.call, page = try quietPage(), size = CGSize(width: 340, height: 760), before = (call.place, call.secret, call.ask, call.devices)
        defer { call.leave(); (call.place, call.secret, call.ask, call.devices) = before }
        call.place = { CallPlace(server: "wss://calls.example.com", key: "k", site: "https://guests.example.com") }
        call.secret = { "hush" }
        call.ask = { _ in }
        call.devices = { (nil, nil, "You") }
        call.hasSecret = { true }
        call.makePage = { _ in page }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("people-\(UUID().uuidString)"), was = model.library.root
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        model.library.use(root)
        model.room = .podcast
        defer { model.rooms.leave(); model.library.use(was); UserDefaults.standard.removeObject(forKey: "recordingsFolder"); model.room = .record; try? FileManager.default.removeItem(at: root) }
        let room = try model.rooms.create("Sam and Dana"), lee = try model.rooms.add(email: "lee@example.com", name: "Lee", to: room)
        _ = try model.rooms.add(email: "robin@example.com", name: "", to: room)
        model.rooms.enter(room)
        page.onMessage?(.state(.init(room: .connected, guests: [.init(id: "guest-a", name: "Sam", camera: true, mic: true, canRecord: true, quality: "good"), .init(id: "guest-b", name: "Dana", camera: true, mic: false, canRecord: true, quality: "good")], waiting: [.init(id: lee.guest, name: "Lee", proof: GuestEmail.proof("lee@example.com", guest: lee.guest))])))
        page.onMessage?(.levels(["guest-a": 0.3, "guest-b": 0]))
        call.setVolume(0.6, of: "guest-b")
        let d = UserDefaults.standard, tab = d.object(forKey: StudioPanel.tabKey)
        defer { d.set(tab, forKey: StudioPanel.tabKey) }
        for name in ["people", "show", "settings"] {
            d.set(name, forKey: StudioPanel.tabKey)
            let host = NSHostingView(rootView: StudioPanel(model: model, prompter: PrompterModel()).frame(width: size.width, height: size.height).background(Color(red: 0.05, green: 0.37, blue: 0.58)).environment(\.colorScheme, .dark).foregroundStyle(.white))
            host.frame = CGRect(origin: .zero, size: size)
            let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            defer { window.contentView = nil; window.close() }
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(400))
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: out).appendingPathComponent(name + ".png"))
        }
    }

    /// With no guest page of their own, the link itself is the pass, and says nothing to the site. It's the same one every time.
    @MainActor func testWithoutAPageOfYourOwnTheLinkIsLong() throws {
        let one = CallRoom.Invite(email: "sam@example.com", name: "Sam"), room = CallNames.newRoom()
        for site in ["", "https://guests.example.com"] {
            let call = CallModel()
            call.place = { CallPlace(server: "wss://calls.example.com", key: "k", site: site) }
            call.secret = { "hush" }
            call.hasSecret = { true }
            call.devices = { (nil, nil, "Ariel") }
            let link = try XCTUnwrap(call.link(for: one, in: room))
            XCTAssertEqual(call.link(for: one, in: room), link)
            XCTAssertFalse(link.contains("hush"))
            XCTAssertFalse(link.contains("sam"), "the address is never in it")
            guard site.isEmpty else {
                XCTAssertTrue(link.hasPrefix(site + "/j/"))
                XCTAssertEqual(InviteCode(code: String(link.split(separator: "/").last!), secret: "hush")?.check, GuestEmail.check("sam@example.com", guest: one.guest))
                continue
            }
            let url = try XCTUnwrap(URLComponents(string: link)), said = URLComponents(string: "x:?" + (url.percentEncodedFragment ?? ""))?.queryItems ?? []
            XCTAssertEqual(url.scheme! + "://" + url.host! + url.path, CallLink.publicPage)
            XCTAssertNil(url.query, "a query would reach the site")
            XCTAssertEqual(said.first { $0.name == "v" }?.value, "2")
            XCTAssertEqual(said.first { $0.name == "u" }?.value, "wss://calls.example.com")
            let token = try XCTUnwrap(said.first { $0.name == "t" }?.value), pass = try XCTUnwrap(CallToken.read(token))
            XCTAssertTrue(CallToken.isSigned(token, secret: "hush"))
            XCTAssertEqual(pass.identity, one.guest)
            XCTAssertEqual(pass.room, room)
            XCTAssertEqual(pass.expires, one.until)
            let video = (try JSONSerialization.jsonObject(with: Base64URL.decode(String(token.split(separator: ".")[1]))!) as! [String: Any])["video"] as! [String: Any]
            XCTAssertEqual(video["canSubscribe"] as? Bool, false, "They see and hear nothing until they are let in")
            XCTAssertEqual(video["canPublishData"] as? Bool, false)
        }
    }

    func testOnlyServersAndSitesAGuestCanUsePass() {
        XCTAssertNil(CallPlace(server: "wss://x.livekit.cloud", key: "API1", site: "https://x.vercel.app").problem)
        XCTAssertNil(CallPlace.thisMac.problem)
        XCTAssertTrue(CallPlace.thisMac.isThisMac)
        XCTAssertNotNil(CallPlace(server: "ws://x.livekit.cloud", key: "k").problem)
        XCTAssertNotNil(CallPlace(server: "https://x.livekit.cloud", key: "k").problem)
        XCTAssertNotNil(CallPlace(server: "wss://x.livekit.cloud", key: " ").problem)
        XCTAssertNotNil(CallPlace(server: "wss://x.livekit.cloud", key: "k", site: "http://x.vercel.app").problem)
        XCTAssertNotNil(CallPlace(server: "wss://x.livekit.cloud", key: "k", site: "https://x.vercel.app/?a=1").problem)
        XCTAssertNil(CallPlace(server: "wss://x.livekit.cloud", key: "k", site: "http://127.0.0.1:8123").problem)
    }

    // MARK: The bridge

    func testWhatOpenCamSaysCanGoToThePage() throws {
        let all: [FromApp] = [
            .connect(server: "ws://127.0.0.1:7880", token: "t", camera: .init(label: "FaceTime HD Camera", width: 1920, height: 1080, fps: 30), mic: .init(label: "MacBook Pro Microphone"), fit: .cover, name: "Ariel"),
            .connect(server: "ws://127.0.0.1:7880", token: "t", camera: nil, mic: nil, fit: .contain, name: ""),
            .record(take: "REC_1", part: 2), .stop(take: "REC_1", part: 2), .ack(guest: "guest-a", key: "REC_1/2/0/7"),
            .mute(mic: true, camera: nil), .volume(3), .volume(.nan), .fit(.cover), .end(open: true), .leave(open: false),
            .screen(.init(url: "/screen.jpg", width: 1920, height: 1080, fps: 24)), .screen(nil), .picture, .remove(guest: "guest-a"),
            .devices(camera: .init(label: "Desk", width: 3840, height: 2160, fps: 30), mic: .init(label: "Desk mic")), .devices(camera: nil, mic: nil),
        ]
        for m in all {
            XCTAssertTrue(JSONSerialization.isValidJSONObject(m.message), "\(m)")
            XCTAssertNotNil(m.message["type"] as? String)
        }
        let connect = all[0].message
        XCTAssertEqual((connect["camera"] as? [String: Any])?["kind"] as? String, "device")
        XCTAssertEqual((connect["camera"] as? [String: Any])?["width"] as? Int, 1920)
        XCTAssertEqual((connect["mic"] as? [String: Any])?["label"] as? String, "MacBook Pro Microphone")
        XCTAssertEqual((all[1].message["camera"] as? [String: Any])?["kind"] as? String, "none")
        XCTAssertTrue(all[1].message["mic"] is NSNull)
        XCTAssertEqual(all[6].message["value"] as? Double, 1)
        XCTAssertEqual(all[7].message["value"] as? Double, 1)
        XCTAssertEqual(all[5].message["mic"] as? Bool, true)
        XCTAssertNil(all[5].message["camera"])
        let screen = all[11].message["screen"] as? [String: Any]
        XCTAssertEqual(screen?["url"] as? String, "/screen.jpg")
        XCTAssertEqual(screen?["width"] as? Int, 1920)
        XCTAssertTrue(all[12].message["screen"] is NSNull)
        XCTAssertEqual(all[14].message["guest"] as? String, "guest-a")
    }

    // MARK: Ending

    func testOnlyTheCallServerIsAskedAndOnlyForThisRoom() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000), room = "oc-0123456789abcdef"
        let close = try XCTUnwrap(CallServer.close(room: room, server: "wss://calls.example.com", key: "k", secret: "hush", now: now))
        XCTAssertEqual(close.url?.absoluteString, "https://calls.example.com/twirp/livekit.RoomService/DeleteRoom")
        XCTAssertEqual(close.httpMethod, "POST")
        XCTAssertEqual(try JSONDecoder().decode([String: String].self, from: XCTUnwrap(close.httpBody)), ["room": room])
        let token = try XCTUnwrap(close.value(forHTTPHeaderField: "Authorization")?.replacingOccurrences(of: "Bearer ", with: ""))
        XCTAssertTrue(CallToken.isSigned(token, secret: "hush"))
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(Base64URL.decode(String(token.split(separator: ".")[1])))) as? [String: Any])
        XCTAssertEqual(body["exp"] as? Int, 1_800_000_060, "It lasts a minute")
        let video = try XCTUnwrap(body["video"] as? [String: Any])
        XCTAssertEqual(video["room"] as? String, room)
        XCTAssertEqual(video["roomAdmin"] as? Bool, true)
        XCTAssertEqual(video["roomCreate"] as? Bool, true)
        XCTAssertEqual(video["roomJoin"] as? Bool, false)

        let out = try XCTUnwrap(CallServer.remove(guest: "guest-a", room: room, server: "ws://127.0.0.1:7880", key: "k", secret: "hush"))
        XCTAssertEqual(out.url?.absoluteString, "http://127.0.0.1:7880/twirp/livekit.RoomService/RemoveParticipant")
        XCTAssertEqual(try JSONDecoder().decode([String: String].self, from: XCTUnwrap(out.httpBody)), ["room": room, "identity": "guest-a"])
        // Taken out: no tracks either way, and what is left of their recording still comes.
        let quiet = try XCTUnwrap(CallServer.quiet(guest: "guest-a", room: room, server: "wss://calls.example.com", key: "k", secret: "hush"))
        XCTAssertEqual(quiet.url?.lastPathComponent, "UpdateParticipant")
        let cut = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(quiet.httpBody)) as? [String: Any])
        XCTAssertEqual(cut["identity"] as? String, "guest-a")
        XCTAssertEqual(cut["permission"] as? [String: Bool], ["canSubscribe": false, "canPublish": false, "canPublishData": true, "canUpdateMetadata": false])
        for server in ["ws://calls.example.com", "", "file:///tmp", "wss://"] { XCTAssertNil(CallServer.close(room: room, server: server, key: "k", secret: "hush"), server) }
    }

    /// A call that has joined, with a made-up server. What it asks that server is kept, and never sent.
    /// `letIn`: who was let in already, so the server isn't asked about them again.
    @MainActor private func madeUpCall(letIn: [String: String] = ["guest-dana": "", "guest-sam": ""], html: String = "<!doctype html>") throws -> (CallModel, CallPage, () -> [String]) {
        final class Asked { var paths: [String] = [] }
        let call = CallModel(), asked = Asked(), page = try quietPage(html)
        call.place = { CallPlace(server: "wss://calls.example.com", key: "k", site: "https://guests.example.com") }
        call.secret = { "hush" }
        call.ask = { request in await MainActor.run { asked.paths.append(request.url?.lastPathComponent ?? "") } }
        call.limits.measure = { _ in nil }
        call.open(page)
        letIn.forEach { call.admit($0.key, visit: $0.value) }
        page.onMessage?(.ready(version: ToApp.version))
        return (call, page, { asked.paths })
    }

    /// Leaving a room keeps its links. Closing it says so on the call server before it goes.
    @MainActor func testClosingForGoodIsMarkedFirst() async throws {
        let (call, page, asked) = try madeUpCall()
        call.hasSecret = { true }
        page.onMessage?(.state(.init(room: .connected)))
        call.end(open: false)
        await call.settled()
        XCTAssertEqual(asked(), ["UpdateRoomMetadata", "DeleteRoom"])
        // From the lobby, with nobody in the call.
        call.closeForGood("oc-0123456789abcdef")
        for _ in 0..<100 where asked().count < 4 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(asked().suffix(2), ["UpdateRoomMetadata", "DeleteRoom"])
    }

    /// Slides over OpenCam must not stop the guest's picture of you.
    @MainActor func testACoveredWindowDoesNotPauseTheCall() throws {
        let page = try quietPage()
        defer { page.close() }
        XCTAssertEqual(page.pausesWhenCovered, false, "WebKit renamed its switch: a covered window pauses the call")
    }

    /// Invite first, then choose a camera: the guest has to see it.
    @MainActor func testTheCallFollowsTheCameraAndMic() throws {
        let call = CallModel(), page = try quietPage()
        call.place = { CallPlace(server: "wss://calls.example.com", key: "k", site: "https://guests.example.com") }
        call.secret = { "hush" }
        call.ask = { _ in }
        var camera: FromApp.Camera?
        call.devices = { (camera, .init(label: "Desk mic"), "Ariel") }
        call.devicesChanged()
        XCTAssertNil(call.told, "no call yet")
        call.open(page)
        page.onMessage?(.ready(version: ToApp.version))
        XCTAssertNotNil(call.told)
        XCTAssertNil(call.told?.camera)
        camera = .init(label: "Desk", width: 3840, height: 2160, fps: 30)
        call.devicesChanged()
        XCTAssertEqual(call.told?.camera, camera)
        camera = nil
        call.devicesChanged()
        XCTAssertNil(call.told?.camera, "off here is off there")
        XCTAssertEqual(call.told?.mic?.label, "Desk mic")
        XCTAssertTrue(call.isLive)
        call.end()
        XCTAssertFalse(call.isLive, "the camera may rest again")
    }

    @MainActor func testEndingWaitsForTheRestAndClosesTheRoom() async throws {
        let (call, page, asked) = try madeUpCall()
        let dana = CallGuest(id: "guest-dana", name: "Dana")
        page.onMessage?(.state(.init(room: .connected, guests: [dana])))
        page.onMessage?(.upload(guest: dana.id, chunks: 3, bytes: 9_000_000, sent: 0))
        call.end()
        XCTAssertEqual(call.phase, .ending)
        XCTAssertEqual(call.names, "Dana")
        page.onMessage?(.upload(guest: dana.id, chunks: 0, bytes: 0, sent: 3))
        XCTAssertEqual(call.phase, .ending, "Their page goes by itself once it knows")
        XCTAssertEqual(asked(), [])
        page.onMessage?(.state(.init(room: .connected)))
        XCTAssertEqual(call.phase, .off)
        await call.settled()
        XCTAssertEqual(asked(), ["DeleteRoom"])
    }

    @MainActor func testACallNobodyJoinedEndsAtOnce() async throws {
        let (call, page, asked) = try madeUpCall()
        page.onMessage?(.state(.init(room: .connected)))
        call.end()
        XCTAssertEqual(call.phase, .off)
        await call.settled()
        XCTAssertEqual(asked(), ["DeleteRoom"])
        call.leave()
        await call.settled()
        XCTAssertEqual(asked(), ["DeleteRoom"], "Only once")
    }

    @MainActor func testAGuestWhoIsRemovedGoesAndTheOthersStay() async throws {
        let (call, page, asked) = try madeUpCall()
        call.dropAfter = 0.3
        let dana = CallGuest(id: "guest-dana", name: "Dana"), sam = CallGuest(id: "guest-sam", name: "Sam")
        page.onMessage?(.state(.init(room: .connected, guests: [dana, sam])))
        XCTAssertEqual(call.shown, dana.id)
        page.onMessage?(.upload(guest: dana.id, chunks: 1, bytes: 1_000_000, sent: 0))
        call.remove(dana.id)
        XCTAssertEqual(call.guests.map(\.id), [sam.id])
        XCTAssertEqual(call.shown, sam.id)
        page.onMessage?(.state(.init(room: .connected, guests: [dana, sam])))
        try await Task.sleep(for: .milliseconds(450))
        XCTAssertEqual(asked(), ["UpdateParticipant"], "They see and hear nobody at once. Theirs is still coming")
        page.onMessage?(.upload(guest: dana.id, chunks: 0, bytes: 0, sent: 1))
        for _ in 0..<50 where asked().count < 2 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(asked(), ["UpdateParticipant", "RemoveParticipant"])
        XCTAssertEqual(call.phase, .on)
        // Nothing is known to be left yet, but their recorder has only just been told to stop.
        call.remove(sam.id)
        page.onMessage?(.state(.init(room: .connected, guests: [sam])))
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(asked(), ["UpdateParticipant", "RemoveParticipant", "UpdateParticipant"])
        call.leave()
        await call.settled()
        XCTAssertEqual(asked(), ["UpdateParticipant", "RemoveParticipant", "UpdateParticipant", "DeleteRoom"])
    }

    /// A changed page can say for ever that some of its recording is left.
    @MainActor func testAGuestWhoIsRemovedCannotStayBySayingSomethingIsLeft() async throws {
        let (call, page, asked) = try madeUpCall()
        (call.dropAfter, call.dropStalled) = (0.1, 0.5)
        let dana = CallGuest(id: "guest-dana", name: "Dana"), sam = CallGuest(id: "guest-sam", name: "Sam")
        page.onMessage?(.state(.init(room: .connected, guests: [dana, sam])))
        call.remove(dana.id)
        for _ in 0..<150 where !asked().contains("RemoveParticipant") {
            page.onMessage?(.upload(guest: dana.id, chunks: 1, bytes: 1_000_000, sent: 0))
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(asked(), ["UpdateParticipant", "RemoveParticipant"])
        XCTAssertEqual(call.guests.map(\.id), [sam.id])
    }

    // MARK: Only who was let in

    /// The bodies of what the server is asked, in order.
    @MainActor private func hear(_ call: CallModel) -> () -> [[String: Any]] {
        final class Heard { var all: [[String: Any]] = [] }
        let heard = Heard()
        call.ask = { request in
            var body = (request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]) ?? [:]
            body["what"] = request.url?.lastPathComponent
            let one = body
            await MainActor.run { heard.all.append(one) }
        }
        return { heard.all }
    }

    private func brief(_ all: [[String: Any]]) -> [String] {
        all.map { one in
            let may = one["permission"] as? [String: Any]
            let what = may.map { ($0["canSubscribe"] as? Bool == true ? "sees" : "blind") + ($0["canPublish"] as? Bool == true ? "+shows" : "") } ?? "gone"
            return "\(one["identity"] as? String ?? "room") \(what)"
        }
    }

    /// A pass kept from another time: they are in the call for the server, and never for OpenCam.
    @MainActor func testAGuestNobodyLetInIsCutOffAndNothingOfTheirsIsTaken() async throws {
        let (call, page, _) = try madeUpCall(letIn: ["guest-sam": "PA_2"]), heard = hear(call)
        call.insistAfter = 0.3
        let dir = try temp(), dana = CallGuest(id: "guest-dana", name: "Dana", visit: "PA_1"), sam = CallGuest(id: "guest-sam", name: "Sam", visit: "PA_2")
        var states: [CallState] = [], reacted: [String] = []
        call.onState = { states.append($1) }
        call.onReact = { reacted.append($1) }
        call.takeStarted("REC_1", movie: dir.appendingPathComponent("REC_1.mov"))
        page.onMessage?(.state(.init(room: .connected, guests: [dana, sam])))
        for one in [dana, sam] {
            page.onMessage?(.piece(.init(kind: .full, guest: one.id, take: "REC_1", part: 0, segment: 0, seq: 0, final: false, at: 5, data: Data("piece".utf8))))
            page.onMessage?(.piece(.init(kind: .backup, guest: one.id, take: "REC_1", part: 0, segment: 0, seq: 0, final: false, at: 5, data: Data("piece".utf8))))
            page.onMessage?(.guestRecording(.init(guest: one.id, take: "REC_1", part: 0, segment: 0, at: 1, error: 1, mime: "video/mp4", width: 640, height: 360)))
            page.onMessage?(.chat(guest: one.id, text: "Hello from \(one.name)", only: false))
            page.onMessage?(.react(guest: one.id, emoji: Reaction.all[0]))
            page.onMessage?(.upload(guest: one.id, chunks: 1, bytes: 9, sent: 0))
        }
        XCTAssertEqual(call.guests.map(\.id), [sam.id])
        XCTAssertEqual(call.shown, sam.id)
        XCTAssertEqual(states.map { $0.guests.map(\.id) }, [[sam.id]])
        XCTAssertEqual(call.chat.lines.map(\.text), ["Hello from Sam"])
        XCTAssertEqual(reacted, ["Sam"])
        XCTAssertEqual(call.left, [sam.id: 9])
        for _ in 0..<100 where call.here[sam.id] == nil { try await Task.sleep(for: .milliseconds(20)) }
        await call.settled()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.appendingPathComponent("guests/REC_1").path), [sam.id])
        XCTAssertEqual(Array(brief(heard()).prefix(2)), ["guest-dana blind", "guest-dana gone"], "Cut off first, then let go")
        // Still there: asked again now and then, not with every message.
        for _ in 0..<10 { page.onMessage?(.state(.init(room: .connected, guests: [dana, sam]))) }
        for _ in 0..<100 where heard().count < 3 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(brief(heard()), ["guest-dana blind", "guest-dana gone", "guest-dana gone"])
        // Back at once, with nothing in between that says they were gone.
        page.onMessage?(.state(.init(room: .connected, guests: [CallGuest(id: dana.id, name: "Dana", visit: "PA_3"), sam])))
        for _ in 0..<100 where heard().count < 5 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(brief(heard()).dropFirst(3).prefix(2), ["guest-dana blind", "guest-dana gone"])
        XCTAssertFalse(brief(heard()).contains { $0.hasPrefix(sam.id) })
        call.leave()
        await call.settled()
    }

    /// Such a page can also say nothing and look like somebody who waits. The server gives them no more than a link does.
    @MainActor func testWhoeverSaysTheyWaitSeesNothing() async throws {
        let (call, page, _) = try madeUpCall(letIn: ["guest-sam": "PA_2"]), heard = hear(call)
        let dana = CallKnock(id: "guest-dana", name: "", proof: "", visit: "PA_1"), sam = CallKnock(id: "guest-sam", name: "", proof: "", visit: "PA_2")
        for _ in 0..<3 { page.onMessage?(.state(.init(room: .connected, waiting: [dana, sam]))) }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(brief(heard()), ["guest-dana blind+shows"], "Once, and not for somebody who was let in and comes back")
        call.admit(dana.id, visit: dana.visit)
        for _ in 0..<100 where heard().count < 2 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(brief(heard()).last, "guest-dana sees+shows")
        call.leave()
        await call.settled()
    }

    /// Taken out, let go by the server, and back with the pass they had.
    @MainActor func testSomebodyWhoWasRemovedAndComesBackIsCutOffAgain() async throws {
        let (call, page, _) = try madeUpCall(letIn: ["guest-dana": "PA_1", "guest-sam": "PA_2"]), heard = hear(call)
        call.dropAfter = 0.3
        let dana = CallGuest(id: "guest-dana", name: "Dana", visit: "PA_1"), sam = CallGuest(id: "guest-sam", name: "Sam", visit: "PA_2")
        page.onMessage?(.state(.init(room: .connected, guests: [dana, sam])))
        call.remove(dana.id)
        for _ in 0..<100 where heard().count < 2 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(brief(heard()), ["guest-dana blind", "guest-dana gone"])
        page.onMessage?(.state(.init(room: .connected, guests: [sam])))
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(heard().count, 2, "They are gone, so nothing more is asked")
        page.onMessage?(.state(.init(room: .connected, guests: [sam, CallGuest(id: dana.id, name: "Dana", visit: "PA_3")])))
        for _ in 0..<5 where heard().count < 3 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(brief(heard()).dropFirst(2).first, "guest-dana blind", "At once, before anything else")
        for _ in 0..<100 where heard().count < 4 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(brief(heard()), ["guest-dana blind", "guest-dana gone", "guest-dana blind", "guest-dana gone"])
        // Or they only say that they wait.
        page.onMessage?(.state(.init(room: .connected, guests: [sam], waiting: [CallKnock(id: dana.id, name: "Dana", proof: "", visit: "PA_4")])))
        for _ in 0..<100 where heard().count < 5 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(brief(heard()).last, "guest-dana blind+shows")
        XCTAssertEqual(call.guests.map(\.id), [sam.id])
        call.leave()
        await call.settled()
    }

    /// They drop out for a while in the middle of a take, wait at the door, and the rest of their recording comes after Let in.
    @MainActor func testTheRestOfARecordingComesAfterTheyAreLetInAgain() async throws {
        let (call, page, _) = try madeUpCall(letIn: ["guest-dana": "PA_1", "guest-sam": "PA_2"]), dir = try temp()
        let dana = CallGuest(id: "guest-dana", name: "Dana", visit: "PA_1"), sam = CallGuest(id: "guest-sam", name: "Sam", visit: "PA_2")
        func send(_ who: String, _ seq: Int, _ kind: Piece.Kind = .full) {
            page.onMessage?(.piece(.init(kind: kind, guest: who, take: "REC_1", part: 0, segment: 0, seq: seq, final: false, at: 5, data: Data("piece".utf8))))
        }
        func have(_ who: String, _ kind: String = "full") -> Int { ((try? FileManager.default.contentsOfDirectory(atPath: dir.appendingPathComponent("guests/REC_1/\(who)/\(kind)/0/0").path)) ?? []).filter { $0.hasSuffix(".part") }.count }
        call.takeStarted("REC_1", movie: dir.appendingPathComponent("REC_1.mov"))
        page.onMessage?(.state(.init(room: .connected, guests: [dana, sam])))
        send(dana.id, 0)
        send(sam.id, 0)
        for _ in 0..<100 where have(dana.id) + have(sam.id) < 2 { try await Task.sleep(for: .milliseconds(20)) }
        // At the door again. Sam never left.
        page.onMessage?(.state(.init(room: .connected, guests: [sam], waiting: [CallKnock(id: dana.id, name: "Dana", proof: "", visit: "PA_3")])))
        XCTAssertEqual(call.letIn, [sam.id: "PA_2"])
        XCTAssertEqual(call.guests.map(\.id), [sam.id])
        send(dana.id, 1)
        // The copy this Mac made of them ends a moment later, and is kept.
        send(dana.id, 0, .backup)
        send(sam.id, 1)
        for _ in 0..<100 where have(sam.id) < 2 || have(dana.id, "backup") < 1 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual([have(dana.id), have(dana.id, "backup"), have(sam.id)], [1, 1, 2], "What was here stays, and nothing new before Let in")
        call.admit(dana.id, visit: "PA_3")
        page.onMessage?(.state(.init(room: .connected, guests: [CallGuest(id: dana.id, name: "Dana", visit: "PA_3"), sam])))
        for seq in 0..<3 { send(dana.id, seq) }
        for _ in 0..<100 where have(dana.id) < 3 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(have(dana.id), 3)
        call.leave()
        await call.settled()
    }

    /// A made-up call that records one part from the Mac's clock at 1000 seconds, with a page that only tells the time.
    @MainActor private final class RecordedCall {
        let call: CallModel, page: CallPage, folder: URL, offset: Double
        private(set) var arrived: [String: Bool] = [:]

        init(_ made: (CallModel, CallPage, () -> [String]), in dir: URL) async throws {
            (call, page) = (made.0, made.1)
            folder = dir.appendingPathComponent("guests/REC_1")
            var read: Double?
            for _ in 0..<250 where read == nil { read = await made.1.clockOffset(); if read == nil { try await Task.sleep(for: .milliseconds(20)) } }
            offset = try XCTUnwrap(read)
            call.onArrived = { [weak self] in self?.arrived[$1] = $3 }
            call.takeStarted("REC_1", movie: dir.appendingPathComponent("REC_1.mov"))
            page.onMessage?(.state(.init(room: .connected, guests: [CallGuest(id: "guest-dana", name: "Dana"), CallGuest(id: "guest-sam", name: "Sam")])))
            call.partStarted("REC_1", at: 0)
            call.tick((host: 1000, file: 0))
        }

        /// Pause, and at once Resume.
        func resume(at time: Double) {
            call.partEnded(at: time)
            call.partStarted("REC_1", at: time)
            call.tick((host: 1000 + time, file: time))
        }

        /// A whole segment: what is in it, and the last piece. `at`: the Mac's clock, in seconds.
        func send(_ guest: String, _ kind: Piece.Kind, _ segment: Int, part: Int = 0, at: Double, _ data: String) {
            let start = offset + at * 1000
            if kind == .full { page.onMessage?(.guestRecording(.init(guest: guest, take: "REC_1", part: part, segment: segment, at: start, error: 1, mime: "video/mp4", width: 640, height: 360))) }
            for (seq, data) in [data, ""].enumerated() {
                page.onMessage?(.piece(.init(kind: kind, guest: guest, take: "REC_1", part: part, segment: segment, seq: seq, final: seq == 1, at: start, data: Data(data.utf8))))
            }
        }

        func note(_ guest: String) -> GuestRecord? { try? JSONDecoder().decode(GuestRecord.self, from: Data(contentsOf: folder.appendingPathComponent("\(guest)/guest.json"))) }

        /// The call's copies of a guest that are joined and written down, once there are this many. What there is after five seconds if not.
        func copies(_ guest: String, _ count: Int) async throws -> [GuestSegment] {
            func have() -> [GuestSegment] { (note(guest)?.segments ?? []).filter { $0.backup != nil } }
            for _ in 0..<250 where have().count < count { try await Task.sleep(for: .milliseconds(20)) }
            return have()
        }

        func text(_ guest: String, _ file: String?) throws -> String { try String(contentsOf: folder.appendingPathComponent("\(guest)/\(XCTUnwrap(file))"), encoding: .utf8) }

        func finish(_ guest: String) async throws -> Bool? {
            call.takeFinished("REC_1", length: 1000, thrown: false)
            for _ in 0..<250 where arrived[guest] == nil { try await Task.sleep(for: .milliseconds(20)) }
            call.leave()
            await call.settled()
            return arrived[guest]
        }
    }

    private static let clockPage = "<!doctype html><script>window.opencam = { now: () => performance.timeOrigin + performance.now(), receive() {} }</script>"

    /// Dana's browser records nothing, so the call's copy is all there is. They drop out twice, once for long, and each visit is kept at its own time.
    @MainActor func testTheCallsCopyOfEachVisitIsKeptAndLinedUp() async throws {
        let c = try await RecordedCall(try madeUpCall(html: Self.clockPage), in: try temp())
        c.send("guest-sam", .backup, 0, at: 1002, "sam")
        for (i, at) in [1002.0, 1030, 1900].enumerated() { c.send("guest-dana", .backup, i, at: at, "visit \(i)") }
        let three = try await c.copies("guest-dana", 3), one = try await c.copies("guest-sam", 1)
        XCTAssertEqual(three.map(\.backup), ["backup-p0-s0.mp4", "backup-p0-s1.mp4", "backup-p0-s2.mp4"])
        XCTAssertEqual(try three.map { try c.text("guest-dana", $0.backup) }, ["visit 0", "visit 1", "visit 2"])
        XCTAssertEqual(try one.map { try c.text("guest-sam", $0.backup) }, ["sam"], "The one who stayed has one")
        // Two readings of the page's clock, so not to the millisecond.
        for (copy, at) in zip(three + one, [1002.0, 1030, 1900, 1002]) { XCTAssertEqual(try XCTUnwrap(copy.backupAt), at, accuracy: 0.1) }
        let dana = try XCTUnwrap(c.note("guest-dana"))
        XCTAssertEqual([dana.name, dana.movie], ["Dana", "REC_1.mov"], "Without the movie, Separate Tracks can't show it")
        XCTAssertEqual(dana.parts.first?.clock, 1000)
        c.call.leave()
        await c.call.settled()
    }

    /// The call's copies are counted apart from their own recording, so one more of them is nothing of theirs to wait for.
    @MainActor func testASecondCopyIsNotAMissingRecording() async throws {
        let c = try await RecordedCall(try madeUpCall(html: Self.clockPage), in: try temp())
        c.send("guest-sam", .full, 0, at: 1001, "own")
        for (i, at) in [1002.0, 1030].enumerated() { c.send("guest-sam", .backup, i, at: at, "visit \(i)") }
        let two = try await c.copies("guest-sam", 2)
        XCTAssertEqual(two.count, 2)
        let whole = try await c.finish("guest-sam")
        XCTAssertEqual(whole, true)
    }

    /// A pause, and then the call has a copy of the new part and nothing of their own came, not even word that it started.
    @MainActor func testAPartWithOnlyTheCallsCopyIsMissing() async throws {
        let c = try await RecordedCall(try madeUpCall(html: Self.clockPage), in: try temp())
        c.send("guest-sam", .full, 0, at: 1001, "own")
        c.send("guest-sam", .backup, 0, at: 1002, "copy")
        c.resume(at: 100)
        c.send("guest-sam", .backup, 1, part: 1, at: 1102, "copy")
        let two = try await c.copies("guest-sam", 2)
        XCTAssertEqual(two.map(\.part), [0, 1])
        let whole = try await c.finish("guest-sam")
        XCTAssertEqual(whole, false)
    }

    @MainActor func testAfterAPauseAllOfItIsHere() async throws {
        let c = try await RecordedCall(try madeUpCall(html: Self.clockPage), in: try temp())
        for part in 0..<2 {
            if part == 1 { c.resume(at: 100) }
            c.send("guest-sam", .full, 0, part: part, at: 1001 + Double(part) * 100, "own")
            c.send("guest-sam", .backup, part, part: part, at: 1002 + Double(part) * 100, "copy")
        }
        let two = try await c.copies("guest-sam", 2)
        XCTAssertEqual(two.map(\.part), [0, 1])
        let whole = try await c.finish("guest-sam")
        XCTAssertEqual(whole, true)
    }

    /// One visit: their own recording and one copy of it, both kept as they came.
    @MainActor func testOneVisitHasTheirOwnRecordingAndOneCopy() async throws {
        let c = try await RecordedCall(try madeUpCall(html: Self.clockPage), in: try temp())
        c.send("guest-sam", .full, 0, at: 1001, "own")
        c.send("guest-sam", .backup, 0, at: 1002, "copy")
        let one = try await c.copies("guest-sam", 1)
        XCTAssertEqual(one.map(\.segment), [0])
        XCTAssertEqual(try c.text("guest-sam", one.first?.backup), "copy")
        XCTAssertEqual(try XCTUnwrap(one.first?.at), 1001, accuracy: 0.1, "When their own started, not the copy")
        XCTAssertEqual(try c.text("guest-sam", "full/0/0/0.part"), "own")
        let whole = try await c.finish("guest-sam")
        XCTAssertEqual(whole, true)
    }

    func testThePageIsToldWhoWasLetInAndSaysWhichVisitItIs() {
        XCTAssertEqual(FromApp.letIn(["guest-b": "PA_2", "guest-a": "PA_1"]).message as NSDictionary, ["type": "let", "guests": [["guest": "guest-a", "visit": "PA_1"], ["guest": "guest-b", "visit": "PA_2"]]])
        XCTAssertEqual(read(#"{"type":"state","room":"connected","guests":[{"identity":"guest-a","visit":"PA_1"}]}"#),
                       .state(.init(room: .connected, guests: [.init(id: "guest-a", name: "", camera: false, mic: false, canRecord: false, visit: "PA_1")])))
    }

    /// Holding somebody back gives exactly what a link gives, and what the wait at the door needs.
    func testHoldingBackIsWhatALinkGives() throws {
        let request = try XCTUnwrap(CallServer.wait(guest: "guest-a", room: "oc-0123456789abcdef", server: "wss://calls.example.com", key: "k", secret: "s"))
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any]), may = try XCTUnwrap(body["permission"] as? [String: Any])
        let pass = CallToken.waiting(key: "k", secret: "s", room: "oc-0123456789abcdef", identity: "guest-a", from: Date(), until: Date().addingTimeInterval(60))
        let video = try XCTUnwrap((JSONSerialization.jsonObject(with: XCTUnwrap(Base64URL.decode(String(pass.split(separator: ".")[1])))) as? [String: Any])?["video"] as? [String: Any])
        for key in ["canSubscribe", "canPublish", "canPublishData"] { XCTAssertEqual(may[key] as? Bool, video[key] as? Bool, key) }
        XCTAssertEqual(may["canUpdateMetadata"] as? Bool, video["canUpdateOwnMetadata"] as? Bool)
        XCTAssertEqual((may["canPublishSources"] as? [String])?.map { $0.lowercased() }, video["canPublishSources"] as? [String])
    }

    // MARK: Room on the disk

    /// A phone starts a new piece after every lock or turn: many small ones are normal, and only their size counts.
    func testManySmallPiecesAreAllSaved() async throws {
        let store = GuestStore(root: try temp(), limits: .init(most: 100_000_000_000, free: 10_000_000_000, measure: { _ in 50_000_000_000 }))
        for part in 0..<3 { for segment in 0..<200 { for seq in 0..<3 {
            let saved = try await store.save(piece(seq, seq == 2 ? "" : "\(part)-\(segment)-\(seq)", final: seq == 2, part: part, segment: segment))
            XCTAssertEqual(saved, .new)
        } } }
        let all = await store.segments(take: "REC_1", guest: "guest-a", kind: .full)
        XCTAssertEqual(all.count, 600)
        for id in all { let have = await store.pieces(id); XCTAssertEqual(have?.whole, true) }
    }

    private func refusal(_ store: GuestStore, _ p: Piece) async -> GuestStore.Full? {
        do { _ = try await store.save(p); return nil } catch { return error as? GuestStore.Full }
    }

    func testAGuestHasALimitForEachTakeAndTheOthersGoOn() async throws {
        let root = try temp(), limits = GuestStore.Limits(most: 20_000, free: 0, measure: { _ in nil }), store = GuestStore(root: root, limits: limits)
        let big = String(repeating: "x", count: 9_000)
        for p in [piece(0, big), piece(0, big, kind: .backup)] { let no = await refusal(store, p); XCTAssertNil(no) }
        var no = await refusal(store, piece(1, big))
        XCTAssertEqual(no, .guest, "Both copies count")
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("REC_1/guest-a/full/0/0/1.part").path))
        let again = try await store.save(piece(0, big))
        XCTAssertEqual(again, .again, "What is here is still answered")
        var other = piece(1, big)
        other.guest = "guest-b"
        no = await refusal(store, other)
        XCTAssertNil(no)
        var next = piece(1, big)
        next.take = "REC_2"
        no = await refusal(store, next)
        XCTAssertNil(no)
        // Also after OpenCam was opened again.
        no = await refusal(GuestStore(root: root, limits: limits), piece(1, big))
        XCTAssertEqual(no, .guest)
    }

    /// More than can be written at a time isn't held in memory. It isn't answered either, so it comes again, and the others go on.
    @MainActor func testAFloodOfPiecesIsNotHeldInMemory() async throws {
        let (call, page, _) = try madeUpCall(), dir = try temp()
        call.savingMost = (4, 1_000)
        call.takeStarted("REC_1", movie: dir.appendingPathComponent("REC_1.mov"))
        func send(_ who: String, _ seqs: Range<Int>, _ text: String) {
            for seq in seqs { page.onMessage?(.piece(.init(kind: .full, guest: who, take: "REC_1", part: 0, segment: 0, seq: seq, final: false, at: 5, data: Data(text.utf8)))) }
        }
        // All in one go, before anything can be saved.
        send("guest-dana", 0..<50, "piece")
        send("guest-sam", 0..<3, String(repeating: "x", count: 400))
        for _ in 0..<100 where call.here["guest-dana"] != 20 || call.here["guest-sam"] != 800 { try await Task.sleep(for: .milliseconds(20)) }
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(call.here, ["guest-dana": 20, "guest-sam": 800], "Four pieces of one, and 1,000 bytes of the other")
        // Again, as their page does: there is room, so nothing is lost.
        for from in stride(from: 4, to: 50, by: 4) {
            send("guest-dana", from..<min(from + 4, 50), "piece")
            for _ in 0..<100 where call.here["guest-dana"] != min(from + 4, 50) * 5 { try await Task.sleep(for: .milliseconds(5)) }
        }
        XCTAssertEqual(call.here["guest-dana"], 250)
        call.leave()
        await call.settled()
    }

    /// Nothing is saved with too little room left. It isn't answered, so their page keeps it, and it comes once there is room.
    @MainActor func testGuestsWaitWhileTheDiskIsLow() async throws {
        final class Disk: @unchecked Sendable { var free: Int64 = 9_000_000_000 }
        let (call, page, _) = try madeUpCall(), disk = Disk(), dir = try temp()
        XCTAssertEqual(call.limits.free, AppModel.warnBytes, "Where OpenCam says that the disk is low")
        XCTAssertEqual(call.limits.most, 100_000_000_000)
        call.limits.measure = { _ in disk.free }
        var said: [String] = []
        call.onProblem = { said.append($0) }
        call.takeStarted("REC_1", movie: dir.appendingPathComponent("REC_1.mov"))
        func send(_ seq: Int) { page.onMessage?(.piece(.init(kind: .full, guest: "guest-dana", take: "REC_1", part: 0, segment: 0, seq: seq, final: false, at: 5, data: Data("piece".utf8)))) }
        for seq in 0..<5 { send(seq) }
        for _ in 0..<100 where said.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(said.count, 1, "Said once: \(said)")
        XCTAssertTrue(said.first?.contains("10 GB") == true, "\(said)")
        XCTAssertTrue(call.here.isEmpty, "Not answered")
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("guests/REC_1/guest-dana/full").path))
        disk.free = 60_000_000_000
        try await Task.sleep(for: .seconds(1.1))
        for seq in 0..<5 { send(seq) }
        for _ in 0..<100 where call.here["guest-dana"] != 25 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(call.here["guest-dana"], 25)
        call.leave()
        await call.settled()
    }

    /// Nor can they keep the call from ending.
    @MainActor func testACallEndsWhenNothingComes() async throws {
        let (call, page, asked) = try madeUpCall()
        call.dropStalled = 0.5
        let dana = CallGuest(id: "guest-dana", name: "Dana")
        page.onMessage?(.state(.init(room: .connected, guests: [dana])))
        call.end()
        for _ in 0..<150 where call.phase != .off {
            page.onMessage?(.upload(guest: dana.id, chunks: 1, bytes: 1, sent: 0))
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(call.phase, .off)
        await call.settled()
        XCTAssertEqual(asked(), ["DeleteRoom"])
    }

    /// Real pieces keep them while they come, but not past the last moment.
    @MainActor func testWhatStillComesIsWaitedForUpToALimit() async throws {
        let (call, page, asked) = try madeUpCall()
        (call.dropAfter, call.dropStalled, call.dropLatest) = (0.1, 0.5, 2)
        let dir = try temp(), dana = CallGuest(id: "guest-dana", name: "Dana")
        call.takeStarted("REC_1", movie: dir.appendingPathComponent("REC_1.mov"))
        page.onMessage?(.state(.init(room: .connected, guests: [dana])))
        call.remove(dana.id)
        let began = Date()
        var seq = 0, gone: Double?
        while gone == nil, -began.timeIntervalSinceNow < 6 {
            page.onMessage?(.upload(guest: dana.id, chunks: 1, bytes: 1_000_000, sent: 0))
            page.onMessage?(.piece(.init(kind: .full, guest: dana.id, take: "REC_1", part: 0, segment: 0, seq: seq, final: false, at: 5, data: Data("piece".utf8))))
            seq += 1
            try await Task.sleep(for: .milliseconds(50))
            if asked().contains("RemoveParticipant") { gone = -began.timeIntervalSinceNow }
        }
        XCTAssertGreaterThan(try XCTUnwrap(gone), 1.5, "They were still sending")
        XCTAssertLessThan(try XCTUnwrap(gone), 4)
    }

    // MARK: The shared screen

    func testTheScreenGoesOutAtItsOwnSizeUpTo1080p() {
        XCTAssertEqual(LiveScreen.size(of: .init(width: 1440, height: 900), crop: nil), .init(width: 1440, height: 900))
        XCTAssertEqual(LiveScreen.size(of: .init(width: 3840, height: 2160), crop: nil), .init(width: 1920, height: 1080))
        XCTAssertEqual(LiveScreen.size(of: .init(width: 1000, height: 3000), crop: nil), .init(width: 400, height: 1200))
        XCTAssertEqual(LiveScreen.size(of: .init(width: 2000, height: 1000), crop: .init(x: 0, y: 0, width: 0.5, height: 1)), .init(width: 1000, height: 1000))
    }

    private func read(_ json: String) -> ToApp? { ToApp.read(json: Data(json.utf8)) }

    func testWhatThePageSaysIsReadAndChecked() {
        XCTAssertEqual(read(#"{"type":"ready","version":1}"#), .ready(version: 1))
        XCTAssertEqual(read(#"{"type":"clock","guest":"guest-a","offset":-12.5,"error":3}"#), .clock(guest: "guest-a", offset: -12.5, error: 3))
        XCTAssertNil(read(#"{"type":"clock","guest":"guest-a/..","offset":1,"error":3}"#))
        XCTAssertEqual(read(#"{"type":"state","room":"connected","guests":[{"identity":"guest-a","name":"Sam","camera":true,"mic":false,"canRecord":true,"quality":"good"},{"identity":"../x","name":"no"}],"mic":true,"camera":true}"#),
                       .state(.init(room: .connected, guests: [.init(id: "guest-a", name: "Sam", camera: true, mic: false, canRecord: true, quality: "good")], mic: true, camera: true)))
        XCTAssertNil(read(#"{"type":"state","room":"elsewhere"}"#))
        XCTAssertEqual(read(#"{"type":"guestRecording","guest":"guest-a","take":"REC_1","part":0,"segment":1,"at":1797000000123.5,"error":4,"mime":"video/mp4;codecs=avc1,opus","width":1280,"height":720}"#),
                       .guestRecording(.init(guest: "guest-a", take: "REC_1", part: 0, segment: 1, at: 1797000000123.5, error: 4, mime: "video/mp4;codecs=avc1,opus", width: 1280, height: 720)))
        XCTAssertNil(read(#"{"type":"guestRecording","guest":"guest-a","take":"../REC_1","part":0,"segment":1,"at":1}"#))
        XCTAssertNil(read(#"{"type":"guestRecording","guest":"guest-a","take":"REC_1","part":-1,"segment":1,"at":1}"#))
        XCTAssertNil(read(#"{"type":"guestRecording","guest":"guest-a","take":"REC_1","part":0.5,"segment":1,"at":1}"#))
        XCTAssertEqual(read(#"{"type":"upload","guest":"guest-a","chunks":3,"bytes":6000000,"sent":10}"#), .upload(guest: "guest-a", chunks: 3, bytes: 6_000_000, sent: 10))
        XCTAssertEqual(read(#"{"type":"error","code":"camera","message":"No camera"}"#), .error(code: "camera", message: "No camera", guest: nil))
        XCTAssertNil(read(#"{"type":"something"}"#))
        XCTAssertNil(read("not json"))
    }

    func testPiecesAreTakenOnlyWhenTheirNameIsWhatTheySay() {
        let data = Data("piece".utf8).base64EncodedString()
        let full = #"{"type":"full","guest":"guest-a","key":"REC_1/0/0/3","take":"REC_1","part":0,"segment":0,"seq":3,"final":false,"mime":"video/mp4","at":5,"data":"\#(data)"}"#
        XCTAssertEqual(read(full), .piece(.init(kind: .full, guest: "guest-a", take: "REC_1", part: 0, segment: 0, seq: 3, final: false, mime: "video/mp4", at: 5, data: Data("piece".utf8))))
        XCTAssertNil(read(full.replacingOccurrences(of: "REC_1/0/0/3", with: "REC_1/0/0/4")))
        XCTAssertNil(read(full.replacingOccurrences(of: "video/mp4", with: "text/html")))
        XCTAssertNil(read(full.replacingOccurrences(of: #""final":false"#, with: #""final":"no""#)))
        XCTAssertNil(read(full.replacingOccurrences(of: data, with: "%%%")))
        let last = #"{"type":"full","guest":"guest-a","key":"REC_1/0/0/9","take":"REC_1","part":0,"segment":0,"seq":9,"final":true,"mime":"video/mp4","at":5,"data":""}"#
        XCTAssertEqual(read(last), .piece(.init(kind: .full, guest: "guest-a", take: "REC_1", part: 0, segment: 0, seq: 9, final: true, at: 5, data: Data())))
        let backup = #"{"type":"backup","guest":"guest-a","take":"REC_1","part":1,"segment":0,"seq":0,"final":false,"mime":"video/mp4","at":7,"width":640,"height":360,"data":"\#(data)"}"#
        XCTAssertEqual(read(backup), .piece(.init(kind: .backup, guest: "guest-a", take: "REC_1", part: 1, segment: 0, seq: 0, final: false, at: 7, data: Data("piece".utf8))))
        // As WebKit hands it over.
        XCTAssertEqual(ToApp.read(["type": "ready", "version": 1] as [String: Any]), .ready(version: 1))
        XCTAssertNil(ToApp.read("text"))
    }

    // MARK: Pieces on disk

    private func temp() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("calltests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func piece(_ seq: Int, _ text: String, final: Bool = false, part: Int = 0, segment: Int = 0, kind: Piece.Kind = .full) -> Piece {
        Piece(kind: kind, guest: "guest-a", take: "REC_1", part: part, segment: segment, seq: seq, final: final, data: Data(text.utf8))
    }

    func testAPieceIsWrittenOnceAndNeverReplaced() async throws {
        let store = GuestStore(root: try temp())
        let first = try await store.save(piece(0, "first"))
        XCTAssertEqual(first, .new)
        let again = try await store.save(piece(0, "something else"))
        XCTAssertEqual(again, .again)
        let id = GuestStore.SegmentID(kind: .full, take: "REC_1", guest: "guest-a", part: 0, segment: 0)
        let file = await store.folder(take: "REC_1", guest: "guest-a").appendingPathComponent("full/0/0/0.part")
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "first")
        let have = await store.pieces(id)
        XCTAssertEqual(have, .init(seqs: [0], bytes: 5, end: nil, whole: false, gap: nil))
        // Nothing half written is left beside it.
        let names = try FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path)
        XCTAssertEqual(names, ["0.part"])
        // The call's copy the same way, and the same number in another segment is another piece.
        var copies: [GuestStore.Saved] = []
        for (segment, text) in [(0, "first"), (0, "first"), (1, "second"), (1, "second")] { copies.append(try await store.save(piece(0, text, segment: segment, kind: .backup))) }
        XCTAssertEqual(copies, [.new, .again, .new, .again])
    }

    func testBadNamesNeverBecomePaths() async throws {
        let store = GuestStore(root: try temp())
        var bad = piece(0, "x")
        bad.take = "../outside"
        do { try await store.save(bad); XCTFail("saved") } catch {}
        bad = piece(0, "x")
        bad.guest = "guest-a/../../b"
        do { try await store.save(bad); XCTFail("saved") } catch {}
    }

    func testASegmentIsJoinedInOrderOnceItIsWhole() async throws {
        let store = GuestStore(root: try temp())
        let id = GuestStore.SegmentID(kind: .full, take: "REC_1", guest: "guest-a", part: 0, segment: 0)
        for (seq, text) in [(2, "C"), (0, "A")] { try await store.save(piece(seq, text)) }
        var have = await store.pieces(id)
        XCTAssertEqual(have?.gap, 1)
        var joined = try await store.join(id)
        XCTAssertNil(joined)
        try await store.save(piece(3, "", final: true))
        have = await store.pieces(id)
        XCTAssertEqual(have?.whole, false)
        XCTAssertEqual(have?.gap, 1)
        try await store.save(piece(1, "B"))
        have = await store.pieces(id)
        XCTAssertEqual(have, .init(seqs: [0, 1, 2], bytes: 3, end: 3, whole: true, gap: nil))
        joined = try await store.join(id)
        XCTAssertEqual(try joined.map { try String(contentsOf: $0, encoding: .utf8) }, "ABC")
        XCTAssertEqual(joined?.lastPathComponent, "full-p0-s0.mp4")
        // Once: joining again gives the same file, as it was.
        try await store.save(piece(4, "late"))
        let again = try await store.join(id)
        XCTAssertEqual(again, joined)
        XCTAssertEqual(try again.map { try String(contentsOf: $0, encoding: .utf8) }, "ABC")
    }

    func testALastPieceWithSoundInItCounts() async throws {
        let store = GuestStore(root: try temp())
        let id = GuestStore.SegmentID(kind: .backup, take: "REC_1", guest: "guest-a", part: 2, segment: 1)
        try await store.save(piece(0, "A", part: 2, segment: 1, kind: .backup))
        try await store.save(piece(1, "B", final: true, part: 2, segment: 1, kind: .backup))
        let have = await store.pieces(id)
        XCTAssertEqual(have?.whole, true)
        let joined = try await store.join(id)
        XCTAssertEqual(try joined.map { try String(contentsOf: $0, encoding: .utf8) }, "AB")
        XCTAssertEqual(joined?.lastPathComponent, "backup-p2-s1.mp4")
    }

    func testAGuestWhoNeverCameBackStillGivesWhatCame() async throws {
        let store = GuestStore(root: try temp())
        let id = GuestStore.SegmentID(kind: .full, take: "REC_1", guest: "guest-a", part: 0, segment: 0)
        for (seq, text) in [(0, "A"), (1, "B"), (3, "D")] { try await store.save(piece(seq, text)) }
        let notYet = try await store.join(id)
        XCTAssertNil(notYet)
        let anyway = try await store.join(id, anyway: true)
        XCTAssertEqual(try anyway.map { try String(contentsOf: $0, encoding: .utf8) }, "AB")
        let all = await store.segments(take: "REC_1", guest: "guest-a", kind: .full)
        XCTAssertEqual(all, [id])
    }

    func testAGuestsRecordIsKeptBesideTheirPieces() async throws {
        let store = GuestStore(root: try temp())
        let made = try await store.change(take: "REC_1", guest: "guest-a", name: "Sam", room: "oc-0123456789abcdef") { r in
            r.parts.append(.init(part: 0, start: 0, end: 12.5, clock: 1000))
            r.segment(0, 0) { $0.at = 1000.2 }
        }
        let read = await store.record(take: "REC_1", guest: "guest-a")
        XCTAssertEqual(read, made)
        let changed = try await store.change(take: "REC_1", guest: "guest-a") { r in r.segment(0, 0) { $0.file = "full-p0-s0.mp4" } }
        XCTAssertEqual(changed.name, "Sam")
        XCTAssertEqual(changed.segments, [{ var s = GuestSegment(part: 0, segment: 0); s.at = 1000.2; s.file = "full-p0-s0.mp4"; return s }()])
    }

    func testPiecesGoInTheProject() {
        XCTAssertEqual(GuestStore.root(for: URL(fileURLWithPath: "/r/Podcast.ftc/media/REC_1.mov")).path, "/r/Podcast.ftc/guests")
        XCTAssertEqual(GuestStore.root(for: URL(fileURLWithPath: "/r/2026-12-17/REC_1.mov")).path, "/r/2026-12-17/guests")
    }

    // MARK: Lining up by the clock

    func testASegmentGoesWhereTheClockSays() {
        // Part 0 is take time 0 to 10, recorded while the Mac's clock read 1000 to 1010. The guest started 0.3 s late.
        let parts = [PartClock(part: 0, start: 0, end: 10, clock: 1000), PartClock(part: 1, start: 10, end: 20, clock: 1015)]
        let places = GuestLineUp.places(parts, [(0, 0, 1000.3, 60), (1, 0, 1024.9, 60)])
        XCTAssertEqual(places.count, 2)
        XCTAssertEqual(places[0].offset, -0.3, accuracy: 1e-9)
        XCTAssertEqual(places[0].start, 0.3, accuracy: 1e-9)
        XCTAssertEqual(places[0].end, 10)
        // Part 1 resumed at take time 10, Mac time 1025. The guest started 0.1 s early, at take time 9.9,
        // so at take time 10 their file is 0.1 s in.
        XCTAssertEqual(places[1].offset, -9.9, accuracy: 1e-9)
        XCTAssertEqual(10 + places[1].offset, 0.1, accuracy: 1e-9)
        XCTAssertEqual(places[1].start, 10)
        XCTAssertEqual(places[1].end, 20)
        // The same moment: take time 15 is Mac time 1030, which is 5.1 s into the guest's file.
        XCTAssertEqual(15 + places[1].offset, 1030 - 1024.9, accuracy: 1e-9)
    }

    /// Two parts of one take with a pause between them, as Pause and Resume make them: each goes in its own place, and nothing in the pause.
    func testAPauseLeavesNoGapAndNoShift() {
        // Recorded 0 to 10, paused for 25 seconds, then 10 to 22. The Mac's clock ran on through the pause.
        let parts = [PartClock(part: 0, start: 0, end: 10, clock: 2000), PartClock(part: 1, start: 10, end: 22, clock: 2025)]
        let places = GuestLineUp.places(parts, [(0, 0, 2000.4, 9.8), (1, 0, 2035.2, 12.5)])
        XCTAssertEqual(places.map(\.part), [0, 1])
        XCTAssertEqual(places[0].start, 0.4, accuracy: 1e-9)
        XCTAssertEqual(places[0].end, 10)
        XCTAssertEqual(places[1].start, 10.2, accuracy: 1e-9, "Right after the resume, not after the pause")
        XCTAssertEqual(places[1].end, 22)
        for (place, began, clock) in [(places[0], 2000.4, 2000.0), (places[1], 2035.2, 2025.0)] {
            let t = place.start + 3
            XCTAssertEqual(t + place.offset, clock + t - began, accuracy: 1e-9, "The same moment in both files")
        }
    }

    /// A call's page that never loads anything: no server, no camera, no mic and no window.
    @MainActor private func quietPage(_ html: String = "<!doctype html>") throws -> CallPage {
        let folder = try temp()
        try Data(html.utf8).write(to: folder.appendingPathComponent("index.html"))
        return try XCTUnwrap(CallPage(files: folder))
    }

    /// The call is opened after Record: its guests are recorded from that moment, lined up like any part.
    @MainActor func testACallOpenedInTheMiddleOfATakeJoinsIt() throws {
        let call = CallModel(), movie = try temp().appendingPathComponent("REC_20261223_120000.mov"), take = "REC_20261223_120000"
        // With no call there is nobody to tell.
        call.takeStarted(take, movie: movie)
        call.partStarted(take, at: 0)
        XCTAssertEqual(call.parts(of: take), [])

        call.onStarted = { call.join(take, movie: movie, recordingAt: 42) }
        call.open(try quietPage())
        XCTAssertEqual(call.parts(of: take), [PartClock(part: 0, start: 42)])
        call.tick((host: 1043, file: 43))
        call.partEnded(at: 60)
        XCTAssertEqual(call.parts(of: take), [PartClock(part: 0, start: 42, end: 60, clock: 1000)])
        // Paused for 30 seconds, then on.
        call.partStarted(take, at: 60)
        call.tick((host: 1095, file: 65))
        call.takeFinished(take, length: 90, thrown: false)
        let parts = call.parts(of: take)
        XCTAssertEqual(parts, [PartClock(part: 0, start: 42, end: 60, clock: 1000), PartClock(part: 1, start: 60, end: 90, clock: 1030)])
        // The guest clicked the link 8 seconds later. Their picture starts there, and is back right after the pause.
        let places = GuestLineUp.places(parts, [(0, 0, 1050, 10.5), (1, 0, 1090.1, 30)])
        XCTAssertEqual(places[0].start, 50, accuracy: 1e-9)
        XCTAssertEqual(places[1].start, 60.1, accuracy: 1e-9)
        XCTAssertEqual(places.map(\.end), [60, 90])
        call.leave()
    }

    /// Opened while the take is paused: guests start with Resume.
    @MainActor func testACallOpenedWhilePausedWaitsForResume() throws {
        let call = CallModel(), movie = try temp().appendingPathComponent("REC_20261223_130000.mov"), take = "REC_20261223_130000"
        call.onStarted = { call.join(take, movie: movie, recordingAt: nil) }
        call.open(try quietPage())
        XCTAssertEqual(call.parts(of: take), [])
        call.partStarted(take, at: 20)
        call.partEnded(at: 30)
        XCTAssertEqual(call.parts(of: take), [PartClock(part: 0, start: 20, end: 30)])
        // Left, and another call opened in the same take: its parts go on, so the first guest keeps their place.
        call.leave()
        call.onStarted = { call.join(take, movie: movie, recordingAt: 33) }
        call.open(try quietPage())
        XCTAssertEqual(call.parts(of: take).map(\.part), [0, 1])
        XCTAssertEqual(call.parts(of: take).last?.start, 33)
        call.partEnded(at: 40)
        call.leave()
    }

    func testASecondSegmentTakesOverFromTheFirst() {
        let parts = [PartClock(part: 0, start: 0, end: 30, clock: 500)]
        let places = GuestLineUp.places(parts, [(0, 0, 500, 100), (0, 1, 512, 100)])
        XCTAssertEqual(places.map(\.start), [0, 12])
        XCTAssertEqual(places.map(\.end), [12, 30])
        // A file shorter than its stretch ends where it ends, and one with no clock or no length goes nowhere.
        XCTAssertEqual(GuestLineUp.places(parts, [(0, 0, 500, 4)]).map(\.end), [4])
        XCTAssertEqual(GuestLineUp.places([PartClock(part: 0, start: 0, end: 30)], [(0, 0, 500, 4)]), [])
        XCTAssertEqual(GuestLineUp.places(parts, [(0, 0, 500, 0)]), [])
        XCTAssertEqual(GuestLineUp.places(parts, [(1, 0, 500, 9)]), [])
    }

    // MARK: Into the take

    func testAGuestFromALinkGetsTheirOwnCardAndVoice() {
        var t = Timeline(marks: [])
        let shot = Timeline.Picture(file: "REC_2.mov", offset: -0.3, length: 60, from: "Sam", start: 0.3, end: 10)
        t.addLinkGuest("guest-a", name: "Sam", in: "REC_1.mov", [shot], layouts: SceneFile(), has: [.me])
        XCTAssertEqual(t.guests?.count, 1)
        let g = t.guests![0]
        XCTAssertEqual(g.id, "guest-a")
        XCTAssertEqual(g.name, "Sam")
        XCTAssertEqual(g.pictures?["REC_1.mov"], [shot])
        XCTAssertEqual(g.voices["REC_1.mov"], [shot])
        XCTAssertEqual(g.card, .guest("guest-a"))
        // Just you, so now the two of you side by side.
        let scene = t.scenes?["REC_1.mov"]?.first?.scene
        XCTAssertEqual(scene?.arrangement, .side)
        XCTAssertEqual(scene?.shownCards.contains(.guest("guest-a")), true)
        XCTAssertEqual(scene?.shownCards.contains(.me), true)

        // A later piece of the same take adds to it; the same file twice does not.
        let more = Timeline.Picture(file: "REC_3.mov", offset: 0.1, length: 60, from: "Sam", start: 10, end: 20)
        t.addLinkGuest("guest-a", name: "Sam", in: "REC_1.mov", [more, shot], layouts: SceneFile(), has: [.me, .guest("guest-a")])
        XCTAssertEqual(t.guests?[0].pictures?["REC_1.mov"], [shot, more])
        XCTAssertEqual(t.guests?[0].voices["REC_1.mov"], [shot, more])
        XCTAssertEqual(t.scenes?["REC_1.mov"]?.count, 1)
    }

    func testALayoutPickedWhileRecordingIsKept() {
        var t = Timeline(marks: [])
        t.frame = .tall
        let picked = SceneLayout().arranged(.speaker, has: [.me, .guest("guest-a")], main: .guest("guest-a"), .tall)
        let recorded = SceneFile(changes: [.init(at: 0, scene: SceneLayout()), .init(at: 5, scene: picked)])
        t.addLinkGuest("guest-a", name: "", in: "REC_1.mov", [.init(file: "REC_2.mov", offset: 0, length: 9)], layouts: recorded, has: [.me])
        XCTAssertNil(t.scenes?["REC_1.mov"])
        XCTAssertEqual(t.guests?[0].name, Guest.unnamed)

        // Never shown while recording, in a vertical frame: stacked.
        var u = Timeline(marks: [])
        u.frame = .tall
        u.addLinkGuest("guest-b", name: "Kim", in: "REC_1.mov", [.init(file: "REC_4.mov", offset: 0, length: 9)], layouts: SceneFile(), has: [.me])
        XCTAssertEqual(u.scenes?["REC_1.mov"]?.first?.scene.arrangement, .stack)
    }

    func testATakeOnDiskGetsItsGuest() throws {
        let folder = try temp(), movie = folder.appendingPathComponent("REC_20261217_100405.mov")
        let shot = Timeline.Picture(file: "REC_20261217_100410.mov", offset: -0.25, length: 30, from: "Sam", start: 0.25, end: 30)
        try Guest.attachLink(to: movie, id: "guest-a", name: "Sam", [shot])
        let t = try Edit.load(for: movie).timeline
        XCTAssertEqual(t?.guests?.first?.pictures?[movie.lastPathComponent], [shot])
        XCTAssertEqual(t?.scenes?[movie.lastPathComponent]?.first?.scene.arrangement, .side)
        // Again, with the same file: nothing changes.
        try Guest.attachLink(to: movie, id: "guest-a", name: "Sam", [shot])
        XCTAssertEqual(try Edit.load(for: movie).timeline, t)
    }
}
