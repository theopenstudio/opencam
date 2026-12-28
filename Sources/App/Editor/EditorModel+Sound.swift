import CoreGraphics
import Document
import Foundation
import Render

/// A sound to pick in the Sound tab, with what it does to this take's voice, for its tile.
struct SoundPreset: Equatable {
    var name: String
    var sound: Sound
    /// The person's own, which can be renamed and deleted.
    var mine: Bool
    var curve: [Double]
}

/// Which voice plays and exports: as recorded, cleaned, or cleaned with a sound. With `clear`, both start from the copy with no noise.
struct VoiceChoice: Equatable, Sendable {
    var clean: Bool
    var sound: Sound?
    var clear = false
}

extension Timeline {
    /// A sound needs Remove noise, so without Clean there is none. Clear voice too, and it needs its program: a copy of OpenCam
    /// without it plays plain Remove noise, and the take still asks for it.
    var voiceChoice: VoiceChoice { .init(clean: clean, sound: clean ? sound : nil, clear: asksClear && VoiceClear.isHere) }
    var asksClear: Bool { clean && clearVoice == true }
    /// What the take asks for, whether or not this Mac can make it.
    var askedVoice: VoiceChoice { .init(clean: clean, sound: clean ? sound : nil, clear: asksClear) }

    /// The same for the recordings `wavs`: without the program, Clear voice still plays and exports when their copies with no noise were made before.
    func voiceChoice(for wavs: [URL]) -> VoiceChoice {
        var choice = voiceChoice
        if asksClear, !choice.clear { choice.clear = EditorModel.isCleared(wavs) }
        return choice
    }
}

extension EditorModel {
    // MARK: The voice files

    /// Where the made voices are kept. In a test run, a temporary folder (see `Caches`).
    nonisolated(unsafe) static var caches = Caches.folder

