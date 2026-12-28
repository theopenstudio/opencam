import AVFoundation
import Document

/// Makes a take out of any video file. The file itself is only read.
package enum Importer {
    package static let types = ["mov", "mp4", "m4v", "qt"]
    package static func isVideo(_ url: URL) -> Bool { types.contains(url.pathExtension.lowercased()) && !url.lastPathComponent.hasPrefix(".") }

    /// The videos in these, folders and all, oldest name first.
    package static func videos(in urls: [URL]) -> [URL] {
        var out: [URL] = []
        for url in urls {
            if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                let all = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
                out += (all?.compactMap { $0 as? URL } ?? []).filter(isVideo).sorted { $0.path < $1.path }
            } else if isVideo(url) {
                out.append(url)
            }
        }
        return out
    }

    /// When it was filmed. Cameras put the time in the name, in local time. Inside the file they often get the time zone wrong.
    package static func date(of url: URL) async -> Date {
        let name = url.lastPathComponent
        if let r = name.range(of: #"(20\d{6})_?(\d{6})"#, options: .regularExpression) {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyyMMddHHmmss"
            if let date = f.date(from: name[r].replacingOccurrences(of: "_", with: "")) { return date }
        }
        if let item = try? await AVURLAsset(url: url).load(.creationDate), let date = try? await item.load(.dateValue) { return date }
        return (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date()
    }

    /// Returns the new take's movie, in `folder`, which is a project's media folder. `partOf` is the take it belongs to.
    package static func bring(_ source: URL, into folder: URL, partOf: String? = nil) async throws -> URL {
        let asset = AVURLAsset(url: source, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        guard let video = try? await asset.loadTracks(withMediaType: .video).first else {
            throw RecorderError("\(source.lastPathComponent) isn't a video this Mac can open.")
        }
        guard let package = Package.of(folder.appendingPathComponent("x.mov")) else { throw RecorderError("Videos can only be imported into a project.") }
        let fm = FileManager.default
        let size = try await video.load(.naturalSize), length = try await video.load(.timeRange).end.seconds
        guard length > 0 else { throw RecorderError("\(source.lastPathComponent) is empty.") }
        let bytes = Int64((try? source.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        try Package.create(package)
        if let free = try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage, free > 0, free < bytes + 1 << 30 {
            throw RecorderError("There isn't enough room on the disk for \(source.lastPathComponent).")
        }
        // In the cache until it's whole, so nobody sees half a take.
        let work = package.appendingPathComponent("cache/import-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }
        let movie = work.appendingPathComponent("x.mov"), wav = work.appendingPathComponent("x.WAV")
        if ["mov", "qt"].contains(source.pathExtension.lowercased()) {
            try fm.copyItem(at: source, to: movie)
        } else {
            try await rewrap(asset, video, to: movie)
        }
        try Task.checkCancellation()
        let copy = AVURLAsset(url: movie, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        guard let check = try await copy.loadTracks(withMediaType: .video).first, try await check.load(.naturalSize) == size,
              abs(try await check.load(.timeRange).end.seconds - length) < 0.2 else {
            throw RecorderError("\(source.lastPathComponent) could not be copied whole.")
        }
        let hasSound = try await sound(of: copy, to: wav)

        let date = await date(of: source)
        let files = try CaptureEngine.newFiles(root: folder, date: date, folder: folder)
        let turned = size.applying(try await check.load(.preferredTransform))
        let code = try await check.load(.formatDescriptions).first.map { fourCC(CMFormatDescriptionGetMediaSubType($0)) } ?? ""
        let seconds = (length * 1000).rounded() / 1000
        let take = Take(
            startedAt: date, duration: seconds,
            video: .init(file: files.movie.lastPathComponent, width: Int(abs(turned.width)), height: Int(abs(turned.height)),
                         fps: (Double(try await check.load(.nominalFrameRate)) * 1000).rounded() / 1000, codec: code, droppedFrames: 0),
            audio: .init(file: hasSound ? files.wav.lastPathComponent : "", device: hasSound ? Take.ownSound : "", sampleRate: 48000),
            camera: "Imported", segments: [.init(start: 0, end: seconds, firstLine: nil, lastLine: nil)], mutes: [], marks: [], lineTimes: [])
        do {
            if hasSound { try fm.moveItem(at: wav, to: files.wav) }
            // The edit first: once the movie is there, it's a take.
            var edit = Edit(title: source.deletingPathExtension().lastPathComponent)
            edit.partOf = partOf
            try edit.save(for: files.movie)
            _ = try TakeFileWriter(files).save(take)
            try fm.moveItem(at: movie, to: files.movie)
            try TakeStore.register(files.movie)
        } catch {
            // Only what was made here, a moment ago.
            for url in [files.movie, files.wav, TakeStore.url(for: files.movie)].compactMap({ $0 }) { try? fm.removeItem(at: url) }
            throw error
        }
        return files.movie
    }

    /// The same picture and sound in a .mov. Nothing is encoded again.
    private static func rewrap(_ asset: AVAsset, _ video: AVAssetTrack, to url: URL) async throws {
        let all = AVMutableComposition()
        for track in [video] + (try await asset.loadTracks(withMediaType: .audio)) {
            let type: AVMediaType = track === video ? .video : .audio
            guard let out = all.addMutableTrack(withMediaType: type, preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
            let range = try await track.load(.timeRange)
            try out.insertTimeRange(range, of: track, at: range.start)
            if type == .video { out.preferredTransform = try await track.load(.preferredTransform) }
        }
        guard let session = AVAssetExportSession(asset: all, presetName: AVAssetExportPresetPassthrough) else { throw CocoaError(.fileWriteUnknown) }
        session.outputURL = url
        session.outputFileType = .mov
        session.metadata = try await asset.load(.metadata)
        await withTaskCancellationHandler { await session.export() } onCancel: { session.cancelExport() }
        if session.status == .cancelled { throw CancellationError() }
        if session.status != .completed { throw session.error ?? CocoaError(.fileWriteUnknown) }
    }

    /// Its first sound track as a WAV, lined up with the picture. False: it has none.
    package static func sound(of asset: AVAsset, to url: URL) async throws -> Bool {
        guard let track = try await asset.loadTracks(withMediaType: .audio).first,
              let basic = try await track.load(.formatDescriptions).first.flatMap({ CMAudioFormatDescriptionGetStreamBasicDescription($0)?.pointee }) else { return false }
        let channels = min(2, max(1, Int(basic.mChannelsPerFrame)))
        return try await BlockingRead.run { check in
            let reader = try AVAssetReader(asset: asset)
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
                AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false, AVNumberOfChannelsKey: channels, AVSampleRateKey: 48000,
            ])
            output.alwaysCopiesSampleData = false
            reader.add(output)
            guard reader.startReading() else { throw reader.error ?? CocoaError(.fileReadUnknown) }
            let wav = try WavFile(url: url, channels: channels)
            while let sample = output.copyNextSampleBuffer() {
                try check()
                guard let data = CMSampleBufferGetDataBuffer(sample) else { continue }
                var values = [Float](repeating: 0, count: CMBlockBufferGetDataLength(data) / 4)
                values.withUnsafeMutableBytes { _ = CMBlockBufferCopyDataBytes(data, atOffset: 0, dataLength: $0.count, destination: $0.baseAddress!) }
                let at = Int((CMSampleBufferGetPresentationTimeStamp(sample).seconds * 48000).rounded())
                if at > wav.frames + 480 {  // starts late, or has a hole
                    let gap = [Float](repeating: 0, count: 48000 * channels)
                    while at > wav.frames {
                        let part = min(48000, at - wav.frames) * channels
                        try gap.withUnsafeBufferPointer { try wav.append(.init(rebasing: $0[..<part])) }
                    }
                }
                try values.withUnsafeBufferPointer { try wav.append($0) }
            }
            try wav.close()
            if reader.status == .failed { throw reader.error ?? CocoaError(.fileReadCorruptFile) }
            return wav.frames > 0
        }
    }

    private static func fourCC(_ c: FourCharCode) -> String {
        String(decoding: [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: c >> $0) }, as: UTF8.self).trimmingCharacters(in: .whitespaces)
    }
}
