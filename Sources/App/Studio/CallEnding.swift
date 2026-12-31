import AppKit
import SwiftUI

/// Quitting while in a room. A take that is recording is stopped and closed first. Leaving it any other way is in RoomActions.
extension AppModel {
    /// Quitting with a call on: it is ended first, the same way, and the window says what it waits for. false: there is nothing to wait for.
    func holdQuit() -> Bool {
        guard !callClosed, call.isOn || closingCall else { return false }
        guard !closingCall else { return true }
        // With a take running it was asked about already, call and all.
        if call.phase == .on, !quitsAnyway, !call.guests.isEmpty {
            let alert = NSAlert()
            alert.messageText = "You are in a call with \(call.names)"
            alert.informativeText = "Quitting ends the call. The room stays open for next time."
            alert.addButton(withTitle: "Stay")
            alert.addButton(withTitle: "End the Call and Quit")
            if alert.runModal() == .alertFirstButtonReturn { return true }
        }
        closingCall = true
        window?.makeKeyAndOrderFront(nil)
        Task {
            await closeCall()
            callClosed = true
            NSApp.terminate(nil)
        }
        return true
    }

    /// Stops the take, ends the call and waits for what is still on its way, or until the person won't wait.
    func closeCall() async {
        leaving = nil
        end(.answered)
        await wait(10) { !mustFinish }
        rooms.leave()
        call.end()
        await wait { !call.isOn || quitNow }
        call.leave()
        var settled = false
        Task { await call.settled(); settled = true }
        // The server is told in a second or two, also when the person won't wait for more.
        await wait(quitNow ? 3 : 30) { settled || quitNow && !call.closingRoom }
    }

    private func wait(_ most: Double = .infinity, until: () -> Bool) async {
        let start = ProcessInfo.processInfo.systemUptime
        while !until(), ProcessInfo.processInfo.systemUptime - start < most { try? await Task.sleep(for: .seconds(0.1)) }
    }

    /// Asks in the main window. The safe answer is the one Return gives.
    func askInWindow(_ title: String, _ text: String, _ no: String, _ yes: String, _ go: @escaping () -> Void) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: no)
        alert.addButton(withTitle: yes)
        showWindow(front: false)
        guard let window, window.isVisible, window.attachedSheet == nil else {
            if alert.runModal() == .alertSecondButtonReturn { go() }
            return
        }
        alert.beginSheetModal(for: window) { if $0 == .alertSecondButtonReturn { go() } }
    }

    static func question(_ title: String, _ text: String, _ answers: [String]) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        for one in answers { alert.addButton(withTitle: one) }
        if answers.last == "Discard Recording and Close Room" {
            alert.buttons.last?.hasDestructiveAction = true
            // Esc cancels the sheet. Never bind it to Discard.
        } else { alert.buttons.last?.keyEquivalent = "\u{1b}" }
        return alert
    }

    /// The same with more answers. The first is the one Return gives, the last the one Esc gives. `go` gets which one.
    func askInWindow(_ title: String, _ text: String, _ answers: [String], _ go: @escaping (Int) -> Void) {
        // A test answers for itself. Never a question on the screen from one.
        guard NSClassFromString("XCTestCase") == nil else { return }
        let alert = Self.question(title, text, answers)
        showWindow(front: false)
        let answer = { (response: NSApplication.ModalResponse) in go(response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue) }
        guard let window, window.isVisible, window.attachedSheet == nil else { return answer(alert.runModal()) }
        alert.beginSheetModal(for: window, completionHandler: answer)
    }
}

/// While OpenCam waits to quit: what it waits for, and a way to not wait.
struct ClosingCall: View {
    @ObservedObject var model: AppModel
    @ObservedObject var call: CallModel

    private var left: Int { call.left.values.reduce(0, +) }

    var body: some View {
        VStack(spacing: 14) {
            ProgressView().controlSize(.small)
            Text(left > 0 ? "Getting the rest of your guest's recording" : model.mustFinish ? "Saving your recording" : "Ending the call").font(.kit(.title))
            Text(left > 0 ? "\(CallModel.megabytes(left)) left. OpenCam quits when it is here." : "OpenCam quits in a moment.").font(.kit(.small)).foregroundStyle(.quiet).monospacedDigit()
            if left > 0 {
                Button("Quit Now") { model.quitNow = true }.buttonStyle(.pill).focusable(false)
                Text("What isn't here yet won't be in your take.").font(.kit(.small)).foregroundStyle(.quiet)
            }
        }
        .multilineTextAlignment(.center).foregroundStyle(.white)
        .padding(28).frame(width: 340).glass()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black.opacity(0.6)).contentShape(Rectangle())
    }
}
