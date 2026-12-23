import CryptoKit
import Foundation

/// Makes a video clip with AI, for a job. The app does it, with the person's own key: the job never sees the key and can't reach the place itself.
package struct ClipMaker: Sendable {
    package struct Request: Equatable, Sendable {
        package var prompt: String
        package var seconds: Int
        /// 16:9, 9:16 or 1:1.
        package var shape: String
        package init(prompt: String, seconds: Int, shape: String) {
            self.prompt = prompt
            self.seconds = seconds
            self.shape = shape
        }
    }

    package struct Made: Sendable {
        package var data: Data
        /// nil: it wasn't said.
        package var dollars: Double?
        package init(data: Data, dollars: Double?) {
            self.data = data
            self.dollars = dollars
        }
    }

    /// It ended, and there is nothing. Anything else that goes wrong while waiting means it may still come.
    package struct Failed: LocalizedError {
        package let why: String
        package init(_ why: String) { self.why = why }
        package var errorDescription: String? { why }
    }

    /// Like "Kling 3.0 from KIE".
    package var name: String
    package var lengths: ClosedRange<Int>
    package var shapes: [String]
    /// The published price. nil: not known, and then the person is always asked.
    package var price: @Sendable (Request) -> Double?
    /// Why it can't be used now, and what to do. nil: it can.
    package var missing: @Sendable () -> String?
    /// From here on it costs money. Returns what to wait for.
    package var start: @Sendable (Request) async throws -> String
    package var finish: @Sendable (_ task: String) async throws -> Made

    package init(name: String, lengths: ClosedRange<Int>, shapes: [String], price: @escaping @Sendable (Request) -> Double?, missing: @escaping @Sendable () -> String?,
                 start: @escaping @Sendable (Request) async throws -> String, finish: @escaping @Sendable (String) async throws -> Made) {
        self.name = name
        self.lengths = lengths
        self.shapes = shapes
        self.price = price
        self.missing = missing
        self.start = start
        self.finish = finish
    }
}

