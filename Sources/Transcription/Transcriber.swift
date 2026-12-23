import AVFoundation
import Document
import Speech

/// Turns speech into words, on this Mac.
package enum Transcriber {
    package enum Ready { case yes, needsDownload, no }

    /// Who listens.
    package enum Ear: String, CaseIterable, Sendable {
        case bark, apple
        package static let key = "transcriptsUse"
        /// Bark, unless Apple's was picked or this Mac can't.
        package static var picked: Self { Bark.works ? UserDefaults.standard.string(forKey: key).flatMap(Self.init) ?? .bark : .apple }
    }

    package static func ready(_ ear: Ear = .picked) async -> Ready {
        if ear == .bark { return !Bark.works ? .no : Bark.isHere ? .yes : .needsDownload }
        guard #available(macOS 26, *), SpeechTranscriber.isAvailable, let module = await module() else { return .no }
        switch await AssetInventory.status(forModules: [module]) {
        case .installed: return .yes
        case .unsupported: return .no
        default: return .needsDownload
        }
    }

    @available(macOS 26, *)
    private static func module() async -> SpeechTranscriber? {
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en-US")) else { return nil }
        return SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [], attributeOptions: [.audioTimeRange])
    }

    /// Downloads the speech model first if it is not on this Mac.
    package static func words(of wav: URL, with ear: Ear = .picked, take: URL? = nil, process: String = "Transcript", step: @escaping @Sendable (Bark.Step) -> Void = { _ in }) async throws -> [Word] {
        let job = AIActivity(process, take: take, tool: ear == .bark ? "FluidAudio" : "Apple Speech", model: ear == .bark ? "Bark 3" : nil)
        return try await job.run {
            let words = Transcript.tidy(ear == .bark ? try await Bark.words(of: wav, step: step) : try await apple(wav))
            return (try? Loudness(of: wav).tighten(words)) ?? words
        } summary: { "\($0.count) words" }
    }

    private static func apple(_ wav: URL) async throws -> [Word] {
        guard #available(macOS 26, *), let module = await module() else { throw RecorderError("Transcripts need macOS 26.") }
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) { try await request.downloadAndInstall() }
        let file = try AVAudioFile(forReading: wav)
        let analyzer = SpeechAnalyzer(modules: [module])
        await WordsToGetRight.give(analyzer)
        let heard = Task {
            var out: [Word] = []
            for try await result in module.results where result.isFinal {
                for run in result.text.runs {
                    guard let time = run.audioTimeRange else { continue }
                    out += Transcript.split(String(result.text[run.range].characters), start: time.start.seconds, end: time.end.seconds)
                }
            }
            return out
        }
        do {
            if let last = try await analyzer.analyzeSequence(from: file) {
                try await analyzer.finalizeAndFinish(through: last)
            } else {
                await analyzer.cancelAndFinishNow()
            }
        } catch {
            heard.cancel()
            await analyzer.cancelAndFinishNow()
            throw error
        }
        return try await heard.value
    }
}
