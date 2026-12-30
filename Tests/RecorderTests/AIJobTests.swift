@testable import Document
@testable import Jobs
@testable import Recorder
import SwiftUI
import XCTest

final class AIJobTests: XCTestCase {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    override func tearDown() { try? FileManager.default.removeItem(at: root) }

    func testVideoRequestsAndGatewayNames() throws {
        try AIActivity.$root.withValue(root) {
            let history = JobHistory(), store = JobStore(root: root)
            let clip = root.appendingPathComponent("A/take.mov"), request = UUID()
            func start(_ name: String, _ url: URL, _ batch: UUID?) -> AIActivity {
                AIActivity(name, take: url, tool: "AI gateway", location: "Third party · OpenAI", requestID: batch)
            }
            let work = start("Clean up", clip, request)
            start("Fillers", clip, request).finish()
            start("Clean up", clip, nil).finish("Stopped", stopped: true)
            start("Clean up", root.appendingPathComponent("B/take.mov"), nil).finish()
            let live = history.read(store)
            let rows = JobRow.rows(live)
            XCTAssertEqual(rows.count, 2)
            let video = try XCTUnwrap(rows.first { $0.video == clip })
            XCTAssertEqual(video.face.id, work.id)
            XCTAssertEqual(JobRow.requests(video.jobs).map { $0.jobs.count }.sorted(), [1, 2])
            XCTAssertTrue(JobRow.Filter(text: "ChatGPT").fits(video.face.job))
            XCTAssertTrue(video.face.job.activitySteps.first?.title.contains("ChatGPT") == true)
            work.finish()
            let finished = history.read(store)
            XCTAssertEqual(JobRow.counts(finished), "Nothing is running")
            let matches = JobRow.sections(finished, .init(show: .stopped)).flatMap(\.rows).flatMap(\.jobs)
            XCTAssertEqual(matches.map(\.job.state), [.stopped])
        }
    }

    func testFeatureRunsAreVisibleWithoutEnablingClaude() throws {
        try AIActivity.$root.withValue(root) {
            let history = JobHistory(), store = JobStore(root: root)
            let work = AIActivity("Home answer", tool: "Claude Code", location: "Third party · Anthropic")
            work.used("mcp__opencam__list_ideas")
            let live = try XCTUnwrap(history.read(store).first?.job)
            XCTAssertEqual(live.state, .working)
            XCTAssertFalse(live.canStop)
            XCTAssertTrue(live.toolsUsed.contains("list_ideas"))
            work.finish("Stopped", stopped: true)
            work.finish("Never")
            let found = try XCTUnwrap(history.read(store).first)
            XCTAssertEqual(found.job.state, .stopped)
            XCTAssertFalse(found.job.canContinue)
            XCTAssertTrue(JobStory.text(found).contains("list_ideas · OpenCam"))
            XCTAssertTrue(store.all().isEmpty)
        }
    }

    func testUsageIsSearchableAndScrubbed() throws {
        let store = JobStore(root: root)
        let job = Job(sentence: "Cut the take", skill: .init(name: "cut", folder: "/skills/cut"))
        let f = try store.make(job, in: Package.url("Inbox", in: root))
        var stream = ClaudeStream(folder: f.folder)
        let line = #"{"type":"assistant","message":{"content":[{"type":"tool_use","id":"read","name":"Read","input":{"file_path":"/skills/light/SKILL.md"}}]}}"#
        guard case let .step(step)? = stream.read(Data(line.utf8)).first else { return XCTFail() }
        try JobLog.add(step, to: f.log)
        try JobStore.change(f.folder) { $0.state = .working }
        let desk = JobDesk(store: store, mine: f.folder, isOn: { true })
        _ = try desk.log(nil, .init(.tool, "Made picture", location: "https://higgsfield.ai?key=hiddenvalue"), tool: "Higgsfield", progress: nil)
        _ = try desk.maySpend(nil, 1, on: "Unused", why: nil)
        let read = try XCTUnwrap(JobHistory(directory: nil).read(store).first)
        XCTAssertTrue(JobRow.Filter(text: "higgs light", skill: "light", process: "Skill", tool: "Higgsfield").fits(read.job))
        XCTAssertFalse(JobRow.Filter(skill: "absent").fits(read.job))
        XCTAssertFalse(read.job.toolsUsed.contains("Unused"))
        let text = JobStory.text(read)
        XCTAssertTrue(text.contains("Higgsfield"))
        XCTAssertTrue(text.contains("(reported)"))
        XCTAssertTrue(text.contains("/skills/light"))
        XCTAssertFalse(try String(contentsOf: f.log, encoding: .utf8).contains("hiddenvalue"))
    }

