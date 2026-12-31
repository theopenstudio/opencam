import Foundation

/// What OpenCam tells the host page: `window.opencam.receive(message)`. The same as `FromApp` in `Web/src/core/protocol.ts`.
package enum FromApp: Equatable {
    /// Joins the call with OpenCam's own camera and mic, asked for at exactly the size OpenCam uses so the camera is never switched.
    case connect(server: String, token: String, camera: Camera?, mic: Mic?, fit: Fit, name: String)
    /// Every guest records this part of the take. A new part stops the last one first.
    case record(take: String, part: Int)
    case stop(take: String, part: Int)
    /// OpenCam wrote this piece, so the guest can let it go.
    case ack(guest: String, key: String)
    case mute(mic: Bool?, camera: Bool?)
    /// The camera or mic changed, came on or went off during the call. nil: off.
    case devices(camera: Camera?, mic: Mic?)
    /// How loud guests play, 0 to 1.
    case volume(Double)
    case fit(Fit)
    /// Where the page draws each guest, as fractions of its view from the top left, and in circles or not. nil: in a grid.
    case places([String: CGRect]?, round: Bool)
    /// What is shared now goes to the guests as a picture of its own. nil: nothing is.
    case screen(Screen?)
    /// There is a new picture of it.
    case picture
    /// Passes on what somebody wrote. `to`: one guest, or everyone. `but`: whoever wrote it.
    case chat(to: String?, but: String?, name: String, text: String)
    /// How loud you hear one guest. No recording changes.
    case guestVolume(guest: String, Double)
    /// Turns the mic off for one guest, or everyone. They can turn it on again.
    case hush(guest: String?)
    /// Shows a reaction to the guests. `but`: whoever sent it.
    case react(emoji: String, but: String?)
    /// Everybody you let in: the guest, and which visit of theirs. The page sends your picture, sound and screen to nobody else, and takes nothing from them.
    case letIn([String: String])
    /// How somebody at the door looks, as their page sent it: base64 of a small JPEG. The page draws it and answers with `knock`.
    case face(guest: String, data: String)
    /// Takes one guest out. What they recorded keeps coming.
    case remove(guest: String)
    /// The call is over: guests send what they still have, then leave. `open`: the room stays, and their links work again next time.
    case end(open: Bool)
    case leave(open: Bool)

    package struct Camera: Equatable {
        package var label: String?, width: Int?, height: Int?, fps: Double?
        package init(label: String?, width: Int?, height: Int?, fps: Double?) {
            self.label = label
            self.width = width
            self.height = height
            self.fps = fps
        }
    }

    package struct Screen: Equatable {
        package var url: String, width: Int, height: Int, fps: Double
        package var share: String
        package init(url: String, width: Int, height: Int, fps: Double, share: String = "") {
            self.share = share
            (self.url, self.width, self.height, self.fps) = (url, width, height, fps)
        }
    }

    package struct Mic: Equatable {
        package var label: String?
        package init(label: String?) { self.label = label }
    }

    package enum Fit: String { case cover, contain }

    private static func source(_ camera: Camera?) -> [String: Any] {
        guard let camera else { return ["kind": "none"] }
        var out: [String: Any] = ["kind": "device"]
        if let v = camera.label { out["label"] = v }
        if let v = camera.width, v > 0 { out["width"] = v }
        if let v = camera.height, v > 0 { out["height"] = v }
        if let v = camera.fps, v.isFinite, v > 0 { out["fps"] = v }
        return out
    }

    private static func source(_ mic: Mic?) -> Any { mic.map { m in m.label.map { ["label": $0] } ?? [String: Any]() } ?? NSNull() }

    /// As a script argument: text, numbers, true and false, lists and dictionaries only.
    package var message: [String: Any] {
        switch self {
        case let .connect(server, token, camera, mic, fit, name):
            return ["type": "connect", "url": server, "token": token, "camera": Self.source(camera), "mic": Self.source(mic), "fit": fit.rawValue, "name": name]
        case let .devices(camera, mic): return ["type": "devices", "camera": Self.source(camera), "mic": Self.source(mic)]
        case let .record(take, part): return ["type": "record", "take": take, "part": part]
        case let .stop(take, part): return ["type": "stop", "take": take, "part": part]
        case let .ack(guest, key): return ["type": "ack", "guest": guest, "key": key]
        case let .mute(mic, camera):
            var out: [String: Any] = ["type": "mute"]
            if let mic { out["mic"] = mic }
            if let camera { out["camera"] = camera }
            return out
        case let .volume(v):
            let value: Double = v.isFinite ? min(max(v, 0), 1) : 1
            return ["type": "volume", "value": value]
        case let .fit(fit): return ["type": "fit", "fit": fit.rawValue]
        case let .places(places, round):
            let rects = places?.mapValues { ["x": Double($0.minX), "y": Double($0.minY), "width": Double($0.width), "height": Double($0.height)] }
            return ["type": "places", "places": rects.map { $0 as Any } ?? NSNull(), "round": round]
        case let .screen(s): return ["type": "screen", "screen": s.map { ["url": $0.url, "width": $0.width, "height": $0.height, "fps": $0.fps, "share": $0.share] as [String: Any] } ?? NSNull()]
        case .picture: return ["type": "picture"]
        case let .chat(to, but, name, text):
            var out: [String: Any] = ["type": "chat", "to": to ?? NSNull(), "name": name, "text": text]
            if let but { out["but"] = but }
            return out
        case let .guestVolume(guest, v): return ["type": "volume", "guest": guest, "value": v.isFinite ? min(max(v, 0), 1) : 1]
        case let .hush(guest): return ["type": "hush", "guest": guest ?? NSNull()]
        case let .react(emoji, but):
            var out: [String: Any] = ["type": "react", "emoji": emoji]
            if let but { out["but"] = but }
            return out
        case let .letIn(guests): return ["type": "let", "guests": guests.sorted { $0.key < $1.key }.map { ["guest": $0.key, "visit": $0.value] }]
        case let .face(guest, data): return ["type": "face", "guest": guest, "data": data]
        case let .remove(guest): return ["type": "remove", "guest": guest]
        case let .end(open): return ["type": "end", "open": open]
        case let .leave(open): return ["type": "leave", "open": open]
        }
    }
}

