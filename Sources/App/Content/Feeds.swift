import AppKit
import Combine
import Foundation
import Ideas
import Jobs

// What Home, Ideas, Skills and Styles need from the jobs and the library. They know nothing else about either.
// Without one, everything that would need it isn't shown: no empty boxes and no button that does nothing.

/// The jobs there are.
@MainActor protocol JobsFeed: AnyObject {
    /// Sends when anything below is different.
    var changed: AnyPublisher<Void, Never> { get }
    /// It looked at least once. Until then, nothing here means nothing is known.
    var isRead: Bool { get }
    /// Running now, or waiting for an answer. Oldest first.
    var working: [HomeJob] { get }
    /// Finished, and not looked at yet. Newest first.
    var toReview: [HomeResult] { get }
    /// The last jobs that used a skill, newest first. Only what really ran.
    func last(skill: String) -> [PastJob]
    func stop(_ id: String)
    func open(_ id: String)
}

/// Starts jobs.
@MainActor protocol AskStarter: AnyObject {
    /// Why nothing can start now. nil: it can.
    var block: JobEngine.Block? { get }
    /// Throws why it didn't start, in words for the person.
    func start(_ ask: JobAsk) throws
}

/// Answers questions while the person waits.
@MainActor protocol QuickAnswerer: AnyObject {
    /// Why it can't now. It needs Claude Code, and not the switch for background work: the person is there and asked.
    var answerBlock: JobEngine.Block? { get }
    /// One at a time: a new one stops the one before.
    func ask(_ question: String, _ heard: @escaping @MainActor (QuickAsk.Event) -> Void)
    func stopAnswer()
}

/// Where footage is.
@MainActor protocol LibraryFeed: AnyObject {
    var changed: AnyPublisher<Void, Never> { get }
    var isRead: Bool { get }
    /// What was filmed last, newest first, and since when.
    var newest: [HomeClip] { get }
    var since: Date? { get }
    /// How many there are in all. nil: not known.
    var total: Int? { get }
    /// A clip by its id, or a take by its id. nil: it isn't there any more.
    func clip(_ id: String) -> HomeClip?
    /// `at`: the moment to show, in seconds.
    func open(_ id: String, at: Double?)
}

extension LibraryFeed {
    var total: Int? { nil }
    func open(_ id: String) { open(id, at: nil) }
}

/// What the person asks an agent to do.
struct JobAsk: Equatable {
    var sentence: String
    /// nil: Claude picks.
    var skill: Skill?
    var idea: Idea?
    var style: Style?
    /// What the person put in the box.
    var attached: [Attachment] = []
    var codexModel: String?

    /// A question with nothing to work on. It gets an answer on the spot, not a job.
    var isQuick: Bool { skill == nil && idea == nil && style == nil && attached.isEmpty && Home.isQuestion(sentence) }
}

/// A take, a clip or a file for Claude to work with. Pointed to, never copied.
struct Attachment: Identifiable, Equatable {
    enum Kind: Equatable {
        /// Its recording.
        case take(URL)
        /// Its id in the Library.
        case clip(String)
        case file(URL)
    }
    var kind: Kind
    var title: String

    var id: String {
        switch kind {
        case let .take(movie): "take " + movie.path
        case let .clip(id): "clip " + id
        case let .file(url): "file " + url.path
        }
    }
    var icon: String {
        switch kind {
        case .take: "video"
        case .clip: "film"
        case .file: "doc"
        }
    }
}

struct HomeJob: Identifiable, Equatable {
    var id: String
    var title: String
    /// What it's doing now, or what it asks.
    var doing: String?
    /// 0 to 1, if it says.
    var progress: Double?
    /// nil: it isn't working now.
    var started: Date?
    var needsYou = false
    var canStop = true
}

struct HomeResult: Identifiable, Equatable {
    var id: String
    var title: String
    /// What was done, in a sentence.
    var note: String?
    var version: Int?
    var seconds: Double?
    /// A picture or a video.
    var picture: URL?
    /// A frame, when what was made isn't a file.
    var frame: NSImage?

    var isWide: Bool { frame.map { $0.size.width > $0.size.height * 1.1 } ?? false }
}

struct PastJob: Identifiable, Equatable {
    var id: String
    var title: String
    var date: Date
}

struct HomeClip: Identifiable, Equatable {
    var id: String
    var title: String
    var seconds: Double?
    /// A picture or a video.
    var picture: URL?
    /// Its recording, when it's a take.
    var take: URL?
}
