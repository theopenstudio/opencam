import Capture
import Document
import Foundation

if CommandLine.arguments.contains("--selftest"), CommandLine.arguments.contains("layouts") {
    LayoutCheck.run(CommandLine.arguments)
} else if CommandLine.arguments.contains("--selftest") {
    SelfTest.run(CommandLine.arguments)
} else if let i = CommandLine.arguments.firstIndex(of: "--carry-over"), CommandLine.arguments.count > i + 1 {
    // `scripts/bundle.sh`, before it replaces an app that may have an add-on inside. Opens no window.
    if CommandLine.arguments.count > i + 2 { AddOns.root = URL(fileURLWithPath: CommandLine.arguments[i + 2]) }
    exit(AddOns.carryOver(from: URL(fileURLWithPath: CommandLine.arguments[i + 1])) ? 0 : 1)
} else if let i = CommandLine.arguments.firstIndex(of: "--cover-keys") {
    // The `footage` tool, before it sends pictures anywhere. Opens no window.
    CoverKeys.run(Array(CommandLine.arguments[(i + 1)...]))
} else if CommandLine.arguments.contains("--room-check") {
    RoomCheck.run(CommandLine.arguments)
} else if let line = Options.refusal(CommandLine.arguments) {
    print(line)
    exit(64)
} else if Updater.takesNewName() {
    // It opens again under its new name.
} else {
    // Before OpenCam writes anything here.
    FirstOpen.decide()
    // Otherwise the one that is open came to the front.
    if !OnlyOne.isOpen() {
        // Before anything looks for an add-on.
        AddOns.tidy()
        AddOns.carryOverAfterUpdate()
        RecorderApp.main()
    }
}
