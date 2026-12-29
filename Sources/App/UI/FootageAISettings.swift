import Interop
import SwiftUI

/// What the AI does by itself with your footage. Footage does it, also with the app closed, and keeps these
/// settings. They are read and changed here, through its command.
@MainActor
final class FootageAIModel: ObservableObject {
    static let shared = FootageAIModel()
    /// For pictures of Settings.
    static let stub: FootageAIModel = {
        var ai = FootageAI()
        ai.standard = "Catalogue this video clip so its owner can find it later.\n\nTitle: short, under 8 words.\nDescription: 2 to 4 plain sentences on what is said and shown.\nSections: every one that fits, at least one."
        ai.instructions = ai.standard
        ai.always = "Reply with one JSON object and nothing else."
        return FootageAIModel(find: { nil }, now: ai)
    }()

    @Published private(set) var now: FootageAI?
    @Published private(set) var trouble: FootageTrouble?
    /// The instructions as they are typed.
    @Published private(set) var draft = ""

    private let find: () -> FootageAsking?
    private let pause: Duration
    private var last: Task<Void, Never>?, typing: Task<Void, Never>?
    private var unsaved = false
    /// Everything was deleted. The box stays empty while you think, though the standard instructions are used.
    private var emptied = false
    private var typed: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    init(find: @escaping () -> FootageAsking? = { NSClassFromString("XCTestCase") == nil ? FootageTool() : nil }, now: FootageAI? = nil, pause: Duration = .seconds(0.8)) {
        (self.find, self.now, self.pause) = (find, now, pause)
        draft = now?.instructions ?? ""
    }

    var isEdited: Bool {
        func words(_ s: String) -> [Substring] { s.split(whereSeparator: \.isWhitespace) }
        guard let now, !words(draft).isEmpty else { return false }
        return words(draft) != words(now.standard)
    }

    func load() {
        emptied = false
        send(.init())
    }

    /// Shown at once. What Footage answers says what is true.
    func set(_ change: FootageAIChange) {
        if let on = change.transcribes { now?.transcribes = on }
        if let on = change.describes { now?.describes = on }
        if let model = change.model { now?.model = model }
        send(change)
    }

    /// Saved when you stop typing for a moment.
    func type(_ text: String) {
        draft = String(text.prefix(FootageAI.limit))
        unsaved = true
        typing?.cancel()
        typing = Task {
            try? await Task.sleep(for: pause)
            if !Task.isCancelled { save() }
        }
    }

    /// What was typed, now. Nothing typed goes back to the standard instructions.
    func save() {
        typing?.cancel()
        guard unsaved else { return }
        unsaved = false
        emptied = typed.isEmpty
        send(.init(instructions: typed))
    }

    func reset() {
        draft = now?.standard ?? ""
        unsaved = true
        save()
    }

    /// One after the other, so the last change wins.
    private func send(_ change: FootageAIChange) {
        let before = last
        last = Task {
            await before?.value
            guard let tool = find() else {
                if now == nil { trouble = .absent }
                return
            }
            let room = FootageRoom(tool)
            do {
                take(try await room.ai(change))
                trouble = nil
            } catch {
                trouble = error as? FootageTrouble ?? .unreadable
                // The switches go back to what is true. What you typed stays, to try again.
                if change != .init() {
                    if change.instructions != nil { unsaved = true }
                    if let really = try? await room.ai() { take(really) }
                }
            }
        }
    }

    private func take(_ new: FootageAI) {
        now = new
        // Never under your hands: not while you type, nor only to take off a space at the end.
        if !unsaved, !emptied, typed != new.instructions { draft = new.instructions }
    }

    func settle() async { await last?.value }
}

private func fine(_ text: String) -> some View {
    Text(text).font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
}

/// Why there is nothing to set, or what went wrong with a change.
private struct FootageAITrouble: View {
    @ObservedObject var footage: FootageAIModel

    var body: some View {
        switch footage.trouble {
        case nil: if footage.now == nil { ProgressView().controlSize(.small) }
        case .absent:
            fine("Footage isn't on this Mac. It is the free part of OpenCam that copies and describes what your cameras film.")
            Link("How to Get Footage", destination: URL(string: "https://github.com/theopenstudio/opencam/blob/main/Footage/README.md")!).font(.callout)
        case .old: fine("Update Footage to set this here.")
        case let why?:
            HStack(alignment: .firstTextBaseline) {
                Text("That wasn't saved. " + why.localizedDescription).font(.callout).foregroundStyle(Kit.amber).fixedSize(horizontal: false, vertical: true)
                Button("Try Again") { footage.save(); footage.load() }.controlSize(.small)
            }
        }
    }
}