    func testRatingsAreIndependentAndMoveWithoutBeingLost() throws {
        let training = TrainingFolder(root: root)
        var job = Job(sentence: "Do something", skill: .init(name: "../../secret"))
        job.usage = JobUsage.summary(job, [])
        let one = JobFeedback(job, version: 2, good: false, note: "The crop. password=hiddenvalue")
        try one.save(in: training)
        try JobFeedback(job, version: nil, good: true, note: "").save(in: training)
        for stage in JobFeedback.Stage.allCases {
            job.feedback = JobFeedback.read(training)[job.id] ?? []
            XCTAssertEqual(job.feedback.count, 2)
            let entry = try XCTUnwrap(job.feedback.first { $0.id == one.id })
            XCTAssertFalse(entry.note.contains("hiddenvalue"))
            XCTAssertEqual(entry.version, 2)
            XCTAssertTrue(entry.file!.resolvingSymlinksInPath().path.hasPrefix(training.jobFeedback.resolvingSymlinksInPath().path + "/"), "\(entry.file!) should be inside \(training.jobFeedback)")
            if entry.stage != stage { try entry.move(to: stage, in: training) }
            job.feedback = JobFeedback.read(training)[job.id] ?? []
            XCTAssertTrue(JobRow.Filter(text: "crop", rating: "Good", stage: stage).fits(job))
            XCTAssertFalse(JobRow.Filter(rating: "Unrated").fits(job))
        }
        XCTAssertTrue(training.clear().isEmpty)
        XCTAssertTrue(JobFeedback.read(training).isEmpty)
    }
}

