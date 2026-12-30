import Agents
import Document
import Foundation
import Ideas
import Interop
import Jobs

// Started by an AI program on this Mac. Reads a message per line, and answers on a line. It ends when that program does.
setvbuf(stdout, nil, _IOLBF, 0)

// Inside the app, or a test copy of it, these are the app's own settings.
let settings = Bundle.main.bundleIdentifier.map { $0 == "local.recorder" || $0.hasPrefix("local.recorder.") } == true ? UserDefaults.standard : UserDefaults(suiteName: "local.recorder") ?? .standard

func root() -> URL {
    if let test = ProcessInfo.processInfo.environment["FREE_THE_CAM_RECORDINGS"] { return URL(fileURLWithPath: test) }
    return settings.string(forKey: "recordingsFolder").map { URL(fileURLWithPath: $0) } ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Recordings/Recorder")
}

let notes = ProcessInfo.processInfo.environment["FREE_THE_CAM_NOTES"].map { URL(fileURLWithPath: $0) } ?? AgentNote.folder
/// For tests: the three folders, in the order of the stages, with a colon between them.
let testIdeas = ProcessInfo.processInfo.environment["FREE_THE_CAM_IDEAS"].map { IdeaStore(folders: Dictionary(uniqueKeysWithValues: zip(Idea.Stage.allCases, $0.split(separator: ":").map { URL(fileURLWithPath: String($0)) }))) }
let server = AgentServer(library: { AgentLibrary(root: root()) }, folder: notes, mayCut: { settings.object(forKey: "agentsCanCut") as? Bool ?? true }, mayRecord: { settings.bool(forKey: "agentsCanRecord") }, kit: { NoteKit.load(settings) },
                         desk: { JobDesk(store: JobStore(root: root()), isOn: { settings.bool(forKey: "agentsCanWork") }) },
                         ideas: { testIdeas ?? ContentFolders.ideas(settings) }, footage: FootageRoom.searching,
                         host: { Speaker.host(settings) })
while let line = readLine() {
    guard !line.allSatisfy(\.isWhitespace) else { continue }
    if let answer = await server.answer(line) { print(answer) }
}
