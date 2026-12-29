import AVFoundation
import Document
import ImageIO
import Vision

/// Reads a screen file picture by picture and finds the keys and passwords that show in it. On this Mac, with Apple's Vision: no picture leaves it.
/// It reads the text now and then, and follows what it found through every picture in between, forwards and backwards.
package enum KeyScan {
    /// Everything found in the picture of a screen file. Throws CancellationError when its task is cancelled.
    package static func look(at file: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> [FoundKey] {
        let task = Task.detached(priority: .utility) { try await Scan(file, progress).run() }
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }
}

// MARK: Still pictures

extension KeyScan {
    /// Why nothing was written. Says nothing of what was read.
    package struct NotCovered: Error { package var why: String, badArguments = false }

    /// Writes each picture again with a solid black box over everything found, sure or not: nobody looks before it is sent on. How many boxes.
    /// All of them or none: each is written beside its place first, and put there once every one is done.
    package static func cover(_ pictures: [(from: URL, to: URL)]) throws -> Int {
        let fm = FileManager.default
        // The same file, however it is named: a link, other capitals.
        func file(_ url: URL) -> String {
            let real = url.standardizedFileURL.resolvingSymlinksInPath()
            let id = (try? fm.attributesOfItem(atPath: real.path)).flatMap { a in (a[.systemFileNumber] as? Int).map { "\(a[.systemNumber] ?? 0):\($0)" } }
            return id ?? real.path.lowercased()
        }
        var taken = Set(pictures.map { file($0.from) })
        for (_, to) in pictures {
            var folder: ObjCBool = false
            guard ["png", "jpg", "jpeg"].contains(to.pathExtension.lowercased()) else { throw NotCovered(why: "An <out> must end in png or jpg.", badArguments: true) }
            guard !(fm.fileExists(atPath: to.path, isDirectory: &folder) && folder.boolValue), taken.insert(file(to)).inserted else {
                throw NotCovered(why: "An <out> must be a file of its own, not an <in>, not named twice and not a folder.", badArguments: true)
            }
        }
        var waiting: [URL] = [], put: [URL] = [], covered = 0
        defer { for url in waiting { try? fm.removeItem(at: url) } }
        for (n, picture) in pictures.enumerated() {
            let beside = picture.to.deletingLastPathComponent().appendingPathComponent(".covering-" + UUID().uuidString)
            waiting.append(beside)
            covered += try autoreleasepool { try cover(picture.from, into: beside, png: picture.to.pathExtension.lowercased() == "png", number: n + 1) }
        }
        for (n, picture) in pictures.enumerated() {
            // In one step, over one left there before.
            guard rename(waiting[n].path, picture.to.path) == 0 else {
                for url in put { try? fm.removeItem(at: url) }
                throw NotCovered(why: "Picture \(n + 1) could not be written.")
            }
            put.append(picture.to)
        }
        return covered
    }

    private static func cover(_ from: URL, into: URL, png: Bool, number: Int) throws -> Int {
        // Upright, as it is shown: a camera often stores it turned and only says so.
        guard let source = CGImageSourceCreateWithURL(from as CFURL, nil),
              let about = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = about[kCGImagePropertyPixelWidth] as? Int, let h = about[kCGImagePropertyPixelHeight] as? Int,
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                                                          kCGImageSourceThumbnailMaxPixelSize: max(w, h)] as CFDictionary),
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete
        else { throw NotCovered(why: "Picture \(number) could not be read.") }
        let width = image.width, height = image.height, all = CGRect(x: 0, y: 0, width: width, height: height)
        func canvas(_ space: CGColorSpace?) -> CGContext? {
            guard let space, space.model == .rgb else { return nil }
            return CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        }
        guard let c = canvas(image.colorSpace) ?? canvas(CGColorSpace(name: CGColorSpace.sRGB)) else { throw NotCovered(why: "Picture \(number) could not be read.") }
        // What is see-through goes on white, so what is read is what can be seen.
        c.setFillColor(CGColor(gray: 1, alpha: 1)); c.fill(all)
        c.draw(image, in: all)
        guard let upright = c.makeImage(), let seen = try? Scan.read(VNImageRequestHandler(cgImage: upright), width: width, height: height)
        else { throw NotCovered(why: "Picture \(number) could not be checked for keys.") }
        c.setFillColor(CGColor(gray: 0, alpha: 1))
        for s in seen { c.fill(CGRect(x: s.box.minX, y: CGFloat(height) - s.box.maxY, width: s.box.width, height: s.box.height)) }
        guard let done = c.makeImage(), let to = CGImageDestinationCreateWithURL(into as CFURL, (png ? "public.png" : "public.jpeg") as CFString, 1, nil)
        else { throw NotCovered(why: "Picture \(number) could not be written.") }
        CGImageDestinationAddImage(to, done, [kCGImageDestinationLossyCompressionQuality: 0.95] as CFDictionary)
        guard CGImageDestinationFinalize(to) else { throw NotCovered(why: "Picture \(number) could not be written.") }
        return seen.count
    }
}

