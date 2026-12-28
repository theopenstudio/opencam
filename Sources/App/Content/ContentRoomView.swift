import Ideas
import SwiftUI

/// One of the rooms in here, for whatever shows the app's rooms. `go` opens another one, `toRecord` the room with the camera, `toTake` a take.
struct ContentRoomView: View {
    let model: AppModel, room: ContentRoom
    let go: (ContentRoom) -> Void
    let toRecord: () -> Void, toTake: (TakeItem) -> Void

    var body: some View {
        let actions = ContentActions(go: go, say: { model.show($0) }, openTake: toTake, record: { if model.read($0) { toRecord() } }, write: { model.writeScript(for: $0) },
                                     again: { model.roughTake($0, lens: $1) }, rough: model.rough,
                                     trashed: { model.offerBack($0, $1) })
        switch room {
        case .home: HomeView(content: model.content, library: model.library, actions: actions, model: model)
        case .ideas: IdeasView(content: model.content, library: model.library, actions: actions)
        case .skills: SkillsView(content: model.content, actions: actions)
        case .styles: StylesView(content: model.content, actions: actions)
        }
    }
}

extension AppModel {
    func offerBack(_ idea: Idea, _ went: TakeLibrary.Moved) {
        let said = "\u{201C}\(idea.title)\u{201D} is in the Trash."
        // Without knowing where it is, there is nothing to put back from here.
        guard went.from != went.to else { return show("Moved to the Trash") }
        offerBack(Trashed(message: said, moved: [went], help: "Edit or delete an idea"))
    }

    /// Puts an idea's script in the script panel. false: a take is running, or the open edit can't be saved.
    func read(_ idea: Idea) -> Bool {
        guard state == .idle else { show("Stop the take first"); return false }
        guard endScriptEdit(keep: true) else { return false }
        prompter.load(content.script(for: idea))
        if prompter.layout == .hidden { prompter.layout = .side }
        // Recorded from a card: it goes where the rough take it came from is.
        if let rough = idea.plan?.rough, let project = library.takes.first(where: { $0.name == rough })?.project { library.current = project }
        return true
    }

    /// Generate Script, with the idea already in it.
    func writeScript(for idea: Idea) {
        guard state == .idle, scriptMaker.working == nil else { return generateScript() }
        scriptMaker.about = content.about(idea)
        generateScript()
    }
}