    private nonisolated static func size(of wav: URL) -> Int64 { Int64((try? wav.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }

    /// For a part added to the take whose own recording is `main`, which take it is in: the end of its voice's name. "" for that recording itself.
    private nonisolated static func taken(_ wav: URL, in main: URL?) -> String {
        guard let main, wav.resolvingSymlinksInPath().path != main.resolvingSymlinksInPath().path else { return "" }
        return "-on-\(main.deletingPathExtension().lastPathComponent)-\(size(of: main))"
    }

    /// The voice for `wav` that `choice` asks for: the recording itself, Clean's, or one with the sound.
    /// Named by the recording, its size and the sound's fingerprint, so a change of sound is a new file and the same sound is found again.
    /// A part added to a take whose own recording is `main` takes that recording's tone, so its name says which take it is in.
    nonisolated static func voiceURL(for wav: URL, bytes: Int64, _ choice: VoiceChoice, main: URL? = nil) -> URL {
        var stem = "\(wav.deletingPathExtension().lastPathComponent)-\(bytes)"
        if choice.clear { stem += "-clear1" }
        if let sound = choice.sound {
            return caches.appendingPathComponent("\(stem)-sound1-\(sound.fingerprint)\(taken(wav, in: main)).wav")
        }
        return choice.clean ? caches.appendingPathComponent("\(stem)-voice1.wav") : wav
    }

    /// The copy of `wav` with no noise, which Clear voice starts from.
    nonisolated static func clearURL(for wav: URL, bytes: Int64) -> URL {
        caches.appendingPathComponent("\(wav.deletingPathExtension().lastPathComponent)-\(bytes)-clear1.wav")
    }

    /// Each of them has its copy with no noise already.
    nonisolated static func isCleared(_ wavs: [URL]) -> Bool {
        !wavs.isEmpty && wavs.allSatisfy { FileManager.default.fileExists(atPath: clearURL(for: $0, bytes: size(of: $0)).path) }
    }

    /// The recordings of the take's voice: its own, and those of the parts in `files`.
    nonisolated static func wavs(of movie: URL, wav: URL?, files: [String]) -> [URL] {
        [wav].compactMap { $0 } + Set(files).sorted().filter { !Timeline.Fill.isFootage($0) }.compactMap { EditMedia.find($0, near: movie).flatMap(EditMedia.wav) }
    }

    /// The take asks for Clear voice, and an export now would not have it.
    nonisolated static func isClearMissing(_ take: TakeItem) -> Bool {
        guard take.wav != nil, let edit = try? Edit.load(for: take.movie), let t = edit.timeline, t.asksClear else { return false }
        return !t.voiceChoice(for: wavs(of: take.movie, wav: take.wav, files: t.files + (edit.more ?? []).map(\.file))).clear
    }

    /// One at a time for each file, so two that need the same copy make it once.
    private nonisolated static let clearing = Gates()

    private final class Gates: @unchecked Sendable {
        private let lock = NSLock()
        private var gates: [String: NSLock] = [:]
        func gate(_ name: String) -> NSLock {
            lock.lock(); defer { lock.unlock() }
            let gate = gates[name] ?? NSLock()
            gates[name] = gate
            return gate
        }
    }

    /// What a voice with `clear` or without is made from: the recording itself, or its copy with no noise, made the first time.
    /// `stop` ends the wait for it, and `clearing` the making of it, which goes on when only the sound changed.
    nonisolated static func source(for wav: URL, clear: Bool, stop: VoiceSound.Stop? = nil, clearing stopClearing: VoiceSound.Stop? = nil) throws -> URL {
        guard clear else { return wav }
        let target = clearURL(for: wav, bytes: size(of: wav)), fm = FileManager.default
        let gate = clearing.gate(target.path)
        while !gate.try() {
            if stop?.isStopped == true || stopClearing?.isStopped == true || Task.isCancelled { throw CancellationError() }
            usleep(20_000)
        }
        defer { gate.unlock() }
        guard !fm.fileExists(atPath: target.path) else { return target }
        try fm.createDirectory(at: caches, withIntermediateDirectories: true)
        try VoiceClear.clear(wav, to: target, stop: stopClearing ?? stop)
        return target
    }

    /// Each recording in `media`, in the order of `voiceFiles`, with its own mic file when it has one.
    private nonisolated static func recordings(_ media: EditMedia) -> [(media: EditMedia, wav: URL?)] {
        ([media] + media.fills.keys.sorted().compactMap { media.fills[$0] } + media.more.compactMap(\.media)).filter(\.hasVoice).map { ($0, $0.wav) }
    }

    /// The voice each recording in `media` would have with `choice`, in the order of `voiceFiles`.
    nonisolated static func voiceFiles(_ media: EditMedia, _ choice: VoiceChoice) -> [URL] {
        let main = EditMedia.wav(of: media.movie)
        return recordings(media).map { m, wav in
            guard let wav else { return m.voiceURL }
            return voiceURL(for: wav, bytes: size(of: wav), choice, main: main)
        }
    }

    /// Removes the voices made with other sounds for the recordings `wavs` of the take whose own recording is `main`,
    /// keeping the ones `keep` asks for. Only those cache files: Clean's voice, the copy with no noise, the tone, the same recording in another take,
    /// and anything else in the folder stay.
    nonisolated static func prune(_ wavs: [URL], main: URL?, keeping keep: [VoiceChoice]) {
        guard main != nil else { return }  // no recording of its own: its parts are named like those recordings' own, so none are this take's to remove
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: caches.path) else { return }
        let hex = Set("0123456789abcdef")
        for wav in wavs {
            let length = size(of: wav)
            let kept = Set(keep.filter { $0.sound != nil }.map { voiceURL(for: wav, bytes: length, $0, main: main).lastPathComponent })
            let end = taken(wav, in: main) + ".wav"
            for start in ["-sound1-", "-clear1-sound1-"].map({ "\(wav.deletingPathExtension().lastPathComponent)-\(length)\($0)" }) {
                for name in names where name.hasPrefix(start) && name.hasSuffix(end) && name.count > start.count + end.count && !kept.contains(name) && !isHeld(name) {
                    let fingerprint = name.dropFirst(start.count).dropLast(end.count)
                    guard fingerprint.allSatisfy(hex.contains) else { continue }
                    try? fm.removeItem(at: caches.appendingPathComponent(name))
                }
            }
        }
    }

    /// Voice files an export or Save to media is reading. Pruning leaves them until the export lets go.
    private nonisolated static let held = HeldFiles()

    private final class HeldFiles: @unchecked Sendable {
        let lock = NSLock()
        var counts: [String: Int] = [:]
    }

    nonisolated static func isHeld(_ name: String) -> Bool {
        held.lock.lock(); defer { held.lock.unlock() }
        return (held.counts[name] ?? 0) > 0
    }

    /// Keeps these voice files from being pruned until the returned closure is called (once).
    nonisolated static func hold(_ files: [URL]) -> () -> Void {
        let names = files.map(\.lastPathComponent)
        held.lock.lock()
        for n in names { held.counts[n, default: 0] += 1 }
        held.lock.unlock()
        let once = HeldFiles()
        return {
            once.lock.lock(); defer { once.lock.unlock() }
            guard once.counts["done"] == nil else { return }
            once.counts["done"] = 1
            held.lock.lock(); defer { held.lock.unlock() }
            for n in names {
                let c = (held.counts[n] ?? 1) - 1
                held.counts[n] = c > 0 ? c : nil
            }
        }
    }

    /// The same for every recording in `media`.
    nonisolated static func prune(_ media: EditMedia, keeping keep: [VoiceChoice]) {
        prune(recordings(media).compactMap(\.wav), main: EditMedia.wav(of: media.movie), keeping: keep)
    }

    /// The same files, however each path was spelled (a folder listing can give /private/var for /var).
    nonisolated static func same(_ a: [URL], _ b: [URL]) -> Bool {
        a.map { $0.resolvingSymlinksInPath().path } == b.map { $0.resolvingSymlinksInPath().path }
    }

    private struct Measured: Codable { var tone: [Double]? }

    /// The tone of the voice in `wav`, measured over its speech once and kept beside its made voices. nil: too little speech to tell.
    nonisolated static func tone(of wav: URL, bytes: Int64) async -> [Double]? {
        let kept = caches.appendingPathComponent("\(wav.deletingPathExtension().lastPathComponent)-\(bytes)-tone1.json")
        if let data = try? Data(contentsOf: kept), let saved = try? JSONDecoder().decode(Measured.self, from: data) {
            return saved.tone.flatMap { $0.count == Sound.bands.count && $0.allSatisfy(\.isFinite) ? $0 : nil }
        }
        guard let samples = try? await BlockingRead.run({ _ in try VoiceTone.read(wav) }) else { return nil }  // not kept: it may read next time
        let tone = VoiceTone.tone(samples, rate: 48000)
        try? FileManager.default.createDirectory(at: caches, withIntermediateDirectories: true)
        try? JSONEncoder().encode(Measured(tone: tone)).write(to: kept, options: .atomic)
        return tone
    }

    /// The tone a sound is fitted to for `wav`: the take's own recording's, so every part sounds like the take around it,
    /// or its own when the take has too little speech to tell. Each is what the voice is made from: see `source`.
    nonisolated static func soundTone(for wav: URL, main: URL?) async -> [Double]? {
        if let main, let measured = await tone(of: main, bytes: size(of: main)) { return measured }
        return await tone(of: wav, bytes: size(of: wav))
    }

    // MARK: Choosing a sound

    /// Only a take with its own mic file has a voice to give a sound to, and only while Voice is on.
    /// With Voice off the take keeps its sound, and it comes back when Voice is turned on.
    var canSound: Bool { take.wav != nil && media?.hasVoice == true && timeline.voiceOn }

    /// Puts the sound on the take, a copy of its own. Picking one turns Remove noise on, since the sound needs it.
    func choose(sound: Sound?) {
        guard sound == nil || canSound else { return }
        let name = sound.map { ["Sound", $0.name].compactMap { $0 }.joined(separator: " ") } ?? "No Sound"
        change(name) { t in
            t.sound = sound
            if sound != nil { t.clean = true }
        }
    }

    /// Clear voice on or off. It needs Remove noise, so turning it on turns that on.
    func setClear(_ on: Bool) {
        guard on != (timeline.clearVoice == true), !on || (canSound && canClear) else { return }
        change("Clear Voice") { t in
            t.clearVoice = on ? true : nil
            if on { t.clean = true }
        }
    }

    /// The voice `t` asks for, with what is on this Mac.
    func choice(_ t: Timeline) -> VoiceChoice { t.asksClear && !VoiceClear.isHere ? t.voiceChoice(for: voiceWavs) : t.voiceChoice }
    var voiceChoice: VoiceChoice { choice(timeline) }
    private var voiceWavs: [URL] { media.map { Self.recordings($0).compactMap(\.wav) } ?? [] }

    /// The add-on is here, or every recording in the take had its noise taken out before.
    var canClear: Bool { VoiceClear.isHere || Self.isCleared(voiceWavs) }

    /// The take asks for Clear voice and plays without it, because the add-on isn't here.
    var clearMissing: Bool { timeline.asksClear && !voiceChoice.clear }

    /// Clear voice or Transcripts was added or removed. What the take asks for changes nothing, only what can be done about it.
    func addOnsChanged() {
        guard !closed else { return }
        objectWillChange.send()
        if timeline.asksClear {
            switchVoice()
            soundChanged()
        }
        transcriptsAdded()
    }

    /// Shows a change to the sound while a slider moves: heard at once through the preview, and the next 10 seconds made
    /// exactly as often as they can be. The whole voice is made again only at `endSound`, as one undo.
    func dragSound(_ body: (inout Sound) -> Void) {
        guard timeline.sound != nil else { return }
        drag(pausing: false) { t in
            guard var sound = t.sound else { return }
            body(&sound)
            t.sound = sound
        }
        soundChanged(dragging: true)
    }

    func endSound(_ name: String) { endDrag(name) }

    /// Back to the preset it was picked from (see `linked`), under that preset's name. No changes on top when there is none.
    func resetSound() {
        guard var sound = timeline.sound else { return }
        if let preset = picked(sound) {
            sound = preset.sound
            sound.name = preset.name
        } else {
            sound.adjust = .init()
            sound.strength = 1
            sound.loudness = -14
        }
        change("Reset Sound") { $0.sound = sound }
    }

    /// A slider put back by a double-click: the adjust to 0, strength to full, evenness and loudness to the picked preset's own.
    func putBack(_ path: WritableKeyPath<Sound, Double>, _ title: String) {
        guard let sound = timeline.sound else { return }
        let from: Sound = path == \Sound.strength ? Sound() : picked(sound)?.sound ?? Sound()
        let rest: Double = from[keyPath: path]
        guard sound[keyPath: path] != rest else { return }
        change("Reset \(title)") { $0.sound?[keyPath: path] = rest }
    }

    /// The preset a take's sound came from. The one of its name; when that name is no preset any more (renamed, then the
    /// rename undone, or renamed in another window), the first one with the same target, the person's own before the
    /// built-in ones, since only those can lose their name. nil: none.
    nonisolated static func linked(_ sound: Sound, in list: [SoundPreset]) -> SoundPreset? {
        if let name = sound.name, let named = list.first(where: { $0.name == name }) { return named }
        guard sound.hasTone else { return nil }
        return (list.filter(\.mine) + list.filter { !$0.mine }).first { $0.sound.target == sound.target }
    }

    /// The preset the take's sound is linked to, for the check on its tile.
    var linkedPreset: SoundPreset? { timeline.sound.flatMap { Self.linked($0, in: presets) } }

    /// The same, read from the folder now, so Reset and a double-click follow a change made in another window.
    private func picked(_ sound: Sound) -> SoundPreset? {
        let fresh = Sound.builtIn.compactMap { s in s.name.map { SoundPreset(name: $0, sound: s, mine: false, curve: []) } }
            + Sounds.names.compactMap { name in Sounds.load(name).map { SoundPreset(name: name, sound: $0, mine: true, curve: []) } }
        return Self.linked(sound, in: fresh)
    }

    // MARK: Presets

    /// The presets to pick from: the built-in ones, then the person's own. None is not one of them.
    /// Read from the folder once and kept, with their curves, until a preset or the take's measured voice changes.
    var presets: [SoundPreset] {
        if let presetCache { return presetCache }
        let made = Sound.builtIn.compactMap { s in s.name.map { (name: $0, sound: s, mine: false) } }
            + Sounds.names.compactMap { name in Sounds.load(name).map { (name: name, sound: $0, mine: true) } }
        let list = made.map { SoundPreset(name: $0.name, sound: $0.sound, mine: $0.mine, curve: curve(for: $0.sound)) }
        presetCache = list
        return list
    }

    /// The presets are read again the next time they are shown.
    func refreshPresets() {
        objectWillChange.send()
        presetCache = nil
        warmSound()
    }

    /// Keeps the sound on the take as a preset of its own. The take is not changed.
    @discardableResult func savePreset(named name: String) throws -> String {
        guard let sound = timeline.sound else { throw RecorderError("Pick a sound first.") }
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw RecorderError("Give the preset a name.") }
        let saved = try Sounds.save(sound, named: name)
        refreshPresets()
        return saved
    }

