import Document
@testable import Render
import XCTest

/// Made-up keys and passwords, put together from parts so that no whole one is written here.
final class KeyRulesTests: XCTestCase {
    private let tail = "4eC39Hq" + "LyjWZpkXM12" + "a8Rt5vQn"
    private let long = "4eC39HqLyjWZpkXM12a8Rt5vQn" + "7bYd2KsL9mFx3GhJ6pTc1"

    /// Lines under one another, all starting at the same place.
    private func page(_ text: [String]) -> [KeyRules.Line] {
        text.enumerated().map { i, t in KeyRules.Line(t, box: CGRect(x: 0.05, y: 0.05 + 0.035 * Double(i), width: 0.008 * Double(t.count), height: 0.025)) }
    }

    private func line(_ t: String, _ x: Double, _ y: Double) -> KeyRules.Line { .init(t, box: CGRect(x: x, y: y, width: 0.008 * Double(t.count), height: 0.025)) }

    private func hits(_ text: String...) -> [KeyRules.Hit] { KeyRules.hits(in: page(text)) }

    private func assertSure(_ text: String, _ kind: FoundKey.Kind? = nil, _ said: String, file: StaticString = #filePath, at: UInt = #line) {
        let h = hits(text)
        XCTAssertTrue(h.contains { $0.sure && (kind == nil || $0.kind == kind) }, "\(said): \(h.map { "\($0.name) \($0.sure)" })", file: file, line: at)
    }

    private var shapes: [(String, String)] {
        [("sk-" + tail + long.prefix(10), "openai"), ("sk-" + "proj-" + long, "openai project"), ("sk-" + "ant-" + "api03-" + long, "anthropic"),
         ("sk_" + "live_" + tail, "stripe"), ("sk_" + "test_" + tail, "stripe test"), ("rk_" + "live_" + tail, "stripe restricted"), ("wh" + "sec_" + tail, "webhook"),
         ("gh" + "p_" + long, "github"), ("gh" + "o_" + long, "github o"), ("gh" + "s_" + long, "github s"), ("gh" + "u_" + long, "github u"), ("github_" + "pat_" + long, "github pat"),
         ("gl" + "pat-" + tail, "gitlab"), ("xox" + "b-" + "123456789012-" + tail, "slack bot"), ("xox" + "p-" + "123456789012-" + tail, "slack user"), ("xa" + "pp-" + "1-A0B1C2-" + tail, "slack app"),
         ("AK" + "IA" + "Q3EGR7XK2MNPL5TW", "aws"), ("AS" + "IA" + "Q3EGR7XK2MNPL5TW", "aws temporary"), ("AI" + "za" + "SyD4eC39HqLyjWZpkXM12a8Rt5vQn7bYd2K", "google"), ("ya" + "29." + long, "google token"),
         ("S" + "G." + tail + "." + long.prefix(30), "sendgrid"), ("h" + "f_" + long.prefix(34), "hugging face"), ("np" + "m_" + long.prefix(36), "npm"), ("py" + "pi-" + "AgEIcHlwaS5vcmc" + tail, "pypi"),
         ("dop_" + "v1_" + long, "digitalocean"), ("shp" + "at_" + tail, "shopify"), ("lin_" + "api_" + long, "linear"), ("nt" + "n_" + long, "notion"), ("r" + "8_" + long, "replicate"),
         ("r" + "e_" + "8Kd2mQz4_" + tail, "resend"), ("fi" + "gd_" + long, "figma"), ("ph" + "x_" + long, "posthog"), ("f" + "c-" + "9f8a7b6c5d4e3f2a1b0c9d8e7f6a5b4c", "firecrawl"),
         ("AGE-SECRET-" + "KEY-1" + long.uppercased(), "age"), ("op" + "s_" + "eyJzaWduSW5BZGRyZXNzIjoi" + long, "1password"),
         ("ey" + "JhbGciOiJIUzI1NiJ9." + "ey" + "JzdWIiOiIxMjM0NTY3ODkwIn0." + tail, "jwt"), ("sk-" + long.prefix(24), "sk and random")]
    }

    func testKnownShapes() {
        for (key, name) in shapes {
            assertSure(key, nil, name)
            assertSure("export THING=\"" + key + "\"", nil, name + " in a line")
        }
    }

