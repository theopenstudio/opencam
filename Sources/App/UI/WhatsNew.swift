import SwiftUI

/// The What's new guide: a few pages, with a small picture each, that explain what changed and how to work now.
/// It opens by itself once for each edition, after the tour, and again from Help, Settings and the How to card.
enum WhatsNewGuide {
    /// Change this when the guide gets new pages, and it opens by itself once more.
    static let edition = "1.161"
    static let seenKey = "whatsNewSeen"

    struct Page: Identifiable {
        let title: String
        /// SF Symbol for the list on the left.
        let symbol: String
        let lead: String
        let steps: [String]
        let picture: Picture
        /// A How to entry or section with the long version.
        var more: String?
        var id: String { title }
    }

    enum Picture {
        case feedback, models, map, folders, editor, takeGrid, footage, between, archive, versions, recordNote, plan, overlays, review, captions, again
    }

    static func isDue(_ defaults: UserDefaults = .standard) -> Bool { defaults.string(forKey: seenKey) != edition }
    static func markSeen(_ defaults: UserDefaults = .standard) { defaults.set(edition, forKey: seenKey) }

    static let pages: [Page] = [
        .init(title: "New in 1.161", symbol: "person.2", lead: "Start a meeting from Meetings or Studio.",
              steps: ["Click Start meeting and copy your link.", "Type a name or email and choose a recent guest. Check the list before sending."],
              picture: .map, more: "Meetings, step by step"),
        .init(title: "New in 1.159", symbol: "lightbulb", lead: "Tell us what would make OpenCam easier to use.",
              steps: ["Choose Feedback above How to in the sidebar.", "Queue an idea or bug, then check back here to see what shipped."],
              picture: .feedback, more: "Feedback, step by step"),
        .init(title: "New in 1.158", symbol: "wand.and.stars",
              lead: "One editor panel, with AI help for the tool you choose.",
              steps: [
                  "Use the tab icons or open the tool name to switch tools.",
                  "Choose Overlays, then Edit style to guide suggestions.",
                  "Ask Edit with AI for a change and review it before approving.",
                  "Preview a new storyline in AI Re-cut. History keeps your changes."
              ], picture: .editor, more: "Editor panel, step by step"),
        .init(title: "New in 1.157", symbol: "rectangle.on.rectangle",
              lead: "Choose what to show, then fine-tune the cut.",
              steps: [
                  "Add a camera beside the mic. Click End Session, then End and Save in the same bar.",
                  "Click a thumbnail in Studio or Presenter to feature a camera or screen.",
                  "Save to a new project or use Screen recordings. Only live rooms appear.",
                  "Choose Edit for skills or AI Overlays to review suggestions beside the video."
              ], picture: .editor, more: "Focus a source"),
        .init(title: "Switch views while recording", symbol: "rectangle.stack",
              lead: "Choose what fills the frame and see which sources are recording.",
              steps: [
                  "Click a picture in Studio. Look above the preview for screens outside the frame.",
                  "In Presenter, use Follow me to switch as you work. Pin a view to keep it on screen.",
                  "Check Recording under the desk camera. Paused or Waiting means it is not writing new frames.",
                  "In the editor, right-click View and pick Follow Recorded Mouse. Cmd Z undoes it."
              ], picture: .editor, more: "Presenter mode, step by step"),
        .init(title: "Record and organize", symbol: "video.badge.plus",
              lead: "Start a recording at the top and add an angle as you go.",
              steps: [
                  "Click Add camera beside the mic. Open Picture to manage each camera.",
                  "Pause or resume at the top. Click End to confirm or cancel.",
                  "When the take is saved, open Project and choose New Project… to create a folder."
              ], picture: .folders, more: "Second camera while recording"),
        .init(title: "Plan overlays beside the cut", symbol: "bubble.left.and.bubble.right",
              lead: "Switch between your transcript and overlays beside the video.",
              steps: [
                  "Click AI Overlays in the editor header. Click again to close it.",
                  "Choose when to add something, then type your request or edit a quick prompt.",
                  "Click a timestamp to preview the moment. Approve or reject on the right of that suggestion."
              ], picture: .overlays, more: "Suggest Notes, step by step"),
        .init(title: "Find your take", symbol: "sparkles",
              lead: "Find the right take and leave your edit ready to resume.",
              steps: [
                  "Browse by day. Rest on a picture for a silent preview and move across it to skim.",
                  "Choose Editing or No edit planned. Use the thumbs to pick or pass.",
                  "Pin a take or select several to group them in a project or stack alternate recordings.",
                  "Resume edit opens the saved cut. New shoot takes you to Studio for a separate recording."
              ], picture: .takeGrid, more: "Review takes, step by step"),
        .init(title: "Editing tools", symbol: "scissors",
              lead: "Choose the AI for your edit, then try a different cut without losing the first.",
              steps: [
                  "In Settings, open AI and choose Connections to set your plan and model.",
                  "In the Cutting room, start a skill on the open take or ask for overlay ideas.",
                  "Save versions as you go. Compare them before you export."
              ], picture: .editor, more: "What's new guide"),
        .init(title: "Choose a model", symbol: "slider.horizontal.3",
              lead: "Set a model for each plan in Settings, AI, Connections.",
              steps: [
                  "Choose your default AI and the model to use with it.",
                  "To give one task a different model, open its AI settings and change Model.",
                  "Check Automatic plan fallback before sending private text. A retry can share it with the other connected provider."
              ], picture: .models, more: "Pick the AI for a feature"),
        .init(title: "Use a skill", symbol: "star",
              lead: "Give the editor a recipe and a specific result to aim for.",
              steps: [
                  "Pick your skills folder in Settings, Content. Each skill lives in a folder with a SKILL.md file.",
                  "Click Edit. Choose Tighten the cut, Make a short or All skills, then review the selected plan.",
                  "Try “Keep the strongest opening and trim repeated lines.” Follow the work in Jobs."
              ], picture: .review, more: "Edit with skill, step by step"),
        .init(title: "Refine the ideas", symbol: "bubble.left.and.bubble.right",
              lead: "In AI Review, choose My overlay style to describe your logos, colors, type and motion.",
              steps: [
                  "Click Suggest Notes to see ideas from the words you kept.",
                  "Use Revise notes to refine a selection. Try “Keep the logo and shorten the headline.”",
                  "Review the changed notes. Your drafts stay with the edit when you close it."
              ], picture: .plan, more: "Suggest Notes, step by step"),
        .init(title: "Approve before making", symbol: "checkmark.circle",
              lead: "A suggestion is a draft. You decide what goes into the job.",
              steps: [
                  "Click a time to see the moment. Edit, approve or reject the idea.",
                  "Check Make Approved Overlays before Start. Choose a skill. ChatGPT can add GIFs and chat graphics.",
                  "Open Jobs for progress and the result."
              ], picture: .overlays, more: "Suggest Notes, step by step"),
        .init(title: "Add another note", symbol: "note.text.badge.plus",
              lead: "Keep a second instruction at the same time as the first.",
              steps: [
                  "Type the first note and press Enter.",
                  "Right-click the picture or a note bar and choose Add Another Note Here. You can also press W again.",
                  "Select the box or bar you want to shorten before choosing End here."
              ], picture: .recordNote, more: "Add a note, step by step"),
        .init(title: "Watch a live edit", symbol: "play.rectangle",
              lead: "Live edit with Claude is a separate option that uses your Claude plan.",
              steps: [
                  "Choose AI Overlays, then Live with Claude. Try “Add a small title when I introduce the demo.”",
                  "Check the take and version, then click Start live edit. Watch the timeline as each batch arrives.",
                  "Use Stop to halt new changes. Check the Undo label before undoing the last action."
              ], picture: .overlays, more: "Live overlays, step by step"),
        .init(title: "Save your take", symbol: "folder",
              lead: "Give a finished recording a name and a project.",
              steps: [
                  "Choose an existing project or create one.",
                  "Save the first version before trying another edit."
              ], picture: .folders, more: "Save a version"),
        .init(title: "Compare edits", symbol: "square.stack.3d.up",
              lead: "Press Command S to save an edit with a name you will recognize.",
              steps: [
                  "Try “First cut” and “Short opening” for two versions.",
                  "Open the versions menu to compare your edits and choose which to continue."
              ], picture: .versions, more: "Save a version"),
        .init(title: "Find this again", symbol: "questionmark.circle",
              lead: "This guide opens once after an update. It is always here when you want it.",
              steps: [
                  "Help menu, What's New in OpenCam.",
                  "Settings, General, What's new.",
                  "The How to card, What's new. Press ? anywhere for the How to card.",
              ],
              picture: .again),
    ]
}

