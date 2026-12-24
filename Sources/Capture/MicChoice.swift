import CoreAudio
import Foundation

/// What is known about a connected mic without opening it.
package struct MicFacts: Equatable {
    package let id: String, name: String
    /// How it is connected, as CoreAudio says it (`kAudioDeviceTransportType...`).
    package let transport: UInt32
    /// The mic inside a camera, or inside a phone or a display that is one.
    package let ofCamera: Bool

    package init(id: String, name: String, transport: UInt32, ofCamera: Bool = false) {
        self.id = id
        self.name = name
        self.transport = transport
        self.ofCamera = ofCamera
    }

    /// A mic of its own on a cable: USB, Thunderbolt, FireWire or a card. Never the one inside a camera.
    package var isOwn: Bool {
        guard !ofCamera else { return false }
        switch transport {
        case kAudioDeviceTransportTypeUSB, kAudioDeviceTransportTypeThunderbolt, kAudioDeviceTransportTypeFireWire, kAudioDeviceTransportTypePCI: return true
        default: return false
        }
    }

    /// A camera's mic under the camera's name, like an Osmo's. The name alone doesn't say that a camera's mic records.
    package var likeCamera: Bool { ofCamera && !name.lowercased().contains("mic") }
    /// Its name, with what it is where the name doesn't say.
    package var said: String { likeCamera ? "\(name), the camera's own mic" : name }
    var info: DeviceInfo { DeviceInfo(id: id, name: name) }
}

/// The mic the person chose, as it is remembered. A mic of its own that records becomes the choice by itself.
package struct MicChosen: Equatable {
    package var id: String?
    /// Kept with the id, so the same mic is known at another plug and can be named when it is away.
    package var name: String?
    /// It is a mic of its own. nil when it was chosen before this was kept.
    package var own: Bool?
    /// A lesser mic the person keeps, though a better one is connected: its id.
    package var kept: String?

    package init(id: String? = nil, name: String? = nil, own: Bool? = nil, kept: String? = nil) {
        self.id = id
        self.name = name
        self.own = own
        self.kept = kept
    }
}

/// Something to say about the mic that records.
package enum MicAdvice: Equatable {
    /// The mic that was chosen is not connected, and a lesser one records.
    case missing(chosen: String?, using: String)
    /// A lesser mic records while a better one is connected. `after`: OpenCam changes to it by itself when the take ends.
    case better(using: String, better: DeviceInfo, after: Bool)

    package var text: String {
        switch self {
        case .missing(let chosen, let using):
            return "\(chosen ?? "The mic you chose") is not connected. Your voice is recorded by \(using)."
        case .better(let using, let better, let after):
            return after
                ? "This take is recorded by \(using). \(better.name) takes over when it ends."
                : "Your voice is recorded by \(using). \(better.name) is connected too."
        }
    }

    /// The mic to offer with a button: the better one, when the person has to choose it.
    package var offer: DeviceInfo? {
        if case .better(_, let better, false) = self { return better }
        return nil
    }
}

/// Which mic records. No devices in here, so it is tested with made-up ones.
package enum MicChoice {
    /// The lower, the better. The mic chosen by hand, then one with its name: the same mic at another plug.
    /// Then a mic of its own, a camera's own mic, the Mac's, and anything else. Bluetooth comes last:
    /// low quality, and opening one changes how it sounds.
    static func rank(_ mic: MicFacts, chosen: MicChosen) -> Int {
        if mic.id == chosen.id { return 0 }
        if let name = chosen.name, mic.name == name { return 1 }
        switch mic.transport {
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return 9
        case kAudioDeviceTransportTypeBuiltIn: return 4
        default: return mic.isOwn ? 2 : mic.ofCamera ? 3 : 5
        }
    }

    /// The mic to record with. Of two equally good ones, the first.
    static func pick(_ all: [MicFacts], chosen: MicChosen) -> MicFacts? {
        all.min { rank($0, chosen: chosen) < rank($1, chosen: chosen) }
    }

    /// The mic inside a camera: macOS says they are one device, or they have one name. Never the Mac's own mic.
    /// An Osmo sends its mic under the camera's name, also when its picture is not there.
    static func isCameraMic(name: String, transport: UInt32, linked: Bool, cameras: [String]) -> Bool {
        guard transport != kAudioDeviceTransportTypeBuiltIn else { return false }
        if linked { return true }
        let mic = bare(name)
        return mic.contains("osmo") || cameras.contains { bare($0) == mic }
    }

    /// A name without the last word that says which part of a device it is:
    /// "Studio Display Microphone" and "Studio Display Camera" are both "studio display".
    static func bare(_ name: String) -> String {
        let all = name.lowercased().trimmingCharacters(in: .whitespaces)
        for part in [" microphone", " mic", " camera", " webcam", " audio", " video"] where all.hasSuffix(part) {
            return String(all.dropLast(part.count)).trimmingCharacters(in: .whitespaces)
        }
        return all
    }

    /// The name inside a USB mic's id, which macOS builds as "AppleUSBAudioEngine:maker:name:serial:inputs".
    /// For a mic that was chosen before names were kept.
    static func name(inID id: String?) -> String? {
        guard let parts = id?.components(separatedBy: ":"), parts.count >= 4, parts[0] == "AppleUSBAudioEngine", !parts[2].isEmpty else { return nil }
        return parts[2]
    }

    /// Choosing a lesser mic by hand while a mic of its own is connected is a choice to keep. Nothing is said about it.
    static func keeps(_ id: String, in all: [MicFacts]) -> Bool {
        guard let mic = all.first(where: { $0.id == id }) else { return false }
        return !mic.isOwn && all.contains(where: \.isOwn)
    }

    /// What to say about the mic in use. Nothing when a mic of its own records, or the person keeps this one.
    static func advice(_ all: [MicFacts], using: String?, chosen: MicChosen) -> MicAdvice? {
        guard let used = all.first(where: { $0.id == using }), !used.isOwn, used.id != chosen.kept else { return nil }
        let here = all.first { $0.id == chosen.id } ?? chosen.name.flatMap { name in all.first { $0.name == name } }
        // The mic that was chosen came back in the middle of a take, which stays on the mic it began with.
        if let here, here.id != used.id { return .better(using: used.said, better: here.info, after: true) }
        // With the lesser mic chosen by hand, the person has to change it. Otherwise a take is in the way.
        if let own = all.first(where: \.isOwn) { return .better(using: used.said, better: own.info, after: here == nil) }
        // Away. Worth saying when it is a mic of its own, or when that is not known.
        if here == nil, chosen.id != nil, chosen.own ?? true { return .missing(chosen: chosen.name, using: used.said) }
        return nil
    }

    /// For the mic check on the command line.
    static func kind(_ mic: MicFacts) -> String {
        if mic.isOwn { return "its own mic" }
        if mic.ofCamera { return "a camera's mic" }
        switch mic.transport {
        case kAudioDeviceTransportTypeBuiltIn: return "the Mac's mic"
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return "Bluetooth"
        default: return "other"
        }
    }
}