/// One thing followed over the pictures it shows in. Its places are in the file's pixels, by the number of the picture.
private struct Track {
    var kind: FoundKey.Kind, name: String, sure: Bool
    var texts: [String]
    var follow: KeyFollow?
    var boxes: [Int: CGRect] = [:]

    mutating func put(_ box: CGRect, at i: Int) { boxes[i] = boxes[i].map { $0.union(box) } ?? box }

    mutating func learn(_ hit: KeyRules.Hit) {
        if hit.sure, !sure { (kind, name, sure) = (hit.kind, hit.name, true) }
        if !texts.contains(hit.text) { texts.append(hit.text) }
    }

    func isSame(as texts: [String]) -> Bool { self.texts.contains { a in texts.contains { KeyRules.same(a, $0) } } }
}

private final class Scan {
    private struct Shot { var buffer: CVPixelBuffer, start: Double }
    /// A picture since the last look. `still`: nothing changed since the one before it.
    private struct Entry { var i: Int, gray: KeyFollow.Gray, still: Bool }
    struct Seen { var hit: KeyRules.Hit, box: CGRect }

    private static let block = 16, most = 40

    private let file: URL, progress: @Sendable (Double) -> Void
    private var width = 0, height = 0, scale = 1
    private var starts: [Double] = [], ends: [Double] = []
    private var window: [Entry] = []
    private var live: [Track] = [], done: [Track] = []

    init(_ file: URL, _ progress: @escaping @Sendable (Double) -> Void) { (self.file, self.progress) = (file, progress) }