package extension JobDesk {
    /// One that was paid for, and isn't here yet. Kept where the job can't write.
    private struct Coming: Codable {
        var task: String
        var dollars: Double?
        /// Its step in the log.
        var step: String
    }

    /// Checks the limit, makes the clip, puts it in the job's `assets` folder and writes all of it in the log. Returns what to tell the job.
    func makeClip(_ request: ClipMaker.Request, with maker: ClipMaker) async throws -> String {
        guard mine != nil else { throw JobTrouble("Only a job that OpenCam runs can make clips.") }
        let found = try open(nil)
        var r = request
        r.prompt = r.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !r.prompt.isEmpty, r.prompt.count <= 2500 else { throw JobTrouble("Say what the clip shows, in at most 2500 letters.") }
        guard maker.lengths.contains(r.seconds) else { throw JobTrouble("seconds is a whole number from \(maker.lengths.lowerBound) to \(maker.lengths.upperBound).") }
        guard maker.shapes.contains(r.shape) else { throw JobTrouble("shape is \(maker.shapes.joined(separator: ", ")).") }
        if let why = maker.missing() { throw JobTrouble(why) }

        let folder = found.folder.appendingPathComponent(".app/clips")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let print = SHA256.hash(data: Data("\(maker.name)\n\(r.seconds)\n\(r.shape)\n\(r.prompt)".utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
        let file = folder.appendingPathComponent(print + ".json")
        let coming: Coming
        if let data = try? Data(contentsOf: file), let there = try? JSONDecoder().decode(Coming.self, from: data) {
            coming = there
            try JobLog.add(.init(.tool, "Waiting for the clip it already paid for"), to: found.log)
        } else {
            let price = maker.price(r), step = UUID().uuidString
            var ask: Job.Question?
            let now = try JobStore.change(found.folder) { job in
                if let price {
                    if case let .ask(limit) = job.maySpend(price, on: maker.name) {
                        ask = .init(text: "It would like to make a \(r.seconds) second clip with \(maker.name), for about \(Self.money(price)): \(r.prompt.prefix(200)). Together that is \(Self.money(limit)), and this job may spend \(Self.money(job.money.limit)).", options: ["Allow", "Don't"], limit: limit)
                    }
                } else if let n = job.money.unpriced, n > 0 {
                    job.money.unpriced = n > 1 ? n - 1 : nil
                } else {
                    ask = .init(text: "It would like to make a \(r.seconds) second clip with \(maker.name): \(r.prompt.prefix(200)). What that costs isn't known.", options: ["Allow", "Don't"], limit: job.money.limit, unpriced: true)
                }
                if ask == nil { job.doing = "Making a clip with \(maker.name)" }
            }
            if let ask {
                try self.ask(now, ask)
                return "Not without asking, and the person is asked now. End your turn. Their answer comes as your next message."
            }
            let cost = price.map { ", about " + Self.money($0) } ?? ", with no known price"
            try JobLog.add(.init(.tool, "Making a \(r.seconds) second clip with \(maker.name)\(cost)", step: step, asked: r.prompt, open: true, tool: maker.name, location: maker.name.contains("KIE") ? "Third party · kie.ai" : "Third party"), to: found.log)
            do { coming = .init(task: try await maker.start(r), dollars: price, step: step) } catch let e as ClipMaker.Failed {
                try settle(found, promised: price, paid: 0, tool: maker.name)
                throw try wrong(e.why, step: step, r, found)
            } catch {
                // The answer got lost, so it may have begun. Counted, so the limit holds.
                try settle(found, promised: price, paid: price ?? 0, tool: maker.name)
                throw try wrong("\(error.localizedDescription) It isn't known whether it began, so its price is counted.", step: step, r, found, dollars: price)
            }
            // Written down before anything else, so it's never paid for twice.
            try? JSONEncoder().encode(coming).write(to: file, options: .atomic)
        }

        let made: ClipMaker.Made
        do { made = try await maker.finish(coming.task) } catch let e as ClipMaker.Failed {
            try? FileManager.default.removeItem(at: file)
            // Whether a failed one is paid back isn't said, so it counts.
            try settle(found, promised: coming.dollars, paid: coming.dollars ?? 0, tool: maker.name)
            throw try wrong(e.why, step: coming.step, r, found, dollars: coming.dollars)
        } catch {
            throw try wrong("\(error.localizedDescription) It may still come, and it's paid for. Call make_clip again with exactly the same prompt, seconds and shape to fetch it. It isn't paid for twice.", step: coming.step, r, found)
        }
        let dollars = made.dollars ?? coming.dollars
        let name = try Self.keep(made.data, called: "made-" + Self.slug(r.prompt, or: "clip"), as: "mp4", in: found.folder.appendingPathComponent("assets"))
        try settle(found, promised: coming.dollars, paid: dollars ?? 0, tool: maker.name) {
            $0.clips = ($0.clips ?? []) + [.init(file: name, prompt: r.prompt, seconds: r.seconds, shape: r.shape, tool: maker.name, dollars: dollars)]
        }
        try? FileManager.default.removeItem(at: file)
        try JobLog.add(.init(.tool, "Made a \(r.seconds) second clip with \(maker.name)", step: coming.step, asked: r.prompt, got: "assets/\(name)", dollars: dollars, files: ["assets/\(name)"], from: "Made by AI, \(maker.name)"), to: found.log)
        return "Made assets/\(name)\(dollars.map { " for " + Self.money($0) } ?? ""). It's written in the log already, so don't log its cost again. To lay it over the take, use set_layers with kind broll and asset {file: \"\(name)\"}."
    }

    private func settle(_ found: JobStore.Found, promised: Double?, paid: Double, tool: String, _ more: (inout Job) -> Void = { _ in }) throws {
        try JobStore.change(found.folder) { job in
            if let promised, let all = job.money.promised[tool] { job.money.promised[tool] = all - promised > 0.000_001 ? all - promised : nil }
            job.money.paid += paid
            more(&job)
        }
    }

    private func wrong(_ why: String, step: String, _ r: ClipMaker.Request, _ found: JobStore.Found, dollars: Double? = nil) throws -> JobTrouble {
        let why = Secrets.strip(why)
        try JobLog.add(.init(.tool, "The clip wasn't made", step: step, asked: r.prompt, got: why, dollars: dollars, wrong: true), to: found.log)
        return JobTrouble(why)
    }

    /// Puts it in the job's folder by a name that isn't taken. Never through a link, since the job can write there too.
    internal static func keep(_ data: Data, called base: String, as type: String, in folder: URL) throws -> String {
        let place = Darwin.open(folder.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard place >= 0 else { throw JobTrouble("The job's assets folder isn't there.") }
        defer { close(place) }
        for n in 1...999 {
            let name = base + (n == 1 ? "" : "-\(n)") + "." + type
            let file = openat(place, name, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o644)
            if file < 0 { if errno == EEXIST { continue } else { break } }
            let handle = FileHandle(fileDescriptor: file, closeOnDealloc: true)
            do { try handle.write(contentsOf: data) } catch {
                unlinkat(place, name, 0)
                throw JobTrouble("The file couldn't be saved: \(error.localizedDescription)")
            }
            return name
        }
        throw JobTrouble("The file couldn't be saved in the job's folder.")
    }

    internal static func slug(_ text: String, or other: String) -> String {
        let words = text.lowercased().folding(options: .diacriticInsensitive, locale: nil).unicodeScalars.split { !($0.isASCII && CharacterSet.alphanumerics.contains($0)) }.prefix(5).map(String.init).joined(separator: "-")
        return words.isEmpty ? other : String(words.prefix(40))
    }
}
