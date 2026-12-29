import XCTest
@testable import Capture

final class HideListTests: XCTestCase {
    private let running = [HidePlan.App(pid: 1, id: "com.apple.Notes"), .init(pid: 2, id: "com.1password.1password"), .init(pid: 3, id: "com.1password.1password.helper"), .init(pid: 9, id: "local.recorder")]
    private let open = [HidePlan.Window(id: 10, pid: 1), .init(id: 11, pid: 1), .init(id: 20, pid: 2), .init(id: 90, pid: 9), .init(id: 91, pid: 9)]

    func testAnAppIsHiddenWithItsHelpersAndNothingElse() {
        let list = HideList(apps: ["com.1Password.1password"])
        XCTAssertTrue(list.hides(app: "com.1password.1password.helper"))
        XCTAssertFalse(list.hides(app: "com.1password.1password7"))
        XCTAssertFalse(list.hides(app: nil))
        XCTAssertEqual(list.plan(apps: running, windows: open), HidePlan(apps: [2, 3], exceptions: []))
    }

    func testAHiddenWindowIsAnExceptionOnlyWhenItsAppShows() {
        XCTAssertEqual(HideList(windows: [10]).plan(apps: running, windows: open), HidePlan(apps: [], exceptions: [10]))
        // As an exception, macOS would show it.
        XCTAssertEqual(HideList(apps: ["com.apple.Notes"], windows: [10]).plan(apps: running, windows: open), HidePlan(apps: [1], exceptions: []))
    }

    func testOpenCamStaysOutAndOnlyKeepsWhatItIsTold() {
        XCTAssertEqual(HideList().plan(apps: running, windows: open, own: 9), HidePlan(apps: [9], exceptions: []))
        XCTAssertEqual(HideList(windows: [10]).plan(apps: running, windows: open, own: 9, kept: [90]), HidePlan(apps: [9], exceptions: [10, 90]))
    }

    func testAWindowThatIsClosedIsLeftAway() {
        XCTAssertEqual(HideList(windows: [77]).plan(apps: running, windows: open).exceptions, [])
    }

    func testTheBoardTellsOnlyWhatMatters() {
        let board = HideBoard()
        var heard: [HideBoard.News] = []
        var token: HideBoard.Token? = board.watch { heard.append($0) }
        board.list = HideList(apps: ["com.apple.Notes"])
        board.list = HideList(apps: ["com.apple.Notes"])
        board.opened(5, app: "com.apple.Safari")
        board.opened(6, app: "com.apple.Notes")
        XCTAssertEqual(heard, [.list(moreApps: true), .opened(6)])
        token = nil
        board.list = HideList()
        XCTAssertEqual(heard.count, 2)
        _ = token
    }
}
