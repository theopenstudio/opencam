import AVFoundation
import Render
import SwiftUI

/// Which takes Home shows, and what gives way to what. Only sums, so tests can ask.
enum HomeTakes {
    /// Today's takes that nothing has been done with yet, newest first.
    static func waiting(_ takes: [TakeItem], now: Date, calendar: Calendar = .current) -> [TakeItem] {
        takes.filter { $0.partOf == nil && $0.cuts == 0 && $0.editedAt == nil && $0.progress.postedAt == nil && !$0.imported && calendar.isDate($0.date, inSameDayAs: now) }
            .sorted { $0.date > $1.date }
    }

    /// The takes that were edited, the last edit first.
    static func edited(_ takes: [TakeItem]) -> [TakeItem] {
        takes.filter { $0.partOf == nil && $0.editedAt != nil }.sorted { ($0.editedAt ?? .distantPast) > ($1.editedAt ?? .distantPast) }
    }

    /// What Home shows: `takes` for the big cards, and `row` for the low line under the picture.
    /// The last one or two edited come first. With none edited: today's takes that wait, or the newest there are.
    static func pick(_ takes: [TakeItem], now: Date, calendar: Calendar = .current) -> (title: String, takes: [TakeItem], row: [TakeItem], edited: Bool) {
        let newest = takes.filter { $0.partOf == nil }.sorted { $0.date > $1.date }
        let last = Array(edited(takes).prefix(2))
        if !last.isEmpty { return ("Last edited", last + newest.filter { take in !last.contains { $0.id == take.id } }, last, true) }
        let today = waiting(takes, now: now, calendar: calendar)
        if !today.isEmpty { return ("Waiting to be cut", today, today, false) }
        return ("Latest takes", newest, newest, false)
    }

    /// How many sit side by side and can still be read.
    static func count(width: Double) -> Int { width >= 900 ? 3 : width >= 380 ? 2 : 1 }

    /// The camera's picture is on Home while there is something to see in it, and when there are no takes to show instead.
    static func showsPicture(cameraOn: Bool, screen: Bool, panel: Bool, call: Bool, takes: Bool) -> Bool {
        cameraOn || screen || panel || call || !takes
    }

    /// The line under the greeting says what the row of takes under the picture already shows. Not when the row has the edited ones.
    static func hidesLine(picture: Bool, edited: Bool = false, needsYou: Int, toReview: Int, uncutToday: Int) -> Bool {
        picture && !edited && needsYou == 0 && toReview == 0 && uncutToday > 0
    }

    static func about(_ take: TakeItem, now: Date) -> String { "\(clockText(take.length)), \(Home.day(take.date, now: now))" }

    static func verb(_ take: TakeItem) -> String { take.cuts > 0 || take.editedAt != nil ? "Open" : "Cut" }
}

/// A take's picture, large enough for a card. The library's own is made for small tiles.
enum HomeStills {
    private static let kept: NSCache<NSString, NSImage> = { let c = NSCache<NSString, NSImage>(); c.countLimit = 12; return c }()

    private static func key(_ take: TakeItem) -> NSString { "\(take.movie.path)|\(take.length)" as NSString }

    static func kept(_ take: TakeItem) -> NSImage? { kept.object(forKey: key(take)) }

    static func forget() { kept.removeAllObjects() }

    /// Read off the main thread, and given up when the card goes.
    @MainActor static func load(_ take: TakeItem) async -> NSImage? {
        if let image = kept(take) { return image }
        let movie = take.movie, at = min(1, take.length / 2)
        let work = Task.detached(priority: .userInitiated) { () -> CGImage? in
            let maker = AVAssetImageGenerator(asset: AVURLAsset(url: movie))
            maker.appliesPreferredTrackTransform = true
            maker.maximumSize = CGSize(width: 1600, height: 1600)
            maker.requestedTimeToleranceBefore = .positiveInfinity
            maker.requestedTimeToleranceAfter = .positiveInfinity
            guard let read = try? await maker.image(at: CMTime(seconds: at, preferredTimescale: 600)) else { return nil }
            return KeyCovers.covered(read.image, movie: movie, at: [at, read.actualTime.seconds])
        }
        guard let found = await withTaskCancellationHandler(operation: { await work.value }, onCancel: { work.cancel() }) else { return nil }
        let image = NSImage(cgImage: found, size: .zero)
        kept.setObject(image, forKey: key(take))
        return image
    }
}