extension AIJobTests {
    func testPastLogsAndSummaryCountOnlyRealCallsOncePerJob() throws {
        let store = JobStore(root: root)
        var job = Job(sentence: "Review this")
        job.state = .done
        let found = try store.make(job, in: Package.url("Inbox", in: root))
        try JobLines.add(Data(#"{"type":"system","subtype":"init","tools":["Unused"]}"#.utf8), to: found.raw)
        let call = #"{"type":"assistant","message":{"content":[{"type":"tool_use","name":"mcp__opencam__log_step","input":{"tool":"Higgsfield"}},{"type":"tool_use","name":"Bash"}]}}"#
        for _ in 0..<2 { try JobLines.add(Data(call.utf8), to: found.raw) }
        let read = try XCTUnwrap(JobHistory(directory: nil).read(store).first?.job)
        XCTAssertFalse(read.toolsUsed.contains("Unused"))
        XCTAssertTrue(read.toolsUsed.contains("Bash"))
        XCTAssertTrue(read.toolsUsed.contains("log_step"))
        XCTAssertTrue(read.usage.contains { $0.name == "Higgsfield" && $0.reported })
        XCTAssertEqual(JobUsage.counts([read]).first(where: { $0.entry.name == "Bash" })?.count, 1)
    }

    @MainActor
    func testJobPageReloadsFeedbackAndPrivacySurvivesStudioExport() async throws {
        let training = TrainingFolder(root: root.appendingPathComponent("Training"))
        let dir = root.appendingPathComponent("AI Jobs")
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let center = AIActivity.$root.withValue(dir) { JobCenter(defaults: defaults, claude: { nil }, footage: nil) }
        defer { center.quit() }
        center.use(root, training: training)
        AIActivity.$root.withValue(dir) {
            AIActivity("Frame expansion", tool: "KIE", location: "Third party · kie.ai").finish("No image", failed: true)
        }
        for _ in 0..<100 where center.all.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        let found = try XCTUnwrap(center.all.first)
        center.open(found.id)
        let page = try XCTUnwrap(center.page)
        try center.rate(page.job, version: nil, good: false, note: "private critique")
        for _ in 0..<100 where page.job.feedback.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        let rating = try XCTUnwrap(page.job.feedback.first)
        XCTAssertEqual(page.job.state, .failed)
        XCTAssertFalse(JobStory.text(page.found).contains("private critique"))
        center.move(rating, to: .current)
        for _ in 0..<100 where page.job.feedback.first?.stage != .current { try await Task.sleep(for: .milliseconds(20)) }
        center.close()
        center.open(found.id)
        XCTAssertEqual(center.page?.job.feedback.first?.stage, .current)
        for _ in 0..<100 where center.page?.summary.isEmpty == true { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(center.page?.summary, "No image")
        XCTAssertFalse(page.job.canContinue)
    }
}


extension AIJobTests {
    @MainActor
    func testFeaturePageShots() async throws {
        guard let path = ProcessInfo.processInfo.environment["AI_JOB_SHOTS"] else { throw XCTSkip("Set AI_JOB_SHOTS to review the screens") }
        _ = NSApplication.shared
        let model = AppModel.shared, training = TrainingFolder(root: root.appendingPathComponent("Training"))
        AIActivity.$root.withValue(root) {
            AIActivity("Frame expansion", title: "Frame expansion · Office", tool: "KIE", location: "Third party · kie.ai", model: "GPT Image 2.6").finish("Made 2 of 2 room options.")
        }
        var f = try XCTUnwrap(JobHistory(directory: root).read(JobStore(root: root)).first)
        try JobFeedback(f.job, version: nil, good: false, note: "The light on the desk changed.").save(in: training)
        f.job.feedback = JobFeedback.read(training)[f.id] ?? []
        let page = JobPage(f)
        await page.read(f)
        func shoot(_ view: some View, _ name: String, _ width: CGFloat, _ height: CGFloat) async throws {
            let host = NSHostingView(rootView: view.frame(width: width, height: height).preferredColorScheme(.dark))
            let window = NSWindow(contentRect: .init(x: 0, y: 0, width: width, height: height), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(400))
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path).appendingPathComponent(name + ".png"))
        }
        let demo = AIActivity.$root.withValue(root) {
            let clip = root.appendingPathComponent("Desk tour.mov"), batch = UUID()
            for process in ["Fillers", "Repeats", "Clean up"] {
                let run = AIActivity(process, take: clip, tool: "AI gateway", location: "Third party · OpenAI", requestID: batch)
                run.step("Reading the transcript")
                run.finish("Completed")
            }
            return AppModel(engine: PretendEngine())
        }
        demo.jobs.use(root, training: training, notes: root.appendingPathComponent("notes"))
        defer { demo.jobs.quit() }
        for _ in 0..<100 where demo.jobs.all.count < 4 { try await Task.sleep(for: .milliseconds(50)) }
        let video = try XCTUnwrap(JobRow.rows(demo.jobs.all).first { $0.video != nil })
        let request = try XCTUnwrap(JobRow.requests(video.jobs).first)
        XCTAssertEqual(request.jobs.count, 3)
        func scene(_ ids: Set<String>, _ caption: String = "") -> some View {
            JobsRoom(model: demo, expanded: ids).padding(24).background(LinearGradient(colors: [Color(hex: 0x224c77), Color(hex: 0x483c57)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(alignment: .bottom) {
                    if !caption.isEmpty {
                        Text(caption).font(.system(size: 22, weight: .semibold)).foregroundStyle(.white)
                            .padding(10).background(.black.opacity(0.85), in: Capsule()).padding(.bottom, 18)
                    }
                }
        }
        try await shoot(scene([], "Open a video to see its jobs."), "videos", 1280, 720)
        try await shoot(scene([video.id], "Expand a Clean up run."), "requests", 1280, 720)
        let both: Set<String> = [video.id, request.id]
        try await shoot(scene(both, "Select a job to read its log."), "parts", 1280, 720)
        demo.jobs.open(try XCTUnwrap(request.jobs.first { $0.job.process == "Clean up" }).id, inPanel: true)
        try await shoot(scene(both, "Expand related jobs to compare their logs."), "log", 1280, 720)
        try await shoot(scene(both).environment(\.fit, Fit.of(Fit.smallest)), "small", 620, 540)
        try await shoot(JobPageView(model: model, jobs: model.jobs, library: model.library, page: page).padding().background(Color.blue), "feature", 800, 600)
        try await shoot(JobUsageSummary(jobs: [f.job]).background(Color.black), "usage", 390, 430)
        try await shoot(Form { TrainingSettings(folder: training) }.formStyle(.grouped), "training", 610, 300)
    }
}
