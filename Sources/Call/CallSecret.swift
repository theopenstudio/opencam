import Foundation
import Security

/// The call server's API secret, in the Keychain. It signs every pass into a call, so it is never in a file, a log or a link.
/// Mac only: the tests on Linux leave this file out.
package enum CallSecret {
    private static let what: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "local.recorder.call", kSecAttrAccount as String: "secret"]

    package static func read() -> String? {
        var out: CFTypeRef?
        let ask = what.merging([kSecReturnData as String: true]) { $1 }
        guard SecItemCopyMatching(ask as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    nonisolated(unsafe) private static var kept: String?
    private static let lock = NSLock()

    /// The same, asked of the Keychain once: macOS can ask for a password each time.
    package static func held() -> String? {
        lock.withLock {
            if kept == nil { kept = read() }
            return kept
        }
    }

    /// Whether there is one, without asking to see it.
    package static var there: Bool { SecItemCopyMatching(what as CFDictionary, nil) == errSecSuccess }

    /// Keeps `secret`, or with only spaces takes it out. One already there is changed in place, so a save that fails never loses it.
    @discardableResult package static func save(_ secret: String) -> Bool {
        lock.withLock { kept = nil }
        let clean = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else {
            SecItemDelete(what as CFDictionary)
            return true
        }
        let data = Data(clean.utf8)
        let changed = SecItemUpdate(what as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        guard changed == errSecItemNotFound else { return changed == errSecSuccess }
        return SecItemAdd(what.merging([kSecValueData as String: data, kSecAttrLabel as String: "OpenCam, call server"]) { $1 } as CFDictionary, nil) == errSecSuccess
    }
}
