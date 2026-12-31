import Foundation

/// What only the call server can do: close a room for everybody, and take one person out. OpenCam asks it itself, with a token that lasts a minute.
/// The page tells guests first. This is for whoever didn't hear it, so nobody is left in a call that is over.
package enum CallServer {
    /// Closes the room. Whoever is in it is told that it's gone.
    package static func close(room: String, server: String, key: String, secret: String, now: Date = Date()) -> URLRequest? {
        ask("DeleteRoom", ["room": room], server: server, token: CallToken.admin(key: key, secret: secret, room: room, now: now))
    }

    /// Takes one guest out.
    package static func remove(guest: String, room: String, server: String, key: String, secret: String, now: Date = Date()) -> URLRequest? {
        ask("RemoveParticipant", ["room": room, "identity": guest], server: server, token: CallToken.admin(key: key, secret: secret, room: room, now: now))
    }

    /// Somebody who was taken out: from now on they see and hear nobody, and nobody sees or hears them. What is left of their recording still comes.
    package static func quiet(guest: String, room: String, server: String, key: String, secret: String, now: Date = Date()) -> URLRequest? {
        ask("UpdateParticipant", ["room": room, "identity": guest, "permission": [
            "canSubscribe": false, "canPublish": false, "canPublishData": true, "canUpdateMetadata": false,
        ] as [String: Any]], server: server, token: CallToken.admin(key: key, secret: secret, room: room, now: now))
    }

    /// Exactly what the pass in a link gives (`CallToken.waiting`): they show their camera, and see and hear nobody.
    /// Somebody who kept a better pass from another time and only says that they wait has no more than that either.
    package static func wait(guest: String, room: String, server: String, key: String, secret: String, now: Date = Date()) -> URLRequest? {
        ask("UpdateParticipant", ["room": room, "identity": guest, "permission": [
            "canSubscribe": false, "canPublish": true, "canPublishData": false, "canUpdateMetadata": true, "canPublishSources": ["CAMERA"],
        ] as [String: Any]], server: server, token: CallToken.admin(key: key, secret: secret, room: room, now: now))
    }

    /// Gives somebody who waits the call: they see, hear, talk and send their recording.
    package static func admit(guest: String, room: String, server: String, key: String, secret: String, now: Date = Date()) -> URLRequest? {
        ask("UpdateParticipant", ["room": room, "identity": guest, "permission": [
            "canSubscribe": true, "canPublish": true, "canPublishData": true, "canUpdateMetadata": true, "canPublishSources": ["CAMERA", "MICROPHONE", "SCREEN_SHARE"],
        ] as [String: Any]], server: server, token: CallToken.admin(key: key, secret: secret, room: room, now: now))
    }

    package static func endHours(room: String, server: String, key: String, secret: String) -> URLRequest? {
        ask("UpdateParticipant", ["room": room, "identity": CallNames.host, "metadata": "{}"],
            server: server, token: CallToken.admin(key: key, secret: secret, room: room))
    }

    /// Whoever is in the room, or comes before it goes, is told that it's closed for good and not only empty.
    package static func markClosed(room: String, server: String, key: String, secret: String, now: Date = Date()) -> URLRequest? {
        ask("UpdateRoomMetadata", ["room": room, "metadata": #"{"closed":true}"#], server: server, token: CallToken.admin(key: key, secret: secret, room: room, now: now))
    }

    /// Which of these rooms somebody is in now.
    package static func rooms(_ names: [String], server: String, key: String, secret: String, now: Date = Date()) -> URLRequest? {
        ask("ListRooms", ["names": names], server: server, token: CallToken.admin(key: key, secret: secret, room: "", now: now))
    }

    package static func people(in room: String, server: String, key: String, secret: String, now: Date = Date()) -> URLRequest? {
        ask("ListParticipants", ["room": room], server: server, token: CallToken.admin(key: key, secret: secret, room: room, now: now))
    }

    /// The answer to `rooms`: their names, of rooms and of their links' waiting rooms.
    package static func readRooms(_ data: Data) -> [String]? {
        struct Answer: Decodable { struct Room: Decodable { var name: String }; var rooms: [Room]? }
        return (try? JSONDecoder().decode(Answer.self, from: data)).map { ($0.rooms ?? []).map(\.name).filter { CallNames.isRoom($0) || CallNames.isDoor($0) } }
    }

    /// The answer to `people`: who is in, without you, and who waits.
    package static func readPeople(_ data: Data) -> (inside: [CallKnock], waiting: [CallKnock])? {
        struct Answer: Decodable {
            struct Person: Decodable {
                struct Permission: Decodable { var canSubscribe: Bool?, can_subscribe: Bool? }
                var sid: String?, identity: String, name: String?, attributes: [String: String]?, permission: Permission?
            }
            var participants: [Person]?
        }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { return nil }
        var inside: [CallKnock] = [], waiting: [CallKnock] = []
        for p in answer.participants ?? [] where CallNames.isGuest(p.identity) {
            let one = CallKnock(id: p.identity, name: CallNames.clean(p.name ?? ""), proof: String((p.attributes?["proof"] ?? "").prefix(80)), visit: String((p.sid ?? "").prefix(80)))
            if p.permission?.canSubscribe ?? p.permission?.can_subscribe ?? false { inside.append(one) } else { waiting.append(one) }
        }
        return (inside, waiting)
    }

    static func ask(_ what: String, _ body: [String: Any], server: String, token: String) -> URLRequest? {
        guard var parts = URLComponents(string: server), let host = parts.host, !host.isEmpty else { return nil }
        // The secret's own work goes only over a safe line, or to this Mac.
        switch parts.scheme {
        case "wss", "https": parts.scheme = "https"
        case "ws", "http":
            guard ["localhost", "127.0.0.1"].contains(host) else { return nil }
            parts.scheme = "http"
        default: return nil
        }
        parts.path = "/twirp/livekit.RoomService/\(what)"
        parts.query = nil
        parts.fragment = nil
        guard let url = parts.url, let data = try? JSONSerialization.data(withJSONObject: body, options: .sortedKeys) else { return nil }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.httpBody = data
        return request
    }
}
