import Document
import Foundation
import Render

/// A change to the sound is heard at once, while the whole voice is made behind it.
///
/// Two things play over the voice file that plays now, only in the editor's playback (`LiveVoice`, a tap on the player):
/// - the preview: the difference between the sound asked for and the sound the playing voice was made with, as a tone change
///   and a gain, within a buffer or two of a slider moving;
/// - the stretches: the voice made exactly with the sound for the next 10 seconds from the playhead, from the whole take's
///   numbers, played in place of the voice file, and made ahead while it plays.
/// When the whole voice is made it plays instead, and both go. Exports and saved files never have either.
extension EditorModel {
    /// The sound asked for now, as the slider stands, during a drag too.
    var askedSound: Sound? { timeline.voiceOn ? timeline.voiceChoice.sound : nil }

    /// Playback changes the voice now: a sound is asked for, and the edited take plays (not the original, not a peek).
    var liveOn: Bool { !original && !soundPeeking && take.wav != nil && askedSound != nil && player.currentItem != nil }

    /// The whole voice is being made with a sound, for the small Updating mark.
    var soundUpdating: Bool { cleaning && makingVoice?.sound != nil && !clearUpdating }

    /// Clear voice was turned on and its voice is being made, for the mark at its switch.
    var clearUpdating: Bool { cleaning && makingVoice?.clear == true && itemVoice?.clear != true }

    /// The voice that plays has its noise taken out, or not, as asked. While it hasn't, no stretch goes over it: that would be
    /// heard come and go. The whole voice takes over as soon as it is made.
    var clearMatches: Bool { itemVoice.map { $0.clear == timeline.voiceChoice.clear } ?? true }

    /// How long a stretch is: the next 10 seconds.
    static let stretchSeconds = 10.0

    /// The player has a new item: where its voice comes from, and which voice it is.
    func itemBuilt(_ built: EditMedia.Built, _ media: EditMedia) {
        // The recordings keep their number for as long as the editor is open, so stretches made before stay in place.
        voiceMap = built.voiceMap.map { s in
            var s = s
            if s.wav >= 0 {
                let url = built.wavs[s.wav]
                if let i = liveWavs.firstIndex(of: url) { s.wav = i } else { liveWavs.append(url); s.wav = liveWavs.count - 1 }
            }
            return s
        }
        let candidates = [madeVoice, wantedVoice, timeline.voiceChoice].compactMap { $0 }
        itemVoice = original ? nil : candidates.first { Self.same(media.voiceFiles, Self.voiceFiles(media, $0)) }
        // The voice file has that sound now: the stretches made with it add nothing.
        if let sound = stretchSound, sound == itemVoice?.sound { stopStretches(publish: false) }
        updateLive()
    }

    /// Tells the playback what to do now: the preview, and the stretches of the sound asked for.
    func updateLive() {
        let on = liveOn, asked = askedSound, made = itemVoice?.sound, tone = takeTone
        // The voice file plays as it was made until the whole voice is ready. Nothing on top when it has no sound yet.
        let fileDelta = on ? asked.flatMap { a in made.flatMap { LiveVoice.delta(asked: a, made: $0, tone: tone) } } : nil
        let use = on && clearMatches && stretchSound != nil && stretchSound != made
        let stretchDelta = use ? asked.flatMap { a in stretchSound.flatMap { LiveVoice.delta(asked: a, made: $0, tone: tone) } } : nil
        liveVoice.publish(on: on, segments: voiceMap, stretches: use ? stretches : [], stretchDelta: stretchDelta, fileDelta: fileDelta)
    }

    /// The sound changed: heard at once, and the next 10 seconds made exactly. During a drag, a stretch being made
    /// is finished first and the newest is made after it, so they never pile up.
    func soundChanged(dragging: Bool = false) {
        updateLive()
        if toneMeasured, toneClear != timeline.voiceChoice.clear {
            toneMeasured = false
            warmSound()
            prepareClean()
            Task { await measureTone() }
        }
        guard liveOn, clearMatches, let sound = askedSound, sound != itemVoice?.sound else { return stopStretches() }
        if dragging, stretchWork != nil { stretchAgain = true; return }
        makeStretches(from: here)
    }

    /// While it plays, the stretches keep 5 seconds or more ahead of the playhead.
    func aheadIfNeeded() {
        guard playing, stretchWork == nil, liveOn, clearMatches, let sound = askedSound, sound != itemVoice?.sound, stretchSound == sound else { return }
        let o = Int(here * LiveVoice.rate), want = o + Int(5 * LiveVoice.rate)
        if liveVoice.covered(from: o, limit: want) < want { makeStretches(from: here) }
    }

