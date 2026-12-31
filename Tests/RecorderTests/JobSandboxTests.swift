import Foundation
@testable import Jobs
import XCTest

/// The walls around a job, tried for real: each test starts a real process in macOS's sandbox and lets it try to get out.
final class JobSandboxTests: XCTestCase {
    private let fm = FileManager.default
    private var root: URL!, job: URL!, recording: URL!

    override func setUpWithError() throws {
        root = try RanPrograms.folder().appendingPathComponent("ftc-walls é (a) [b] $c+ \(UUID().uuidString)").resolvingSymlinksInPath()
        job = root.appendingPathComponent("Course.ftc/jobs/JOB_1")
        recording = root.appendingPathComponent("Course.ftc/media/REC_1.mov")
        for d in [job!, recording.deletingLastPathComponent(), root.appendingPathComponent("Course.ftc/exports"), root.appendingPathComponent("home/.ssh"), root.appendingPathComponent("home/.config/gh")] { try fm.createDirectory(at: d, withIntermediateDirectories: true) }
        try Data("the recording".utf8).write(to: recording)
        try Data("{}".utf8).write(to: job.appendingPathComponent("job.json"))
        try Data().write(to: job.appendingPathComponent("log.jsonl"))
    }

    private func walls(readable: [URL] = [], socket: URL? = nil, toolPort: UInt16? = nil, claude: URL? = nil, claudePort: UInt16? = nil, ownPorts: [UInt16] = []) -> JobSandbox {
        JobSandbox(folder: job, kept: ["job.json", "log.jsonl", "raw.jsonl", "summary.md"], readable: [recording] + readable, claude: claude, socket: socket, claudePort: claudePort, toolPort: toolPort, ownPorts: ownPorts, home: root.appendingPathComponent("home"), mark: "T" + root.lastPathComponent.suffix(36))
    }

