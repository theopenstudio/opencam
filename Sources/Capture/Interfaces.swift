import AVFoundation
import Foundation

// Shared contracts between workstreams. Swift 5 language mode.
// All times are seconds on the FILE timeline (pauses removed) unless noted.

package struct DeviceInfo: Identifiable, Hashable { package let id: String; package let name: String }

package struct FormatInfo: Identifiable, Hashable {
    package let id: String
    package let width: Int, height: Int
    package let fps: Double
    /// The pixel format macOS gives it, such as 420v.
    package var kind = "420v"
    package var size: String { "\(width)x\(height)" }
    package var rate: Int { Int(fps.rounded()) }

    /// The format of this size nearest to the rest. `all` has the best first.
    package static func closest(_ all: [FormatInfo], size: String, rate: Int?, kind: String?) -> FormatInfo? {
        let fits = all.filter { $0.size == size }
        guard let rate = fits.contains(where: { $0.rate == rate }) ? rate : fits.first?.rate else { return nil }
        let same = fits.filter { $0.rate == rate }
        return same.first { $0.kind == kind } ?? same.first
    }

    package var label: String { "\(width)x\(height) @ \(Int(fps.rounded())) fps" }
}

package enum VideoCodecChoice: String, CaseIterable, Identifiable {
    case hevc, hevcMostDetail, proRes422HQ
    package var id: String { rawValue }
    package var label: String { self == .hevc ? "HEVC" : self == .hevcMostDetail ? "HEVC, most detail" : "ProRes 422 HQ" }
    /// Value written to take.json. Both HEVC choices are HEVC.
    package var jsonName: String { self == .proRes422HQ ? "prores422hq" : "hevc" }
    package var isHEVC: Bool { self != .proRes422HQ }

    /// Bits a second for an HEVC picture, by pixels and frames. 25 Mb/s at 4K 30, which looked the same as
    /// 60 on a real talking head and is under half the size. Most detail is the old 60.
    package static func hevcRate(width: Int, height: Int, fps: Double, mostDetail: Bool = false) -> Int {
        let scale = Double(width * height) * fps / (3840 * 2160 * 30)
        return mostDetail ? Int(max(16_000_000, 60_000_000 * scale)) : Int(max(8_000_000, 25_000_000 * scale))
    }
}

package struct TakeFiles: Equatable {
    package let movie: URL, wav: URL, folder: URL, baseName: String
    var takeJSON: URL { folder.appendingPathComponent(baseName + ".take.json") }
}

/// Facts about a finished take, measured by the engine.
package struct TakeResult {
    package let files: TakeFiles
    package let startedAt: Date
    package let durationSeconds: Double
    package let width: Int, height: Int
    package let fps: Double
    package let droppedFrames: Int
    package let codec: VideoCodecChoice
    package let cameraName: String
    package let micName: String
    package let sampleRate: Int
    /// nil when clean. Otherwise why the take ended early (camera unplugged, writer error).
    package let problem: String?
    /// What the second camera recorded, if one was on.
    package var second: SecondResult? = nil
    /// Where the camera's picture changed size on its own and where it came back, in the take's time. Empty when it never did.
    package var pictureNotes: [PictureNote] = []
}

/// A moment the camera's picture changed size in the middle of a take, for a note on its timeline.
package struct PictureNote: Equatable {
    package let at: Double
    package let text: String
}

package enum EngineState: Equatable { case idle, recording, paused, finishing }

/// Every call arrives on the main thread.
package protocol CaptureEngineDelegate: AnyObject {
    /// About 20 times a second, also when idle. Real mic level even while muted. dBFS, floor -100.
    func engine(didUpdateAudioLevel peakDB: Float, rmsDB: Float)
    /// Twice a second. fps is measured. dropped counts this take. width/height are what arrives (0 when no camera).
    func engine(didUpdateVideoStats fps: Double, dropped: Int, width: Int, height: Int)
    func engine(didChangeState state: EngineState)
    /// Cameras or mics were plugged or unplugged, or the selected device/format changed.
    func engineDevicesChanged()
    /// Auto found no picture at a size, and is trying a smaller one.
    func engine(didTrySmaller from: FormatInfo, to: FormatInfo)
    func engine(didFinishTake result: TakeResult)
    func engine(didFail error: Error)
}

