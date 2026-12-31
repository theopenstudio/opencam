import CryptoKit
import Darwin
import Document
import Foundation
import Jobs

/// Freeze each published revision before it reaches the editor. The sandbox
/// protects live-revisions, while the job can still revise its working files.
enum LiveAssets {
    static func snapshot(_ layers: [Layer], in job: URL) throws -> [Layer] {
        var files: [String: String] = [:]
        return try layers.map { layer in
            guard layer.clip == nil else { throw JobTrouble("Use a job asset for live B-roll.") }
            guard let asset = layer.asset else { return layer }
            var result = layer
            let path = try files[asset.file] ?? copy(asset.file, in: job.appendingPathComponent("assets"))
            files[asset.file] = path
            result.asset = .init(job: job.lastPathComponent, file: path)
            return result
        }
    }

    // LayerReader already validated the relative path. Reopen with no symlinks
    // anywhere in the source path, even if the job replaces a directory.
    private static func copy(_ file: String, in assets: URL) throws -> String {
        let issue = JobTrouble("Cannot preserve this overlay asset. Check the file and available disk space.")
        guard let source = Layer.file(file, in: assets) else { throw issue }
        if file.hasPrefix("live-revisions/") { return file }
        let input = open(assets.deletingLastPathComponent().resolvingSymlinksInPath().appendingPathComponent("assets/" + file).path, O_RDONLY | O_NOFOLLOW_ANY | O_CLOEXEC | O_NONBLOCK)
        guard input >= 0 else { throw issue }
        let reader = FileHandle(fileDescriptor: input, closeOnDealloc: true)
        var info = stat()
        guard fstat(input, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { throw issue }

        let revisions = assets.appendingPathComponent("live-revisions")
        guard mkdir(revisions.path, 0o755) == 0 || errno == EEXIST else { throw issue }
        let dir = open(revisions.path, O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC)
        guard dir >= 0 else { throw issue }
        defer { close(dir) }
        let temp = UUID().uuidString
        let output = openat(dir, temp, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o644)
        guard output >= 0 else { throw issue }
        defer { unlinkat(dir, temp, 0) }
        let writer = FileHandle(fileDescriptor: output, closeOnDealloc: true)
        var hash = SHA256()
        while let data = try reader.read(upToCount: 1024 * 1024), !data.isEmpty {
            try writer.write(contentsOf: data)
            hash.update(data: data)
        }
        try writer.close()
        let ext = source.pathExtension
        let name = hash.finalize().map { String(format: "%02x", $0) }.joined() + (ext.isEmpty ? "" : "." + ext)
        guard renameatx_np(dir, temp, dir, name, UInt32(RENAME_EXCL)) == 0 || errno == EEXIST else { throw issue }
        return "live-revisions/" + name
    }
}