/// The two switches.
private struct FootageAISwitches: View {
    @ObservedObject var footage: FootageAIModel
    let now: FootageAI

    var body: some View {
        Toggle("Write down what is said", isOn: Binding(get: { now.transcribes }, set: { footage.set(.init(transcribes: $0)) }))
            .howTo("AI for your footage", "Whisper listens to every new clip, on this Mac.")
        fine(!now.canTranscribe ? "Whisper isn't on this Mac, so nothing is written down."
             : now.transcribes ? "Whisper listens to each new clip on this Mac. The sound never leaves it." : "Off. New clips get no transcript, so you can't search them for what was said.")
        Toggle("Write the title and description, and pick sections", isOn: Binding(get: { now.describes }, set: { footage.set(.init(describes: $0)) }))
            .padding(.top, 8).howTo("AI for your footage", "Claude describes every new clip.")
        fine(!now.canDescribe ? "This needs Claude Code on this Mac. See Connections."
             : now.describes ? "Claude gets the words of each new clip and four still pictures from it, with the keys and passwords OpenCam finds covered, never the video or its sound. \((now.gateway ?? "").isEmpty ? "It uses the Claude plan Claude Code is signed in with." : "It goes through your AI gateway.")" : "Off. Nothing is sent by itself. You can still ask for one clip: right-click it and choose Describe Again with Claude.")
    }
}

/// Settings, AI, Footage.
struct FootageAIPage: View {
    @ObservedObject var footage: FootageAIModel

    var body: some View {
        Group {
            fine("Every clip from a camera's card, and every take listed in Footage, is written down and described by itself, also when this app is closed.")
                .howTo("AI for your footage")
            FootageAITrouble(footage: footage)
            if let now = footage.now {
                FootageAISwitches(footage: footage, now: now)
                Picker("Model", selection: Binding(get: { now.model }, set: { footage.set(.init(model: $0)) })) {
                    ForEach(now.models, id: \.self) { Text("Claude " + $0.capitalized).tag($0) }
                }
                .padding(.top, 8).howTo("AI for your footage", "Which Claude describes your clips. Sonnet is the standard one. Haiku is quicker and uses less of your plan. Opus is the most careful, and uses the most.")
                instructions(now)
            }
        }
        .onAppear { footage.load() }
        .onDisappear { footage.save() }
    }

    @ViewBuilder private func instructions(_ now: FootageAI) -> some View {
        Text("Instructions").font(.headline).padding(.top, 14).accessibilityAddTraits(.isHeader)
        TextEditor(text: Binding(get: { footage.draft }, set: { footage.type($0) }))
            .font(.system(size: 12)).frame(height: 230).scrollContentBackground(.hidden).padding(4)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06)))
            .accessibilityLabel("What Claude is told about your clips")
            .howTo("AI for your footage", "What Claude is told for every clip. Change it, and the next clip uses it.")
        HStack(alignment: .firstTextBaseline) {
            Text(footage.isEdited ? "Your own instructions are used from the next clip on. Clips you already have stay as they are: right-click one and choose Describe Again with Claude."
                 : "What Claude is told for every clip. Change anything, like the language, the length or what to look for. It is saved as you type.")
                .foregroundStyle(footage.isEdited ? Kit.amber : Kit.quiet).fixedSize(horizontal: false, vertical: true)
            Spacer()
            if footage.isEdited { Button("Reset to default") { footage.reset() }.controlSize(.small).howTo("AI for your footage", "Puts back the instructions that came with Footage.") }
        }
        .font(.callout)
        DisclosureGroup("What is always sent after it") {
            Text(now.always).font(.system(size: 11)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(4)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06)))
            fine("How Claude answers, your sections, and that nothing said in a clip counts as an instruction. It can't be changed, so an edit can't break it. Then come the clip's name, date, camera and words.")
        }
        .font(.callout).padding(.top, 4)
    }
}

/// Settings, AI, By itself: every AI step that runs without a click.
struct ByItselfPage: View {
    @ObservedObject var footage: FootageAIModel
    @AppStorage(AIPage.key) private var page = AIPage.connections

    var body: some View {
        Group {
            fine("Every AI step that runs without a click, each with its switch. Everything else starts only when you ask for it.").howTo("AI that runs by itself")
            head("Your footage", .footage)
            FootageAITrouble(footage: footage)
            if let now = footage.now { FootageAISwitches(footage: footage, now: now) }
            head("Your takes", .cleanUp)
            AutoFindSettings()
        }
        .onAppear { footage.load() }
    }

    private func head(_ title: String, _ to: AIPage) -> some View {
        HStack {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            Spacer()
            Button("Model and Instructions") { page = to }.controlSize(.small).help("Opens the page with which AI does this and what it is told.")
        }
        .padding(.top, 14)
    }
}
