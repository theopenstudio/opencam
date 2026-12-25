import CoreAudio
import Foundation

/// What was picked to share, as far as macOS says. Before macOS 15.2 it says nothing.
package struct ScreenPick: Equatable {
    package var app: String?, title: String?

    package init(app: String? = nil, title: String? = nil) {
        self.app = app
        self.title = title
    }

    private static let callers: Set = [
        "us.zoom.xos", "com.apple.facetime", "com.microsoft.teams2", "com.microsoft.teams", "com.tinyspeck.slackmacgap", "com.hnc.discord",
        "net.whatsapp.whatsapp", "desktop.whatsapp", "com.cisco.webexmeetingsapp", "cisco-systems.spark",
    ]
    private static let browsers: Set = [
        "com.google.chrome", "com.apple.safari", "company.thebrowser.browser", "com.microsoft.edgemac", "com.brave.browser", "org.mozilla.firefox",
    ]
    private static let rooms: Set = ["meet", "zoom", "teams", "webex", "whereby", "riverside", "streamyard"]

    /// Somebody else is talking in it: an app for calls, or a browser's window with a call in it.
    package var isCall: Bool {
        guard let app = app?.lowercased() else { return false }
        if Self.callers.contains(app) { return true }
        // Whole words, so "Meeting notes" isn't one. "Riverside.fm" is.
        let words = (title ?? "").lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        return Self.browsers.contains(app) && words.contains(where: Self.rooms.contains)
    }
}

package enum Speakers {
    /// Sound plays from the Mac's own speakers, where the mic hears it. Only asks macOS; nothing plays.
    package static var builtIn: Bool {
        func read<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope, _ empty: T) -> T? {
            var at = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
            var size = UInt32(MemoryLayout<T>.size), value = empty
            return AudioObjectGetPropertyData(object, &at, 0, nil, &size, &value) == noErr ? value : nil
        }
        guard let device = read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal, AudioObjectID(0)),
              device != 0, read(device, kAudioDevicePropertyTransportType, kAudioObjectPropertyScopeGlobal, UInt32(0)) == kAudioDeviceTransportTypeBuiltIn else { return false }
        // The headphone jack is built in too. It says "hdpn".
        return read(device, kAudioDevicePropertyDataSource, kAudioDevicePropertyScopeOutput, UInt32(0)) != 0x6864_706E
    }
}
