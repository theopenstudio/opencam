import AVFoundation

/// What holding a camera needs of it. The tests have one of their own.
protocol HoldableCamera: AnyObject {
    var isInUseByAnotherApplication: Bool { get }
    func lockForConfiguration() throws
    func unlockForConfiguration()
}

extension AVCaptureDevice: HoldableCamera {}

/// Keeps the camera's settings ours from Record to Stop, through pauses, so a call that opens the same camera can't make its picture smaller.
/// One owner and one lock: our own changes during a take go through `with`, which never locks what is held already. Call on the session's queue.
final class CameraHold {
    private var held: HoldableCamera?
    var isHeld: Bool { held != nil }

    /// What to write in the camera's log, if anything.
    func take(_ camera: HoldableCamera?) -> String? {
        guard let camera else { release(); return nil }
        guard held !== camera else { return nil }
        release()
        let shared = camera.isInUseByAnotherApplication
        do { try camera.lockForConfiguration() } catch {
            return "Could not hold the camera's settings: \(error.localizedDescription)"
        }
        held = camera
        return shared ? "Shared with another app; holding its settings" : nil
    }

    func release() {
        held?.unlockForConfiguration()
        held = nil
    }

    /// Runs `body` with the camera's settings ours, and gives them back after, unless a take holds them.
    /// Throws, and doesn't run it, when another app has them.
    func with(_ camera: HoldableCamera, _ body: () -> Void) throws {
        guard held !== camera else { return body() }
        try camera.lockForConfiguration()
        defer { camera.unlockForConfiguration() }
        body()
    }
}