/// Drawn over the window like the How to card, so it never blocks the window behind it in a sheet.
struct WhatsNewOverlay: View {
    @ObservedObject var model: AppModel
    @Environment(\.fit) private var fit

    private var index: Int { min(max(model.whatsNewPage, 0), WhatsNewGuide.pages.count - 1) }
    private var page: WhatsNewGuide.Page { WhatsNewGuide.pages[index] }

    var body: some View {
        ZStack {
            Color.black.opacity(0.35).contentShape(Rectangle()).onTapGesture { model.closeWhatsNew() }
            VStack(spacing: 0) {
                HStack {
                    Text("What's new in OpenCam").font(.system(size: 28 * fit, weight: .light))
                    Spacer()
                    Button { model.closeWhatsNew() } label: {
                        HStack(spacing: 6) { Text("Close"); KeyCap("Esc") }
                    }
                    .buttonStyle(.pill).focusable(false).help("Closes the guide. It is in the Help menu whenever you want it.")
                }
                .padding(20)
                Rectangle().fill(.white.opacity(0.14)).frame(height: 1)
                HStack(alignment: .top, spacing: 0) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(Array(WhatsNewGuide.pages.enumerated()), id: \.element.id) { i, p in
                                Button { model.whatsNewPage = i } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: p.symbol).frame(width: 18)
                                        Text(p.title).lineLimit(2).multilineTextAlignment(.leading)
                                    }
                                    .font(.system(size: 13.5, weight: .medium))
                                    .padding(.horizontal, 10).padding(.vertical, 6)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(i == index ? Color.white.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain).focusable(false)
                            }
                        }
                        .padding(12)
                    }
                    .frame(width: 252)
                    Rectangle().fill(.white.opacity(0.14)).frame(width: 1)
                    VStack(spacing: 0) {
                        ScrollView {
                            WhatsNewPageView(page: page).padding(24).id(page.id)
                        }
                        Rectangle().fill(.white.opacity(0.14)).frame(height: 1)
                        HStack(spacing: 10) {
                            if let more = page.more {
                                Button("Read more in How to") { model.closeWhatsNew(); model.explain(more) }
                                    .buttonStyle(.kitLink).focusable(false).help("Opens the How to card at this feature.")
                            }
                            Spacer()
                            Text("\(index + 1) of \(WhatsNewGuide.pages.count)").font(.system(size: 12)).foregroundStyle(.quiet)
                            Button("Back") { model.whatsNewPage = index - 1 }
                                .buttonStyle(.pill).focusable(false).disabled(index == 0).help("The page before. Or press the left arrow.")
                            if index < WhatsNewGuide.pages.count - 1 {
                                Button("Next") { model.whatsNewPage = index + 1 }
                                    .buttonStyle(.pillMain).focusable(false).help("The next page. Or press the right arrow.")
                            } else {
                                Button("Done") { model.closeWhatsNew() }
                                    .buttonStyle(.pillMain).focusable(false).help("Closes the guide.")
                            }
                        }
                        .padding(.horizontal, 20).padding(.vertical, 14)
                    }
                }
            }
            .floatingGlass()
            .frame(maxWidth: 920, maxHeight: 720)
            .padding(32 * fit * fit)
        }
    }
}

