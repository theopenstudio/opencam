import SwiftUI

/// The switch for jobs, beside the other things agents may do.
struct WorkSettings: View {
    @ObservedObject var jobs: JobCenter
    @AppStorage(JobCenter.atOnceKey) private var atOnce = 2
    @Environment(\.stubbed) private var stubbed

    var body: some View {
        let on = stubbed == nil && jobs.isOn
        Toggle("Let Claude work in the background", isOn: Binding(get: { on }, set: { jobs.turn(on: $0) }))
            .help(HelpCatalog.tip("Let Claude work in the background"))
        if on {
            if jobs.block == .noClaude { Text("Background jobs need Claude Code on this Mac, and it isn't here.").font(.callout).foregroundStyle(Kit.amber) }
            Stepper("Jobs at once: \(atOnce)", value: $atOnce, in: 1...4).help("The others wait for their turn. Only one renders at a time.")
        }
        Text("Claude can read the takes you give a job, and save only in the job's folder. It can't change a recording, post, or send for you. It asks before paid tools cost more than $5 in a job. What it reads goes to Anthropic.")
            .font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
    }
}
