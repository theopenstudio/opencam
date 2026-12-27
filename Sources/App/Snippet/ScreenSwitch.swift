import Foundation
import Security

/// macOS keeps its Screen Recording switch for one signature. After an update with another one, its list still shows OpenCam as on, and macOS says no.
/// Clearing OpenCam's own entry makes macOS put the right one in the list.
enum ScreenSwitch {
    private static let key = "screenSwitchClearedFor"

    /// This exact build, by its signature. nil: not signed.
    static let build: String? = {
        var me: SecCode?, still: SecStaticCode?, info: CFDictionary?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me, SecCodeCopyStaticCode(me, [], &still) == errSecSuccess, let still,
              SecCodeCopySigningInformation(still, [], &info) == errSecSuccess, let hash = (info as? [String: Any])?[kSecCodeInfoUnique as String] as? Data else { return nil }
        return hash.map { String(format: "%02x", $0) }.joined()
    }()

    /// Only call this when macOS says no. Once for each build: a switch that was just turned on may count only after OpenCam is reopened, and must not be cleared.
    static func clearOld(app: String? = Bundle.main.bundleIdentifier, build: String? = build, store: UserDefaults = .standard, clear: @Sendable (String) async -> Bool = reset) async {
        guard let app, let build, store.string(forKey: key) != build else { return }
        if await clear(app) { store.set(build, forKey: key) }
    }

    /// Only this app's entry, and only for the screen. It needs no password.
    @Sendable private static func reset(_ app: String) async -> Bool {
        await withCheckedContinuation { done in
            let tool = Process()
            tool.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
            tool.arguments = ["reset", "ScreenCapture", app]
            (tool.standardOutput, tool.standardError) = (FileHandle.nullDevice, FileHandle.nullDevice)
            tool.terminationHandler = { done.resume(returning: $0.terminationStatus == 0) }
            do { try tool.run() } catch { done.resume(returning: false) }
        }
    }
}
