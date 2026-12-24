import AppKit
import SwiftUI

/// Ending a call from anywhere: the People panel, More, a right-click, leaving the Studio and quitting. A take that is recording is stopped and closed first.
extension AppModel {
    /// Ends the call for everyone. While a take is recording it asks, then stops the take first.
    func endCall() {
        guard call.phase == .on else { return }
        guard state != .idle else { return call.end() }
        guard isTaking else { endCallAfter = true; return }
        confirm("Stop recording and end the call?", "The recording is stopped and saved first. Then the call ends for \(call.names), once the rest of their recording is here.", "Keep Recording", "Stop and End the Call") { [weak self] in
            guard let self else { return }
            guard isTaking else { return call.end() }
            endCallAfter = true
            stop()
        }
    }

    /// Takes one guest out of the call. The others stay.
    func removeGuest(_ id: String) {
        let name = call.name(of: id)
        confirm("Remove \(name)?", "They leave the call now, and their link stops working. What they recorded still comes to this Mac.", "Cancel", "Remove \(name)") { [weak self] in self?.call.remove(id) }
    }

    /// Going to another room ends the call. `go` is what the person wanted.
    func leaveStudio(_ go: @escaping () -> Void) {
        confirm("End the call and leave the Studio?", call.guests.isEmpty ? "The link you copied stops working." : "The call ends for \(call.names). The rest of their recording still comes to this Mac.", "Stay", "End the Call") { [weak self] in
            self?.call.end()
            go()
        }
    }

    /// Quitting with a call on: it is ended first, the same way, and the window says what it waits for. false: there is nothing to wait for.
    func holdQuit() -> Bool {
        guard !callClosed, call.isOn || closingCall else { return false }
        guard !closingCall else { return true }
        if call.phase == .on, isTaking || !call.guests.isEmpty {
            let alert = NSAlert()
            alert.messageText = call.guests.isEmpty ? "You are recording in the Studio" : "You are in a call with \(call.names)"
            alert.informativeText = isTaking ? "Quitting stops the recording, saves it, and ends the call." : "Quitting ends the call."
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
        endCallAfter = false
        if isTaking { stop() }
        await wait(10) { !mustFinish }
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
        guard let window, window.isVisible, window.attachedSheet == nil else {
            if alert.runModal() == .alertSecondButtonReturn { go() }
            return
        }
        alert.beginSheetModal(for: window) { if $0 == .alertSecondButtonReturn { go() } }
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
