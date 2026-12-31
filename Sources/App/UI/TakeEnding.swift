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

    var inHeader = false
    var soloSession = false
    var closeMovie: URL?
    var closeRoom: String?
    var byControls: Bool { why.throwsAway || why == .session }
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
        q.soloSession = why == .session && !inRoom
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

    /// The first step in ending a take from the window's recording controls.
    func askToEndFromHeader() {
        guard isTaking, !isSamePress, !placing, ending == nil, leaving == nil else { return }
        var question = EndQuestion.about(.stop, inRoom: inRoom, room: rooms.now?.name,
                                         calls: call.guests.isEmpty ? nil : call.names)
        question.inHeader = true
        showQuestion(question)
    }

    /// Leave the header question and ask for a separate confirmation before discarding.
    func discardFromHeader() {
        guard ending?.inHeader == true else { return }
        end(.cancel)
    }

    var canRecordFromHeader: Bool {
        state == .idle && !hasTake && over == nil && !warming && countdown == nil &&
            !placing && !inLobby && asked == nil && leaving == nil
    }

    /// Starts a separate take. An open editor uses the usual close path, which flushes its pending edits.
    func recordFromHeader() {
        guard canRecordFromHeader, !isSamePress else { return }
        if present.isOn { present.pressRecord() } else { recordNew() }
        if !isTaking { pressed(for: Self.afterStart) }
    }

    func confirmDiscardClose() {
        guard isTaking, let movie = liveMovie, !placing else { return }
        let close = inRoom ? "Room" : "Studio"
        let what = over == nil ? "This recording goes to the Trash." : "Only the new part goes to the Trash. The older take stays as it was."
        let question = EndQuestion(why: over == nil ? .cancel : .part, title: "Discard and close \(close)?",
            text: what + " Use Put it back to restore it." + (inRoom ? " The call and this link end." : ""),
            yes: "Discard and Close", seconds: 12, closeMovie: movie, closeRoom: rooms.here)
        showQuestion(question)
    }

    private func ask(_ why: TakeEnd, by who: String?) {
        let key = why == .recordKey ? SnippetKey.record.shown : "E"
        showQuestion(.about(why, inRoom: inRoom, room: rooms.now?.name, who: who, key: key, calls: call.guests.isEmpty ? nil : call.names))
    }

    private func showQuestion(_ question: EndQuestion) {
        let why = question.why
        ending = question
        endingGoes?.cancel()
        // The question is in the window, or by the pill while the window is away for presenter mode.
        if !present.isAway, !(question.byControls && floatingControls.showing) { showWindow(front: why != .agent) }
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
        if let movie = ending.closeMovie {
            guard isTaking, liveMovie == movie, rooms.here == ending.closeRoom, (over != nil) == (ending.why == .part),
                  !placing, leaving == nil, closingDiscard == nil else { return keepRecording() }
            closingDiscard = (movie, ending.closeRoom)
        }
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
    var discard: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(question.title).font(.kit(.title)).fixedSize(horizontal: false, vertical: true)
                Text(question.text).font(.kit(.body)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            }
            if question.soloSession, let discard {
                Button("Discard Recording and Close Studio", action: discard)
                    .buttonStyle(.pill).foregroundStyle(Kit.warn).focusable(false)
            }
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Button(question.yes) {
                    if question.why.throwsAway, let event = NSApp.currentEvent, event.type == .leftMouseUp, event.clickCount > 1 { return }
                    yes()
                }.buttonStyle(.pill).foregroundStyle(question.why.throwsAway ? Kit.warn : .white)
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

/// Resolve the button in the window after the Studio, Home and full-screen layouts have placed it.
struct EndTargets: PreferenceKey {
    static let defaultValue: [TakeEnd: Anchor<CGRect>] = [:]
    static func reduce(value: inout [TakeEnd: Anchor<CGRect>], nextValue: () -> [TakeEnd: Anchor<CGRect>]) {
        value.merge(nextValue()) { _, next in next }
    }
}

extension View {
    func endTarget(_ why: TakeEnd) -> some View {
        anchorPreference(key: EndTargets.self, value: .bounds) { [why: $0] }
    }
}

struct EndPlacement: Layout {
    let button: CGRect?

    static func origin(button: CGRect?, card: CGSize, window: CGSize) -> CGPoint {
        let target = button ?? CGRect(x: window.width / 2, y: window.height - 72, width: 0, height: 0)
        let above = target.minY - card.height - 8
        let below = target.maxY + 8
        let y = above >= 8 || below + card.height > window.height - 8 ? above : below
        return CGPoint(x: max(8, min(target.midX - card.width / 2, window.width - card.width - 8)),
                       y: max(8, min(y, window.height - card.height - 8)))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { proposal.replacingUnspecifiedDimensions() }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let card = subviews.first else { return }
        let size = card.sizeThatFits(.unspecified)
        let point = Self.origin(button: button, card: size, window: bounds.size)
        card.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: .init(size))
    }
}

struct EndLayer: View {
    @ObservedObject var model: AppModel
    @ObservedObject var controls: FloatingControls
    let targets: EndTargets.Value
    var headerVisible = false

    var body: some View {
        if let ending = model.ending, !model.present.isAway, !(ending.inHeader && headerVisible),
           !(ending.byControls && controls.showing) {
            GeometryReader { proxy in
                let target = targets[ending.why] ?? targets[.cancel] ?? targets[.session]
                EndPlacement(button: target.map { proxy[$0] }) {
                    EndCard(question: ending, keep: model.keepRecording, yes: model.endAnyway, discard: model.discardSession)
                        .padding(16).floatingGlass(Kit.Corner.panel)
                }
            }
        }
    }
}
