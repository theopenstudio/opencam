import Foundation
import Render

/// `Recorder --cover-keys <in> <out> [<in> <out> ...]`: the `footage` tool has keys and passwords blacked out of still pictures before it sends them anywhere. Opens no window and touches no settings.
/// Prints `{"covered": n}`. Exit 1: not done, and no `<out>` of this call is left. Exit 2: wrong arguments. Never says what it read.
enum CoverKeys {
    static func run(_ paths: [String]) -> Never {
        func stop(_ why: String, _ code: Int32) -> Never {
            FileHandle.standardError.write(Data((why + "\n").utf8))
            exit(code)
        }
        let usage = "Usage: Recorder --cover-keys <in.png|jpg> <out.png|jpg> [<in> <out> ...]"
        guard !paths.isEmpty, paths.count % 2 == 0, !paths.contains(where: { $0.isEmpty }) else { stop(usage, 2) }
        let pairs = stride(from: 0, to: paths.count, by: 2).map { (from: URL(fileURLWithPath: paths[$0]), to: URL(fileURLWithPath: paths[$0 + 1])) }
        do {
            let covered = try KeyScan.cover(pairs)
            print("{\"covered\": \(covered)}")
            exit(0)
        } catch let no as KeyScan.NotCovered {
            stop(no.why, no.badArguments ? 2 : 1)
        } catch {
            stop("The pictures could not be covered.", 1)
        }
    }
}
