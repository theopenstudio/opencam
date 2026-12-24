import Document
import FluidAudio
import Foundation

/// Underdog Bark 3.0, a speech model that keeps ums and words said twice. It runs on this Mac, through FluidAudio.
/// It is the Transcripts add-on: only `fetch` downloads it, and only when the person adds it.
package enum Bark {
    package enum Step: Equatable, Sendable { case downloading(Double), preparing, listening }

    package static var works: Bool { AddOn.transcripts.cantWork == nil }

    package static let missing = "Transcripts isn't added. Add it in Settings, Add-ons."

    static var folder: URL { AddOns.home(.transcripts) }

    package static var isHere: Bool { works && AsrModels.modelsExist(at: folder, version: .bark3) }

    /// Gets the published version in the list of add-ons, all of its files, into `work`.
    package static let fetch: AddOns.Fetch = { _, work, progress in
        ModelRegistry.revisionOverrides["FluidInference/bark-3.0-coreml"] = AddOn.barkVersion
        // FluidAudio names the folder itself, in the one around it.
        let inside = work.appendingPathComponent("bark-3.0"), fm = FileManager.default
        _ = try await AsrModels.download(to: inside, version: .bark3) { p in
            if case .downloading = p.phase { progress(p.fractionCompleted) }
        }
        for name in try fm.contentsOfDirectory(atPath: inside.path) { try fm.moveItem(at: inside.appendingPathComponent(name), to: work.appendingPathComponent(name)) }
        try fm.removeItem(at: inside)
    }

    static func words(of wav: URL, step: @escaping @Sendable (Step) -> Void) async throws -> [Word] {
        guard works else { throw RecorderError("Bark needs macOS 15 and an Apple chip. Pick Apple's in the AI settings.") }
        let done = AddOns.use(.transcripts)
        defer { done() }
        guard isHere else { throw RecorderError(missing) }
        try Task.checkCancellation()
        step(.preparing)
        // Nothing goes over the internet once it's here.
        let models = try AsrModels.loadLocal(from: folder, version: .bark3)
        let asr = AsrManager(config: .default)
        try await asr.loadModels(models)
        var state = TdtDecoderState.make(decoderLayers: await asr.decoderLayerCount)
        step(.listening)
        let found = try await asr.transcribe(wav, decoderState: &state)
        return apart(buildWordTimings(from: found.tokenTimings ?? []).map { Word(text: $0.word, start: $0.startTime, end: $0.endTime) })
    }

    /// No word runs into the next.
    static func apart(_ words: [Word]) -> [Word] {
        var out = words
        for i in out.indices.dropLast() where out[i].end > out[i + 1].start && out[i + 1].start > out[i].start { out[i].end = out[i + 1].start }
        return out
    }
}
