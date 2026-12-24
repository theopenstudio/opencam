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

    private static func ask(_ what: String, _ body: [String: String], server: String, token: String) -> URLRequest? {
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
        guard let url = parts.url, let data = try? JSONEncoder().encode(body) else { return nil }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.httpBody = data
        return request
    }
}
