import AppKit
import SwiftUI

// The one way a recording ends. Only the person ends it, on purpose. Everything that wants to end a take comes here with its reason,
// and `TakeEnd.rule` says whether that ends it, asks first, or never does. The table of every reason is in docs/features/recording/basics.md.
// `endNow`, `throwAwayNow` and `dropPartNow` are for this file only: `TakeEndingTests` reads the sources and fails on any other caller.

/// Why a take would end.
enum TakeEnd: String, CaseIterable {
    /// The Stop button. In a room it is End.
    case stop
    case session
    /// Stop in the Take menu, the menu bar and the Dock, and Cmd .
    case menu
    /// Stop and save, on a warning.
    case warning
    /// The Edit now button.
    case editButton
    /// The trash, and Cmd Delete.
    case cancel
    /// Restart, and Cmd R.
    case restart
    /// Cancel and Esc, for a part that is being recorded into an older take.
    case part
    /// The key that also starts a recording, from any app.
    case recordKey
    /// E.
    case editKey
    /// Quitting, logging out, and restarting for an update.
    case quit
    /// A program connected through the agent tools.
    case agent
    /// Stop and Save was picked in the question about leaving, closing or deleting the room.
    case answered
    /// The lid was closed. Nothing records while a Mac sleeps, so the take is saved first.
    case sleep
    /// The disk is almost full. Going on would lose the take.
    case fullDisk

    enum Rule: Equatable {
        /// It ends and is saved.
        case now
        /// The recording goes on while it asks.
        case ask
        /// It asks, and the same key again is a yes.
        case askAgain
        /// It only pauses, or goes on.
        case pause
    }

    /// In a room nothing ends a recording with one click or one key.
    func rule(inRoom: Bool) -> Rule {
        switch self {
        case .stop, .menu, .warning, .editButton: inRoom ? .ask : .now
        case .session, .cancel, .restart, .part, .quit, .agent: .ask
        case .recordKey: inRoom ? .pause : .askAgain
        case .editKey: inRoom ? .ask : .askAgain
        case .answered, .sleep, .fullDisk: .now
        }
    }

    /// Where a second click or press lands right after the first one started the recording. That one is not meant.
    var canBeTheSamePress: Bool { [.session, .stop, .menu, .editButton, .recordKey, .editKey].contains(self) }

    /// The recording goes to the Trash.
    var throwsAway: Bool { [.cancel, .restart, .part].contains(self) }
}

/// The question, while it is on screen.
struct EndQuestion: Equatable {
    let why: TakeEnd
    let title: String
    var text: String
    let yes: String
    /// What to press again to say yes. nil: only the button does.
    var again: String?
    /// Goes away by itself after this long, and the recording goes on.
    var seconds: Double?

    static let keep = "Keep Recording"

    static func about(_ why: TakeEnd, inRoom: Bool, room: String? = nil, who: String? = nil, key: String = "", calls: String? = nil) -> EndQuestion {
        let back = "It goes to the Trash, and you can put it back."
        let again = why.rule(inRoom: inRoom) == .askAgain
        var q: EndQuestion
        switch why {
        case .cancel: q = .init(why: why, title: "Throw this recording away?", text: back, yes: "Throw Away")
        case .restart: q = .init(why: why, title: "Throw this recording away and start over?", text: back, yes: "Start Over")
        case .part: q = .init(why: why, title: "Throw this recording away?", text: "The new part goes to the Trash. The older take stays as it was.", yes: "Throw Away")
        case .quit:
            q = .init(why: why, title: "Quit and end this recording?", text: "It is saved first." + (calls.map { " The call ends for \($0)." } ?? ""), yes: "Stop, Save and Quit")
        case .session:
            q = .init(why: why, title: "End this session?", text: inRoom ? "Save this recording and stay in the room. Leave Room is separate." : "Save this recording and return to OpenCam.", yes: "End and Save")
        case .agent:
            q = .init(why: why, title: "\(who ?? "A program") wants to end this recording", text: "Only you can end it. It is saved.", yes: "Stop and Save")
        case .editButton, .editKey:
            q = .init(why: why, title: "Stop and edit this recording?", text: "It is saved and opens in the editor.", yes: "Stop and Edit")
        default:
            q = inRoom ? .init(why: why, title: "End this recording?", text: "It is saved. You stay in \(room ?? "the room")\(calls.map { " with \($0)" } ?? "").", yes: "End and Save")
                : .init(why: why, title: "Stop this recording?", text: "It is saved.", yes: "Stop and Save")
        }
        if again {
            q.again = key
            q.text += " Press \(key) again for yes."
        }
        // It goes by itself, and the recording goes on. Only quitting waits for an answer.
        if why != .quit { q.seconds = again ? 6 : why == .agent ? 20 : 12 }
        return q
    }
}

extension AppModel {
    /// You are in a room, on whichever page you look.
    var inRoom: Bool { rooms.here != nil }

    /// The gate. Whatever wants to end the take that runs says why.
    func end(_ why: TakeEnd, by who: String? = nil) {
        guard isTaking else { return }
        let why = over != nil && why == .cancel ? .part : why
        // A part for an older take is not started over.
        if over != nil, why == .restart { return }
        if why.canBeTheSamePress, isSamePress { return }
        switch why.rule(inRoom: inRoom) {
        case .now: carryOut(why)
        case .pause: roll()
        case .askAgain where ending?.why == why: carryOut(why)
        case .ask, .askAgain: ask(why, by: who)
        }
    }

