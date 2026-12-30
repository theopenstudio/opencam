import AVFoundation
import Document

/// What a camera can do as the second one. Read without starting it.
package struct JobCamera: Equatable {
    package let id: String, name: String
    /// An iPhone or iPad that this Mac uses as a camera.
    package var isPhone: Bool
    /// It has Desk View: a second picture, of the desk in front of it.
    package var hasDesk: Bool

    package init(id: String, name: String, isPhone: Bool = false, hasDesk: Bool = false) {
        self.id = id
        self.name = name
        self.isPhone = isPhone
        self.hasDesk = hasDesk
    }

    init(_ device: AVCaptureDevice) {
        self.init(id: device.uniqueID, name: device.localizedName, isPhone: device.isContinuityCamera, hasDesk: device.companionDeskViewCamera != nil)
    }
}

extension CameraJob {
    /// What was picked last. A room films another angle all the same.
    package static var saved: CameraJob {
        get { UserDefaults.standard.string(forKey: "secondJob").flatMap(CameraJob.init) ?? .angle }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "secondJob") }
    }

    /// The camera the jobs are offered for: the second one, or an iPhone that is there and has nothing to do yet. nil: jobs are not shown.
    /// An iPhone that is camera 1 counts too when it has Desk View, as it can film the desk at the same time.
    package static func candidate(second: String?, first: String?, _ all: [JobCamera]) -> JobCamera? {
        all.first { $0.id == second } ?? all.first { $0.isPhone && $0.id != first } ?? all.first { $0.isPhone && $0.hasDesk }
    }

    /// Whether this camera can do it, next to camera 1.
    package func works(_ camera: JobCamera, first: String?) -> Bool { camera.id != first || self == .desk && camera.hasDesk }

    /// The picture comes from Desk View, not from the camera itself.
    package func usesDeskView(_ camera: JobCamera) -> Bool { self == .desk && camera.hasDesk }

    /// One line on what to do, or on what can't be done. nil: nothing to say.
    package static func advice(_ job: CameraJob?, _ camera: JobCamera, first: String?) -> String? {
        if camera.id == first { return job == .desk ? "\(camera.name) films you and your desk at the same time." : "\(camera.name) is your camera already. It can film your desk too, but not another angle or a whiteboard." }
        switch job {
        case .desk? where camera.hasDesk: return camera.isPhone ? "Put it on top of your screen, upright, with its back cameras toward you." : nil
        case .desk? where camera.isPhone: return "It has no Desk View (that needs an iPhone 11 or later, and not a 16e or SE). Hold it above the desk on an arm, looking down."
        case .desk?: return "Put it above the desk, looking down."
        case .board?: return "Point it at the board, so all four corners are in the picture."
        default: return nil
        }
    }
}

/// Whether a camera that films a desk or a board still sends its picture. A phone call stops an iPhone's without a word.
struct FilmWatch {
    static let patience = 2.5
    private(set) var on = false

    /// `last`: when its last picture came. nil: none yet, or it is off. Returns what changed.
    mutating func tick(last: Double?, now: Double) -> Bool? {
        let live = last.map { now - $0 < Self.patience } ?? false
        guard live != on else { return nil }
        on = live
        return live
    }
}

extension CaptureEngine {
    package func jobCamera(_ id: String?) -> JobCamera? { id.flatMap { id in jobCameras.first { $0.id == id } } }

    /// Picks the second camera and what it is for, in one go. nil: no second camera.
    package func selectSecond(_ id: String?, for job: CameraJob) {
        guard state == .idle else { return }
        if let id {
            guard let camera = jobCamera(id), job.works(camera, first: selectedVideoID) else { return }
        }
        setSecond(id, job)
    }

    /// What it films right now, which is camera 2 in a room whatever was picked.
    package func useJob(_ job: CameraJob) {
        guard state == .idle, job != secondJob else { return }
        setJob(job)
    }
}
