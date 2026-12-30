import Agents
import AppKit
import Document
import SwiftUI
import Transcription
import UniformTypeIdentifiers

/// Copy Transcript and Save Transcript. The text is `TakeTranscript.text`, and nothing leaves this Mac.
extension AppModel {
    func copyTranscript(_ take: TakeItem) {
        let board = transcriptBoard, was = board.changeCount
        withTranscript(of: take, then: "It's copied when it's ready.") { [weak self] read in
            // Something else was copied while it listened: that stays.
            guard board.changeCount == was else { return "The transcript of \(take.title) is ready. Click Copy Transcript." }
            board.clearContents()
            board.setString(read.text, forType: .string)
            return "Copied the transcript of \(take.title)." + (self?.stillComing(take) ?? "")
        }
    }

    /// Where first, so no panel comes up later by itself.
    func saveTranscript(_ take: TakeItem) {
        guard let url = pickTranscriptFile(take.title) else { return }
        withTranscript(of: take, then: "It's saved when it's ready.") { [weak self] read in
            try read.text.write(to: url, atomically: true, encoding: .utf8)
            return "Saved \(url.lastPathComponent)." + (self?.stillComing(take) ?? "")
        }
    }

    static func savePanelForTranscript(_ title: String) -> URL? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = title.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-") + " transcript.txt"
        panel.prompt = "Save"
        return panel.runModal() == .OK ? panel.url : nil
    }

    private func stillComing(_ take: TakeItem) -> String {
        call.coming(take.name).map { " \($0)'s own recording is still coming in, so do it again after that." } ?? ""
    }

    /// Makes the transcript first when it isn't made, then does `go`, whose words are said.
    private func withTranscript(of take: TakeItem, then: String, _ go: @escaping (TakeTranscript) throws -> String) {
        guard !transcribing.contains(take.name) else { return say("Already making it") }
        transcribing.insert(take.name)
        Task {
            do {
                let read = try await TakeTranscript.read(library.now(take.movie), host: transcripts.host())
                guard !read.wavs.isEmpty else { throw RecorderError("This take has no separate mic file to listen to.") }
                if read.made {
                    tell(.init(text: try go(read)))
                    transcribing.remove(take.name)
                    return
                }
                switch await transcripts.ready() {
                case .yes: finishTranscript(take, then: then, download: false, go)
                case .needsDownload:
                    // Asked first, as Make transcript does. Cancel leaves everything as it was.
                    transcribing.remove(take.name)
                    askForSpeechModel { [weak self] in
                        guard let self, !transcribing.contains(take.name) else { return }
                        transcribing.insert(take.name)
                        // They said yes to the add-on.
                        finishTranscript(take, then: then, download: Transcriber.Ear.picked == .bark && !Bark.isHere, go)
                    }
                case .no:
                    throw RecorderError("Transcripts need macOS 26 and a Mac that supports them.")
                }
            } catch {
                transcribing.remove(take.name)
                problem = "Could not get the transcript: \(error.localizedDescription)"
            }
        }
    }

    /// `download`: the person just agreed to get the speech model. Nothing is downloaded otherwise.
    private func finishTranscript(_ take: TakeItem, then: String, download add: Bool, _ go: @escaping (TakeTranscript) throws -> String) {
        let notice = OverlayNotice(text: (add ? "Adding Transcripts, then listening to \(take.title). " : "Making the transcript of \(take.title). ")
            + (isTaking ? "That starts after you stop. " : "") + then)
        tell(notice, stays: true)
        Task {
            defer { transcribing.remove(take.name) }
            do {
                if add, await !AddOnStore.shared.add(.transcripts).value {
                    // Cancelled, or it says why.
                    if let why = AddOnStore.shared.problems[.transcripts] { throw RecorderError(why) }
                    if overlayNotice?.id == notice.id { tell(nil) }
                    return
                }
                let read = try await transcripts.make(library.now(take.movie))
                tell(.init(text: try go(read)))
            } catch {
                if overlayNotice?.id == notice.id { tell(nil) }
                problem = "Could not make the transcript: \(error.localizedDescription)"
            }
        }
    }
}

/// The two in a take's menu.
struct TranscriptMenuItems: View {
    /// nil: the app's.
    var model: AppModel?
    let take: TakeItem

    var body: some View {
        Button("Copy Transcript") { (model ?? .shared).copyTranscript(take) }.help(HelpCatalog.tip("Copy the transcript"))
        Button("Save Transcript...") { (model ?? .shared).saveTranscript(take) }.help(HelpCatalog.tip("Copy the transcript"))
    }
}
