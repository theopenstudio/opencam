import Foundation

/// The take record written next to each recording: schema recorder.take/1.
/// All times are seconds on the file timeline.
package struct Take: Codable, Equatable {
    package static let schemaName = "recorder.take/1"
    /// The mic of a video that was brought in: its sound was written out as a file.
    package static let ownSound = "The video's own sound"

    package struct Video: Codable, Equatable {
        var file: String
        package var width: Int, height: Int
        var fps: Double
        var codec: String
        var droppedFrames: Int
        package enum CodingKeys: String, CodingKey {
            case file, width, height, fps, codec
            case droppedFrames = "dropped_frames"
        }

        package init(file: String, width: Int, height: Int, fps: Double, codec: String, droppedFrames: Int) {
            self.file = file
            self.width = width
            self.height = height
            self.fps = fps
            self.codec = codec
            self.droppedFrames = droppedFrames
        }
    }

    package struct Audio: Codable, Equatable {
        package var file: String
        package var device: String
        var sampleRate: Int
        package enum CodingKeys: String, CodingKey {
            case file, device
            case sampleRate = "sample_rate"
        }

        package init(file: String, device: String, sampleRate: Int) {
            self.file = file
            self.device = device
            self.sampleRate = sampleRate
        }
    }

    package struct Script: Codable, Equatable {
        /// null for a script that did not come from a file.
        package var path: String?
        package var title: String
        package var lines: [String]

        package enum CodingKeys: String, CodingKey { case path, title, lines }
        package func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(path, forKey: .path)
            try c.encode(title, forKey: .title)
            try c.encode(lines, forKey: .lines)
        }

        package init(path: String? = nil, title: String, lines: [String]) {
            self.path = path
            self.title = title
            self.lines = lines
        }
    }

    package struct Segment: Codable, Equatable {
        package var start: Double, end: Double
        package var firstLine: Int?, lastLine: Int?

        package enum CodingKeys: String, CodingKey {
            case start, end
            case firstLine = "first_line"
            case lastLine = "last_line"
        }
        package func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(start, forKey: .start)
            try c.encode(end, forKey: .end)
            try c.encode(firstLine, forKey: .firstLine)
            try c.encode(lastLine, forKey: .lastLine)
        }

        package init(start: Double, end: Double, firstLine: Int? = nil, lastLine: Int? = nil) {
            self.start = start
            self.end = end
            self.firstLine = firstLine
            self.lastLine = lastLine
        }
    }

    package struct Span: Codable, Equatable {
        package var start: Double, end: Double

        package init(start: Double, end: Double) {
            self.start = start
            self.end = end
        }
    }

    package struct LineTime: Codable, Equatable {
        package var line: Int, at: Double

        package init(line: Int, at: Double) {
            self.line = line
            self.at = at
        }
    }

    package var id: String?
    package var startedAt: Date
    package var duration: Double
    package var video: Video
    package var audio: Audio
    package var camera: String
    package var script: Script?
    package var segments: [Segment]
    package var mutes: [Span]
    package var marks: [Mark]
    package var lineTimes: [LineTime]
    /// Points where the take was split while recording, in seconds. New in 1.47.
    package var splits: [Double] = []
    /// Marks taken away while recording, kept switched off so nothing is lost. New in 1.47.
    package var removed: [Mark] = []
    /// Splits taken away while recording. New in 1.47.
    package var removedSplits: [Double] = []
    /// Recorded in the Studio. New in 1.100.
    package var podcast = false
    /// Moments marked while recording a podcast, in seconds, sorted. New in 1.100.
    package var markers: [Double] = []
    /// What was sent with React while recording. New in 1.100.
    package var reactions: [Reaction] = []
    /// Banners, a logo and pictures shown over the picture while recording, as layers. New in 1.100.
    package var shown: [Layer] = []
    /// What a quick screen recording is of, so it can be continued the same way. New in 1.108.
    package var screen: Screen?

    package struct Screen: Codable, Equatable {
        /// area, window or screen.
        package var kind: String
        /// For an area: x, y, width and height, in macOS's own places.
        package var area: [Double]?
        /// OpenCam's own window was what was in the picture.
        package var own: Bool?

        package init(kind: String, area: [Double]? = nil, own: Bool? = nil) { (self.kind, self.area, self.own) = (kind, area, own) }
    }

    package enum CodingKeys: String, CodingKey {
        case schema, id, video, audio, camera, script, segments, mutes, marks, splits, studio, markers, reactions, shown, screen
        case removed = "removed_marks"
        case removedSplits = "removed_splits"
        case startedAt = "started_at"
        case duration = "duration_s"
        case lineTimes = "line_times"
    }

    package init(id: String? = nil, startedAt: Date, duration: Double, video: Video, audio: Audio, camera: String, script: Script? = nil, segments: [Segment], mutes: [Span], marks: [Mark], lineTimes: [LineTime], splits: [Double] = [], removed: [Mark] = [], removedSplits: [Double] = []) {
        self.id = id
        self.startedAt = startedAt
        self.duration = duration
        self.video = video
        self.audio = audio
        self.camera = camera
        self.script = script
        self.segments = segments
        self.mutes = mutes
        self.marks = marks
        self.lineTimes = lineTimes
        self.splits = splits
        self.removed = removed
        self.removedSplits = removedSplits
    }
}

