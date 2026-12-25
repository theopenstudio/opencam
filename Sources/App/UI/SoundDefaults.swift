import Document
import Foundation
import Render

/// The sound every new or imported take starts with, chosen in the Sound tab with "Use for new takes".
/// Each take gets a copy of its own, so changing or deleting the preset later leaves the takes as they were.
enum SoundDefaults {
    static let key = "soundForNewTakes", clearKey = "clearVoiceForNewTakes"
    /// Where the choice is kept. Tests swap it so the real settings are never touched.
    static var store: UserDefaults = .standard

    /// The preset's name. A name that no longer loads (deleted in Finder, say) reads as nil and is forgotten,
    /// so a preset saved later with that name does not become the default unasked.
    static var name: String? {
        get {
            guard let name = store.string(forKey: key) else { return nil }
            guard sound(named: name) != nil else {
                store.removeObject(forKey: key)
                return nil
            }
            return name
        }
        set {
            if let newValue { store.set(newValue, forKey: key) } else { store.removeObject(forKey: key) }
        }
    }

    /// New takes start with Clear voice. Never while the add-on isn't here, and the choice is kept for when it is.
    static var clear: Bool {
        get { VoiceClear.isHere && store.bool(forKey: clearKey) }
        set { store.set(newValue, forKey: clearKey) }
    }

    private static func builtIn(_ name: String) -> Bool { Sound.builtIn.contains { $0.name == name } }

    private static func sound(named name: String) -> Sound? {
        Sound.builtIn.first { $0.name == name } ?? Sounds.load(name)
    }

    /// Gives the take at `movie` the default sound as a copy, and Clear voice if new takes get it, unless it has either already or no voice of its own
    /// (a video with no sound, a recording with no mic file), which a sound could not be heard on. Nothing else about the take changes.
    static func apply(to movie: URL, marks: [Mark], splits: [Double] = [], removed: [Mark] = []) {
        guard EditMedia.wav(of: movie) != nil else { return }
        let sound = name.flatMap { name in
            sound(named: name).map { s in
                var s = s
                s.name = name
                return s
            }
        }
        guard sound != nil || clear else { return }
        do {
            var edit = try Edit.load(for: movie)
            var timeline = edit.timeline ?? Timeline(marks: marks, splits: splits, removed: removed)
            guard timeline.sound == nil, timeline.clearVoice == nil else { return }
            timeline.sound = sound
            timeline.clearVoice = clear ? true : nil
            timeline.clean = true  // both need Remove noise
            edit.timeline = timeline
            try edit.save(for: movie)
        } catch {
            // The take is kept as it is, with no sound. It can be picked in the Sound tab.
        }
    }

    /// The default preset was renamed: the default follows. The built-in ones never change name.
    static func renamed(_ old: String, to new: String) {
        guard !builtIn(old), store.string(forKey: key) == old else { return }
        store.set(new, forKey: key)
    }

    /// The default preset was deleted: there is no default now. Built-in ones can't be deleted.
    static func deleted(_ name: String) {
        guard !builtIn(name), store.string(forKey: key) == name else { return }
        store.removeObject(forKey: key)
    }
}
