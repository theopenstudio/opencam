import Foundation

/// What the chat about a script reads from the content library: how it should behave, and the files that go with it.
/// Only text files inside the library are read, whatever a list or a link says.
package struct PartnerReads: Equatable, Sendable {
    /// Which scripts a file is read for.
    package enum When: Equatable, Sendable { case always, short, long }

    package struct File: Equatable, Sendable {
        /// From the library's root, as it was listed.
        package var path: String
        package var text: String
        package var when: When

        package init(path: String, text: String, when: When) {
            self.path = path
            self.text = text
            self.when = when
        }
    }

    package enum Why: Equatable, Sendable {
        case notFound, outside, kind, tooBig, noRoom, unreadable

        package var label: String {
            switch self {
            case .notFound: "not found"
            case .outside: "outside the content library"
            case .kind: "not a .md or .txt file"
            case .tooBig: "too big"
            case .noRoom: "too much together with the files before it"
            case .unreadable: "empty, or not text"
            }
        }
    }

    package struct Left: Equatable, Sendable {
        package var path: String
        package var why: Why
    }

    package static let folder = "_Playbook/script-partner"
    package static let instructionsPath = folder + "/AGENTS.md"
    package static let listPath = folder + "/reads.md"
    /// Bytes of everything together.
    package static let together = 300_000

    /// `AGENTS.md`. nil: the built-in instructions are used.
    package var instructions: String?
    package var files: [File]
    package var left: [Left]

    package init(instructions: String? = nil, files: [File] = [], left: [Left] = []) {
        self.instructions = instructions
        self.files = files
        self.left = left
    }

    /// The paths in `reads.md`: lines that start with `- `, each under the heading before it.
    package static func listed(_ text: String) -> [(path: String, when: When)] {
        var when = When.always
        var out: [(String, When)] = []
        for line in text.split(whereSeparator: \.isNewline) {
            if line.hasPrefix("#") {
                let heading = line.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces).lowercased()
                when = heading.hasPrefix("short scripts") ? .short : heading.hasPrefix("long scripts") ? .long : .always
            } else if line.hasPrefix("- ") {
                let path = line.dropFirst(2).trimmingCharacters(in: CharacterSet(charactersIn: "`").union(.whitespaces))
                if !path.isEmpty { out.append((path, when)) }
            }
        }
        return out
    }
}

extension ContentLibrary {
    /// What the chat reads for a short or a long script. Read again each time, so a change counts at once.
    package func partner(short: Bool) -> PartnerReads { partner { $0 == .always || $0 == (short ? .short : .long) } }

    /// Everything it reads for any script, for Settings. A file is left out here only when no script gets it.
    package func partnerOverview() -> PartnerReads {
        let both = [partner(short: true), partner(short: false)]
        var out = PartnerReads(instructions: both[0].instructions)
        for (path, when) in listed() {
            let found = both.compactMap { $0.files.first { $0.path == path } }
            guard let file = found.first, !out.files.contains(where: { $0.path == path }) else { continue }
            out.files.append(.init(path: path, text: file.text, when: found.count == 2 ? .always : when))
        }
        for one in both.flatMap(\.left) where !out.left.contains(where: { $0.path == one.path }) && !out.files.contains(where: { $0.path == one.path }) { out.left.append(one) }
        return out
    }

    private func listed() -> [(path: String, when: PartnerReads.When)] {
        guard let root = realRoot, case let .success(found) = inside(PartnerReads.listPath, root) else { return [] }
        return PartnerReads.listed(found.text)
    }

    private func partner(_ counts: (PartnerReads.When) -> Bool) -> PartnerReads {
        var out = PartnerReads()
        guard let root = realRoot else { return out }
        switch inside(PartnerReads.instructionsPath, root) {
        case let .success(found): out.instructions = found.text
        case .failure(.notFound): break  // the built-in ones
        case let .failure(why): out.left.append(.init(path: PartnerReads.instructionsPath, why: why))
        }
        if case let .failure(why) = inside(PartnerReads.listPath, root), why != .notFound { out.left.append(.init(path: PartnerReads.listPath, why: why)) }
        var room = PartnerReads.together - (out.instructions?.utf8.count ?? 0)
        var seen = Set<String>()
        for (path, when) in listed() where counts(when) {
            switch inside(path, root) {
            case let .success(found):
                // The same file by another path is read once.
                guard seen.insert(found.real).inserted else { continue }
                guard found.text.utf8.count <= room else { out.left.append(.init(path: path, why: .noRoom)); continue }
                room -= found.text.utf8.count
                out.files.append(.init(path: path, text: found.text, when: when))
            case let .failure(why):
                if !out.left.contains(where: { $0.path == path }) { out.left.append(.init(path: path, why: why)) }
            }
        }
        return out
    }

    /// Where the library really is, with links followed.
    private var realRoot: String? { folder.flatMap { Self.real($0.path) } }

    private static func real(_ path: String) -> String? {
        guard let found = realpath(path, nil) else { return nil }
        defer { free(found) }
        return String(cString: found)
    }

    private enum Found {
        case success((text: String, real: String))
        case failure(PartnerReads.Why)
    }

    /// One text file in the library. `path` is from the root. It may not climb out, and neither may a link in it or behind it.
    private func inside(_ path: String, _ root: String) -> Found {
        guard !path.hasPrefix("/"), !path.hasPrefix("~") else { return .failure(.outside) }
        var depth = 0
        for part in path.split(separator: "/") where part != "." {
            depth += part == ".." ? -1 : 1
            if depth < 0 { return .failure(.outside) }
        }
        func isText(_ path: String) -> Bool { ["md", "txt"].contains((path as NSString).pathExtension.lowercased()) }
        guard let real = Self.real(root + "/" + path) else { return .failure(isText(path) ? .notFound : .kind) }
        guard real.hasPrefix(root == "/" ? root : root + "/") else { return .failure(.outside) }
        guard isText(path), isText(real) else { return .failure(.kind) }
        let url = URL(fileURLWithPath: real), facts = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard facts?.isRegularFile == true, let size = facts?.fileSize else { return .failure(.unreadable) }
        guard size <= Self.largest else { return .failure(.tooBig) }
        return Self.read(url).map { .success(($0, real)) } ?? .failure(.unreadable)
    }
}
