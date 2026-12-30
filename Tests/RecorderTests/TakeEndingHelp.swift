@testable import Recorder

/// Tests that are about what happens after a take has ended go past the question. In the app everything goes through `end(_ why:)`,
/// and `TakeEndingTests` checks that.
extension AppModel {
    func stop() { endNow() }
    func cancelTake(startOver: Bool = false) { throwAwayNow(startOver: startOver) }
    func editNow() { endNow(edit: true) }
}
