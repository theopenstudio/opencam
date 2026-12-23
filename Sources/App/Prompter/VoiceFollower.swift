import AVFoundation
import Combine
import Foundation
import Speech
import Document

/// Moves the prompter as the speaker reads. On-device recognition only, off until toggled.
@MainActor
final class VoiceFollower: NSObject, ObservableObject {
    @Published private(set) var isAvailable = false
    @Published private(set) var isOn = false

    private let prompter: PrompterModel
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private let feed = SpeechFeed()
    private var matcher = LineMatcher(lines: [])
    private var task: SFSpeechRecognitionTask?
    /// Callbacks from a replaced request carry an old number and are ignored.
    private var activity: AIActivity?
    private var generation = 0
    private var startedAt = Date()
    private var lastHeardAt = Date()
    private var failures = 0
    private var ticker: Timer?
    private var retry: DispatchWorkItem?
    private var subscription: AnyCancellable?

    init(prompter: PrompterModel) {
        self.prompter = prompter
        super.init()
        recognizer?.delegate = self
        subscription = prompter.changes.sink { [weak self] move in
            MainActor.assumeIsolated { self?.prompterChanged(move) }
        }
        rebuildMatcher()
        refreshAvailability()
    }

    /// Asks once. Safe to call again.
    func requestPermission() {
        guard SFSpeechRecognizer.authorizationStatus() == .notDetermined else { return refreshAvailability() }
        // Asking without the Info.plist text makes macOS kill the app.
        guard Bundle.main.object(forInfoDictionaryKey: "NSSpeechRecognitionUsageDescription") != nil else { return }
        Self.askForAccess { [weak self] in self?.refreshAvailability() }
    }

    func toggle() {
        if isOn { turnOff(); return }
        refreshAvailability()
        guard isAvailable else { return }
        isOn = true
        activity = AIActivity("Follow Voice", tool: "Apple Speech")
        failures = 0
        rebuildMatcher()
        startRequest()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    /// Any thread. Does nothing while voice follow is off, or held.
    nonisolated func append(_ buffer: CMSampleBuffer) { feed.append(buffer) }

    /// Held while a paused take plays back: the mic hears the playback then, and the matcher only moves forward,
    /// so hearing the line you mean to redo would move past it. Let go, it starts a fresh request.
    func hold(_ on: Bool) {
        feed.hold(on)
        if !on, isOn {
            failures = 0
            startRequest()
        }
    }

    // MARK: Requests

    private func startRequest() {
        guard isOn, let recognizer else { return }
        retry?.cancel()
        retry = nil
        generation += 1
        let number = generation

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        request.contextualStrings = hints()

        // New request in before the old one goes, so no audio falls between them.
        let old = task
        feed.swap(request)
        old?.cancel()
        matcher.beginTranscript()
        startedAt = Date()
        lastHeardAt = startedAt
        task = Self.run(recognizer, request) { [weak self] text, isFinal, error in
            self?.received(number, text: text, isFinal: isFinal, error: error)
        }
    }

    private func received(_ number: Int, text: String?, isFinal: Bool, error: NSError?) {
        guard isOn, number == generation else { return }
        if let text, !text.isEmpty {
            failures = 0
            lastHeardAt = Date()
            if let line = matcher.update(transcript: text) { prompter.jump(to: line, how: .voice) }
        }
        if let error {
            // Dictation is switched off in System Settings, or the language model is missing.
            if error.domain == "kLSRErrorDomain" && (error.code == 201 || error.code == 102) {
                activity?.finish(error.localizedDescription, failed: true)
                turnOff()
                isAvailable = false
                return
            }
            failures += 1
        }
        if error != nil || isFinal { restartSoon() }
    }

    private func restartSoon() {
        feed.swap(nil)
        retry?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.startRequest() }
        }
        retry = work
        let delay = failures == 0 ? 0.05 : min(5, 0.2 * pow(2, Double(min(failures, 6) - 1)))
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// Long requests get slow and inaccurate. Replace them in a pause if one comes along, or at 50 s.
    private func tick() {
        guard isOn, retry == nil else { return }
        let age = Date().timeIntervalSince(startedAt)
        let quiet = Date().timeIntervalSince(lastHeardAt)
        if age > 50 || (age > 35 && quiet > 1.5) { startRequest() }
    }

    private func turnOff() {
        activity?.finish()
        activity = nil
        isOn = false
        generation += 1
        ticker?.invalidate()
        ticker = nil
        retry?.cancel()
        retry = nil
        feed.swap(nil)
        task?.cancel()
        task = nil
    }

    // MARK: Script and state

    private func prompterChanged(_ move: PrompterMove?) {
        switch move {
        case .voice: break
        case nil:
            rebuildMatcher()
            // Drop the old script's transcript and word hints.
            if isOn { startRequest() }
        default: matcher.reset(to: prompter.currentLine)
        }
    }

    private func rebuildMatcher() {
        matcher = LineMatcher(lines: prompter.script?.lines ?? [], line: prompter.currentLine)
    }

    /// Unusual words from the script, so names and jargon are recognised.
    private func hints() -> [String] {
        var seen = Set<String>()
        return (prompter.script?.lines ?? []).dropFirst(prompter.currentLine)
            .flatMap { $0.split { !($0.isLetter || $0 == "-") }.map(String.init) }
            .filter { $0.count >= 6 && seen.insert($0.lowercased()).inserted }
            .prefix(100).map { $0 }
    }

    private func refreshAvailability() {
        isAvailable = SFSpeechRecognizer.authorizationStatus() == .authorized
            && recognizer?.supportsOnDeviceRecognition == true
    }

    // Speech calls back on its own threads. These live outside the main actor so the
    // closures are not assumed to run on it.

    private nonisolated static func askForAccess(_ done: @escaping @MainActor () -> Void) {
        SFSpeechRecognizer.requestAuthorization { _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { done() } }
        }
    }

    private nonisolated static func run(
        _ recognizer: SFSpeechRecognizer, _ request: SFSpeechRecognitionRequest,
        _ done: @escaping @MainActor (String?, Bool, NSError?) -> Void
    ) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let nsError = error.map { $0 as NSError }
            DispatchQueue.main.async { MainActor.assumeIsolated { done(text, isFinal, nsError) } }
        }
    }
}

extension VoiceFollower: SFSpeechRecognizerDelegate {
    nonisolated func speechRecognizer(_ speechRecognizer: SFSpeechRecognizer, availabilityDidChange available: Bool) {
        DispatchQueue.main.async { MainActor.assumeIsolated { self.refreshAvailability() } }
    }
}

/// Hands audio from the capture queue to whichever request is live.
private final class SpeechFeed: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var held = false

    func append(_ buffer: CMSampleBuffer) {
        lock.lock()
        defer { lock.unlock() }
        if !held { request?.appendAudioSampleBuffer(buffer) }
    }

    func hold(_ on: Bool) {
        lock.lock()
        held = on
        lock.unlock()
    }

    func swap(_ new: SFSpeechAudioBufferRecognitionRequest?) {
        lock.lock()
        let old = request
        request = new
        lock.unlock()
        old?.endAudio()
    }
}