/// What the host page tells OpenCam, through the script message handler `opencam`. The same as `ToApp` in the protocol,
/// checked again here: guests and takes become folder names, and numbers become file names.
package enum ToApp: Equatable {
    case ready(version: Int)
    case state(CallState)
    /// Host page time = the guest's time + offset, give or take error, in milliseconds.
    case clock(guest: String, offset: Double, error: Double)
    /// A guest's recorder started a segment. `at` is on the host page's clock.
    case guestRecording(SegmentStart)
    case guestStopped(guest: String, take: String, part: Int, segment: Int, chunks: Int, bytes: Int, why: String)
    case piece(Piece)
    case screenPiece(Piece)
    case point(guest: String, visit: String, share: String, x: Double, y: Double, click: Bool)
    case screenPreview(guest: String, picture: Data)
    /// What a guest still has to send.
    case upload(guest: String, chunks: Int, bytes: Int, sent: Int)
    /// A guest wrote something. `only`: just for the host.
    case chat(guest: String, text: String, only: Bool)
    /// How loud each guest is, 0 to 1.
    case levels([String: Double])
    /// A guest sent a reaction.
    case react(guest: String, emoji: String)
    /// How somebody who waits looks now: a small JPEG.
    case knock(guest: String, picture: Data)
    case error(code: String, message: String, guest: String?)
    case log(String)

    package static let version = 1

    /// From a script message's body, or nil when it isn't one or doesn't check out.
    package static func read(_ body: Any) -> ToApp? {
        guard JSONSerialization.isValidJSONObject(body), let data = try? JSONSerialization.data(withJSONObject: body) else { return nil }
        return read(json: data)
    }

    package static func read(json: Data) -> ToApp? {
        guard let w = try? JSONDecoder().decode(Wire.self, from: json) else { return nil }
        return w.message
    }
}

/// The room as the host page sees it.
package struct CallState: Equatable {
    package enum Room: String { case idle, connecting, connected, reconnecting, disconnected }
    package var room: Room
    package var guests: [CallGuest]
    /// Who asks to come in. They see and hear nothing yet.
    package var waiting: [CallKnock]
    /// Whether the host's own mic and camera go out to the call.
    package var mic: Bool, camera: Bool
    package var why: String?

    package init(room: Room, guests: [CallGuest] = [], waiting: [CallKnock] = [], mic: Bool = false, camera: Bool = false, why: String? = nil) {
        self.room = room
        self.guests = guests
        self.waiting = waiting
        self.mic = mic
        self.camera = camera
        self.why = why
    }
}

/// Somebody who opened their link and asks to come in.
package struct CallKnock: Equatable, Identifiable {
    package var id: String
    package var name: String
    /// Made from the email they typed (`GuestEmail.proof`). Empty until their page has said it.
    package var proof: String
    /// The call server's own name for this time they came. Somebody who leaves and is back at once is a new visit.
    package var visit: String

    package init(id: String, name: String, proof: String, visit: String = "") {
        self.id = id
        self.name = name
        self.proof = proof
        self.visit = visit
    }
}