    func testMisreadLetters() {
        let swaps: [(Character, Character)] = [("l", "1"), ("i", "l"), ("o", "0"), ("s", "5"), ("b", "8"), ("_", "-"), ("-", "_"), ("a", "а"), ("e", "е")]
        for (key, name) in shapes where !name.hasPrefix("aws") {
            // Only the letters of the known beginning are misread: the rest may be anything.
            for (from, to) in swaps {
                let head = key.prefix(5), bad = head.map { $0 == from ? to : $0 }
                if bad == Array(head) { continue }
                assertSure(String(bad) + key.dropFirst(5), nil, "\(name) \(from) read as \(to)")
            }
        }
        assertSure("sk_ live_" + tail, .key, "stray space in the beginning")
        assertSure("sk_live_" + "4eC39HqLyj WZpkXM12a8Rt5vQn", .key, "stray space inside")
        assertSure("sk live " + tail, .key, "dashes read as spaces")
    }

    func testOnlyTheValueIsCovered() {
        let text = "API_KEY=" + "sk_" + "live_" + tail
        let h = hits(text)
        XCTAssertEqual(h.count, 1)
        XCTAssertEqual(h[0].name, "Stripe key")
        XCTAssertEqual(h[0].boxes[0].minX, 0.05 + 0.008 * 8, accuracy: 0.0001)
    }

    func testPrivateKey() {
        let dash = "-----", body = "MIIEvQIBADANBgkqhkiG9w0BAQEFAASCBKcwggSjAgEAAoIBAQ"
        let h = hits("$ cat id_rsa", dash + "BEGIN RSA PRIVATE" + " KEY" + dash, body, body + "x+/a", "Zm9vYmFy==", dash + "END RSA PRIVATE" + " KEY" + dash, "$ ls")
        XCTAssertEqual(h.map(\.kind), [.privateKey])
        XCTAssertEqual(h[0].boxes.count, 5)
        // Cut off by the window: as far as it is one block.
        let cut = hits(dash + "BEGIN OPENSSH PRIVATE" + " KEY" + dash, body, body, "this is not part of it")
        XCTAssertEqual(cut.first?.boxes.count, 3)
    }

    func testNamedValues() {
        for t in ["API_KEY=" + tail, "clientSecret: \"" + tail + "\",", "DB_PASSWORD = hunter2!x9", "  token: " + tail, "Authorization: Bearer " + long,
                  "SECRET_KEY_BASE=" + long, "pwd=Xk9#mP2$vL", "SENTRY_DSN=abc123def456ghi", "Client secret: " + tail] {
            assertSure(t, nil, t.prefix(14) + "…")
        }
    }

    func testLinks() {
        assertSure("postgres://admin:" + "s3cr3tPw9x" + "@db.example.com:5432/app", .link, "password in a link")
        for q in ["token", "key", "code", "secret", "access_token", "api_key"] { assertSure("https://example.com/cb?" + q + "=" + tail + "&x=1", .link, q) }
        let h = hits("redis://default:" + "Zp4kQ9wR" + "@host:6379")
        XCTAssertEqual(h.first?.boxes.first?.width ?? 0, 0.008 * 8, accuracy: 0.0001)
    }

    func testPasswords() {
        assertSure("Password: hunter2!x", .password, "same line")
        assertSure("Passcode = 4821", .password, "digits")
        assertSure("PIN: 9034", .password, "pin")
        assertSure("Passwort: Tr0ub4dor", .password, "german")
        assertSure("contraseña: M1gato!", .password, "spanish")
        assertSure("Mot de passe : Chat0n-99", .password, "french")
        assertSure("Passw0rd: hunter2!x", .password, "misread label")
        // In the box beside, and right under.
        let right = KeyRules.hits(in: [line("Password", 0.1, 0.3), line("Xy7!kq9Lm", 0.3, 0.302)])
        XCTAssertEqual(right.map(\.sure), [true])
        let under = KeyRules.hits(in: [line("Root password", 0.1, 0.3), line("Xy7!kq9Lm", 0.101, 0.335)])
        XCTAssertEqual(under.map(\.sure), [true])
        XCTAssertEqual(under.first?.boxes.first?.minY ?? 0, 0.335, accuracy: 0.0001)
    }

    /// The reader often gives a label and its value as one piece of text.
    func testLabelAndValueInOnePiece() {
        assertSure("Password  hunter2x9", .password, "password in one piece")
        assertSure("PIN 4821", .password, "PIN in one piece")
        for t in ["Password manager", "Password reset", "Password settings", "password must have 8 characters", "Pin 3 tabs"] { XCTAssertTrue(hits(t).isEmpty, t) }
    }

