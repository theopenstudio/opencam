import Foundation

/// Folders for programs a test makes and runs.
///
/// macOS checks a new program while it runs, and sometimes only after it has ended. When the file is gone by then, its checker
/// (`syspolicyd`) can crash, and what waits for it stands still, the screen too (ARI-1323). So a test never removes a program it ran:
/// the folder stays, and one that is over an hour old goes when a new one is made.
enum RanPrograms {
    static let all = FileManager.default.temporaryDirectory.appendingPathComponent("opencam-ran-programs").resolvingSymlinksInPath()

    static func folder(in all: URL = all, now: Date = Date()) throws -> URL {
        let fm = FileManager.default, new = all.appendingPathComponent(UUID().uuidString)
        for old in (try? fm.contentsOfDirectory(at: all, includingPropertiesForKeys: [.creationDateKey])) ?? [] {
            guard let made = try? old.resourceValues(forKeys: [.creationDateKey]).creationDate, now.timeIntervalSince(made) > 3600 else { continue }
            try? fm.removeItem(at: old)
        }
        try fm.createDirectory(at: new, withIntermediateDirectories: true)
        return new
    }
}