    func run() async throws -> [FoundKey] {
        let asset = AVURLAsset(url: file)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { return [] }
        let range = try await track.load(.timeRange), length = range.end.seconds
        let reader = try AVAssetReader(asset: asset)
        let out = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange])
        out.alwaysCopiesSampleData = false
        reader.add(out)
        guard reader.startReading() else { throw reader.error ?? CocoaError(.fileReadCorruptFile) }
        defer { reader.cancelReading() }

        func read() -> Shot? {
            while let sample = out.copyNextSampleBuffer() {
                if let buffer = CMSampleBufferGetImageBuffer(sample) { return Shot(buffer: buffer, start: CMSampleBufferGetPresentationTimeStamp(sample).seconds) }
            }
            return nil
        }

        var next = read(), previous: Shot?, lastGray: KeyFollow.Gray?
        /// When the picture last changed a lot, when it was last looked at, and whether it changed since.
        var calm = 0.0, looked = -1.0, lookedEnd = -1.0, dirty = true, distinct = 0
        while let shot = next {
            try Task.checkCancellation()
            try autoreleasepool {
                next = read()
                let end = max(shot.start + 0.001, next?.start ?? max(length, shot.start + 1.0 / 60))
                if starts.isEmpty {
                    (width, height) = (CVPixelBufferGetWidth(shot.buffer), CVPixelBufferGetHeight(shot.buffer))
                    scale = width > 2000 ? 2 : 1
                }
                var gray = luma(shot.buffer, halved: scale == 2)
                let changed = lastGray.map { Self.changed($0, gray) } ?? Int.max
                let still = changed == 0
                // The same memory for the same picture.
                if still, let g = lastGray { gray = g }
                let blocks = (gray.width / Self.block) * (gray.height / Self.block)
                if lastGray != nil, changed >= max(24, blocks / 100) {
                    // What was there is about to go: if it stood a moment and was not read, read it now.
                    if dirty, let was = previous, shot.start - calm >= 0.1, shot.start - lookedEnd >= 0.12 {
                        try look(was.buffer)
                        (looked, lookedEnd, dirty, distinct) = (was.start, shot.start, false, 0)
                    }
                    calm = shot.start
                }
                let i = starts.count
                starts.append(shot.start)
                ends.append(end)
                window.append(Entry(i: i, gray: gray, still: still))
                if !still { (dirty, distinct) = (true, distinct + 1) }
                let due = shot.start - looked >= 0.5 || end - shot.start >= 0.5 || next == nil
                if looked < 0 || dirty && due && end - lookedEnd >= 0.12 || distinct >= Self.most {
                    try look(shot.buffer)
                    (looked, lookedEnd, dirty, distinct) = (shot.start, end, false, 0)
                }
                lastGray = gray
                previous = shot
                progress(min(1, max(0, end / max(length, 0.001))))
            }
        }
        if reader.status == .failed { throw reader.error ?? CocoaError(.fileReadCorruptFile) }
        follow(nil, nil)
        progress(1)
        return keys(length: ends.last.map { max($0, length) } ?? length)
    }

    // MARK: The picture

    private func luma(_ buffer: CVPixelBuffer, halved: Bool) -> KeyFollow.Gray {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        return KeyFollow.Gray(CVPixelBufferGetBaseAddressOfPlane(buffer, 0)!, width: width, height: height, rowBytes: CVPixelBufferGetBytesPerRowOfPlane(buffer, 0), halved: halved)
    }

    /// How many blocks of a coarse grid are not as they were.
    private static func changed(_ a: KeyFollow.Gray, _ b: KeyFollow.Gray) -> Int {
        var count = 0
        a.pixels.withUnsafeBufferPointer { p in
            b.pixels.withUnsafeBufferPointer { q in
                var y = 0
                while y < a.height {
                    var x = 0
                    while x < a.width {
                        let w = min(block, a.width - x)
                        var off = 0, j = y
                        while j < min(y + block, a.height), off < 3 {
                            let at = j * a.stride + x
                            if memcmp(p.baseAddress! + at, q.baseAddress! + at, w) != 0 {
                                var i = at
                                let end = at &+ w
                                while i < end {
                                    let u = p[i], v = q[i]
                                    if (u > v ? u &- v : v &- u) > 24 { off &+= 1 }
                                    i &+= 1
                                }
                            }
                            j += 1
                        }
                        if off >= 3 { count += 1 }
                        x += block
                    }
                    y += block
                }
            }
        }
        return count
    }

    // MARK: Reading

    /// Every key and password in one picture, with where to cover it, in its pixels from the top left.
    static func read(_ handler: VNImageRequestHandler, width: Int, height: Int) throws -> [Seen] {
        let ask = VNRecognizeTextRequest()
        ask.recognitionLevel = .accurate
        ask.usesLanguageCorrection = false
        ask.minimumTextHeight = 0
        try handler.perform([ask])
        let lines = (ask.results ?? []).compactMap { seen -> KeyRules.Line? in
            guard let top = seen.topCandidates(1).first else { return nil }
            let text = top.string
            return KeyRules.Line(text, box: Self.flipped(seen.boundingBox)) { range in
                guard let b = try? top.boundingBox(for: range) else { return nil }
                var part = Self.part(Self.flipped(b.boundingBox), of: range, in: text)
                // The ends of a line are known better than a place inside it.
                let line = Self.flipped(seen.boundingBox)
                if range.lowerBound == text.startIndex { part = part.union(CGRect(x: line.minX, y: part.minY, width: 0.0001, height: part.height)) }
                if range.upperBound == text.endIndex { part = part.union(CGRect(x: line.maxX - 0.0001, y: part.minY, width: 0.0001, height: part.height)) }
                return part
            }
        }
        return KeyRules.hits(in: lines).compactMap { hit in
            let around = hit.boxes.reduce(CGRect.null) { all, b in
                let r = CGRect(x: b.minX * CGFloat(width), y: b.minY * CGFloat(height), width: b.width * CGFloat(width), height: b.height * CGFloat(height))
                // What is read is not exactly where it is.
                return all.union(r.insetBy(dx: -r.height * 0.9 - 2, dy: -r.height * 0.2 - 2))
            }
            let box = around.intersection(CGRect(x: 0, y: 0, width: width, height: height))
            return box.isNull || box.isEmpty ? nil : Seen(hit: hit, box: box.integral)
        }
    }

    private static func flipped(_ b: CGRect) -> CGRect { CGRect(x: b.minX, y: 1 - b.maxY, width: b.width, height: b.height) }

    /// Vision often gives the whole word for part of one. Then the part is worked out from how many letters come before it.
    private static func part(_ box: CGRect, of range: Range<String.Index>, in text: String) -> CGRect {
        var a = range.lowerBound, b = range.upperBound
        while a > text.startIndex, !text[text.index(before: a)].isWhitespace { a = text.index(before: a) }
        while b < text.endIndex, !text[b].isWhitespace { b = text.index(after: b) }
        let all = text.distance(from: a, to: b), mine = text.distance(from: range.lowerBound, to: range.upperBound)
        guard all > mine, mine > 0 else { return box }
        let before = text.distance(from: a, to: range.lowerBound)
        // Only when what came back is clearly more than the part.
        guard box.width > box.height * 0.3 * CGFloat(mine) * 1.6 else { return box }
        let each = box.width / CGFloat(all)
        let from = box.minX + each * CGFloat(max(0, Double(before) - 1.5)), to = box.minX + each * CGFloat(min(Double(all), Double(before + mine) + 1.5))
        return CGRect(x: from, y: box.minY, width: to - from, height: box.height)
    }

    // MARK: Following

    /// Reads the last picture of the window and follows everything through the ones before it.
    private func look(_ buffer: CVPixelBuffer) throws {
        let seen = try Self.read(VNImageRequestHandler(cvPixelBuffer: buffer), width: width, height: height)
        try Task.checkCancellation()
        follow(seen, seen.isEmpty ? nil : luma(buffer, halved: false))
    }

    /// `seen` is what was read in the last picture of the window, nil when it was not read. `full`: that picture at its own size.
    private func follow(_ seen: [Seen]?, _ full: KeyFollow.Gray?) {
        guard !window.isEmpty else { return }
        let entries = window, last = entries.count - 1
        window = []
        // Forwards, from where each was.
        var paths: [[CGRect]] = live.indices.map { n in
            var path: [CGRect] = []
            for e in entries {
                if e.still, let was = path.last ?? live[n].follow?.box { path.append(was); continue }
                guard let box = live[n].follow?.find(in: e.gray) else { break }
                path.append(box)
            }
            return path
        }
        var taken = Set<Int>(), kept: [Track] = [], unread = seen ?? []
        // One that lands on something read is that thing.
        for n in live.indices where paths[n].count == entries.count {
            let at = paths[n][last]
            let hit = unread.indices.filter { !taken.contains($0) && Self.overlap(at, unread[$0].box) > 0.4 }
                .max { a, b in Self.overlap(at, unread[a].box) < Self.overlap(at, unread[b].box) }
            guard let h = hit, let full else { continue }
            taken.insert(h)
            var t = live[n]
            let both = at.union(unread[h].box), dx = both.minX - at.minX, dy = both.minY - at.minY
            for (k, e) in entries.enumerated() { t.put(CGRect(x: paths[n][k].minX + dx, y: paths[n][k].minY + dy, width: both.width, height: both.height), at: e.i) }
            t.learn(unread[h].hit)
            t.follow = KeyFollow(full, box: both, scale: scale) ?? t.follow
            kept.append(t)
            paths[n] = []
            live[n].boxes = [:]
            live[n].texts = []
        }
        // Backwards, for what was not followed here.
        var fresh: [(track: Track, back: [Int: CGRect])] = []
        for h in unread.indices where !taken.contains(h) {
            guard let full else { break }
            let s = unread[h]
            var t = Track(kind: s.hit.kind, name: s.hit.name, sure: s.hit.sure, texts: [s.hit.text])
            t.follow = KeyFollow(full, box: s.box, scale: scale)
            var back = [last: s.box], going = t.follow
            for k in stride(from: last - 1, through: 0, by: -1) {
                if entries[k + 1].still { back[k] = back[k + 1]; continue }
                guard let box = going?.find(in: entries[k].gray) else { break }
                back[k] = box
            }
            fresh.append((t, back))
        }
        for n in live.indices where !live[n].texts.isEmpty {
            var t = live[n]
            let path = paths[n]
            if path.count < entries.count, let j = fresh.firstIndex(where: { t.isSame(as: $0.track.texts) }) {
                // Lost on the way and read again: where neither way saw it, both places are covered.
                let (other, back) = fresh.remove(at: j)
                let first = back.keys.min() ?? last, from = path.last ?? t.follow?.box ?? back[first]!
                for (k, e) in entries.enumerated() {
                    if k < path.count { t.put(path[k], at: e.i) }
                    if let b = back[k] { t.put(b, at: e.i) } else if k >= path.count { t.put(from.union(back[first]!), at: e.i) }
                }
                t.sure = t.sure || other.sure
                t.texts += other.texts
                t.follow = other.follow
                kept.append(t)
                continue
            }
            for (k, box) in path.enumerated() { t.put(box, at: entries[k].i) }
            // Still there but not read this time: it stays covered.
            if path.count == entries.count { kept.append(t) } else { done.append(t) }
        }
        for (var t, back) in fresh {
            for (k, b) in back { t.put(b, at: entries[k].i) }
            kept.append(t)
        }
        live = kept
    }

    private static func overlap(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let i = a.intersection(b)
        return i.isNull ? 0 : i.width * i.height / max(1, min(a.width * a.height, b.width * b.height))
    }

    // MARK: What it comes to

    /// The same thing however often it shows is one. Two of it at once, in two places, are two.
    private func keys(length: Double) -> [FoundKey] {
        var all: [Track] = []
        for t in (done + live).sorted(by: { ($0.boxes.keys.min() ?? 0) < ($1.boxes.keys.min() ?? 0) }) where !t.boxes.isEmpty {
            let j = all.firstIndex { a in
                a.isSame(as: t.texts) && t.boxes.allSatisfy { i, box in a.boxes[i].map { Self.overlap($0, box) > 0.3 } ?? true }
            }
            guard let j else { all.append(t); continue }
            for (i, box) in t.boxes { all[j].put(box, at: i) }
            if t.sure, !all[j].sure { (all[j].kind, all[j].name, all[j].sure) = (t.kind, t.name, true) }
            all[j].texts += t.texts.filter { !all[j].texts.contains($0) }
        }
        return all.map { FoundKey(kind: $0.kind, name: $0.name, sure: $0.sure, spans: spans($0.boxes, length: length)) }
    }

    private static let pad = 0.2

    private func spans(_ boxes: [Int: CGRect], length: Double) -> [FoundKey.Span] {
        var runs: [[(at: Double, box: CGRect)]] = [], before: Int?
        for i in boxes.keys.sorted() {
            let box = boxes[i]!, start = starts[i], end = ends[i]
            if let p = before, i == p + 1 || start - ends[p] <= Self.pad * 2 {
                // A short time unseen: both places.
                if i != p + 1 {
                    let both = boxes[p]!.union(box)
                    runs[runs.count - 1] += [(ends[p], both), (start - 0.001, both)]
                }
            } else {
                runs.append([])
            }
            // A picture holds still until the next one.
            runs[runs.count - 1].append((start, box))
            if end - start > 0.004 { runs[runs.count - 1].append((end - 0.002, box)) }
            before = i
        }
        return runs.map { run in
            let start = max(0, run[0].at - Self.pad), end = min(length, run[run.count - 1].at + 0.002 + Self.pad)
            var places = run
            if start < run[0].at { places.insert((start, run[0].box), at: 0) }
            places.append((end, run[run.count - 1].box))
            return FoundKey.Span(start: start, end: end, places: Self.thin(places).map { Blur.Key(at: $0.at, box: fraction($0.box)) })
        }
    }

    /// Drops the places that a straight line between their neighbours gets right within a pixel and a half.
    private static func thin(_ p: [(at: Double, box: CGRect)]) -> [(at: Double, box: CGRect)] {
        guard p.count > 2 else { return p }
        var keep = [Bool](repeating: false, count: p.count), todo = [(0, p.count - 1)]
        (keep[0], keep[p.count - 1]) = (true, true)
        while let (a, b) = todo.popLast() {
            guard b - a > 1 else { continue }
            let from = p[a], to = p[b], span = max(to.at - from.at, 0.000001)
            var worst = 1.5, at = -1
            for i in a + 1..<b {
                let k = CGFloat((p[i].at - from.at) / span), r = p[i].box
                let off = max(abs(from.box.minX + (to.box.minX - from.box.minX) * k - r.minX), abs(from.box.minY + (to.box.minY - from.box.minY) * k - r.minY),
                              abs(from.box.maxX + (to.box.maxX - from.box.maxX) * k - r.maxX), abs(from.box.maxY + (to.box.maxY - from.box.maxY) * k - r.maxY))
                if off > worst { (worst, at) = (off, i) }
            }
            if at >= 0 {
                keep[at] = true
                todo += [(a, at), (at, b)]
            }
        }
        // Standing still is one place.
        let out = p.indices.filter { keep[$0] }.map { p[$0] }
        return out.allSatisfy { $0.box == out[0].box } ? [out[0]] : out
    }

    private func fraction(_ r: CGRect) -> Blur.Box {
        let c = r.intersection(CGRect(x: 0, y: 0, width: width, height: height))
        let box = c.isNull ? r : c
        return Blur.Box(x: box.minX / CGFloat(width), y: box.minY / CGFloat(height), width: box.width / CGFloat(width), height: box.height / CGFloat(height))
    }
}