    /// A key without a known beginning, by the label beside it.
    func testLabelledKeys() {
        let hex = "9f8a7b6c5d4e3f2a" + "1b0c9d8e7f6a5b4c"
        assertSure("API key  " + hex, .key, "hex in one piece")
        assertSure("Client secret: " + tail, .key, "client secret")
        XCTAssertTrue(KeyRules.hits(in: [line("Secret key", 0.1, 0.2), line(hex, 0.35, 0.2)]).contains { $0.sure }, "to the right")
        XCTAssertTrue(KeyRules.hits(in: [line("Access token", 0.1, 0.2), line(hex, 0.1, 0.24)]).contains { $0.sure }, "under it")
        for t in ["commit " + hex, "Secret santa 2026", "API key " + "ph" + "c_" + long, "Token count 4096", "API key settings"] { XCTAssertFalse(hits(t).contains { $0.sure }, t) }
    }

    func testAsks() {
        for t in ["Password: sunflower", "API_KEY=sunflower", "4111 1111 1111 1112", "aB3dE6gH9jK2mN5pQ8sT1vW4yZ7cF0"] {
            let h = hits(t)
            XCTAssertEqual(h.count, 1, t)
            XCTAssertEqual(h.first?.sure, false, t)
        }
        XCTAssertEqual(KeyRules.hits(in: [line("Password", 0.1, 0.3), line("butterfly", 0.3, 0.3)]).map(\.sure), [false])
    }

    func testOneTimeCodes() {
        for t in ["Your verification code is 482913", "Security code: 123 456", "2FA code 123-456", "Authenticator  90871234", "OTP: 5521", "Your sign-in code is 7O4912"] {
            assertSure(t, .code, t)
        }
        let under = KeyRules.hits(in: [line("Enter this one-time code", 0.3, 0.3), line("824 193", 0.34, 0.38)])
        XCTAssertEqual(under.map(\.kind), [.code])
        XCTAssertEqual(under[0].boxes[0].minY, 0.38, accuracy: 0.0001)
        let right = KeyRules.hits(in: [line("Verification code", 0.1, 0.3), line("551902", 0.5, 0.3)])
        XCTAssertEqual(right.map(\.kind), [.code])
    }

    func testRecoveryCodes() {
        let h = hits("Recovery codes", "Keep these somewhere safe.", "4f9a2-b71cd", "9e2c1-0aa4f", "77b3d-c1e90", "Download  Print  Copy")
        XCTAssertEqual(h.map(\.kind), [.code])
        XCTAssertEqual(h[0].boxes.count, 3)
        // A garbled heading, two columns.
        var two = [line("Backup c0des", 0.1, 0.1)]
        for i in 0..<4 { two += [line("\(1000 + i * 37) \(2000 + i)", 0.1, 0.16 + 0.04 * Double(i)), line("a1b2-c3d\(i)", 0.4, 0.16 + 0.04 * Double(i))] }
        let found = KeyRules.hits(in: two)
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(found.first?.boxes.count, 8)
    }

    /// Read with letters of another alphabet, or wrong in the middle: every code in the list is covered still.
    func testRecoveryCodesReadWrong() {
        let h = hits("Recovery codes", "m4d3u-p7k2q", "m4d3и-р9х5r", "m4dЗu-t2w8z", "m4d3u.k6 1n", "m4d3u-h8j4c", "", "Download  Print  Copy")
        XCTAssertEqual(h.count, 1)
        XCTAssertEqual(h.first?.boxes.count, 5, "\(h)")
        XCTAssertEqual(hits("Backup codes", "и4d3u-р7k2q", "m4d3u-p9x5r").first?.boxes.count, 2, "The first one, too")
        let halves = [line("Recovery codes", 0.1, 0.1), line("0652", 0.1, 0.2), line("1279", 0.2, 0.2), line("6131", 0.1, 0.25), line("9028", 0.2, 0.25)]
        XCTAssertEqual(KeyRules.hits(in: halves).first?.boxes.count, 4, "Both halves of each")
    }

    func testCards() {
        for t in ["4111 1111 1111 1111", "4111-1111-1111-1111", "3782 822463 10005", "4111111111111111", "Card 5555 5555 5555 4444 12/29"] { assertSure(t, .card, t) }
    }

