// For one trial only: do two or more AVAssetReaders reading sound at once ever stop here?
import AVFoundation

let dir = FileManager.default.temporaryDirectory.appendingPathComponent("probe-\(UUID().uuidString)")
try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
let file = dir.appendingPathComponent("a.wav")
do {
    let out = try! AVAudioFile(forWriting: file, settings: format.settings)
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100 * 10)!
    buffer.frameLength = buffer.frameCapacity
    for i in 0..<Int(buffer.frameLength) { buffer.floatChannelData![0][i] = Float(sin(Double(i) / 30)) * 0.1 }
    try! out.write(from: buffer)
}

@Sendable func read() {
    let asset = AVURLAsset(url: file)
    let track = asset.tracks(withMediaType: .audio).first!
    let reader = try! AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
        AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
        AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false, AVNumberOfChannelsKey: 1, AVSampleRateKey: 48000,
    ])
    reader.add(output)
    guard reader.startReading() else { fatalError() }
    while output.copyNextSampleBuffer() != nil {}
}

print("cores:", ProcessInfo.processInfo.processorCount)
for how in ["own threads", "Swift tasks"] {
    for n in [1, 2, 3, 4, 8] {
        var stuck = 0
        for _ in 0..<20 where stuck == 0 {
            let done = DispatchGroup()
            for i in 0..<n {
                done.enter()
                if how == "own threads" {
                    Thread { read(); done.leave() }.start()
                } else {
                    Task.detached(priority: i == 0 ? .userInitiated : .utility) { read(); done.leave() }
                }
            }
            if done.wait(timeout: .now() + 15) == .timedOut { stuck = 1 }
        }
        print("\(how), \(n) at once:", stuck == 0 ? "fine" : "STUCK")
        fflush(stdout)
        if stuck == 1 { break }
    }
}
exit(0)
