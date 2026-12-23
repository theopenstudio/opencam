import Foundation

/// Takes passwords, keys and tokens out of what is about to be written down.
package enum LogRedaction {
    package static let gone = "[removed]"

    /// Things that are a secret by how they look.
    private static let shapes: [NSRegularExpression] = [
        #"-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?(-----END [A-Z ]*PRIVATE KEY-----|$)"#,
        #"\b(sk|pk|rk|whsec|sess)[-_][A-Za-z0-9_-]{16,}"#,
        #"\b(gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|glpat-[A-Za-z0-9_-]{16,}|npm_[A-Za-z0-9]{20,}|xox[a-z]-[A-Za-z0-9-]{10,}|hf_[A-Za-z0-9]{20,}|lin_api_[A-Za-z0-9]{20,}|phx_[A-Za-z0-9]{20,}|dop_v1_[a-f0-9]{20,}|AIza[A-Za-z0-9_-]{30,}|ya29\.[A-Za-z0-9_-]{20,}|(AKIA|ASIA)[A-Z0-9]{16})"#,
        #"\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}(\.[A-Za-z0-9_-]*)?"#,
    ].map { try! NSRegularExpression(pattern: $0) }

    /// Things that are a secret by what is said before them. The second part goes.
    private static let named: [NSRegularExpression] = [
        #"(?i)(\b(?:bearer|basic|token)\s+)([A-Za-z0-9._~+/=-]{12,})"#,
        #"(?i)([A-Za-z0-9_.-]*(?:api[_-]?key|apikey|secret|token(?!s\W*\d)|passw(?:or)?d|passphrase|credential|private[_-]?key|access[_-]?key|auth[_-]?key|client[_-]?key)[A-Za-z0-9_.-]*\\?["']?\s*(?:=>|[:=])\s*\\?["']?)((?!\[removed\]|true\b|false\b|null\b|nil\b|\$)[^\s"'\\,;&})]{4,})"#,
        #"(?i)((?:--?(?:password|token|api-key|key|secret)|-u)(?:\s+|=)["']?)((?!\[removed\])[^\s"']{6,})"#,
        #"(?i)(\b(?:cookie|authorization|x-api-key|x-auth-token)["']?\s*[:=]\s*["']?)((?!\[removed\])[^"'\r\n]{4,})"#,
        // Someone's name and password in a web address.
        #"([a-zA-Z][a-zA-Z0-9+.-]*://)([^\s/@:]*:[^\s/@]+)(?=@)"#,
        // And in what follows its question mark.
        #"(?i)([?&](?:key|sig|signature|auth|code|access_token|x-amz-[a-z-]+)=)([^&\s"']{6,})"#,
    ].map { try! NSRegularExpression(pattern: $0) }

    package static func strip(_ text: String) -> String {
        var out = text
        for r in named { out = r.stringByReplacingMatches(in: out, range: NSRange(out.startIndex..., in: out), withTemplate: "$1" + gone) }
        for r in shapes { out = r.stringByReplacingMatches(in: out, range: NSRange(out.startIndex..., in: out), withTemplate: gone) }
        return out
    }

    private static let name = try! NSRegularExpression(pattern: #"(?i)^(.*[_-])?(api[_-]?key|apikey|secret|(access|refresh|auth|id|oauth|session|bearer)?[_-]?token|password|passwd|passphrase|credentials?|private[_-]?key|access[_-]?key|authorization|cookie|signature)$"#)

    /// A whole JSON value. What is under a name like `password` goes, whatever it looks like.
    static func strip(json value: Any, under key: String = "") -> Any {
        switch value {
        case let all as [String: Any]:
            // A picture, as a page of letters, says nothing here.
            if all["type"] as? String == "base64", let data = all["data"] as? String { return ["type": "base64", "media_type": all["media_type"] ?? "", "data": "[left out, \(data.count) letters]"] }
            return Dictionary(all.map { (strip($0), strip(json: $1, under: $0)) }, uniquingKeysWith: { $1 })
        case let all as [Any]: return all.map { strip(json: $0, under: key) }
        case let text as String:
            // Claude Code's own ids are needed, and are no secret.
            if ["uuid", "session_id", "parent_tool_use_id", "tool_use_id", "id"].contains(key) { return text }
            if !text.isEmpty, name.firstMatch(in: key, range: NSRange(key.startIndex..., in: key)) != nil { return gone }
            return strip(text)
        default: return value
        }
    }

    /// A line of JSON, or of anything.
    package static func strip(line: Data) -> Data {
        if let all = try? JSONSerialization.jsonObject(with: line, options: .fragmentsAllowed),
           let out = try? JSONSerialization.data(withJSONObject: strip(json: all), options: [.sortedKeys, .withoutEscapingSlashes, .fragmentsAllowed]) { return out }
        return Data(strip(String(decoding: line, as: UTF8.self)).utf8)
    }
}
