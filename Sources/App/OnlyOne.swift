import AppKit

/// One OpenCam at a time, also when there are two copies of the app. macOS only stops a second one from the same place.
enum OnlyOne {
    /// Held until the app ends. macOS lets go of it, also after a crash, so it can't get stuck.
    nonisolated(unsafe) private static var held: Int32 = -1

    private static var file: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Free the Cam/open.lock")
    }

    /// The open file, locked. nil: another one has it. -1: it can't be made, and that must not keep the app from opening.
    static func lock(_ file: URL) -> Int32? {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Closed in the programs the app starts, or they would keep it after the app ends.
        let fd = open(file.path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return -1 }
        if flock(fd, LOCK_EX | LOCK_NB) == 0 { return fd }
        let taken = errno == EWOULDBLOCK
        close(fd)
        return taken ? nil : -1
    }

    /// True: OpenCam is open already. Its window comes to the front, and this one ends.
    static func isOpen() -> Bool {
        // `swift run` has no bundle, and is for working on the app.
        guard let id = Bundle.main.bundleIdentifier else { return false }
        if let fd = lock(file) { held = fd; return false }
        let me = ProcessInfo.processInfo.processIdentifier
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: { $0.processIdentifier != me })?.bundleURL {
            let show = Process()
            show.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            show.arguments = [app.path]
            try? show.run()
            show.waitUntilExit()
        }
        return true
    }
}
