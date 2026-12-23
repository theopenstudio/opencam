import Capture
import Foundation

if CommandLine.arguments.contains("--selftest"), CommandLine.arguments.contains("layouts") {
    LayoutCheck.run(CommandLine.arguments)
} else if CommandLine.arguments.contains("--selftest") {
    SelfTest.run(CommandLine.arguments)
} else if CommandLine.arguments.contains("--room-check") {
    RoomCheck.run(CommandLine.arguments)
} else if Updater.takesNewName() {
    // It opens again under its new name.
} else if OnlyOne.isOpen() {
    // The one that is open came to the front.
} else {
    RecorderApp.main()
}
