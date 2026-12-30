import AppKit
import Call

// The chat while you present is the floating one (`FloatingChat`), over your monitors. Here is what presenter mode has of it: the pill's button, and what the pill says.

extension PresentModel {
    var chatUp: Bool { isOn && app.floating.isUp }

    /// What waits for you while the chat is put away. The small one counts itself.
    var chatNew: Int { isOn && app.floating.form == .away ? app.floating.new : 0 }

    func showChat(_ on: Bool) {
        guard isOn, inStream() else { return }
        // What it would say is in front of you.
        if on { forgetMessage() }
        if on { app.floating.open() } else { app.floating.minimize() }
        windows.sync()
    }

    /// A line was written. With nothing of the chat to read, what a guest wrote is said by the pill for a moment.
    func chatChanged() {
        if let last = app.call.chat.lines.last, last.id != seenLine {
            seenLine = last.id
            if let from = last.from, app.call.chat.said, inStream(), !chatUp { say(.message(from: from, name: last.name, text: last.text)) }
        }
        windows.sync()
    }
}
