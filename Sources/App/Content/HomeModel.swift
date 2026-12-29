import Foundation

/// What Home says. Every number is counted from something that is there.
enum Home {
    /// Said where Working now isn't on screen.
    static let started = "Started. You can follow it in Jobs."

    /// The Mac user's first name. Empty: the greeting goes without.
    static func firstName(_ full: String = NSFullUserName()) -> String { full.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? "" }

    static func greeting(_ now: Date, name: String, calendar: Calendar = .current) -> String {
        let hour = calendar.component(.hour, from: now), part = (5..<12).contains(hour) ? "morning" : (12..<18).contains(hour) ? "afternoon" : "evening"
        return "Good \(part)" + (name.isEmpty ? "" : ", \(name)")
    }

    /// The one line under the greeting: what needs the person first. nil: nothing does.
    static func line(needsYou: Int, toReview: Int, uncutToday: Int, ideas: Int) -> String? {
        func s(_ n: Int, _ one: String, _ many: String) -> String { "\(spelled(n).capitalizedFirst) \(n == 1 ? one : many)" }
        if needsYou > 0 { return s(needsYou, "job needs an answer from you.", "jobs need an answer from you.") }
        if toReview > 0 { return s(toReview, "video is ready for you to look at.", "videos are ready for you to look at.") }
        if uncutToday > 0 { return s(uncutToday, "take from today is waiting to be cut.", "takes from today are waiting to be cut.") }
        if ideas > 0 { return s(ideas, "idea is waiting.", "ideas are waiting.") }
        return nil
    }

    /// Whether this asks for an answer, and not for something to be made. "Find the best clips and make a short" is a job.
    static func isQuestion(_ text: String) -> Bool {
        var words = text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init)
        if words.first == "please" { words.removeFirst() }
        guard let first = words.first, words.count > 1 || text.contains("?") else { return false }
        let two = words.prefix(2).joined(separator: " ")
        if !["how about", "what about", "what if"].contains(two) {
            if ["what", "what's", "which", "where", "where's", "when", "who", "why", "how"].contains(first) { return true }
            if ["do i", "did i", "have i", "am i", "is there", "are there"].contains(two) { return true }
        }
        let making: Set = ["make", "cut", "edit", "create", "turn", "export", "render", "write", "draft", "add", "put", "build", "trim", "shorten", "caption", "generate", "design", "clean", "remove"]
        return (["find", "list", "show"].contains(first) || text.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("?")) && making.isDisjoint(with: words)
    }

    static func uncutToday(_ takes: [TakeItem], now: Date, calendar: Calendar = .current) -> Int {
        HomeTakes.waiting(takes, now: now, calendar: calendar).count
    }

    static func spelled(_ n: Int) -> String {
        let words = ["no", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine"]
        return words.indices.contains(n) ? words[n] : "\(n)"
    }

    /// "today", "yesterday", "December 2", with the year if it's another one.
    static func day(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "today" }
        if let y = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: y) { return "yesterday" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.dateFormat = calendar.isDate(date, equalTo: now, toGranularity: .year) ? "MMMM d" : "MMMM d, yyyy"
        return f.string(from: date)
    }

    /// "since Friday" within the week, else the day.
    static func since(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 99
        guard (2..<7).contains(days) else { return "since " + day(date, now: now, calendar: calendar) }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.dateFormat = "EEEE"
        return "since " + f.string(from: date)
    }

    static func time(_ seconds: Double) -> String {
        let s = Int(seconds.rounded())
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
