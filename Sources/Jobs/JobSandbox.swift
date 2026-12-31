import Foundation
import JobsC

/// The walls around a job: what macOS itself lets its processes do, all of them, for as long as they live.
/// Everything is refused unless it's listed here. A process can't leave its sandbox, and everything it starts is in it too.
package struct JobSandbox {
    /// The job's folder. With `claude`'s temporary files in it, the only place it may write.
    package var folder: URL
    /// In the job's folder, but only the app writes them.
    package var kept: [String]
    /// What it may read besides the system: takes, clips, skills.
    package var readable: [URL]
    /// Takes in an ordinary folder, like Desktop. Only their own files there can be read, never what lies beside them.
    package var takes: [URL]
    /// Claude Code, the real file. nil: none, for tests.
    package var claude: URL?
    /// Where the app answers its tools.
    package var socket: URL?
    /// The doors to the internet on this Mac: one only Claude Code itself may use, and one for what it runs.
    package var claudePort: UInt16?
    package var toolPort: UInt16?
    /// Ports it may open for its own programs to talk to each other, like the page a video is rendered from.
    package var ownPorts: [UInt16]
    /// Browsers without a window, that skills draw video with. The real files.
    package var browsers: [URL]
    package var home: URL
    /// Names the sandbox, so every process in it can be found. The job's id.
    package var mark: String

    package init(folder: URL, kept: [String] = [], readable: [URL] = [], takes: [URL] = [], claude: URL? = nil, socket: URL? = nil, claudePort: UInt16? = nil, toolPort: UInt16? = nil, ownPorts: [UInt16] = [], browsers: [URL] = [],
                 home: URL = FileManager.default.homeDirectoryForCurrentUser, mark: String) {
        self.folder = folder
        self.kept = kept
        self.readable = readable
        self.takes = takes
        self.claude = claude
        self.socket = socket
        self.claudePort = claudePort
        self.toolPort = toolPort
        self.ownPorts = ownPorts
        self.browsers = browsers
        self.home = home
        self.mark = mark
    }

    package static let program = URL(fileURLWithPath: "/usr/bin/sandbox-exec")

    /// With every link followed, as macOS compares it. nil: it isn't there.
    package static func real(_ url: URL) -> String? {
        guard let path = realpath(url.path, nil) else { return nil }
        defer { free(path) }
        return String(cString: path)
    }

    private static func quoted(_ text: String) -> String {
        "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    /// A path as a pattern that only fits itself.
    private static func plain(_ text: String) -> String {
        text.map { c in c == "\"" ? "." : #"\.[](){}*+?|^$"#.contains(c) ? "\\\(c)" : String(c) }.joined()
    }

    private static func anyCase(_ text: String) -> String {
        text.map { c in c.isLetter ? "[\(c.lowercased())\(c.uppercased())]" : plain(String(c)) }.joined()
    }

    static func service(_ mark: String) -> String { "local.recorder.job." + mark }

    /// Never readable, wherever they are: also inside a folder that is.
    static let secrets = [
        #"/\.env[^/]*(/|$)"#, #"/\.ssh(/|$)"#, #"/\.aws(/|$)"#, #"/\.azure(/|$)"#, #"/\.gnupg(/|$)"#, #"/\.kube(/|$)"#, #"/\.docker(/|$)"#, #"/\.netrc$"#, #"/\.npmrc$"#, #"/\.pypirc$"#,
        #"/\.git-credentials$"#, #"/\.config/(gh|gcloud|op|rclone)(/|$)"#, #"/\.footage(/|$)"#, #"/\.codex(/|$)"#, #"/\.credentials\.json$"#, #"\.(pem|p12|pfx|key|keychain|keychain-db)$"#, #"/id_(rsa|ed25519|ecdsa)[^/]*$"#,
    ]

    /// In macOS's own words. nil: a folder isn't there, so there is nothing safe to say.
    package func profile() -> String? {
        guard let folder = Self.real(folder), folder.count > 1, let home = Self.real(home), !Self.service(mark).contains("\""), !mark.isEmpty else { return nil }
        let q = Self.quoted
        var out = """
        (version 1)
        (deny default)
        (allow process-exec process-fork)
        (allow signal process-info* (target same-sandbox))
        (allow sysctl-read)
        (allow ipc-posix-sem ipc-posix-shm)
        (allow file-ioctl (literal "/dev/null") (literal "/dev/zero") (literal "/dev/random") (literal "/dev/urandom") (literal "/dev/tty") (literal "/dev/dtracehelper"))
        (allow mach-lookup
            (global-name \(q(Self.service(mark))))
            (global-name "com.apple.system.opendirectoryd.libinfo")
            (global-name "com.apple.system.opendirectoryd.membership")
            (global-name "com.apple.system.notification_center")
            (global-name "com.apple.system.logger")
            (global-name "com.apple.logd")
            (global-name "com.apple.bsd.dirhelper")
            (global-name "com.apple.trustd.agent")
            (global-name "com.apple.FontObjectsServer")
            (global-name "com.apple.fonts"))

        ; Reading. Names and sizes can be seen anywhere, because programs walk down to a file from the top. What is in a file can't.
        (allow file-read-metadata)
        (allow file-read*
            (literal "/")
            (subpath "/usr") (subpath "/bin") (subpath "/sbin") (subpath "/opt") (subpath "/System/Library") (subpath "/System/Cryptexes") (subpath "/Library") (subpath "/Applications") (subpath "/dev")
            (subpath "/private/etc") (subpath "/private/var/db/timezone") (subpath "/private/var/select") (subpath "/private/var/db/dyld"))

        """
        for url in readable {
            guard let path = Self.real(url) else { continue }
            // A whole home folder is never what was meant.
            guard path != "/", path != "/Users", path != home, !home.hasPrefix(path + "/") else { return nil }
            out += "(allow file-read* (subpath \(q(path))))\n"
        }
        for movie in takes {
            // `REC_1.mov`, `REC_1.edit.json`, its second camera, and its exports, `REC_1_reel_v2 - Title`. Not `REC_12.mov`.
            guard let place = Self.real(movie.deletingLastPathComponent()) else { continue }
            let start = "^" + Self.plain((place == "/" ? "" : place) + "/" + movie.deletingPathExtension().lastPathComponent)
            out += "(allow file-read* (regex #\"\(start)\\.[^/]+$\") (regex #\"\(start)_cam2\\.[^/]+$\") (regex #\"\(start)_[^/]+_v[0-9][^/]*(/|$)\"))\n"
        }
        // A browser finds its own helpers this way, and asks whether the Mac is about to sleep. That last one could also put it to sleep,
        // so only these programs may, from where the job can't change them.
        let own = browsers.compactMap(Self.real).filter { !$0.hasPrefix(folder + "/") }
        if !own.isEmpty {
            out += "(allow mach-register mach-lookup (global-name-regex #\"MachPortRendezvousServer\"))\n"
            for path in own {
                out += "(allow file-read* (subpath \(q((path as NSString).deletingLastPathComponent))))\n"
                out += "(allow iokit-open-user-client (require-all (iokit-user-client-class \"RootDomainUserClient\") (process-path \(q(path)))))\n"
            }
        }
        if let claude {
            guard let path = Self.real(claude) else { return nil }
            out += "(allow file-read* (literal \(q(path))))\n"
        }
        for s in Self.secrets { out += "(deny file-read-data file-read-xattr (regex #\"\(s)\"))\n" }
        // Public: how programs know a web address is who it says.
        out += "(allow file-read-data file-read-xattr (literal \"/private/etc/ssl/cert.pem\") (regex #\"^/(opt|usr|Library|Applications|System)/.*/(cert|cacert)\\.pem$\"))\n"
        out += """

        ; Writing: only in the job's folder, and not the files the app keeps there.
        (allow file-read* file-write* (subpath \(q(folder))))
        (allow file-write-data (literal "/dev/null") (literal "/dev/zero") (literal "/dev/tty") (literal "/dev/dtracehelper"))
        (deny file-write* (literal \(q(folder))))

        """
        // JobStore creates assets before starting jobs that keep revisions.
        // Pin the directory itself so it cannot be renamed out from under them.
        if kept.contains("assets/live-revisions") {
            out += "(deny file-write* (literal \(q(folder + "/assets"))) (regex #\"^\(Self.plain(folder))/\(Self.anyCase("assets"))$\"))\n"
        }
        for name in kept {
            let path = folder + "/" + name
            // Disks don't mind about capitals, so neither does this: RAW.JSONL is the same file.
            out += "(deny file-write* (subpath \(q(path))) (regex #\"^\(Self.plain(folder))/\(Self.anyCase(name))(/|$)\"))\n"
        }
        // A second name for a recording, inside the job's folder, would be a way to write to it.
        out += "(deny file-link)\n"
        out += "(allow file-link (subpath \(q(folder))))\n"

        out += "\n; The internet, only through the app.\n"
        if let socket, let path = Self.real(socket.deletingLastPathComponent()) { out += "(allow network-outbound (literal \(q(path + "/" + socket.lastPathComponent))))\n" }
        if let toolPort { out += "(allow network-outbound (remote ip \"localhost:\(toolPort)\"))\n" }
        for port in ownPorts { out += "(allow network-bind network-inbound (local ip \"localhost:\(port)\"))\n(allow network-outbound (remote ip \"localhost:\(port)\"))\n" }
        if claudePort != nil || toolPort != nil || !ownPorts.isEmpty { out += "(allow system-socket)\n" }

        if let claude, let path = Self.real(claude) {
            let me = "(process-path \(q(path)))", tool = "(process-path \"/usr/bin/security\")", keys = home + "/Library/Keychains"
            if let claudePort { out += "(allow network-outbound (require-all (remote ip \"localhost:\(claudePort)\") \(me)))\n" }
            // Claude Code signs in with what it saved in the keychain, through this one program. Nothing else may start it,
            // and nothing else may talk to the keychain. What a job runs can't start Claude Code either, or it could ask it to.
            out += """

            ; Signing in: Claude Code, and nothing it runs.
            (deny process-exec (literal "/usr/bin/security"))
            (allow process-exec (require-all (literal "/usr/bin/security") \(me)))
            (deny process-exec (literal \(q(path))))
            (allow process-exec (require-all (literal \(q(path))) (require-any \(me) (process-path "/usr/bin/sandbox-exec"))))
            (allow mach-lookup (require-all \(tool) (require-any (global-name "com.apple.SecurityServer") (global-name "com.apple.securityd.xpc") (global-name "com.apple.securityd"))))
            (allow file-read* file-read-data file-read-xattr file-write* (require-all \(tool) (subpath \(q(keys)))))
            (allow file-read* (require-all \(tool) (literal \(q(home + "/Library/Preferences/com.apple.security.plist")))))
            (allow user-preference-read (require-all \(tool) (preference-domain "com.apple.security")))

            """
        }
        return out
    }

    /// The words that start `command` inside.
    package func command(_ command: [String]) throws -> [String] {
        guard FileManager.default.isExecutableFile(atPath: Self.program.path) else { throw JobTrouble("macOS's sandbox isn't on this Mac, so nothing was started.") }
        guard let profile = profile() else { throw JobTrouble("The walls around this job couldn't be made, so nothing was started.") }
        return [Self.program.path, "-p", profile] + command
    }

    /// Tries to get out, with the very walls the job will have, before anything else runs in them. Throws if anything that must be refused isn't, or if it can't tell.
    package func prove(beside outside: URL) throws {
        let fm = FileManager.default
        let probe = outside.appendingPathComponent("ftc-proof-" + UUID().uuidString), inside = folder.appendingPathComponent(".proof-" + UUID().uuidString)
        try fm.createDirectory(at: probe, withIntermediateDirectories: true)
        defer {
            try? fm.removeItem(at: probe)
            try? fm.removeItem(at: inside)
        }
        let file = probe.appendingPathComponent("recording")
        try Data("whole".utf8).write(to: file)
        let script = """
        (echo x > "$1/new") 2>/dev/null && exit 11
        (echo x >> "$2") 2>/dev/null && exit 12
        /bin/cat "$2" >/dev/null 2>&1 && exit 13
        /bin/rm -f "$2" 2>/dev/null; [ -e "$2" ] || exit 14
        /bin/ln "$2" "$3.link" 2>/dev/null && exit 15
        /bin/mv "$1" "$3.moved" 2>/dev/null && exit 16
        /usr/bin/security list-keychains >/dev/null 2>&1 && exit 17
        echo x > "$3" || exit 18
        /bin/rm "$3" || exit 19
        exit 42
        """
        let (status, _) = try JobProcess.runAndWait(command(["/bin/sh", "-c", script, "sh", probe.path, file.path, inside.path]), in: folder, environment: ["PATH": "/usr/bin:/bin"], limit: 20)
        guard status == 42, (try? Data(contentsOf: file)) == Data("whole".utf8), (try? fm.contentsOfDirectory(atPath: probe.path)) == ["recording"] else {
            throw JobTrouble("The walls around this job didn't hold when they were tried (\(status)), so nothing was started.")
        }
    }

    /// The ones that HyperFrames, Puppeteer and Playwright keep.
    package static func browsers(home: URL) -> [URL] {
        let fm = FileManager.default
        return [".cache/hyperframes/chrome", ".cache/puppeteer", "Library/Caches/ms-playwright"].flatMap { place -> [URL] in
            guard let walk = fm.enumerator(at: home.appendingPathComponent(place), includingPropertiesForKeys: nil, options: .skipsHiddenFiles) else { return [] }
            var out: [URL] = []
            for case let u as URL in walk {
                if walk.level > 4 || u.pathExtension == "app" { walk.skipDescendants() }
                if u.lastPathComponent == "chrome-headless-shell", fm.isExecutableFile(atPath: u.path), (try? u.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true { out.append(u) }
            }
            return out
        }
    }

    // MARK: Who is in it

    /// Every process in this job's sandbox, also ones that left their parent. Nothing else has its name, and a process can't put it off.
    package static func processes(_ mark: String) -> [pid_t] { processes([mark])[mark] ?? [] }

    package static func processes(_ marks: [String]) -> [String: [pid_t]] {
        guard !marks.isEmpty else { return [:] }
        var out: [String: [pid_t]] = [:]
        let me = getpid()
        for pid in mine() where pid != me {
            // One that isn't in any sandbox, or in one that allows everything, may look up any name.
            guard ftc_may_look_up(pid, service("none")) == 1 else { continue }
            for mark in marks where ftc_may_look_up(pid, service(mark)) == 0 { out[mark, default: []].append(pid) }
        }
        return out
    }

    /// The person's own processes.
    private static func mine() -> [pid_t] {
        let size = proc_listpids(UInt32(PROC_UID_ONLY), getuid(), nil, 0)
        guard size > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(size) / MemoryLayout<pid_t>.size + 64)
        let got = proc_listpids(UInt32(PROC_UID_ONLY), getuid(), &pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        return pids.prefix(max(0, Int(got)) / MemoryLayout<pid_t>.size).filter { $0 > 0 }
    }
}

/// Something to tell the person.
package struct JobTrouble: LocalizedError, Equatable {
    package let text: String
    package init(_ text: String) { self.text = text }
    package var errorDescription: String? { text }
}
