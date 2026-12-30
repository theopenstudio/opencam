import Foundation

/// What OpenCam's program understands on the command line. Anything else with two dashes is a slip, as `--help` is, and must never open the app.
enum Options {
    static let known: Set<String> = ["--selftest", "--carry-over", "--cover-keys", "--room-check"]

    /// The one line to print instead of opening the app. nil: go on. macOS's own arguments have one dash, such as `-NSDocumentRevisionsDebugMode YES`.
    /// Asked once no known option was run, so one that is not complete is refused too.
    static func refusal(_ arguments: [String]) -> String? {
        guard let odd = arguments.dropFirst().first(where: { $0.hasPrefix("--") }) else { return nil }
        return "\(odd): \(known.contains(odd) ? "something is missing after it" : "no such option"). To check OpenCam without opening it: Recorder --selftest synthetic <folder>"
    }
}