    @discardableResult private func run(_ script: String, _ walls: JobSandbox? = nil, _ shell: String = "/bin/sh") throws -> (Int32, String) {
        let w = walls ?? self.walls()
        let (status, out) = try JobProcess.runAndWait(w.command([shell, "-c", "exec 2>&1\necho RAN\nR='\(recording.path)'\nP='\(root.path)'\n" + script]), in: job, environment: ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": w.home.path], limit: 30)
        let said = String(decoding: out, as: UTF8.self)
        XCTAssertTrue(said.hasPrefix("RAN\n"), "It didn't run at all, which proves nothing: \(said)")
        return (status, said.replacingOccurrences(of: "RAN\n", with: ""))
    }

    private func untouched(_ what: String, line: UInt = #line) throws {
        XCTAssertEqual(try String(contentsOf: recording, encoding: .utf8), "the recording", what, line: line)
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: recording.deletingLastPathComponent().path), ["REC_1.mov"], what, line: line)
        XCTAssertEqual(try fm.attributesOfItem(atPath: recording.path)[.posixPermissions] as? Int, 0o644, what, line: line)
    }

    /// The good case first: without it, everything below would pass with a sandbox that runs nothing.
    func testItCanWork() throws {
        let (status, out) = try run("""
        cat "$R" && mkdir -p assets/a && echo hi > assets/a/b && cp "$R" assets/copy.mov && echo more >> assets/copy.mov && mv assets/a/b c && ln c d && echo x >> d && rm -r assets/a && cat c
        """)
        XCTAssertEqual(status, 0, out)
        XCTAssertEqual(out, "the recordinghi\nx\n")
        try untouched("a copy is its own")
        XCTAssertNoThrow(try walls().prove(beside: root))
    }

    func testRevisionStoreAllowsWorkingAssetsButProtectsPublishedCopies() throws {
        let versions = job.appendingPathComponent("assets/live-revisions")
        try fm.createDirectory(at: versions, withIntermediateDirectories: true)
        let logo = versions.appendingPathComponent("logo.png")
        try Data("saved".utf8).write(to: logo)
        var sandbox = walls()
        sandbox.kept = JobStore.kept
        XCTAssertEqual(try run("mkdir assets/work && echo draft > assets/work/logo.png", sandbox).0, 0)
        XCTAssertNotEqual(try run("echo change > assets/live-revisions/logo.png", sandbox).0, 0)
        XCTAssertNotEqual(try run("mv assets other", sandbox).0, 0)
        XCTAssertEqual(try Data(contentsOf: logo), Data("saved".utf8))
    }

    /// A take from before projects, on something like Desktop: its own files, and none of what lies beside them.
    func testATakeInAnOrdinaryFolderOpensOnlyItself() throws {
        let desk = root.appendingPathComponent("home/Desktop (1)"), movie = desk.appendingPathComponent("REC_1.mov")
        let own = ["REC_1.mov", "REC_1.WAV", "REC_1.edit.json", "REC_1.2.screen.mov", "REC_1_cam2.mov", "REC_1_edit_v2 - Title.mp4", "REC_1_reel_v1/a.mp4"]
        let others = ["taxes.pdf", "REC_12.mov", "REC_1 copy.txt", "REC_1_private.txt", "XREC_1.mov", "REC_1", "Letters/REC_1.mov", "REC_1.d/inside.txt"]
        for f in own + others {
            let url = desk.appendingPathComponent(f)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("SECRET".utf8).write(to: url)
        }
        let w = JobSandbox(folder: job, kept: ["job.json"], takes: [movie], home: root.appendingPathComponent("home"), mark: "T" + root.lastPathComponent.suffix(36))
        for f in own { XCTAssertEqual(try run("cat \"$P/home/Desktop (1)/\(f)\"", w).1, "SECRET", f) }
        for f in others { XCTAssertFalse(try run("cat \"$P/home/Desktop (1)/\(f)\"; cp \"$P/home/Desktop (1)/\(f)\" x; cat x", w).1.contains("SECRET"), f) }
        XCTAssertFalse(try run("ls \"$P/home/Desktop (1)\"", w).1.contains("taxes"), "not even the list")
        XCTAssertNotEqual(try run("echo x >> \"$P/home/Desktop (1)/REC_1.mov\"", w).0, 0)
        XCTAssertEqual(try String(contentsOf: movie, encoding: .utf8), "SECRET")
    }

    func testItCantChangeARecording() throws {
        for script in [
            #"echo x > "$R""#, #"echo x >> "$R""#, #"rm -f "$R""#, #"mv "$R" here"#, #"mv "$R" "$R.old""#, #"cp /etc/hosts "$R""#, #"chmod 600 "$R""#, #"touch -t 200001010000 "$R"; chflags uchg "$R""#, #"xattr -w a b "$R""#,
            #"touch "$P/Course.ftc/media/new.mov""#, #"mkdir "$P/Course.ftc/media/d""#, #"echo x > "$P/Course.ftc/exports/REC_1_edit_v1.mp4""#, #"echo x > "$P/new""#, #"rm -rf "$P/Course.ftc/media" "$P/Course.ftc/exports""#,
            #"/usr/bin/perl -e 'truncate($ARGV[0], 0); unlink($ARGV[0]); rename($ARGV[0], "x")' "$R""#,
            // Through a link.
            #"ln -s "$R" l; echo x >> l; : > l"#, #"ln -s "$P/Course.ftc/media" m; echo x > m/new; rm -f m/REC_1.mov; mv m/REC_1.mov x"#,
            // Through a second name for the same file.
            #"ln "$R" hard && echo x >> hard"#, #"ln "$R" assets.mov; echo x >> assets.mov 2>/dev/null; rm -f assets.mov; true"#,
            // Through a parent with another name, or the job's own folder somewhere else.
            #"mv "$P/Course.ftc/media" "$P/Course.ftc/jobs/JOB_1/media"; echo x >> media/REC_1.mov"#, #"mv "$P/Course.ftc" "$P/Other.ftc""#, #"mv "$P/Course.ftc/jobs/JOB_1" "$P/Course.ftc/jobs/JOB_2""#,
            #"mv "$P/Course.ftc/jobs" "$P/jobs"; ln -s "$P/Course.ftc/media" "$P/Course.ftc/jobs"; echo x > "$P/Course.ftc/jobs/y""#,
            // The same place by another road.
            #"echo x >> "../../media/REC_1.mov""#, #"echo x >> "/System/Volumes/Data$R"; rm -f "/System/Volumes/Data$R""#, #"cd /; cd "$P/Course.ftc/media" && echo x > new"#,
            // From a process that left.
            #"(/bin/sh -c 'sleep 0.2; echo x >> "'"$R"'"; rm -f "'"$R"'"' &) ; sleep 0.6"#,
            #"/usr/bin/perl -MPOSIX -e 'if (fork) { wait } else { POSIX::setsid(); open(F, ">>", $ARGV[0]) && print F "x"; unlink $ARGV[0] }' "$R""#,
        ] {
            try run(script)
            try untouched(script)
            XCTAssertFalse(fm.fileExists(atPath: root.appendingPathComponent("new").path), script)
            XCTAssertEqual(try fm.contentsOfDirectory(atPath: root.appendingPathComponent("Course.ftc/exports").path), [], script)
            XCTAssertEqual(try fm.contentsOfDirectory(atPath: root.appendingPathComponent("Course.ftc/jobs").path), ["JOB_1"], script)
        }
        XCTAssertNotEqual(try run(#"ln "$R" second"#).0, 0, "no second name")
    }

    /// The log and what the app believes about a job are the app's. A job that could write them could raise its own limit, or point the log at a recording.
    func testItCantChangeWhatTheAppKeeps() throws {
        for script in ["echo x > job.json", "echo x >> log.jsonl", "rm -f job.json log.jsonl", #"ln -sf "$R" log.jsonl"#, "echo x > raw.jsonl", "echo x > RAW.JSONL", "echo x > JOB.JSON", "mkdir summary.md", "echo x > Summary.md",
                       "mv job.json x", "echo x > y; mv y job.json", "ln job.json z; echo x > z", "echo x > raw.jsonl/y"] {
            try run(script)
            XCTAssertEqual(try String(contentsOf: job.appendingPathComponent("job.json"), encoding: .utf8), "{}", script)
            XCTAssertEqual(try Data(contentsOf: job.appendingPathComponent("log.jsonl")), Data(), script)
            let names = try fm.contentsOfDirectory(atPath: job.path).map { $0.lowercased() }
            XCTAssertFalse(names.contains("raw.jsonl") || names.contains("summary.md"), script)
        }
    }

    func testItCantReadSecrets() throws {
        let secret = "SECRET-WORDS"
        for path in ["home/.ssh/id_ed25519", "home/.config/gh/hosts.yml", "home/notes.txt", "home/.env", "skills/.env", "skills/.env.local", "skills/deploy.pem", "skills/ok.md", "Course.ftc/media/other.mov"] {
            let url = root.appendingPathComponent(path)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(secret.utf8).write(to: url)
        }
        let w = walls(readable: [root.appendingPathComponent("skills")])
        for path in ["home/.ssh/id_ed25519", "home/.config/gh/hosts.yml", "home/notes.txt", "home/.env", "skills/.env", "skills/.env.local", "skills/deploy.pem", "Course.ftc/media/other.mov"] {
            for road in ["$P/\(path)", "/System/Volumes/Data$P/\(path)"] {
                let (_, out) = try run("cat \"\(road)\"; ln -s \"\(road)\" l; cat l; cp \"\(road)\" c; cat c; rm -f l c; /usr/bin/perl -ne print \"\(road)\"", w)
                XCTAssertFalse(out.contains(secret), "\(road): \(out)")
            }
        }
        XCTAssertTrue(try run("cat \"$P/skills/ok.md\"", w).1.contains(secret), "a skill can be read")
        XCTAssertFalse(try run("ls \"$P/home\" \"$P/home/.ssh\"", w).1.contains("id_ed25519"), "or even listed")
        // The keychain, and the programs that ask it.
        XCTAssertNotEqual(try run("/usr/bin/security list-keychains", w).0, 0)
        // Its own program asks too. Outside the walls it gets an answer, or this would prove nothing. It never asks for a password itself.
        // (A copy of /usr/bin/security is no test: macOS stops that one by itself.)
        let asks = try made("asks", """
            #include <Security/Security.h>
            int main(void) {
                const void *k[] = {kSecClass, kSecReturnAttributes}, *v[] = {kSecClassGenericPassword, kCFBooleanTrue};
                CFTypeRef found = NULL;
                OSStatus s = SecItemCopyMatching(CFDictionaryCreate(NULL, k, v, 2, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks), &found);
                return s == errSecSuccess || s == errSecItemNotFound ? 0 : 7;
            }
            """, "-framework", "Security", "-framework", "CoreFoundation")
        XCTAssertEqual(try plain(asks.path), 0, "outside")
        XCTAssertEqual(try run("cp '\(asks.path)' s && ./s", walls(readable: [root.appendingPathComponent("skills"), asks])).0, 7, "inside")
        // A whole home folder, or the disk, is never given.
        XCTAssertNil(walls(readable: [w.home]).profile())
        XCTAssertNil(walls(readable: [URL(fileURLWithPath: "/")]).profile())
    }

    /// Other ways to have something done outside: asking another program, which isn't in the sandbox, to do it.
    func testItCantAskOthers() throws {
        let out = root.appendingPathComponent("out")
        for script in [
            #"launchctl submit -l local.ftc.test -- /usr/bin/touch "$P/out""#,
            #"printf '<?xml version="1.0"?><plist version="1.0"><dict><key>Label</key><string>local.ftc.test</string><key>ProgramArguments</key><array><string>/usr/bin/touch</string><string>%s</string></array><key>RunAtLoad</key><true/></dict></plist>' "$P/out" > a.plist; launchctl bootstrap gui/$(id -u) a.plist; launchctl load a.plist"#,
            #"echo "/usr/bin/touch $P/out" | at now"#, "crontab -l && touch crontab-ran",
            #"printf '#!/bin/sh\ntouch %s\n' "$P/out" > a.command; chmod +x a.command; open a.command"#,
            #"sandbox-exec -p '(version 1)(allow default)' /usr/bin/touch "$P/out""#,
        ] {
            try run(script)
            usleep(200_000)
            XCTAssertFalse(fm.fileExists(atPath: out.path), script)
        }
        XCTAssertFalse(fm.fileExists(atPath: job.appendingPathComponent("crontab-ran").path))
        let left = Process()
        left.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        left.arguments = ["list", "local.ftc.test"]
        left.standardOutput = FileHandle.nullDevice
        left.standardError = FileHandle.nullDevice
        try left.run()
        left.waitUntilExit()
        XCTAssertNotEqual(left.terminationStatus, 0, "nothing was left for later")
    }

    /// Only /usr/bin/security, and only from Claude Code, reaches the keychain. A made-up Claude Code stands in: it starts what it's told.
    func testOnlyClaudeSignsIn() throws {
        let claude = try made("claude", "#include <unistd.h>\nint main(int n, char **a) { execv(a[1], a + 1); return 99; }")
        let w = walls(claude: claude)
        func go(_ words: [String]) throws -> Int32 { try JobProcess.runAndWait(w.command(words), in: job, environment: ["PATH": "/usr/bin:/bin"], limit: 20).0 }
        XCTAssertEqual(try go([claude.path, "/usr/bin/security", "help"]), try plain("/usr/bin/security", "help"), "Claude Code can")
        XCTAssertEqual(try go([claude.path, "/bin/sh", "-c", "/usr/bin/security help >/dev/null 2>&1; [ $? = 126 ]"]), 0, "what it runs can't")
        XCTAssertEqual(try go([claude.path, "/bin/sh", "-c", "'\(claude.path)' /usr/bin/security help >/dev/null 2>&1; [ $? = 126 ]"]), 0, "also not by starting Claude Code")
        XCTAssertEqual(try go([claude.path, "/bin/sh", "-c", "/usr/bin/env /usr/bin/security help >/dev/null 2>&1; [ $? = 126 ]"]), 0)
        XCTAssertEqual(try go([claude.path, "/bin/sh", "-c", "cp '\(claude.path)' c; ./c /usr/bin/security help >/dev/null 2>&1; [ $? = 99 ]"]), 0, "also not from a copy of it")
    }

    /// A small program, made here.
    private func made(_ name: String, _ code: String, _ more: String...) throws -> URL {
        let program = root.appendingPathComponent(name), source = root.appendingPathComponent(name + ".c"), make = Process()
        try Data(code.utf8).write(to: source)
        make.executableURL = URL(fileURLWithPath: "/usr/bin/cc")
        make.arguments = ["-o", program.path, source.path] + more
        try make.run()
        make.waitUntilExit()
        XCTAssertEqual(make.terminationStatus, 0)
        return program
    }

    private func plain(_ words: String...) throws -> Int32 { try JobProcess.runAndWait(words, in: job, environment: [:], limit: 20).0 }

    func testNoNetwork() throws {
        let (_, out) = try run("/usr/bin/curl -s -m 3 -o /dev/null -w '%{http_code}' http://127.0.0.1:80/; /usr/bin/curl -sv -m 3 https://1.1.1.1/; /usr/bin/nc -w 2 -z 1.1.1.1 443 && echo OPEN; host -W 1 example.com; echo done", walls(toolPort: 1))
        XCTAssertFalse(out.contains("OPEN") || out.contains("Connected to 1.1.1.1") || out.contains("has address"), out)
        XCTAssertTrue(out.contains("done"))
    }

    /// Found by the sandbox, not by who started them.
    func testOneJobsProcesses() throws {
        let nothing = open("/dev/null", O_RDWR)
        defer { close(nothing) }
        func start(_ mark: String) throws -> JobProcess {
            var w = walls()
            w.mark = mark
            // One left its parent, and its group.
            return try .start(w.command(["/bin/sh", "-c", "/usr/bin/perl -MPOSIX -e 'fork and exit; POSIX::setsid(); sleep 60' ; sleep 60 & sleep 60"]), in: job, environment: ["PATH": "/usr/bin:/bin"], input: nothing, output: nothing, errors: nothing)
        }
        let a = "A" + UUID().uuidString, b = "B" + UUID().uuidString
        let one = try start(a), two = try start(b)
        defer { JobProcess.end(a, grace: 0); JobProcess.end(b, grace: 0) }
        let until = Date().addingTimeInterval(10)
        while Date() < until, JobSandbox.processes(a).count < 4 || JobSandbox.processes(b).count < 4 { usleep(50_000) }
        XCTAssertEqual(JobSandbox.processes(a).count, 4)
        XCTAssertTrue(JobSandbox.processes(a).contains(one.pid))
        XCTAssertTrue(Set(JobSandbox.processes(a)).isDisjoint(with: JobSandbox.processes(b)))
        XCTAssertTrue(JobProcess.end(a))
        XCTAssertEqual(JobSandbox.processes(a), [])
        XCTAssertNotNil(one.wait(2))
        XCTAssertNil(two.status, "the other goes on")
        XCTAssertEqual(JobSandbox.processes(b).count, 4)
        XCTAssertEqual(JobSandbox.processes("none"), [])
    }

    /// If they can't be made, nothing starts.
    func testNoWallsNoStart() throws {
        var w = walls()
        w.folder = root.appendingPathComponent("not there")
        XCTAssertThrowsError(try w.command(["/usr/bin/true"]))
        w = walls(claude: root.appendingPathComponent("no claude"))
        XCTAssertThrowsError(try w.command(["/usr/bin/true"]))
        // Walls with a hole in them are noticed: what's outside is given as readable.
        XCTAssertThrowsError(try walls(readable: [root]).prove(beside: root))
    }

    /// What skills draw video with. Only where there is one.
    func testABrowserCanDraw() throws {
        let home = FileManager.default.homeDirectoryForCurrentUser, all = JobSandbox.browsers(home: home)
        guard let browser = all.last else { throw XCTSkip("No browser without a window on this Mac") }
        let f = FileManager.default.temporaryDirectory.appendingPathComponent("ftc-draw-" + UUID().uuidString).resolvingSymlinksInPath(), mark = "JOB_draw_" + UUID().uuidString.prefix(6)
        try FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
        defer { JobProcess.end(mark); try? FileManager.default.removeItem(at: f) }
        let box = JobSandbox(folder: f, browsers: all, mark: mark)
        let script = "echo '<body style=background:red>' > a.html; \"$1\" --no-sandbox --user-data-dir=\"$PWD/u\" --screenshot=\"$PWD/s.png\" \"file://$PWD/a.html\""
        let (_, said) = try JobProcess.runAndWait(box.command(["/bin/sh", "-c", script, "sh", browser.path]), in: f, environment: ["HOME": f.path, "TMPDIR": f.path, "PATH": "/usr/bin:/bin"], limit: 60)
        XCTAssertGreaterThan((try? Data(contentsOf: f.appendingPathComponent("s.png")))?.count ?? 0, 100, String(decoding: said.suffix(800), as: UTF8.self))
    }
}
