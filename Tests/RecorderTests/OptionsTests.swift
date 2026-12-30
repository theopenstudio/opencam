import Foundation
import XCTest
@testable import Recorder

/// The program never opens the app for something it doesn't understand.
final class OptionsTests: XCTestCase {
    func testAnUnknownOptionIsRefused() throws {
        for odd in ["--help", "--version", "--selftests", "--"] {
            let line = try XCTUnwrap(Options.refusal(["Recorder", odd]), odd)
            XCTAssertTrue(line.contains("--selftest synthetic") && !line.contains("\n"), line)
        }
        XCTAssertNotNil(Options.refusal(["Recorder", "--carry-over"]), "Without what comes after it")
        XCTAssertNotNil(Options.refusal(["Recorder", "-NSQuitAlwaysKeepsWindows", "NO", "--help"]))
    }

    func testOpeningTheAppIsLeftAlone() {
        XCTAssertNil(Options.refusal(["/Applications/OpenCam.app/Contents/MacOS/Recorder"]))
        XCTAssertNil(Options.refusal(["Recorder", "-NSDocumentRevisionsDebugMode", "YES"]))
        XCTAssertNil(Options.refusal(["Recorder", "-psn_0_12345"]))
        XCTAssertNil(Options.refusal([]))
    }

    /// Every option `main.swift` runs is known here, and the refusal comes before anything that opens the app.
    func testMainAsksBeforeItOpens() throws {
        let main = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Sources/App/main.swift"), encoding: .utf8)
        for one in Options.known { XCTAssertTrue(main.contains("\"\(one)\""), one) }
        let asks = try XCTUnwrap(main.range(of: "Options.refusal"))
        for opens in ["Updater.takesNewName()", "FirstOpen.decide()", "RecorderApp.main()"] {
            XCTAssertLessThan(asks.lowerBound, try XCTUnwrap(main.range(of: opens)).lowerBound, opens)
        }
    }
}
