import Ideas

/// Hints for the installed skill catalog. A missing recipe is never executed by name.
enum EditStage: String, CaseIterable, Identifiable {
    case tighten = "Tighten the cut"
    case short = "Make a short"
    case overlays = "Add overlays"
    case all = "All skills"

    var id: Self { self }
    var recipes: [String] {
        switch self {
        case .tighten: ["talking-head-cut", "short-form-cut"]
        case .short: ["short-form-cut", "talking-head-reels", "talking-head-cut"]
        case .overlays: ["overlay-plan", "asset-kit", "motion-lab", "motion-reel", "short-form-cut"]
        case .all: []
        }
    }

    func matches(_ skills: [Skill]) -> [Skill] {
        if self == .all { return skills }
        return recipes.flatMap { id in skills.filter { $0.id == id } }
    }

    var direction: String {
        switch self {
        case .tighten: "Trim repeated starts and long pauses. Keep the strongest complete thoughts and preserve the existing cuts."
        case .short: "Keep a self-contained short with a clear hook and payoff. Mark cuts on this take for review. Do not publish."
        case .overlays: "Add editable overlays using the supplied instructions. Preserve all cuts."
        case .all: ""
        }
    }
}
