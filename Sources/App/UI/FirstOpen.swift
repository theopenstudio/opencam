import Foundation

/// Whether OpenCam was ever used on this Mac before it opened the first time with this in it. Decided once and kept, so it can't change later.
/// The page with the add-ons and guest calls both go by it.
enum FirstOpen {
    static let newKey = "firstOpenWasNew", pageKey = "addOnsPageShown"

    /// What OpenCam leaves on a Mac. Only whether each is there is looked at, never what is in it.
    static func signs(home: URL = FileManager.default.homeDirectoryForCurrentUser, app: String = Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.processName) -> [URL] {
        [
            "Library/Preferences/\(app).plist",  // its settings
            "Library/Application Support/Free the Cam",  // its lock, sounds, add-ons and more
            "Library/Logs/Recorder",
            "Recordings/Recorder",  // takes. A folder picked by hand is in the settings
            ".footage",  // the footage library
            "OpenCam",  // the studio folder
        ].map { home.appendingPathComponent($0) }
    }

    /// True: nobody used OpenCam here before. Any sign at all counts as used.
    /// Call it before OpenCam writes anything of its own, also before `OnlyOne`, which makes a folder.
    @discardableResult static func decide(_ store: UserDefaults = .standard, _ signs: [URL] = signs()) -> Bool {
        if let known = store.object(forKey: newKey) as? Bool { return known }
        // Without following a link: one to a drive that is away is a sign too.
        let new = !signs.contains { (try? FileManager.default.attributesOfItem(atPath: $0.path)) != nil }
        store.set(new, forKey: newKey)
        return new
    }

    static func wasNew(_ store: UserDefaults = .standard) -> Bool { store.bool(forKey: newKey) }

    // MARK: The page with the add-ons

    enum Next: Equatable { case page, wait, goOn }

    /// After the question about the studio folder. The page waits until macOS has asked about the camera and the mic, and shows once.
    static func next(_ store: UserDefaults = .standard, asked: Bool, free: Bool) -> Next {
        guard wasNew(store), !store.bool(forKey: pageKey) else { return .goOn }
        return !asked ? .wait : free ? .page : .goOn
    }

    static func pageShown(_ store: UserDefaults = .standard) { store.set(true, forKey: pageKey) }
}