    /// Makes the voice with the sound asked for, for the next 10 seconds from `output`, off the main thread.
    /// A newer one stops it at once.
    func makeStretches(from output: Double) {
        guard liveOn, clearMatches, let sound = askedSound, sound != itemVoice?.sound else { return }
        let o = Int(output * LiveVoice.rate), count = Int(Self.stretchSeconds * LiveVoice.rate)
        var parts = LiveVoice.sources(voiceMap, out: o, count: count)
        if stretchSound == sound { parts = parts.compactMap { uncovered($0) } }
        guard !parts.isEmpty else { return }
        stretchStop?.stop()
        stretchTicket &+= 1
        let stop = VoiceSound.Stop(), ticket = stretchTicket, wavs = liveWavs, takes = takes, main = take.wav, clear = timeline.voiceChoice.clear, clearing = clearStop
        stretchStop = stop
        stretchWork = Task {
            let made = await Task.detached(priority: .userInitiated) { () -> [LiveVoice.Stretch]? in
                var out: [LiveVoice.Stretch] = []
                func from(_ wav: URL) -> URL? { try? Self.source(for: wav, clear: clear, stop: stop, clearing: clearing) }
                for p in parts {
                    guard wavs.indices.contains(p.wav), let source = from(wavs[p.wav]), let take = try? takes.take(source, stop: stop), take.rate == LiveVoice.rate else { continue }
                    let r = max(0, p.range.lowerBound)..<min(take.count, p.range.upperBound)
                    guard !r.isEmpty else { continue }
                    let tone = Self.soundTone(for: source, main: main.flatMap(from))
                    guard let samples = try? take.stretch(r, sound: sound, tone: tone, stop: stop) else { return nil }
                    out.append(.init(wav: p.wav, start: r.lowerBound, samples: samples))
                }
                return out
            }.value
            guard ticket == stretchTicket else { return }
            stretchWork = nil
            if let made, !closed, askedSound == sound, sound != itemVoice?.sound {
                if stretchSound != sound {
                    stretches = made
                    stretchSound = sound
                } else {
                    // The newest are kept: about four minutes of voice at most.
                    stretches = Array((stretches + made).suffix(24))
                }
                updateLive()
            }
            if stretchAgain {
                stretchAgain = false
                soundChanged()
            } else {
                aheadIfNeeded()
            }
        }
    }

    /// The part of `p` that no stretch has yet: nil when it all has.
    private func uncovered(_ p: (wav: Int, range: Range<Int>)) -> (wav: Int, range: Range<Int>)? {
        var start = p.range.lowerBound
        var moved = true
        while moved, start < p.range.upperBound {
            moved = false
            for s in stretches where s.wav == p.wav && s.start <= start && start < s.end {
                start = s.end
                moved = true
            }
        }
        return start < p.range.upperBound ? (p.wav, start..<p.range.upperBound) : nil
    }

    /// Drops the stretches and stops the one being made.
    func stopStretches(publish: Bool = true) {
        stretchStop?.stop()
        stretchStop = nil
        stretchTicket &+= 1
        stretchWork = nil
        stretchAgain = false
        let had = !stretches.isEmpty || stretchSound != nil
        stretches = []
        stretchSound = nil
        if publish, had { updateLive() }
    }

    /// Reads the take ahead and measures it with the sound it has and with every preset, in the background, so a click on any
    /// tile only has its next 10 seconds to make. Again when the Sound panel opens and when the presets change: what is
    /// measured already is kept, so only what is new is measured. Stopped when the editor closes.
    func warmSound() {
        guard let wav = take.wav, media?.hasVoice == true, !closed else { return }
        let sounds = [timeline.sound].compactMap { $0 } + presets.map { p in
            var s = p.sound
            s.name = p.name
            return s
        }
        soundWarmStop?.stop()
        let stop = VoiceSound.Stop(), takes = takes, before = soundWarm, clear = timeline.voiceChoice.clear, clearing = clearStop
        soundWarmStop = stop
        soundWarm = Task.detached(priority: .utility) {
            await before?.value
            guard let source = try? Self.source(for: wav, clear: clear, stop: stop, clearing: clearing), let take = try? takes.take(source, stop: stop), take.rate == LiveVoice.rate else { return }
            let tone = Self.soundTone(for: source, main: source)
            for sound in sounds {
                guard !stop.isStopped else { return }
                try? take.prepare(sound, tone: tone, stop: stop)
            }
        }
    }

    /// For tests: waits until the take is measured ahead.
    func soundWarmed() async {
        while let work = soundWarm {
            await work.value
            if soundWarm == work { return }
        }
    }

    /// For tests: waits until no stretch is being made.
    func stretchesReady() async {
        while let work = stretchWork { await work.value }
    }
}
