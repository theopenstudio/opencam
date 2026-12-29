import CoreGraphics
import Document

/// Says what in the lines of a picture is a key, a password or a code. Text read from a picture swaps letters (l and 1, O and 0), so both sides are folded to one alphabet before they are compared.
/// What it reads stays in memory: it is never logged or saved.
package enum KeyRules {
    package struct Line {
        package var text: String
        /// Fractions of the picture, from the top left.
        package var box: CGRect
        /// Where part of the text is, if the reader knows.
        package var part: (Range<String.Index>) -> CGRect?

        package init(_ text: String, box: CGRect, part: @escaping (Range<String.Index>) -> CGRect? = { _ in nil }) { (self.text, self.box, self.part) = (text, box, part) }
    }

    package struct Hit {
        package var kind: FoundKey.Kind
        package var name: String
        package var sure: Bool
        /// Only of the secret itself, not of the word beside it.
        package var boxes: [CGRect]
        /// Only in memory, to know the same thing again.
        var text: String
    }

    // MARK: One alphabet

    private static let alike: [Character: Character] = [
        "o": "0", "о": "0", "ο": "0", "l": "1", "i": "1", "|": "1", "7": "1", "і": "1", "ı": "1", "s": "5", "ѕ": "5", "b": "8", "в": "8", "z": "2",
        "_": "-", "–": "-", "—": "-", "−": "-", "‐": "-", "а": "a", "е": "e", "р": "p", "с": "c", "х": "x", "у": "y", "к": "k", "м": "m", "н": "h", "т": "t",
    ]

    /// Letters of other alphabets that look like ours: a code in a plain font is sometimes read with them.
    private static let latin: [Character: Character] = Dictionary(zip(
        "аАвВбеЕёзЗиИіІїјЈкКмМнНоОпПрРсСѕЅтТуУхХцчьЬгдԁԛԝαΑβΒεΕηΗιΙκΚμΜνΝοΟρΡτΤυΥχΧωγζΖıł",
        "aABB6eEe33uUiIijJkKmMhHoOnNpPcCsStTyYxXu4bBrgdqwaABBeEnHiIkKuMvNoOpPtTuYxXwyzZil").map { ($0, $1) }, uniquingKeysWith: { a, _ in a })

    private static func fold(_ c: Character) -> Character {
        let l = c.lowercased().first ?? c
        return alike[l] ?? l
    }

    static func fold(_ s: String) -> [Character] { s.map(fold) }

    /// The same thing read twice: a letter or two swapped, or only most of it read.
    package static func same(_ a: String, _ b: String) -> Bool {
        let x = fold(a).filter { $0 != " " }, y = fold(b).filter { $0 != " " }
        if x == y { return true }
        let (short, long) = x.count <= y.count ? (x, y) : (y, x)
        guard short.count >= 5 else { return false }
        if Double(short.count) >= 0.6 * Double(long.count), String(long).contains(String(short)) { return true }
        let most = Int(0.2 * Double(long.count))
        return long.count - short.count <= most && distance(short, long, anywhere: false) <= most
    }

    /// How many letters have to change. `anywhere`: `a` may sit anywhere inside `b`.
    private static func distance(_ a: [Character], _ b: [Character], anywhere: Bool) -> Int {
        guard !a.isEmpty, !b.isEmpty else { return anywhere ? a.count : max(a.count, b.count) }
        var row = Array(0...a.count), best = a.count
        for (j, c) in b.enumerated() {
            var corner = row[0]
            row[0] = anywhere ? 0 : j + 1
            for i in 1...a.count {
                let was = row[i]
                row[i] = min(row[i] + 1, row[i - 1] + 1, corner + (a[i - 1] == c ? 0 : 1))
                corner = was
            }
            best = min(best, row[a.count])
        }
        return anywhere ? best : row[a.count]
    }

    // MARK: A line, letter by letter

    private struct Row {
        let line: Line, raw: [Character], f: [Character], at: [String.Index]
        var box: CGRect { line.box }
        var n: Int { raw.count }

        init(_ line: Line) {
            self.line = line
            raw = line.text.map { KeyRules.latin[$0] ?? $0 }
            f = raw.map(KeyRules.fold)
            at = Array(line.text.indices) + [line.text.endIndex]
        }

        func text(_ r: Range<Int>) -> String { String(raw[r]) }

        func box(_ r: Range<Int>) -> CGRect {
            if let b = line.part(at[r.lowerBound]..<at[r.upperBound]) { return b }
            let w = box.width / CGFloat(max(n, 1))
            return CGRect(x: box.minX + w * CGFloat(r.lowerBound), y: box.minY, width: w * CGFloat(r.count), height: box.height)
        }

        /// The runs without spaces from `start` on.
        func words(from start: Int = 0) -> [Range<Int>] {
            var out: [Range<Int>] = [], a: Int?
            for i in start..<max(start, n) {
                if raw[i].isWhitespace { if let s = a { out.append(s..<i); a = nil } } else if a == nil { a = i }
            }
            if let s = a { out.append(s..<n) }
            return out
        }

        /// Without what is around a value: quotes, commas, brackets.
        func trimmed(_ r: Range<Int>) -> Range<Int> {
            var (a, b) = (r.lowerBound, r.upperBound)
            while a < b, "\"'`“”‘’([{<".contains(raw[a]) { a += 1 }
            while b > a, "\"'`“”‘’)]}>,;".contains(raw[b - 1]) { b -= 1 }
            return a..<b
        }

        func startsWord(_ i: Int) -> Bool { i == 0 || !(raw[i - 1].isLetter || raw[i - 1].isNumber) }

        /// Where `needle` (folded) ends if it is at `i`. A stray space is let through, and one may stand for a dash.
        func match(_ needle: [Character], at i: Int) -> Int? {
            var j = i, spaces = 0
            for c in needle {
                while j < n, j > i, f[j] == " ", c != " ", c != "-", spaces < 2 { j += 1; spaces += 1 }
                guard j < n, f[j] == c || c == "-" && f[j] == " " else { return nil }
                j += 1
            }
            return j
        }

        /// The folded letters and digits only.
        var letters: [Character] { f.filter { $0.isLetter || $0.isNumber } }
    }

    private struct Found {
        var kind: FoundKey.Kind, name: String, sure: Bool
        var parts: [(row: Int, range: Range<Int>)]
    }

    private struct Search {
        var rows: [Row]
        var found: [Found] = []

        /// The first rule that claims a place keeps it.
        mutating func add(_ kind: FoundKey.Kind, _ name: String, _ sure: Bool, _ parts: [(row: Int, range: Range<Int>)]) {
            let parts = parts.filter { !$0.range.isEmpty }
            guard !parts.isEmpty, !parts.contains(where: { p in taken(p.row, p.range) }) else { return }
            found.append(.init(kind: kind, name: name, sure: sure, parts: parts))
        }

        func taken(_ row: Int, _ range: Range<Int>) -> Bool { found.contains { $0.parts.contains { $0.row == row && $0.range.overlaps(range) } } }
    }

    package static func hits(in lines: [Line]) -> [Hit] {
        var s = Search(rows: lines.map(Row.init))
        privateKeys(&s)
        prefixed(&s)
        links(&s)
        named(&s)
        labelled(&s)
        keyed(&s)
        recovery(&s)
        cards(&s)
        codes(&s)
        lone(&s)
        wrapped(&s)
        return s.found.map { f in
            Hit(kind: f.kind, name: f.name, sure: f.sure, boxes: f.parts.map { s.rows[$0.row].box($0.range) }, text: f.parts.map { s.rows[$0.row].text($0.range) }.joined())
        }
    }

    // MARK: What a value looks like

    private static func isKeyChar(_ c: Character) -> Bool { c.isLetter || c.isNumber || "_-.+/=–—−".contains(c) }

    private static func isBase64(_ c: Character) -> Bool { c.isASCII && (c.isLetter || c.isNumber) || "+/=".contains(c) }

    /// Words joined by dashes, dots or underscores, as names in code are.
    private static func isWordy(_ s: [Character]) -> Bool {
        let parts = s.split(whereSeparator: { "-_./–—".contains($0) })
        return parts.count > 1 && parts.allSatisfy { p in p.allSatisfy { $0.isLowercase } || p.allSatisfy { $0.isUppercase } || p.count <= 4 && p.allSatisfy { $0.isNumber } }
    }

    /// Not a word or a name: it has digits, or capitals and small letters.
    private static func random(_ s: [Character]) -> Bool {
        (s.contains { $0.isNumber } || s.contains { $0.isLowercase } && s.contains { $0.isUppercase }) && !isWordy(s) && Set(s).count > 3
    }

    /// `userName`, `AuthenticationKey`: capitals in the middle of letters only.
    private static func isCamel(_ s: [Character]) -> Bool {
        guard s.allSatisfy({ $0.isLetter }), s.contains(where: { $0.isLowercase }) else { return false }
        return zip(s, s.dropFirst()).contains { $0.isLowercase && $1.isUppercase }
    }

    private static let placeholders: Set<String> = Set([
        "password", "changeme", "changeit", "yourpassword", "required", "optional", "null", "undefined", "true", "false", "none", "nil", "empty",
        "show", "hide", "example", "redacted", "string", "secret", "hidden", "forgot", "change", "reset", "update", "protected", "settings", "security",
        "manager", "strength", "sessions", "username", "enabled", "disabled", "generate", "remember", "continue", "submit", "cancel", "confirm",
        "current", "incorrect", "invalid", "missing", "expired", "value", "number", "boolean", "object", "token", "apikey",
    ].map { String(fold($0)) })

    private static let publishable = ["pk_live_", "pk_test_", "phc_"].map { fold($0) }

    private static func isPlaceholder(_ s: String) -> Bool {
        let l = s.lowercased()
        if placeholders.contains(String(fold(l.trimmingCharacters(in: .punctuationCharacters)))) { return true }
        if ["xxx", "***", "•••", "●●●", "···", "...", "…", "${", "{{", "process.env", "os.environ"].contains(where: l.contains) { return true }
        if ["your", "<", "$", "env.", "my_", "pk_live_", "pk_test_", "phc_"].contains(where: l.hasPrefix) || l.hasSuffix("here") { return true }
        return s.allSatisfy { "•●·*∙・.○⚫".contains($0) }
    }

    /// A number, a price, a date or a time.
    private static func isNumeric(_ s: String) -> Bool {
        s.contains { $0.isNumber } && s.allSatisfy { $0.isNumber || "$€£₪+-.,:/%#()".contains($0) }
    }

    // MARK: Private keys

    private static func below(_ rows: [Row], _ i: Int) -> [Int] {
        rows.indices.filter { rows[$0].box.midY > rows[i].box.maxY - rows[i].box.height * 0.25 && $0 != i }.sorted { rows[$0].box.minY < rows[$1].box.minY }
    }

    private static func privateKeys(_ s: inout Search) {
        let begin = fold("begin"), end = fold("end"), key = fold("privatekey")
        func says(_ r: Row, _ word: [Character]) -> Bool {
            let t = String(r.letters)
            return t.contains(String(word)) && t.contains(String(key)) && r.raw.filter { "-–—".contains($0) }.count >= 3
        }
        for i in s.rows.indices where says(s.rows[i], begin) {
            var parts: [(row: Int, range: Range<Int>)] = [(i, 0..<s.rows[i].n)], last = s.rows[i].box
            for j in below(s.rows, i) {
                let r = s.rows[j]
                guard r.box.minY - last.maxY < last.height * 2.5 else { break }
                guard r.box.minX < max(last.maxX, s.rows[i].box.maxX), r.box.maxX > s.rows[i].box.minX else { continue }
                let done = says(r, end), body = r.raw.filter { $0 != " " }
                guard done || body.count >= 4 && body.allSatisfy(isBase64) && r.words().count <= 3 else { break }
                parts.append((j, 0..<r.n))
                last = r.box
                if done { break }
            }
            s.add(.privateKey, "Private key", true, parts)
        }
    }

    // MARK: Known beginnings

    private struct Prefix {
        let needle: [Character], name: String, kind: FoundKey.Kind, least: Int

        init(_ p: String, _ name: String, _ least: Int, _ kind: FoundKey.Kind = .key) { (needle, self.name, self.least, self.kind) = (fold(p), name, least, kind) }
    }

    /// The longer of two that start alike comes first.
    private static let prefixes: [Prefix] = [
        .init("sk-ant-", "Anthropic key", 16), .init("sk-proj-", "OpenAI key", 16), .init("sk_live_", "Stripe key", 10), .init("sk_test_", "Stripe test key", 10),
        .init("rk_live_", "Stripe key", 10), .init("rk_test_", "Stripe test key", 10), .init("whsec_", "Webhook secret", 16),
        .init("github_pat_", "GitHub token", 20, .token), .init("ghp_", "GitHub token", 20, .token), .init("gho_", "GitHub token", 20, .token),
        .init("ghs_", "GitHub token", 20, .token), .init("ghu_", "GitHub token", 20, .token), .init("glpat-", "GitLab token", 16, .token),
        .init("xoxb-", "Slack token", 10, .token), .init("xoxp-", "Slack token", 10, .token), .init("xapp-", "Slack token", 10, .token),
        .init("AKIA", "AWS key", 14), .init("ASIA", "AWS key", 14), .init("AIza", "Google key", 30), .init("ya29.", "Google token", 20, .token),
        .init("SG.", "SendGrid key", 30), .init("hf_", "Hugging Face token", 24, .token), .init("npm_", "npm token", 28, .token), .init("pypi-", "PyPI token", 24, .token),
        .init("dop_v1_", "DigitalOcean token", 24, .token), .init("shpat_", "Shopify token", 16, .token), .init("lin_api_", "Linear key", 20),
        .init("ntn_", "Notion token", 24, .token), .init("r8_", "Replicate token", 24, .token), .init("re_", "Resend key", 20), .init("figd_", "Figma token", 20, .token),
        .init("phx_", "PostHog key", 24), .init("fc-", "Firecrawl key", 24), .init("AGE-SECRET-KEY-", "age key", 20), .init("ops_", "1Password token", 30, .token),
        .init("eyJ", "Sign-in token", 30, .token), .init("sk-", "OpenAI key", 20),
    ]

    private static func prefixed(_ s: inout Search) {
        for (n, row) in s.rows.enumerated() {
            var i = 0
            while i < row.n {
                defer { i += 1 }
                guard row.startsWord(i), row.raw[i] != " ", let (p, from) = prefixes.lazy.compactMap({ p in row.match(p.needle, at: i).map { (p, $0) } }).first else { continue }
                var j = from
                while j < row.n {
                    if isKeyChar(row.raw[j]) { j += 1; continue }
                    // A stray space in the middle: go on only into something that is surely no word.
                    guard row.raw[j] == " " else { break }
                    let next = Array(row.raw[(j + 1)...].prefix { isKeyChar($0) })
                    guard next.count >= 3, next.contains(where: { $0.isNumber }) && next.contains(where: { $0.isLetter }) || isCamel(next) else { break }
                    j += 1 + next.count
                }
                while j > from, ".-".contains(row.raw[j - 1]) { j -= 1 }
                let tail = row.raw[from..<j].filter { $0 != " " }
                guard tail.count >= p.least else { continue }
                var name = p.name
                switch String(p.needle) {
                case "ak1a", "a51a":
                    let letters = tail.filter { $0.isLetter && !"lo".contains($0) }
                    guard tail.count <= 18, tail.allSatisfy({ $0.isLetter || $0.isNumber }), letters.filter({ $0.isLowercase }).count * 5 <= letters.count else { continue }
                case "eyj":
                    let folded = String(row.f[from..<j])
                    guard folded.contains(".eyj") || tail.count >= 40 && random(tail) else { continue }
                default:
                    guard random(tail) else { continue }
                    if String(p.needle) == "5k-", from > 0, row.raw[from - 1] != "-" { name = "Secret key" }
                }
                s.add(p.kind, name, true, [(n, i..<j)])
                i = j - 1
            }
        }
    }

    // MARK: Web addresses

    private static let asked = Set(["token", "key", "code", "secret", "accesstoken", "apikey"].map { String(fold($0)) })

    private static func links(_ s: inout Search) {
        for (n, row) in s.rows.enumerated() where row.n > 8 {
            for i in 0..<row.n - 3 where row.raw[i] == ":" && row.raw[i + 1] == "/" && row.raw[i + 2] == "/" {
                var end = i + 3
                while end < row.n, !"/?# \"'".contains(row.raw[end]) { end += 1 }
                guard let at = row.raw[(i + 3)..<end].lastIndex(of: "@") else { continue }
                if let colon = row.raw[(i + 3)..<at].firstIndex(of: ":") {
                    let r = (colon + 1)..<at
                    if !r.isEmpty, !isPlaceholder(row.text(r)) { s.add(.link, "Password in a link", true, [(n, r)]) }
                } else if at - i - 3 >= 16, random(Array(row.raw[(i + 3)..<at])) {
                    s.add(.link, "Token in a link", true, [(n, (i + 3)..<at)])
                }
            }
            for i in 0..<row.n where row.raw[i] == "?" || row.raw[i] == "&" {
                guard let eq = row.raw[(i + 1)...].prefix(14).firstIndex(of: "="), asked.contains(String(row.f[(i + 1)..<eq].filter { $0 != "-" })) else { continue }
                var end = eq + 1
                while end < row.n, !"&# \"'".contains(row.raw[end]) { end += 1 }
                let v = Array(row.raw[(eq + 1)..<end])
                if v.count >= 8, random(v), !isPlaceholder(String(v)) { s.add(.link, "Key in a link", true, [(n, (eq + 1)..<end)]) }
            }
        }
    }

    // MARK: name=value

    private static let secretNames = ["key", "keys", "token", "secret", "password", "passwd", "pwd", "passphrase", "dsn", "credential", "credentials", "bearer", "auth", "authorization"].map { String(fold($0)) }

    private static func named(_ s: inout Search) {
        let bearer = fold("bearer")
        for (n, row) in s.rows.enumerated() {
            for i in 0..<row.n {
                if row.startsWord(i), let e = row.match(bearer, at: i), e < row.n, row.raw[e] == " " {
                    let r = row.trimmed(row.words(from: e).first ?? e..<e)
                    if r.count >= 16, random(Array(row.raw[r])), !isPlaceholder(row.text(r)) { s.add(.token, "Sign-in token", true, [(n, r)]) }
                }
                guard "=:：".contains(row.raw[i]) else { continue }
                var b = i
                while b > 0, " \"'`]".contains(row.raw[b - 1]) { b -= 1 }
                var a = b
                while a > 0, row.raw[a - 1].isLetter || row.raw[a - 1].isNumber || "_-.".contains(row.raw[a - 1]) { a -= 1 }
                guard a < b, isSecretName(Array(row.raw[a..<b])) else { continue }
                var v = i + 1
                while v < row.n, " =>\"'`".contains(row.raw[v]) { v += 1 }
                var e = v
                while e < row.n, row.raw[e] != " ", !"\"'`".contains(row.raw[e]) { e += 1 }
                while e > v, ",;".contains(row.raw[e - 1]) { e -= 1 }
                guard let sure = judge(Array(row.raw[v..<e])) else { continue }
                // Words that go on after a plain word are a sentence.
                if !sure, row.words(from: e).filter({ row.raw[$0].allSatisfy { $0.isLetter } }).count >= 2 { continue }
                let name = String(row.f[a..<b])
                let kind: FoundKey.Kind = name.contains(String(fold("token"))) ? .token : name.contains(String(fold("pass"))) || name.contains("pwd") ? .password : .key
                let said = kind == .password ? "password" : "secret"
                s.add(kind, sure ? said.capitalized : "Possible " + said, sure, [(n, v..<e)])
            }
        }
    }

    /// One part of the name ends in such a word: `API_KEY`, `clientSecret`.
    private static func isSecretName(_ name: [Character]) -> Bool {
        var parts: [[Character]] = [[]]
        for c in name {
            if "_-.".contains(c) { parts.append([]); continue }
            if c.isUppercase, parts.last?.last?.isLowercase == true { parts.append([]) }
            parts[parts.count - 1].append(c)
        }
        return parts.contains { p in
            let f = String(p.map(fold))
            return secretNames.contains { f.hasSuffix($0) }
        }
    }

    /// Sure, to be asked about, or nothing.
    private static func judge(_ v: [Character]) -> Bool? {
        let s = String(v)
        guard v.count >= 8, !isPlaceholder(s), !isNumeric(s), !s.contains("://"), !s.contains("("), !s.contains("["), !s.hasPrefix("{") else { return nil }
        guard !["/", "./", "../", "~/", "self.", "this.", "config.", "process.", "os.", "req."].contains(where: s.hasPrefix) else { return nil }
        if isWordy(v) || isCamel(v) || v.contains(".") && v.allSatisfy({ $0.isLetter || "._".contains($0) }) { return nil }
        if v.allSatisfy({ $0.isLetter }) { return false }
        let classes = [v.contains { $0.isLowercase }, v.contains { $0.isUppercase }, v.contains { $0.isNumber }, v.contains { !$0.isLetter && !$0.isNumber }]
        return classes.filter { $0 }.count >= 2 ? true : nil
    }

    // MARK: After the word "password"

    private static let labels = ["password", "passcode", "passphrase", "passwort", "contraseña", "contrasena", "mot de passe", "pin"].map { fold($0) }

    private static func labelled(_ s: inout Search) {
        for (n, row) in s.rows.enumerated() {
            for i in 0..<row.n where row.startsWord(i) && row.raw[i] != " " {
                guard let (word, e) = labels.lazy.compactMap({ w in row.match(w, at: i).map { (w, $0) } }).first, e == row.n || !row.raw[e].isLetter else { continue }
                var j = e
                while j < row.n, row.raw[j] == " " { j += 1 }
                let colon = j < row.n && ":=：".contains(row.raw[j])
                if colon { j += 1 } else if j < row.n {
                    // "Password  hunter2x" in one piece: the label and one thing that is surely no word.
                    let words = row.words(from: j)
                    if i == 0, words.count == 1, word.count > 3 || row.text(i..<e) == "PIN" {
                        let r = row.trimmed(words[0])
                        if judgePassword(Array(row.raw[r])) == true { s.add(.password, "Password", true, [(n, r)]) }
                    }
                    continue
                }
                if word.count == 3, !colon, row.text(i..<e) != "PIN" { continue }
                let words = row.words(from: j)
                if let first = words.first {
                    let r = row.trimmed(first)
                    guard let sure = judgePassword(Array(row.raw[r])) else { continue }
                    if !sure, words.count >= 3 { continue }
                    s.add(.password, sure ? "Password" : "Possible password", sure, [(n, r)])
                } else {
                    beside(&s, n)
                }
            }
        }
    }

    private static let keyLabels = ["api key", "secret key", "access key", "secret access key", "access token", "api token", "auth token", "personal access token", "client secret", "signing secret", "webhook secret", "app secret", "secret", "token"].map { String(fold($0)) }

    /// A key without a known beginning, beside or under a label that says what it is. Also one of only 0 to 9 and a to f.
    private static func keyed(_ s: inout Search) {
        func value(_ k: Int, _ r: Range<Int>) -> Range<Int>? {
            let r = s.rows[k].trimmed(r), v = Array(s.rows[k].raw[r])
            guard (16...200).contains(v.count), v.allSatisfy(isKeyChar), random(v), v.contains(where: { $0.isNumber }), !isPlaceholder(String(v)), !isNumeric(String(v)) else { return nil }
            return r
        }
        for (n, row) in s.rows.enumerated() {
            let words = row.words()
            guard !words.isEmpty, words.count <= 5 else { continue }
            func says(_ r: Range<Int>) -> Bool {
                var label = String(row.f[r])
                while let c = label.last, " :：".contains(c) { label.removeLast() }
                return keyLabels.contains(label)
            }
            if words.count > 1, says(0..<words[words.count - 2].upperBound), let r = value(n, words[words.count - 1]) {
                s.add(.key, "Secret", true, [(n, r)])
            } else if says(0..<row.n), let k = near(s, n), s.rows[k].words().count == 1, let r = value(k, s.rows[k].words()[0]) {
                s.add(.key, "Secret", true, [(k, r)])
            }
        }
    }

    /// The piece of text to the right on the same row, else the one right under it.
    private static func near(_ s: Search, _ n: Int) -> Int? {
        let l = s.rows[n].box
        let right = s.rows.indices.filter { k in
            let b = s.rows[k].box
            return k != n && abs(b.midY - l.midY) < l.height * 0.7 && b.minX > l.maxX - 0.005 && b.minX - l.maxX < 0.45
        }.min { s.rows[$0].box.minX < s.rows[$1].box.minX }
        return right ?? s.rows.indices.filter { k in
            let b = s.rows[k].box
            return k != n && b.minY > l.maxY - l.height * 0.3 && b.minY < l.maxY + l.height * 2.2 && abs(b.minX - l.minX) < 0.02
        }.min { s.rows[$0].box.minY < s.rows[$1].box.minY }
    }

    /// The value in its own piece of text: to the right on the same row, or right under the label.
    private static func beside(_ s: inout Search, _ n: Int) {
        let l = s.rows[n].box
        func alone(_ k: Int) -> Range<Int>? {
            let w = s.rows[k].words()
            return w.count == 1 ? s.rows[k].trimmed(w[0]) : nil
        }
        let right = s.rows.indices.filter { k in
            let b = s.rows[k].box
            return k != n && abs(b.midY - l.midY) < l.height * 0.7 && b.minX > l.maxX - 0.005 && b.minX - l.maxX < 0.45
        }.min { s.rows[$0].box.minX < s.rows[$1].box.minX }
        if let k = right, let r = alone(k), let sure = judgePassword(Array(s.rows[k].raw[r])) {
            s.add(.password, sure ? "Password" : "Possible password", sure, [(k, r)])
            return
        }
        let under = s.rows.indices.filter { k in
            let b = s.rows[k].box
            return k != n && b.minY > l.maxY - l.height * 0.3 && b.minY < l.maxY + l.height * 2.2 && abs(b.minX - l.minX) < 0.012
        }.min { s.rows[$0].box.minY < s.rows[$1].box.minY }
        if let k = under, let r = alone(k), judgePassword(Array(s.rows[k].raw[r])) == true { s.add(.password, "Password", true, [(k, r)]) }
    }

    /// `getPassword(`, `form.value(`: a call in code.
    private static func isCall(_ v: [Character]) -> Bool {
        guard let open = v.firstIndex(of: "("), open > 2 else { return false }
        return v[..<open].allSatisfy { $0.isLetter || "._".contains($0) }
    }

    private static func judgePassword(_ v: [Character]) -> Bool? {
        var v = v
        while let c = v.last, ".,;:?!".contains(c), v.dropLast().allSatisfy({ $0.isLetter }) { v.removeLast() }
        let s = String(v)
        guard v.count >= 4, !isPlaceholder(s), !s.contains("://"), !isCall(v), !s.hasPrefix("{"), !(isNumeric(s) && s.contains { "$€£₪/:.,%".contains($0) }) else { return nil }
        if v.contains(where: { !$0.isLetter }) { return true }
        return v.count >= 6 ? false : nil
    }

    // MARK: Recovery codes

    private static func isCode(_ w: [Character]) -> Bool {
        let parts = w.split(whereSeparator: { "-–—".contains($0) })
        guard parts.allSatisfy({ $0.allSatisfy { $0.isLetter || $0.isNumber } }) else { return false }
        let digit = w.contains { $0.isNumber }
        if (2...4).contains(parts.count) { return parts.allSatisfy { (4...6).contains($0.count) } && (digit || parts.allSatisfy { $0.count == 5 }) }
        guard parts.count == 1, (8...12).contains(w.count) else { return false }
        return digit && (w.allSatisfy { $0.isNumber } ? w.count == 8 : true) || isCamel(w) && w.filter { $0.isUppercase }.count > 2
    }

    private static func recovery(_ s: inout Search) {
        let headings = [fold("recoverycode"), fold("backupcode")]
        for (n, row) in s.rows.enumerated() {
            let letters = row.letters
            guard headings.contains(where: { letters.count >= $0.count - 2 && distance($0, letters, anywhere: true) <= 2 }) else { continue }
            var parts: [(row: Int, range: Range<Int>)] = [], block = CGRect.null, last = row.box
            /// Rows that are no code as read, but may be one that was read wrong.
            var doubts: [(row: Int, words: [Range<Int>])] = [], lengths: Set<Int> = []
            for k in below(s.rows, n) {
                let r = s.rows[k]
                if block.isNull ? r.box.minY - row.box.maxY > 0.3 : r.box.minY - last.maxY > last.height * 4 { break }
                // "1." before a code is its number, not part of it.
                let words = r.words().filter { w in !(w.count <= 3 && r.raw[w].allSatisfy { $0.isNumber || ".)-•".contains($0) }) }
                func group(_ r: Row, _ w: Range<Int>) -> Bool { (4...6).contains(w.count) && r.raw[w].allSatisfy { $0.isNumber } }
                // In big letters the two halves of a code can be read as two pieces.
                let half = words.count == 1 && s.rows.indices.contains { j in
                    let o = s.rows[j], w = o.words()
                    return j != k && abs(o.box.midY - r.box.midY) < r.box.height * 0.5 && w.count == 1 && group(o, w[0])
                }
                let pairs = (words.count >= 2 || half) && words.allSatisfy { group(r, $0) }
                if !words.isEmpty, pairs || words.allSatisfy({ isCode(Array(r.raw[r.trimmed($0)])) }) {
                    parts.append((k, words[0].lowerBound..<words[words.count - 1].upperBound))
                    lengths.formUnion(words.map(\.count))
                    block = block.union(r.box)
                    last = r.box
                } else if !words.isEmpty {
                    doubts.append((k, words))
                }
            }
            // One that was read wrong stands among the others, is about as long, and is no word.
            for d in doubts {
                let r = s.rows[d.row]
                guard r.box.minX > block.minX - 0.012, r.box.minX < block.maxX, r.box.minY > row.box.maxY - row.box.height * 0.3 else { continue }
                let near = d.words.allSatisfy { w in lengths.contains { abs($0 - w.count) <= 2 } } || lengths.contains { abs($0 - r.n) <= 2 }
                guard near, r.raw.contains(where: { $0.isNumber || "-–—".contains($0) }) || !r.raw.contains(where: { $0.isASCII }) else { continue }
                parts.append((d.row, d.words[0].lowerBound..<d.words[d.words.count - 1].upperBound))
            }
            s.add(.code, "Recovery codes", true, parts)
        }
    }

    // MARK: Cards

    private static func isDigitish(_ c: Character) -> Bool { c.isNumber || "OolIBS|".contains(c) }

    private static func digit(_ c: Character) -> Int { c.wholeNumberValue ?? (c == "O" || c == "o" ? 0 : c == "B" ? 8 : c == "S" ? 5 : 1) }

    /// Runs of digits, and of letters that are read for digits, that stand on their own.
    private static func numbers(_ row: Row) -> [Range<Int>] {
        var out: [Range<Int>] = [], i = 0
        while i < row.n {
            guard isDigitish(row.raw[i]), row.startsWord(i) else { i += 1; continue }
            var j = i
            while j < row.n, isDigitish(row.raw[j]) { j += 1 }
            if (j == row.n || !row.raw[j].isLetter), row.raw[i..<j].filter({ $0.isNumber }).count * 2 >= j - i { out.append(i..<j) }
            i = j
        }
        return out
    }

    private static func luhn(_ d: [Int]) -> Bool {
        d.reversed().enumerated().reduce(0) { sum, x in sum + (x.offset % 2 == 0 ? x.element : x.element > 4 ? x.element * 2 - 9 : x.element * 2) } % 10 == 0
    }

    private static func cards(_ s: inout Search) {
        let not = [fold("tracking"), fold("order"), fold("invoice")].map { String($0) }
        for (n, row) in s.rows.enumerated() {
            let t = String(row.f)
            if not.contains(where: t.contains) { continue }
            let all = numbers(row)
            var i = 0
            while i < all.count {
                var run = [all[i]]
                while i + run.count < all.count, let next = Optional(all[i + run.count]), next.lowerBound == run[run.count - 1].upperBound + 1, " -–".contains(row.raw[next.lowerBound - 1]) { run.append(next) }
                var used = 0
                for k in stride(from: min(run.count, 5), through: 1, by: -1) {
                    let groups = run.prefix(k), shape = groups.map(\.count), r = groups.first!.lowerBound..<groups.last!.upperBound
                    let d = groups.flatMap { row.raw[$0].map(digit) }
                    guard (13...19).contains(d.count), groups.reduce(0, { $0 + row.raw[$1].filter { $0.isNumber }.count }) * 4 >= d.count * 3 else { continue }
                    let grouped = shape == [4, 4, 4, 4] || shape == [4, 6, 5] || shape == [4, 6, 4] || shape == [4, 4, 4, 4, 3]
                    let network = d[0] == 4 || d[0] == 5 && (1...5).contains(d[1]) || d[0] == 2 && (2...7).contains(d[1]) || d[0] == 3 && (d[1] == 4 || d[1] == 7) || d[0] == 6
                    if luhn(d), grouped || shape.count == 1 && network { s.add(.card, "Card number", true, [(n, r)]) }
                    else if shape == [4, 4, 4, 4], run.count == 4 { s.add(.card, "Possible card number", false, [(n, r)]) }
                    else { continue }
                    used = k
                    break
                }
                i += max(used, 1)
            }
        }
    }

    // MARK: One-time codes

    private static let asks = ["verificationcode", "securitycode", "onetime", "2fa", "authenticator", "signincode"].map { String(fold($0)) }

    private static func codes(_ s: inout Search) {
        let otp = fold("otp")
        /// The codes in a line: 4 to 8 digits, or three and three.
        func inside(_ row: Row) -> [Range<Int>] {
            let all = numbers(row)
            var out: [Range<Int>] = [], i = 0
            while i < all.count {
                var r = all[i]
                if r.count == 3, i + 1 < all.count, all[i + 1].count == 3, all[i + 1].lowerBound == r.upperBound + 1, " -".contains(row.raw[r.upperBound]) {
                    r = r.lowerBound..<all[i + 1].upperBound
                    i += 1
                } else if !(4...8).contains(r.count) {
                    i += 1
                    continue
                }
                i += 1
                let digits = row.text(r)
                if digits.count == 4, digits.hasPrefix("19") || digits.hasPrefix("20") { continue }
                if r.lowerBound > 0, ".,:/$€£#+-".contains(row.raw[r.lowerBound - 1]) && r.lowerBound > 1 && !" ".contains(row.raw[r.lowerBound - 2]) || r.lowerBound > 0 && "$€£".contains(row.raw[r.lowerBound - 1]) { continue }
                if r.upperBound + 1 < row.n, ".,:/".contains(row.raw[r.upperBound]), row.raw[r.upperBound + 1].isNumber { continue }
                out.append(r)
            }
            return out
        }
        for (n, row) in s.rows.enumerated() {
            let letters = String(row.letters)
            guard asks.contains(where: letters.contains) || (0..<row.n).contains(where: { row.startsWord($0) && row.match(otp, at: $0).map { $0 == row.n || !row.raw[$0].isLetter } == true }) else { continue }
            var here = inside(row).map { (n, $0) }
            let l = row.box
            for (k, other) in s.rows.enumerated() where k != n {
                let b = other.box
                let right = abs(b.midY - l.midY) < l.height * 0.7 && b.minX > l.maxX - 0.005
                let under = b.minY > l.maxY - l.height * 0.3 && b.minY < l.maxY + l.height * 6 && b.maxX > l.minX - 0.05 && b.minX < l.maxX + 0.05
                guard right || under else { continue }
                let found = inside(other)
                // Under or beside, only a code that stands alone.
                if found.count == 1, other.letters.count == found[0].count - (other.raw[found[0]].contains { " -".contains($0) } ? 1 : 0) { here.append((k, found[0])) }
            }
            for p in here { s.add(.code, "One-time code", true, [p]) }
        }
    }

    // MARK: A long random string on its own

    private static func lone(_ s: inout Search) {
        for (n, row) in s.rows.enumerated() {
            for word in row.words() {
                var r = row.trimmed(word)
                if let eq = row.raw[r].lastIndex(of: "="), eq + 1 < r.upperBound, row.raw[eq + 1] != "=" { r = row.trimmed((eq + 1)..<r.upperBound) }
                let v = Array(row.raw[r])
                if (20...128).contains(v.count), looksMade(v) { s.add(.key, "Possible key", false, [(n, r)]) }
            }
        }
    }

    /// Capitals, small letters and digits thrown together, as a machine makes them.
    private static func looksMade(_ v: [Character]) -> Bool {
        guard v.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "_-+/=".contains($0)) }) else { return false }
        let t = String(v), f = v.map(fold)
        if t.hasPrefix("/") || t.lowercased().hasPrefix("sha") || t.contains("AAAA") || publishable.contains(where: { f.starts(with: $0) }) { return false }
        let slashes = t.split(separator: "/", omittingEmptySubsequences: false)
        if slashes.count > 3 || slashes.count > 1 && slashes.contains(where: { $0.count >= 3 && $0.allSatisfy { $0.isLowercase } }) { return false }
        guard v.filter({ $0.isNumber }).count >= 3, v.filter({ $0.isLowercase }).count >= 3, v.filter({ $0.isUppercase }).count >= 3 else { return false }
        let kinds = v.compactMap { $0.isNumber ? 0 : $0.isLowercase ? 1 : $0.isUppercase ? 2 : nil }
        guard Double(zip(kinds, kinds.dropFirst()).filter { $0 != $1 }.count) / Double(max(kinds.count - 1, 1)) >= 0.4 else { return false }
        let counts = Dictionary(v.map { ($0, 1) }, uniquingKeysWith: +)
        return counts.values.reduce(0.0) { e, c in e - Double(c) / Double(v.count) * log2(Double(c) / Double(v.count)) } >= 3.6
    }

    // MARK: A key that goes on in the next line

    private static func wrapped(_ s: inout Search) {
        for i in s.found.indices where [.key, .token, .link, .password].contains(s.found[i].kind) && s.found[i].parts.count == 1 {
            while true {
                let last = s.found[i].parts[s.found[i].parts.count - 1], row = s.rows[last.row], first = s.rows[s.found[i].parts[0].row]
                guard row.raw[last.range.upperBound...].allSatisfy({ " \"'`,;\\".contains($0) }) else { break }
                let start = first.box(s.found[i].parts[0].range).minX
                guard let k = below(s.rows, last.row).first(where: { k in
                    let b = s.rows[k].box
                    return b.minY - row.box.maxY < row.box.height * 1.2 && (abs(b.minX - first.box.minX) < 0.012 || abs(b.minX - start) < 0.012)
                }), s.rows[k].words().count == 1 else { break }
                let r = s.rows[k].trimmed(s.rows[k].words()[0]), v = Array(s.rows[k].raw[r])
                guard v.count >= 4, v.allSatisfy(isKeyChar), random(v), !s.taken(k, r) else { break }
                s.found[i].parts.append((k, r))
            }
        }
    }
}
