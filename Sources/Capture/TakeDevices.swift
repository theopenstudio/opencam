import Foundation

/// The camera and the mic of a take, from Record to Stop. One of them going away never ends it: the take goes on with what is left,
/// says so, and has the device back when it returns. Only decides. It holds no device, so it is tested without one.
struct TakeDevices: Equatable {
    enum Step: Equatable {
        case cameraAway
        /// Put this camera back in, with the size the take began with.
        case cameraBack(String)
        /// The mic is gone. `to`: the one to go on with.
        case micAway(to: String?)
        case micBack(String)
    }

    /// What the take began with. nil: it has no camera, or no mic.
    let camera: DeviceInfo?, mic: DeviceInfo?
    private(set) var cameraAway = false
    /// The mic that records now. nil: none.
    private(set) var micNow: DeviceInfo?
    var micAway: Bool { mic != nil && micNow?.id != micHere }
    /// The ids they have now: at another plug macOS gives a device another one.
    private var cameraHere: String?, micHere: String?
    /// What was connected when the take began. One of these with the same name is another device, not the same one at another plug.
    private let others: Set<String>

    init(camera: DeviceInfo?, mic: DeviceInfo?, connected: [DeviceInfo] = []) {
        (self.camera, self.mic, micNow, cameraHere, micHere) = (camera, mic, mic, camera?.id, mic?.id)
        others = Set(connected.map(\.id))
    }

    /// The same device, also at another plug, where only its name is the same.
    private func find(_ one: DeviceInfo, _ here: String?, in all: [DeviceInfo]) -> DeviceInfo? {
        all.first { $0.id == here } ?? all.first { $0.id == one.id } ?? all.first { $0.name == one.name && !others.contains($0.id) }
    }

    /// What is connected now. `gone`: macOS just said this one went, though it can still be in the list. `best`: the mic to go on with, of those left.
    mutating func update(cameras: [DeviceInfo], mics: [DeviceInfo], gone: String? = nil, best: ([DeviceInfo]) -> String?) -> [Step] {
        let cameras = cameras.filter { $0.id != gone }, mics = mics.filter { $0.id != gone }
        var out: [Step] = []
        if let camera {
            if let here = find(camera, cameraHere, in: cameras) {
                if cameraAway || here.id != cameraHere {
                    (cameraAway, cameraHere) = (false, here.id)
                    out.append(.cameraBack(here.id))
                }
            } else if !cameraAway {
                cameraAway = true
                out.append(.cameraAway)
            }
        }
        if let mic {
            if let here = find(mic, micHere, in: mics) {
                if micNow?.id != here.id {
                    (micNow, micHere) = (here, here.id)
                    out.append(.micBack(here.id))
                }
            } else if micNow.map({ now in !mics.contains { $0.id == now.id } }) ?? !mics.isEmpty {
                let next = best(mics).flatMap { id in mics.first { $0.id == id } } ?? mics.first
                micNow = next
                out.append(.micAway(to: next?.id))
            }
        }
        return out
    }

    /// What to say as long as something is missing. nil: everything is there.
    var words: String? {
        let camera = cameraAway ? "The camera was unplugged. The recording goes on with its last picture." : nil
        let mic = !micAway ? nil : micNow.map { "The mic was unplugged. The recording goes on with \($0.name)." } ?? "The mic was unplugged. The recording goes on without your voice."
        let back = cameraAway && micAway ? "Plug them in again, and they come back by themselves." : "Plug it in again, and it comes back by itself."
        let all = [camera, mic].compactMap { $0 }
        return all.isEmpty ? nil : (all + [back]).joined(separator: " ")
    }
}
