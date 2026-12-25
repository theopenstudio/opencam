import Foundation

/// One spoken word. Seconds in the recording.
package struct Word: Codable, Equatable {
    package var text: String
    package var start: Double, end: Double
    /// The cut it was recorded into. nil: the main recording.
    package var cut: UUID?
    /// Who said it, by the guest's id. nil: you.
    package var who: String?
    package var middle: Double { (start + end) / 2 }

    package init(text: String, start: Double, end: Double, cut: UUID? = nil, who: String? = nil) {
        self.text = text
        self.start = start
        self.end = end
        self.cut = cut
        self.who = who
    }
}