/// Call from the main thread. Implemented by `CaptureEngine` (NSObject, init() takes no arguments).
package protocol CaptureControlling: AnyObject {
    var delegate: CaptureEngineDelegate? { get set }
    var session: AVCaptureSession { get }
    var state: EngineState { get }
    var videoDevices: [DeviceInfo] { get }
    var audioDevices: [DeviceInfo] { get }
    var selectedVideoID: String? { get }
    var selectedAudioID: String? { get }
    /// Formats of the selected camera, best first.
    var formats: [FormatInfo] { get }
    /// The format in use; nil when no camera.
    var activeFormat: FormatInfo? { get }
    /// What the camera was asked for and what it sends, as text.
    var report: String { get }
    /// File-timeline seconds. Frozen while paused. 0 when idle.
    var currentTime: Double { get }
    /// The same, but nil when nothing is being recorded, also while paused. Any thread.
    var fileTime: CMTime? { get }
    var isMuted: Bool { get }
    /// Files of the take in progress.
    var currentFiles: TakeFiles? { get }
    /// Where the next take goes. nil is today's date folder.
    var projectFolder: URL? { get set }
    /// Mic buffers (48 kHz LPCM Float32 interleaved), always flowing, on a background queue. Not muted.
    var audioBufferTap: ((CMSampleBuffer) -> Void)? { get set }
    /// While recording, a small picture every 1.5 seconds and its time in the file, on a background queue.
    var pictureTap: ((CGImage, Double) -> Void)? { get set }

    /// The camera and mic are on. Only then does macOS show that they are.
    var isOn: Bool { get }
    /// Both are sending.
    var isReady: Bool { get }
    /// Does nothing before `prepare`.
    func turnOn()
    /// Does nothing during a take.
    func turnOff()
    /// Asks for camera and mic access, and restores saved device choices (UserDefaults). Turns nothing on.
    func prepare(completion: @escaping (_ cameraOK: Bool, _ micOK: Bool) -> Void)
    func selectVideo(_ id: String)
    /// The real picture is recorded on a camera's own card. A camera here is only for reference, or there is none.
    var ownCard: Bool { get }
    /// The camera for reference sends nothing, so takes have a black picture.
    var noReference: Bool { get }
    /// `camera`: the one to use for reference ("" for none), or to record with when off. nil: as it was.
    func setOwnCard(_ on: Bool, camera: String?)
    /// A size: while no camera is selected and `ownCard` is off, takes have a black picture of it. nil: not any more.
    /// Only between takes. It ends by itself when the take has ended or did not start. Nothing is remembered.
    func goWithoutCamera(_ size: CGSize?)
    /// nil = automatic best format.
    func selectFormat(_ id: String?)
    /// Starts the camera's picture again.
    func reconnect()
    /// The next smaller size, or nil at the smallest.
    var smaller: FormatInfo? { get }
    /// No format was picked by hand.
    var isAuto: Bool { get }
    /// The USB connection of the camera, in megabits a second.
    var linkSpeed: Int? { get }
    /// What can be changed about the camera in use: Center Stage, Desk View, Video Effects.
    var look: CameraLook { get }
    func setCenterStage(_ on: Bool)
    /// The iPhone's 0.5x lens, or its 1x.
    func setUltraWide(_ on: Bool)
    func sayLensAgain()
    func selectAudio(_ id: String)
    /// Throws with a readable message when there is no camera or mic. Creates the files and folder.
    /// `small`: the picture is only for reference.
    @discardableResult func start(codec: VideoCodecChoice, small: Bool) throws -> TakeFiles
    func pause()
    func resume()
    func setMuted(_ muted: Bool)
    /// Finalizes; `didFinishTake` follows.
    func stop()
}

// Prompter contract (Prompter/). UI owns one PrompterModel and one VoiceFollower.
//
// struct PrompterScript { let url: URL?; let title: String; let lines: [String]
//     init(text: String, title: String, url: URL?); static func load(_ url: URL) throws -> PrompterScript }
// enum PrompterLayout: String, CaseIterable { case side, overlay, hidden; var next: PrompterLayout }
// enum PrompterMove { case key, click, back, voice }
// @MainActor final class PrompterModel: ObservableObject {
//     @Published private(set) var script: PrompterScript?; @Published private(set) var currentLine: Int
//     @Published var layout: PrompterLayout; @Published var fontSize: Double   // both persisted in UserDefaults
//     var onMove: ((_ from: Int, _ to: Int, _ how: PrompterMove) -> Void)?   // fires only on a real change
//     func load(_ script: PrompterScript); func clear()
//     func next(); func previous(); func back()  // back = one line, how .back
//     func jump(to: Int, how: PrompterMove); func bigger(); func smaller() }
// struct PrompterView: View { init(model: PrompterModel, overlay: Bool) }
// @MainActor final class VoiceFollower: ObservableObject {
//     init(prompter: PrompterModel); @Published private(set) var isAvailable: Bool; @Published private(set) var isOn: Bool
//     func requestPermission(); func toggle(); nonisolated func append(_ buffer: CMSampleBuffer) }