    /// Measures the voice in a recording the person likes, keeps it as a preset named after the file, and uses it.
    func addPreset(from url: URL) async throws {
        let measured = try await BlockingRead.run { _ in try Sounds.fromRecording(url) }
        var sound = measured
        sound.name = try Sounds.save(measured, named: measured.name ?? "Sound")
        refreshPresets()
        guard !closed else { return }
        choose(sound: sound)
    }

    private func mine(_ name: String) throws {
        guard !Sound.builtIn.contains(where: { $0.name == name }) else { throw RecorderError("The sounds that come with OpenCam can't be changed.") }
    }

    /// Renames a preset of the person's own. The open take's sound follows the new name when it had the old one, as one undo step,
    /// so Reset still finds the preset. Its values stay as they are. Other takes keep their copy and the old name.
    @discardableResult func renamePreset(_ name: String, to new: String) throws -> String {
        try mine(name)
        guard !new.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw RecorderError("Give the preset a name.") }
        let renamed = try Sounds.rename(name, to: new)
        SoundDefaults.renamed(name, to: renamed)
        refreshPresets()
        if timeline.sound?.name == name, renamed != name { change("Rename Sound") { $0.sound?.name = renamed } }
        return renamed
    }

    /// Moves a preset of the person's own to the Trash. Takes that use it keep their sound. Undo puts it back while the tab is open.
    func deletePreset(_ name: String) throws {
        try mine(name)
        let wasDefault = SoundDefaults.name == name
        deletedBytes = try Sounds.delete(name)
        deletedPreset = name
        deletedWasDefault = wasDefault
        SoundDefaults.deleted(name)
        refreshPresets()
    }

    /// Puts the last deleted preset back. Only the last one, and only once.
    func undoDelete() throws {
        guard let name = deletedPreset, let bytes = deletedBytes else { throw RecorderError("There is no preset to put back.") }
        let restored = try Sounds.restore(bytes, named: name)
        // Only when no other preset was made the default since.
        if deletedWasDefault, restored == name, SoundDefaults.name == nil { SoundDefaults.name = name }
        forgetDelete()
        refreshPresets()
    }

    /// The tab closed: a delete can't be undone from it any more.
    func forgetDelete() {
        deletedPreset = nil
        deletedBytes = nil
        deletedWasDefault = false
    }

    /// Whether new takes start with the sound this take is linked to. Off when it is linked to none.
    var useForNewTakes: Bool {
        get { linkedPreset.map { $0.name == SoundDefaults.name } ?? false }
        set {
            if newValue, let preset = linkedPreset { SoundDefaults.name = preset.name }
            else if !newValue, useForNewTakes { SoundDefaults.name = nil }
            objectWillChange.send()
        }
    }

    // MARK: The tab

    /// What a sound does to this take's voice, in dB for each band, for its tile. The target's own shape until the take is measured.
    func curve(for sound: Sound) -> [Double] {
        VoiceSound.eq(sound, tone: takeTone ?? Array(repeating: 0, count: Sound.bands.count))
    }

    /// Measures the take's voice once, off the main thread, for the curves.
    func measureTone() async {
        guard !toneMeasured, let wav = take.wav else { return }
        toneMeasured = true
        let clear = voiceChoice.clear, clearing = clearStop
        toneClear = clear
        let tone = await Task.detached(priority: .utility) { () -> [Double]? in
            guard let from = try? Self.source(for: wav, clear: clear, clearing: clearing) else { return nil }
            return await Self.tone(of: from, bytes: Self.size(of: from))
        }.value
        guard clear == toneClear else { return }  // measured again since
        if tone == nil { toneMeasured = false }  // it may read next time
        guard !closed else { return }
        takeTone = tone
        presetCache = nil  // the curves follow the measured voice
    }

    /// Starts making Clean's voice for every recording in the take, so holding the key to hear without the sound plays at once.
    /// It waits for a voice being made, and the next one waits for it, so no file is written twice at once.
    func prepareClean() {
        guard canSound, !closed, let media else { return }
        let wavs = ([media] + media.fills.keys.sorted().compactMap { media.fills[$0] } + media.more.compactMap(\.media))
            .filter(\.hasVoice).compactMap(\.wav)
        let before = voicePrep, making = voiceWork, clear = voiceChoice.clear, clearing = clearStop
        voicePrep = Task.detached(priority: .utility) {
            await before?.value
            _ = try? await making?.value
            for wav in wavs where !Task.isCancelled { _ = try? await Self.cleaned(wav, voice: .init(clean: true, sound: nil, clear: clear), main: nil, clearing: clearing) }
        }
    }

    /// For tests: waits until Clean's voice made ahead is done.
    func cleanPrepared() async { await voicePrep?.value }

    /// Hold the key to hear the voice without its sound. Like `peekSound`, and the key is kept to notice when it is let go elsewhere.
    func peekSound(_ on: Bool, key: UInt16?) {
        peekSound(on)
        soundPeekKey = soundPeeking ? key : nil
    }

    /// The key may have been let go where nobody heard.
    func checkSoundPeek() {
        if soundPeeking, let k = soundPeekKey, !CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(k)) { peekSound(false, key: nil) }
    }

    /// For tests: waits until no voice is being made.
    func voiceReady() async throws {
        for _ in 0..<1200 {
            if !cleaning { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw CocoaError(.userCancelled)
    }
}
