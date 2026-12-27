import Editing
import Foundation
import Security

/// One door to AI that the person runs themselves, for all their own apps: an address and a key. It asks Claude and ChatGPT for OpenCam and keeps its own log of it.
/// Off until they turn it on. On, whatever would go through Claude Code or Codex goes through it, and never around it when it fails.
package enum Gateway {
    package typealias Send = Claude.Send

    package static let onKey = "aiGateway", addressKey = "aiGatewayAddress"
    /// The longest it may take, in seconds.
    static let limit = 900

    package static func isOn(_ d: UserDefaults) -> Bool { d.bool(forKey: onKey) }

    /// The AIs that go through it: the two that use a plan. A key of the person's own and what runs on this Mac don't.
    package static func carries(_ e: AIEngine) -> Bool { e == .plan || e == .chatgpt }

    /// What was typed, as an address. nil: not one the key and the words may be sent to, which is https anywhere, or http on this Mac.
    package static func address(_ text: String) -> URL? {
        var clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while clean.hasSuffix("/") { clean.removeLast() }
        guard let url = URL(string: clean), let host = url.host(), !host.isEmpty, url.user() == nil, url.password() == nil, url.query() == nil, url.fragment() == nil else { return nil }
        switch url.scheme?.lowercased() {
        case "https": return url
        case "http": return ["localhost", "127.0.0.1"].contains(host.lowercased()) ? url : nil
        default: return nil
        }
    }

    // MARK: Asking

    /// What the gateway calls a model. Claude's are the same names. It has one ChatGPT, and picks which itself.
    static func model(_ e: AIEngine, _ picked: String?) -> String {
        guard e == .plan else { return "chatgpt" }
        return picked.flatMap { ClaudeCode.models.contains($0) ? $0 : nil } ?? ClaudeCode.model
    }

    static func request(_ at: URL, key: String, model: String, system: String, text: String, schema: String, label: String) throws -> URLRequest {
        var out = URLRequest(url: at.appendingPathComponent("v1/ask"), timeoutInterval: Double(limit) + 30)
        out.httpMethod = "POST"
        out.setValue("application/json", forHTTPHeaderField: "Content-Type")
        out.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        out.httpBody = try JSONSerialization.data(withJSONObject: ["model": model, "system": system, "input": text, "label": label, "effort": "high", "seconds": limit,
                                                                  "schema": JSONSerialization.jsonObject(with: Data(schema.utf8))] as [String: Any])
        return out
    }

    private struct Reply: Decodable { let output: String, model: String? }
    private struct Wrong: Decodable { let error: String }

    static func trouble(_ data: Data, _ status: Int) -> Trouble {
        if status == 401 { return Trouble("Your AI gateway didn't accept the key. Check it in Settings, AI, Connections.") }
        let why = (try? JSONDecoder().decode(Wrong.self, from: data))?.error ?? ""
        return Trouble("Your AI gateway said: " + (why.isEmpty ? "error \(status)." : String(why.prefix(300))))
    }

    static func answer(_ data: Data, _ status: Int) throws -> (json: Data, model: String?) {
        guard status == 200 else { throw trouble(data, status) }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data), (try? JSONSerialization.jsonObject(with: Data(reply.output.utf8))) is [String: Any] else {
            throw Trouble("The answer from your AI gateway couldn't be read. Try again.")
        }
        return (Data(reply.output.utf8), reply.model)
    }

    /// Where it is and the key for it, or what is missing.
    private static func door(_ d: UserDefaults, _ key: () -> String?) throws -> (URL, String) {
        guard let at = address(d.string(forKey: addressKey) ?? "") else { throw Trouble("Your AI gateway has no address yet. Add it in Settings, AI, Connections, or turn it off there.") }
        guard let key = key(), !key.isEmpty else { throw Trouble("Your AI gateway has no key yet. Add it in Settings, AI, Connections, or turn it off there.") }
        return (at, key)
    }

    /// How to ask this AI through the gateway. nil: it is off, or this AI doesn't go through it. `label` says in the gateway's log what it was for.
    package static func way(_ e: AIEngine, model picked: String?, label: String, _ d: UserDefaults, key: @escaping @Sendable () -> String? = { GatewayKey.read() }, send: @escaping Send = Gateway.send) -> ClaudeCode.Run? {
        guard isOn(d), carries(e) else { return nil }
        let door = Result { try door(d, key) }, name = model(e, picked)
        return { system, text, schema in
            let (at, key) = try door.get()
            let (data, status) = try await send(request(at, key: key, model: name, system: system, text: text, schema: schema, label: label))
            let out = try answer(data, status)
            if e == .plan { ClaudeCode.last = (out.model ?? name, "high") } else { Codex.Memory.shared.last = (out.model ?? name, "high") }
            return out.json
        }
    }

    // MARK: Whether it works

    private struct Models: Decodable { struct One: Decodable { let id: String }; let data: [One] }

    /// Which of the two it lets this app use. Asks no AI.
    package static func open(_ d: UserDefaults, key: () -> String? = GatewayKey.read, send: Send = Gateway.send) async throws -> Set<AIEngine> {
        let (at, key) = try door(d, key)
        var ask = URLRequest(url: at.appendingPathComponent("v1/models"), timeoutInterval: 10)
        ask.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        let (data, status) = try await send(ask)
        guard status == 200 else { throw trouble(data, status) }
        guard let list = try? JSONDecoder().decode(Models.self, from: data) else { throw Trouble("There is no AI gateway at that address.") }
        let ids = Set(list.data.map(\.id))
        return Set([ids.isDisjoint(with: ClaudeCode.models) ? nil : AIEngine.plan, ids.contains("chatgpt") ? .chatgpt : nil].compactMap { $0 })
    }

    /// A key must not follow to another address.
    private final class Stay: NSObject, URLSessionTaskDelegate {
        func urlSession(_: URLSession, task _: URLSessionTask, willPerformHTTPRedirection _: HTTPURLResponse, newRequest _: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
    }

    package static let send: Send = { request in
        do {
            let (data, response) = try await URLSession.shared.data(for: request, delegate: Stay())
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            throw Trouble(error.code == .timedOut ? "Your AI gateway took too long. Try again." : "Your AI gateway doesn't answer. Turn it on, or turn it off in Settings, AI, Connections.")
        }
    }
}

/// The key for the gateway, in the login keychain.
package enum GatewayKey {
    private static let what: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "local.recorder.gateway", kSecAttrAccount as String: "key"]

    private static let lock = NSLock()
    nonisolated(unsafe) private static var kept: String?

    /// Asked of the keychain once while the app runs, because whether the gateway answers is checked each time the app comes to the front.
    package static func read() -> String? {
        if let known = lock.withLock({ kept }) { return known }
        let found = find()
        lock.withLock { kept = found }
        return found
    }

    private static func find() -> String? {
        var out: CFTypeRef?
        guard SecItemCopyMatching(what.merging([kSecReturnData as String: true]) { $1 } as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Whether there is one, without asking to see it.
    package static var there: Bool { SecItemCopyMatching(what as CFDictionary, nil) == errSecSuccess }

    @discardableResult package static func save(_ key: String) -> Bool {
        SecItemDelete(what as CFDictionary)
        lock.withLock { kept = nil }
        let clean = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return true }
        return SecItemAdd(what.merging([kSecValueData as String: Data(clean.utf8), kSecAttrLabel as String: "OpenCam, AI gateway"]) { $1 } as CFDictionary, nil) == errSecSuccess
    }
}