package struct CallGuest: Equatable, Identifiable {
    package var id: String
    package var name: String
    package var camera: Bool, mic: Bool
    /// Their browser makes the full quality copy.
    package var canRecord: Bool
    /// excellent, good, poor, lost or unknown.
    package var quality: String
    /// The call server's own name for this time they came, as in `CallKnock`.
    package var visit: String

    /// Pieces of their sound or picture are really missing.
    package var isWeak: Bool { quality == "poor" || quality == "lost" }

    package init(id: String, name: String, camera: Bool = true, mic: Bool = true, canRecord: Bool = true, quality: String = "unknown", visit: String = "") {
        self.id = id
        self.name = name
        self.camera = camera
        self.mic = mic
        self.canRecord = canRecord
        self.quality = quality
        self.visit = visit
    }
}

/// When a guest's segment started.
package struct SegmentStart: Equatable, Codable {
    package var guest: String, take: String
    package var part: Int, segment: Int
    /// Milliseconds on the host page's clock, give or take `error`.
    package var at: Double, error: Double
    package var mime: String
    package var width: Int, height: Int
}

/// One piece of a guest's recording: their own full quality copy, or the call quality copy the host page makes of them.
/// The pieces of a segment, joined in order, are one MP4 file. The last one of a segment is empty and `final`.
package struct Piece: Equatable {
    package enum Kind: String, Codable { case full, backup }
    package var kind: Kind
    package var guest: String, take: String
    package var part: Int, segment: Int, seq: Int
    package var final: Bool
    package var mime: String
    /// When its segment started, in milliseconds: on the guest's clock for `full`, on the host page's for `backup`.
    package var at: Double
    package var data: Data

    package init(kind: Kind, guest: String, take: String, part: Int, segment: Int, seq: Int, final: Bool, mime: String = "video/mp4", at: Double = 0, data: Data) {
        self.kind = kind
        self.guest = guest
        self.take = take
        self.part = part
        self.segment = segment
        self.seq = seq
        self.final = final
        self.mime = mime
        self.at = at
        self.data = data
    }

    /// `take/part/segment/seq`, as the guest knows it.
    package var key: String { "\(take)/\(part)/\(segment)/\(seq)" }

    /// A whole piece is at most this big: two seconds at 20 Mbit/s is 5 MB.
    package static let most = 64 * 1024 * 1024
}

/// The JSON, read with every check the protocol makes.
private struct Wire: Decodable {
    let message: ToApp?

    private enum K: String, CodingKey {
        case type, version, room, guests, mic, camera, why, guest, offset, error, take, part, segment, at, mime, width, height
        case visit, share, x, y, click
        case chunks, bytes, sent, key, seq, final, data, code, message, to, text, emoji, levels, waiting, picture
    }

    private struct GuestWire: Decodable {
        let identity: String, name: String?
        let camera: Bool?, mic: Bool?, canRecord: Bool?, quality: String?, visit: String?
    }

    private struct KnockWire: Decodable { let identity: String, name: String?, proof: String?, visit: String? }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        func text(_ k: K, most: Int = 200) -> String? { (try? c.decode(String.self, forKey: k)).map { String($0.prefix(most)) } }
        func number(_ k: K) -> Double? { (try? c.decode(Double.self, forKey: k)).flatMap { $0.isFinite ? $0 : nil } }
        /// A plain count, as file names take it.
        func count(_ k: K, most: Int) -> Int? {
            guard let v = number(k), v >= 0, v <= Double(most), v == v.rounded() else { return nil }
            return Int(v)
        }
        func guest() -> String? { text(.guest, most: 60).flatMap { CallNames.isGuest($0) ? $0 : nil } }
        func take() -> String? { text(.take, most: 130).flatMap { CallNames.isTake($0) ? $0 : nil } }