    private func ask(_ why: TakeEnd, by who: String?) {
        let key = why == .recordKey ? SnippetKey.record.shown : "E"
        ending = .about(why, inRoom: inRoom, room: rooms.now?.name, who: who, key: key, calls: call.guests.isEmpty ? nil : call.names)
        endingGoes?.cancel()
        // The question is in the window, or by the pill while the window is away for presenter mode.
        if !present.isAway, !(why == .session && floatingControls.showing) { showWindow(front: why != .agent) }
        // A key that bounces is not a yes.
        if why.rule(inRoom: inRoom) == .askAgain { pressed(for: Self.shortly) }
        guard let seconds = ending?.seconds else { return }
        endingGoes = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds * (self?.endingPace ?? 1)))
            if !Task.isCancelled { self?.keepRecording() }
        }
    }

    /// The answer that Return and Esc give, and no answer at all: the recording simply goes on.
    func keepRecording() {
        endingGoes?.cancel()
        endingGoes = nil
        if ending != nil { ending = nil }
    }

    /// The other button.
    func endAnyway() {
        guard let ending else { return }
        carryOut(ending.why)
    }

    private func carryOut(_ why: TakeEnd) {
        keepRecording()
        switch why {
        case .cancel: throwAwayNow()
        case .restart: throwAwayNow(startOver: true)
        case .part: dropPartNow()
        case .editButton, .editKey: endNow(edit: true)
        case .quit:
            quitsAnyway = true
            quit()
        default: endNow()
        }
    }

    /// Quitting while a take runs: asks, and quits again after a yes. true: OpenCam stays for now.
    func holdForTake() -> Bool {
        guard isTaking, !quitsAnyway else { return false }
        end(.quit)
        return true
    }

    // MARK: For the gate only

    /// Ends the take and saves it. `edit`: and opens it, where Continue recording carries on from there.
    func endNow(edit: Bool = false) {
        guard isTaking else { return }
        keepRecording()
        if edit { editAfter = true }
        keepTakeNote()
        if pausedHere { clock.place.live() }
        endPlayback()
        engine.stop()
    }

    /// Ends the take and puts it in the Trash. Starting over records a new one right away.
    func throwAwayNow(startOver: Bool = false) {
        guard isTaking else { return }
        if over != nil { return startOver ? () : dropPartNow() }
        throwAway = true
        recordAfter = startOver
        endNow()
    }

    /// Back to the older take as it was. What was recorded for it so far goes to the Trash.
    func dropPartNow() {
        guard over != nil, !placing, isTaking else { return }
        dropOver = true
        throwAway = true
        endNow()
    }

    // MARK: One press is one press

    /// Record, Pause and Stop are in the same place and on the same key. So what is pressed right after a recording began is the same,
    /// impatient press: it neither ends nor pauses it. In seconds, after a start and after a pause or a stop.
    static let afterStart = 1.0, shortly = 0.35

    /// From now on, presses are the same press for this long.
    func pressed(for seconds: Double) {
        let until = Date().addingTimeInterval(seconds * clickGrace)
        if until > samePressUntil { samePressUntil = until }
    }

    var isSamePress: Bool { Date() < samePressUntil }

    /// Pause and Continue, as a person presses them. Never right after a start.
    func pressPause() {
        guard !isSamePress else { return }
        keepRecording()
        togglePause()
        pressed(for: Self.shortly)
    }

    /// Record, as a person presses it.
    func pressRecord() {
        guard !isSamePress else { return }
        record()
        // The camera can take some seconds to come. A second click must not take the start back.
        if !isTaking { pressed(for: Self.afterStart) }
    }

    // MARK: The one big button

    /// Record, then Pause, then Continue: the same button and key everywhere in a room. It never ends a recording.
    func roll() {
        if isTaking { pressPause() } else if present.isOn { present.pressRecord() } else { pressRecord() }
    }

    /// The key for record, from any app. In a room it starts, pauses and goes on. By yourself it starts, and asks before it stops.
    func recordKey() {
        if inRoom { roll() } else if isTaking { end(.recordKey) } else { pressRecord() }
    }
}

/// The question over the window. The recording goes on under it, and so do the sound and the clock.
struct EndCard: View {
    let question: EndQuestion
    let keep: () -> Void, yes: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(question.title).font(.kit(.title)).fixedSize(horizontal: false, vertical: true)
                Text(question.text).font(.kit(.body)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Button(question.yes, action: yes).buttonStyle(.pill).foregroundStyle(question.why.throwsAway ? Kit.warn : .white)
                Button(EndQuestion.keep, action: keep).buttonStyle(.pillMain).help("The recording goes on. Or press Return or Esc.")
            }
            .focusable(false)
        }
        .foregroundStyle(.white)
        .frame(width: 300)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(question.title)
    }
}

/// In the main window: small, near the top, and nothing under it is blocked.
struct EndLayer: View {
    @ObservedObject var model: AppModel

    @ObservedObject private var controls: FloatingControls

    init(model: AppModel) {
        self.model = model
        controls = model.floatingControls
    }

    var body: some View {
        if let ending = model.ending, !model.present.isAway, !(ending.why == .session && controls.showing) {
            EndCard(question: ending, keep: model.keepRecording, yes: model.endAnyway)
                .padding(16).floatingGlass(Kit.Corner.panel)
                .padding(.top, 64)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }
}