private struct WhatsNewPageView: View {
    @Environment(\.fit) private var fit
    let page: WhatsNewGuide.Page
    /// The narrowest a picture is laid out.
    private static let drawn = 590.0

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if page.picture == .feedback, let notes = try? ProductFeedback.read(ProductFeedback.folder), !notes.isEmpty {
                FeedbackHistory(notes: notes, results: ProductFeedback.Results.load(ProductFeedback.folder))
            }
            Text(page.title).font(.system(size: 24, weight: .light))
            Text(page.lead).font(.system(size: 15)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            // Drawn for the big window, and the whole drawing gets smaller in a small one.
            GeometryReader { g in
                GuidePicture(kind: page.picture)
                    .frame(width: max(g.size.width, Self.drawn), height: 190)
                    .scaleEffect(min(1, g.size.width / Self.drawn))
                    .position(x: g.size.width / 2, y: g.size.height / 2)
            }
            .frame(height: 190 * fit)
                .padding(14 * fit)
                .background(.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Kit.line).allowsHitTesting(false))
            VStack(alignment: .leading, spacing: 9) {
                ForEach(page.steps, id: \.self) { step in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        if step.first?.isNumber != true {
                            Circle().fill(.white.opacity(0.6)).frame(width: 5, height: 5).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 2.5 }
                        }
                        Text(step).font(.system(size: 14.5)).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

// MARK: Pictures

/// Small drawings of the window, made of the kit's shapes. Not screenshots, so they never go stale with the look.
private struct GuidePicture: View {
    let kind: WhatsNewGuide.Picture

    var body: some View {
        switch kind {
        case .models:
            VStack(spacing: 10) {
                box("Default AI", symbol: "slider.horizontal.3")
                HStack { box("Claude model"); box("ChatGPT model") }
                Image(systemName: "arrow.down")
                HStack { box("Clean up"); box("Fillers"); box("Scripts") }
            }
        case .feedback:
            VStack(spacing: 12) {
                box("Feedback", symbol: "lightbulb")
                Image(systemName: "arrow.down")
                box("Queue feedback")
                Image(systemName: "arrow.down")
                box("Your feedback")
            }
        case .map: map
        case .folders: folders
        case .editor: editor(footage: false)
        case .takeGrid:
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    box("Today", symbol: "calendar")
                    Spacer()
                    box("New shoot", symbol: "record.circle")
                }
                HStack(spacing: 12) {
                    ForEach(["Editing", "Recorded", "No edit planned"], id: \.self) { stage in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Image(systemName: stage == "Editing" ? "pin.fill" : "circle")
                                Spacer()
                                Image(systemName: stage == "Editing" ? "hand.thumbsup.fill" : "hand.thumbsup")
                                Image(systemName: "hand.thumbsdown")
                            }
                            Text(stage).font(.kit(.row))
                            Text(stage == "Editing" ? "3 cuts · Resume edit" : "0 cuts").foregroundStyle(.quiet)
                        }.font(.kit(.small)).padding(12).frame(maxWidth: .infinity, alignment: .leading).plate()
                    }
                }
            }
        case .footage: editor(footage: true)
        case .between: between
        case .archive: archive
        case .versions: versions
        case .recordNote: recordNote
        case .plan: plan
        case .overlays: overlays
        case .review: review
        case .captions: captions
        case .again: again
        }
    }

    // A box with a word in it.
    private func box(_ text: String, symbol: String? = nil, fill: Color = Kit.fill, stroke: Color = Kit.line, dashed: Bool = false) -> some View {
        HStack(spacing: 5) {
            if let symbol { Image(systemName: symbol) }
            Text(text).lineLimit(1).minimumScaleFactor(0.7)
        }
        .font(.system(size: 12, weight: .medium))
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(fill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(stroke, style: StrokeStyle(lineWidth: 1.2, dash: dashed ? [5, 4] : [])))
    }

    private var arrow: some View { Image(systemName: "arrow.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(.quiet) }

    private var map: some View {
        VStack(spacing: 14) {
            HStack(spacing: 8) {
                box("Record", symbol: "record.circle")
                arrow
                box("Notes", symbol: "pencil")
                arrow
                box("Cut", symbol: "scissors")
                arrow
                box("Make Overlays", symbol: "wand.and.stars", fill: Kit.amber.opacity(0.25))
                arrow
                box("Review", symbol: "eye")
            }
            HStack(spacing: 8) {
                box("Projects", symbol: "folder")
                box("Footage", symbol: "film.stack")
                box("Versions", symbol: "square.stack.3d.up")
                box("Captions", symbol: "captions.bubble")
            }
            .opacity(0.85)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var folders: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                box("All Takes  24", symbol: "square.grid.2x2", fill: Kit.on)
                box("Unsorted  3", symbol: "tray")
                box("Series  9", symbol: "folder")
                box("Tips  12", symbol: "folder", stroke: Kit.amber)
                box("New Project", symbol: "plus", dashed: true)
            }
            HStack(spacing: 10) {
                ForEach(0..<4) { i in
                    RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Kit.fill).frame(width: 92, height: 56)
                        .overlay(alignment: .bottomLeading) { Text(["Series", "Tips", "Series", "Unsorted"][i]).font(.system(size: 10)).foregroundStyle(.quiet).padding(6) }
                        .offset(y: i == 3 ? -8 : 0)
                        .overlay(alignment: .topTrailing) { if i == 3 { Image(systemName: "hand.point.up.left.fill").offset(x: -14, y: -14) } }
                }
            }
            Text("Drag a take onto a folder to move it.").font(.system(size: 12)).foregroundStyle(.quiet)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func editor(footage: Bool) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 0) {
                if footage {
                    VStack(spacing: 4) {
                        Text("Footage").font(.system(size: 10, weight: .semibold))
                        HStack(spacing: 4) { tile(on: footage); tile(on: false) }
                        HStack(spacing: 4) { tile(on: false); tile(on: false) }
                    }
                    .padding(6).frame(width: 110).frame(maxHeight: .infinity, alignment: .top)
                    .background(Kit.fill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                } else {
                    pane("Editor panel", lines: true).frame(width: 110)
                }
                handle
                pane(footage ? "" : "Video", lines: false)
                    .overlay {
                        if footage {
                            RoundedRectangle(cornerRadius: 6).strokeBorder(.white.opacity(0.8), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                                .frame(width: 70, height: 44).overlay(Text("Lies on top").font(.system(size: 9)))
                                .offset(x: 30, y: -14)
                        }
                    }
            }
            Capsule().fill(.white.opacity(0.85)).frame(width: 40, height: 4)
            RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Kit.fill).frame(height: 30)
                .overlay(alignment: .leading) { Text("Timeline").font(.system(size: 10)).foregroundStyle(.quiet).padding(.leading, 8) }
        }
        .overlay(alignment: .topLeading) {
            if footage {
                Image(systemName: "arrow.left").font(.system(size: 16, weight: .bold)).foregroundStyle(Kit.amber)
                    .offset(x: 0, y: 0).frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, 118).padding(.top, 30)
            }
        }
    }

    private var handle: some View { Capsule().fill(.white.opacity(0.85)).frame(width: 4, height: 40).padding(.horizontal, 5) }

    private func pane(_ title: String, lines: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 10, weight: .semibold))
            if lines { ForEach(0..<5) { i in Capsule().fill(.white.opacity(0.3)).frame(width: i % 2 == 0 ? 80 : 60, height: 4) } }
            Spacer(minLength: 0)
        }
        .padding(6).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(lines ? Kit.fill : Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func tile(on: Bool) -> some View {
        RoundedRectangle(cornerRadius: 4).fill(on ? Kit.amber.opacity(0.6) : .white.opacity(0.22)).frame(width: 44, height: 28)
    }

    private var between: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("On a split: Goes in between").font(.system(size: 12, weight: .semibold))
                HStack(spacing: 0) {
                    part("Take", width: 150)
                    Rectangle().fill(Kit.amber).frame(width: 3, height: 34).padding(.horizontal, 3)
                    part("Clip", width: 80, fill: Kit.amber.opacity(0.35))
                    part("Take, plays later", width: 170).padding(.leading, 6)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Anywhere else: Lies on top").font(.system(size: 12, weight: .semibold))
                ZStack(alignment: .topLeading) {
                    part("Take", width: 410).padding(.top, 20)
                    RoundedRectangle(cornerRadius: 6).strokeBorder(.white.opacity(0.85), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                        .frame(width: 90, height: 18).overlay(Text("Clip").font(.system(size: 10)))
                        .offset(x: 160)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func part(_ text: String, width: Double, fill: Color = Kit.fill) -> some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous).fill(fill).frame(width: width, height: 34)
            .overlay(Text(text).font(.system(size: 11)).lineLimit(1))
    }

    private var archive: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "archivebox")
                Text("Archive").font(.system(size: 13, weight: .semibold))
                Spacer()
                Text("Not connected").font(.system(size: 12)).foregroundStyle(Kit.warn)
            }
            .padding(10).background(Kit.fill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .frame(maxWidth: 420)
            HStack(spacing: 8) { ForEach(0..<5) { _ in RoundedRectangle(cornerRadius: 6).fill(.white.opacity(0.22)).frame(width: 74, height: 46) } }
            Text("Your footage. Nothing from the archive is mixed in.").font(.system(size: 12)).foregroundStyle(.quiet)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var versions: some View {
        HStack(spacing: 40) {
            ZStack {
                ForEach(0..<3) { i in
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(white: 0.24 + Double(i) * 0.08))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Kit.line))
                        .frame(width: 150, height: 90)
                        .overlay(alignment: .topLeading) { Text(["Long cut", "Fast cut", "Final"][i]).font(.system(size: 11)).padding(.horizontal, 9).padding(.vertical, 5) }
                        .offset(x: Double(i - 1) * 14, y: Double(i - 1) * 24)
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) { KeyCap("Cmd S"); Text("Save version").font(.system(size: 13)) }
                box("3 versions", symbol: "chevron.down")
                Text("Switch any time. Nothing is lost.").font(.system(size: 12)).foregroundStyle(.quiet)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var recordNote: some View {
        HStack(spacing: 22) {
            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.black.opacity(0.4)).frame(width: 260, height: 150)
                .overlay(alignment: .topLeading) {
                    HStack(spacing: 5) { Circle().fill(Kit.red).frame(width: 8, height: 8); Text("REC 2:14").font(.system(size: 10, weight: .semibold)) }.padding(8)
                }
                .overlay {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Logo of the company here").font(.system(size: 11))
                        HStack(spacing: 6) { Text("Logo").font(.system(size: 10)).padding(.horizontal, 6).padding(.vertical, 2).background(Kit.on, in: Capsule()); Text("End now").font(.system(size: 10, weight: .semibold)).padding(.horizontal, 6).padding(.vertical, 2).background(Kit.amber.opacity(0.4), in: Capsule()) }
                    }
                    .padding(8).background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 8)).offset(x: 30, y: 10)
                }
            VStack(alignment: .leading, spacing: 8) {
                Label("Double-click the picture", systemImage: "cursorarrow.click.2")
                Label("Type, then Enter", systemImage: "keyboard")
                Label("End now when it's over", systemImage: "stop.circle")
            }
            .font(.system(size: 12.5))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var plan: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                noteCard("The tweet where Sam says this", tag: "Screenshot", place: "Full screen", link: true)
                noteCard("Our logo", tag: "Logo", place: "Beside me", link: false)
                noteCard("Open with a bar door", tag: "Transition", place: "Full screen", link: false)
            }
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 6).fill(Kit.fill).frame(height: 18)
                HStack(spacing: 0) {
                    Capsule().fill(Kit.amber.opacity(0.7)).frame(width: 60, height: 8).padding(.leading, 20)
                    Capsule().fill(Kit.amber.opacity(0.7)).frame(width: 40, height: 8).padding(.leading, 70)
                    Capsule().fill(Kit.amber.opacity(0.7)).frame(width: 90, height: 8).padding(.leading, 60)
                }
            }
            Text("Each bar is a note. Its length is how long the overlay shows.").font(.system(size: 12)).foregroundStyle(.quiet)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func noteCard(_ words: String, tag: String, place: String, link: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(words).font(.system(size: 11.5)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 4) {
                chip(tag, on: true)
                chip(place, on: false)
                if link { Image(systemName: "link").font(.system(size: 10)) }
            }
        }
        .padding(8).frame(width: 184, alignment: .leading)
        .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func chip(_ text: String, on: Bool) -> some View {
        Text(text).font(.system(size: 9.5, weight: .medium)).lineLimit(1)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(on ? Kit.on : Kit.fill, in: Capsule())
    }

    private var overlays: some View {
        HStack(spacing: 8) {
            box("Notes", symbol: "pencil")
            arrow
            VStack(alignment: .leading, spacing: 4) {
                Text("What Claude will get").font(.system(size: 11, weight: .semibold))
                ForEach(["0:04  Transition  Bar door", "0:12  Screenshot  link", "0:31  Sound  whoosh"], id: \.self) { Text($0).font(.system(size: 10, design: .monospaced)) }
            }
            .fixedSize()
            .padding(8).background(Kit.fill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            arrow
            box("Start", fill: .white.opacity(0.85)).foregroundStyle(Color(hex: 0x1a1c22))
            arrow
            VStack(spacing: 8) {
                box("Job checks frames", symbol: "checkmark.seal")
                arrow.rotationEffect(.degrees(90))
                box("Layers", symbol: "square.3.layers.3d")
            }
            .fixedSize()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var review: some View {
        HStack(spacing: 18) {
            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.black.opacity(0.4)).frame(width: 230, height: 140)
                .overlay {
                    RoundedRectangle(cornerRadius: 6).fill(.white.opacity(0.85)).frame(width: 90, height: 56)
                        .overlay(Text("the real post").font(.system(size: 10)).foregroundStyle(Color(hex: 0x1a1c22)))
                        .offset(x: 40, y: -20)
                }
                .overlay(alignment: .bottomLeading) { Image(systemName: "play.fill").padding(8) }
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Text("Make the post smaller and later").font(.system(size: 12)).foregroundStyle(.quiet)
                    Image(systemName: "arrow.up.circle.fill")
                }
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(Kit.fill, in: Capsule())
                Text("Say what to change").font(.system(size: 11)).foregroundStyle(.quiet)
                box("Take back all", symbol: "arrow.uturn.backward")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var captions: some View {
        HStack(spacing: 18) {
            ForEach(Array([("Editorial", "money", true), ("Magazine", "never", false), ("Soft pill", "today", false)].enumerated()), id: \.offset) { _, s in
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.black.opacity(0.45)).frame(width: 130, height: 150)
                    .overlay {
                        Group {
                            if s.0 == "Soft pill" {
                                Text(s.1).font(.system(size: 22, weight: .bold)).foregroundStyle(Color(hex: 0x1a1c22))
                                    .padding(.horizontal, 8).padding(.vertical, 2).background(Color(hex: 0xffe066), in: Capsule())
                            } else {
                                Text(s.1).font(.system(size: 26, weight: .regular, design: .serif)).italic()
                                    .foregroundStyle(s.2 ? Color(hex: 0xe9c46a) : .white)
                            }
                        }
                        .offset(y: 28)
                    }
                    .overlay(alignment: .top) { Text(s.0).font(.system(size: 10)).foregroundStyle(.quiet).padding(6) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var again: some View {
        HStack(spacing: 12) {
            box("Help", symbol: "questionmark.circle")
            arrow
            box("What's New in OpenCam", fill: Kit.on)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