    func testWrapped() {
        let a = "sk-" + "proj-" + tail, b = "Zq81LmP0xY7", c = "Ab9"
        let h = hits("OPENAI_API_KEY=" + a, b + "TT42", c + "xQ7", "done")
        XCTAssertEqual(h.count, 1)
        XCTAssertEqual(h[0].boxes.count, 3)
    }

    func testOrdinaryTextGivesNothing() {
        let text = [
            "Password", "Forgot password?", "Password reset", "Enter your password", "Reset your password", "Change Password", "Show password", "Password: ••••••••", "Password: ********",
            "Password: required", "password: <your password>", "Password: at least 8 characters", "password = changeme", "API_KEY=your-key-here", "API_KEY=<paste it here>", "API_KEY=xxxxxxxxxxxx",
            "const key = process.env.OPENAI_API_KEY", "api_key=os.environ[\"KEY\"]", "token: ${GITHUB_TOKEN}", "secret: null", "password?: string | undefined", "apiKey: String", "let token: AuthenticationToken",
            "sortKey: createdAt", "cacheKey: user-profile-list", "const password = getPasswordFromUser()", "key={item.identifier}", "NEXT_PUBLIC_POSTHOG_KEY=phc_" + tail, "STRIPE_KEY=pk_" + "live_" + tail, "pk_" + "test_" + tail,
            "commit 9fceb02d0ae598e95dc970b74767f19372d61af8", "f33cdc3 Merge pull request #143 from theopenstudio/ariel/how-to-library", "id: 550e8400-e29b-41d4-a716-446655440000", "sha256:e3b0c44298fc1c149afbf4c8996fb92427ae41e4",
            "integrity sha512-oKzZ3rS0mFBcDuVbyvsEbmT4vQ7yLs1h9bD2nWq8PpT0vXbJm5cR2aY6fUe", "+1 (555) 123-4567", "Call 0800 123 4567", "28/12/2026 14:03", "$1,299.00", "Total: 4,500,000", "Order number 4111 2222 3333 4444",
            "Tracking 1Z999AA10123456784", "9400 1000 0000 0000 0000 00", "internationalization", "useEffectAfterFirstRenderOnly", "getUserById2FromDatabaseV3Handler",
            ".MuiButton-root-contained { margin: 0 auto; }", "import { useState, useEffect } from \"react\"", "/Users/someone/Library/Application Support/Code/User/settings.json",
            "src/components/Settings/SecurityPanel2.tsx", "https://github.com/theopenstudio/opencam/pull/143", "https://www.google.com/search?q=password+manager", "Sign-in options", "Two-factor authentication is on since 2024",
            "Security", "Privacy and security", "Passwords and autofill", "The code was merged in 2024", "error code 404", "task-management-something-long-enough", "npm_config_registry_url", "re_compile_pattern_for_something",
            "Asia/Jerusalem", "Hi Dana, your invoice for March is attached. Thanks!", "PIN TO TOP", "Pinned messages", "keyboard shortcuts: Command K", "Primary key: id", "Test Suite 'All tests' passed at 2026-12-28",
            "Executed 214 tests, with 0 failures (0 unexpected) in 41.377 seconds", "drwxr-xr-x  12 user  staff  384 Dec 28 10:14 Sources", "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGb7 user@host",
        ]
        for t in text {
            let h = hits(t)
            XCTAssertTrue(h.isEmpty, "\(t): \(h.map(\.name))")
        }
        let all = KeyRules.hits(in: page(text))
        XCTAssertTrue(all.isEmpty, "\(all.map { "\($0.name): \($0.text)" })")
        XCTAssertTrue(KeyRules.hits(in: [line("Password", 0.1, 0.3), line("Continue", 0.101, 0.335)]).isEmpty)
    }

    func testSameThingReadTwice() {
        let k = "sk_" + "live_" + tail
        XCTAssertTrue(KeyRules.same(k, k.replacingOccurrences(of: "l", with: "1")))
        XCTAssertTrue(KeyRules.same(k, String(k.dropLast(6))))
        XCTAssertTrue(KeyRules.same("482913", "4829I3"))
        XCTAssertFalse(KeyRules.same(k, "sk_" + "live_" + "Zz81LmP0xY7qW3e" + "R5tY9uI"))
        XCTAssertFalse(KeyRules.same("abc", "abd"))
    }
}
