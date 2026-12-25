// swift-tools-version:6.2
import PackageDescription

// The parts, and what each may use. See docs/ARCHITECTURE.md.
let core: [String: [String]] = [
    "Document": [],
    "Ideas": [],
    "Editing": ["Document"],
    "Capture": ["Document"],
    "Call": ["Document"],
    "Transcription": ["Document"],
    "Render": ["Document"],
    "Assist": ["Document", "Editing"],
    "Jobs": ["Document"],
    "Agents": ["Document", "Editing", "Ideas", "Jobs", "Render", "Transcription"],
    "Interop": ["Document", "Editing", "Render"],
]
let parts = core.keys.sorted().map { Target.Dependency(stringLiteral: $0) }

let package = Package(
    name: "Recorder",
    platforms: [.macOS(.v14)],
    // Only its speech to text: `traits` leaves the rest out.
    dependencies: [.package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.5", traits: [])],
    targets: core.keys.sorted().map { name in
        .target(name: name, dependencies: core[name]!.map { .init(stringLiteral: $0) } + (name == "Transcription" ? [.product(name: "FluidAudio", package: "FluidAudio")] : name == "Jobs" ? ["JobsC"] : []))
    } + [
        // One call to macOS's sandbox that Swift can't make.
        .target(name: "JobsC"),
        .executableTarget(name: "Recorder", dependencies: parts, path: "Sources/App"),
        .executableTarget(name: "opencam-mcp", dependencies: ["Agents", "Document", "Ideas", "Interop", "Jobs"], path: "Sources/MCP"),
        .testTarget(name: "RecorderTests", dependencies: ["Recorder", "opencam-mcp"] + parts),
    ],
    swiftLanguageModes: [.v5]
)