        switch text(.type, most: 40) {
        case "ready":
            message = .ready(version: count(.version, most: 1_000) ?? 0)
        case "state":
            guard let room = text(.room).flatMap(CallState.Room.init) else { message = nil; return }
            let guests = ((try? c.decode([GuestWire].self, forKey: .guests)) ?? []).compactMap { g -> CallGuest? in
                guard CallNames.isGuest(g.identity) else { return nil }
                return CallGuest(id: g.identity, name: String((g.name ?? "").prefix(80)), camera: g.camera ?? false, mic: g.mic ?? false,
                                 canRecord: g.canRecord ?? false, quality: String((g.quality ?? "unknown").prefix(20)), visit: String((g.visit ?? "").prefix(80)))
            }
            let waiting = ((try? c.decode([KnockWire].self, forKey: .waiting)) ?? []).filter { CallNames.isGuest($0.identity) }
                .map { CallKnock(id: $0.identity, name: String(($0.name ?? "").prefix(80)), proof: String(($0.proof ?? "").prefix(80)), visit: String(($0.visit ?? "").prefix(80))) }
            message = .state(.init(room: room, guests: guests, waiting: waiting, mic: (try? c.decode(Bool.self, forKey: .mic)) ?? false,
                                   camera: (try? c.decode(Bool.self, forKey: .camera)) ?? false, why: text(.why)))
        case "clock":
            guard let guest = guest(), let offset = number(.offset), let error = number(.error), error >= 0 else { message = nil; return }
            message = .clock(guest: guest, offset: offset, error: error)
        case "guestRecording":
            guard let guest = guest(), let take = take(), let part = count(.part, most: 100_000), let segment = count(.segment, most: 10_000),
                  let at = number(.at) else { message = nil; return }
            message = .guestRecording(.init(guest: guest, take: take, part: part, segment: segment, at: at, error: max(0, number(.error) ?? 1_000),
                                            mime: text(.mime, most: 120) ?? "", width: count(.width, most: 100_000) ?? 0, height: count(.height, most: 100_000) ?? 0))
        case "guestStopped":
            guard let guest = guest(), let take = take(), let part = count(.part, most: 100_000), let segment = count(.segment, most: 10_000) else { message = nil; return }
            message = .guestStopped(guest: guest, take: take, part: part, segment: segment, chunks: count(.chunks, most: 10_000_000) ?? 0,
                                    bytes: count(.bytes, most: Int.max / 2) ?? 0, why: text(.why) ?? "")
        case "full", "backup", "screenPiece":
            let kind: Piece.Kind = text(.type) == "full" ? .full : .backup
            guard let guest = guest(), let take = take(), let part = count(.part, most: 100_000), let segment = count(.segment, most: 10_000),
                  let seq = count(.seq, most: 10_000_000), let final = try? c.decode(Bool.self, forKey: .final), let at = number(.at),
                  let mime = text(.mime, most: 120), mime.hasPrefix("video/mp4"),
                  let base64 = try? c.decode(String.self, forKey: .data), base64.utf8.count <= Piece.most / 3 * 4 + 4,
                  let data = Data(base64Encoded: base64), data.count <= Piece.most else { message = nil; return }
            let piece = Piece(kind: kind, guest: guest, take: take, part: part, segment: segment, seq: seq, final: final, mime: mime, at: at, data: data)
            // A full piece names itself, and the name has to be what its fields say.
            if kind == .full, text(.key, most: 200) != piece.key { message = nil; return }
            message = text(.type) == "screenPiece" ? .screenPiece(piece) : .piece(piece)
        case "upload":
            guard let guest = guest() else { message = nil; return }
            message = .upload(guest: guest, chunks: count(.chunks, most: 10_000_000) ?? 0, bytes: count(.bytes, most: Int.max / 2) ?? 0,
                              sent: count(.sent, most: Int.max / 2) ?? 0)
        case "chat":
            guard let guest = guest(), let words = text(.text, most: ChatLine.most).flatMap(ChatLine.clean) else { message = nil; return }
            // Anything unclear is private.
            message = .chat(guest: guest, text: words, only: text(.to) != "all")
        case "levels":
            let all = (try? c.decode([String: Double].self, forKey: .levels)) ?? [:]
            message = .levels(all.filter { CallNames.isGuest($0.key) && $0.value.isFinite }.mapValues { min(max($0, 0), 1) })
        case "point":
            guard let guest = guest(), let visit = text(.visit), !visit.isEmpty, let share = text(.share), !share.isEmpty,
                  let x = number(.x), let y = number(.y), (0...1).contains(x), (0...1).contains(y),
                  let click = try? c.decode(Bool.self, forKey: .click) else { message = nil; return }
            message = .point(guest: guest, visit: visit, share: share, x: x, y: y, click: click)
        case "react":
            guard let guest = guest(), let emoji = text(.emoji, most: 8) else { message = nil; return }
            message = .react(guest: guest, emoji: emoji)
        case "knock", "screenPreview":
            guard let guest = guest(), let base64 = try? c.decode(String.self, forKey: .picture), base64.utf8.count < 400_000, let picture = Data(base64Encoded: base64) else { message = nil; return }
            message = text(.type) == "screenPreview" ? .screenPreview(guest: guest, picture: picture) : .knock(guest: guest, picture: picture)
        case "error":
            message = .error(code: text(.code, most: 40) ?? "", message: text(.message) ?? "", guest: guest())
        case "log":
            message = .log(text(.message, most: 500) ?? "")
        default:
            message = nil
        }
    }
}