extension Take {
    package func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(Take.schemaName, forKey: .schema)
        try c.encode(id, forKey: .id)  // explicit null
        try c.encode(Take.dateFormatter().string(from: startedAt), forKey: .startedAt)
        try c.encode(duration, forKey: .duration)
        try c.encode(video, forKey: .video)
        try c.encode(audio, forKey: .audio)
        try c.encode(camera, forKey: .camera)
        try c.encode(script, forKey: .script)  // explicit null
        try c.encode(segments, forKey: .segments)
        try c.encode(mutes, forKey: .mutes)
        try c.encode(marks, forKey: .marks)
        try c.encode(lineTimes, forKey: .lineTimes)
        if !splits.isEmpty { try c.encode(splits, forKey: .splits) }
        if !removed.isEmpty { try c.encode(removed, forKey: .removed) }
        if !removedSplits.isEmpty { try c.encode(removedSplits, forKey: .removedSplits) }
        if podcast { try c.encode("podcast", forKey: .studio) }
        if !markers.isEmpty { try c.encode(markers, forKey: .markers) }
        if !reactions.isEmpty { try c.encode(reactions, forKey: .reactions) }
        if !shown.isEmpty { try c.encode(shown, forKey: .shown) }
        try c.encodeIfPresent(screen, forKey: .screen)
    }

    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let schema = try c.decode(String.self, forKey: .schema)
        guard schema == Take.schemaName else {
            throw DecodingError.dataCorruptedError(forKey: .schema, in: c, debugDescription: "Unknown schema \(schema)")
        }
        guard let date = Take.dateFormatter().date(from: try c.decode(String.self, forKey: .startedAt)) else {
            throw DecodingError.dataCorruptedError(forKey: .startedAt, in: c, debugDescription: "Bad date")
        }
        self.init(
            id: try c.decodeIfPresent(String.self, forKey: .id),
            startedAt: date,
            duration: try c.decode(Double.self, forKey: .duration),
            video: try c.decode(Video.self, forKey: .video),
            audio: try c.decode(Audio.self, forKey: .audio),
            camera: try c.decode(String.self, forKey: .camera),
            script: try c.decodeIfPresent(Script.self, forKey: .script),
            segments: try c.decode([Segment].self, forKey: .segments),
            mutes: try c.decode([Span].self, forKey: .mutes),
            marks: try c.decode([Mark].self, forKey: .marks),
            lineTimes: try c.decode([LineTime].self, forKey: .lineTimes),
            splits: try c.decodeIfPresent([Double].self, forKey: .splits) ?? [],
            removed: try c.decodeIfPresent([Mark].self, forKey: .removed) ?? [],
            removedSplits: try c.decodeIfPresent([Double].self, forKey: .removedSplits) ?? [])
        podcast = try c.decodeIfPresent(String.self, forKey: .studio) == "podcast"
        markers = try c.decodeIfPresent([Double].self, forKey: .markers) ?? []
        reactions = try c.decodeIfPresent([Reaction].self, forKey: .reactions) ?? []
        shown = try c.decodeIfPresent([Layer].self, forKey: .shown) ?? []
        screen = try? c.decodeIfPresent(Screen.self, forKey: .screen)
    }

    package func jsonData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    package var cutCount: Int { marks.filter(\.isCut).count }

    private static func dateFormatter() -> ISO8601DateFormatter {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        f.timeZone = .current
        return f
    }
}

package enum Mark: Codable, Equatable {
    package enum Reason: String, Codable { case scrap, manual, retake }

    /// `lines` is [first, last] of the lines a retake replaces.
    case cut(start: Double, end: Double, reason: Reason, lines: [Int]?)
    case keeper(at: Double)

    package var isCut: Bool { if case .cut = self { return true } else { return false } }

    private enum CodingKeys: String, CodingKey { case type, start, end, reason, lines, at }

    package func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case let .cut(start, end, reason, lines):
            try c.encode("cut", forKey: .type)
            try c.encode(start, forKey: .start)
            try c.encode(end, forKey: .end)
            try c.encode(reason, forKey: .reason)
            try c.encodeIfPresent(lines, forKey: .lines)
        case let .keeper(at):
            try c.encode("keeper", forKey: .type)
            try c.encode(at, forKey: .at)
        }
    }

    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(String.self, forKey: .type) {
        case "cut":
            self = .cut(
                start: try c.decode(Double.self, forKey: .start), end: try c.decode(Double.self, forKey: .end),
                reason: try c.decode(Reason.self, forKey: .reason), lines: try c.decodeIfPresent([Int].self, forKey: .lines))
        case "keeper":
            self = .keeper(at: try c.decode(Double.self, forKey: .at))
        case let other:
            throw DecodingError.dataCorruptedError(forKey: .type, in: c, debugDescription: "Unknown mark \(other)")
        }
    }
}

extension Take {
    /// What the camera is called in a take whose main picture is the screen.
    package static let ofScreen = "Screen recording"
    package var isOfScreen: Bool { camera == Self.ofScreen }
}
