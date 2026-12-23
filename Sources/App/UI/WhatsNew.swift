import SwiftUI

/// The What's new guide: a few pages, with a small picture each, that explain what changed and how to work now.
/// It opens by itself once for each edition, after the tour, and again from Help, Settings and the How to card.
enum WhatsNewGuide {
    /// Change this when the guide gets new pages, and it opens by itself once more.
    static let edition = "1.97"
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
        case map, folders, editor, footage, between, archive, versions, recordNote, plan, overlays, review, captions, again
    }

    static func isDue(_ defaults: UserDefaults = .standard) -> Bool { defaults.string(forKey: seenKey) != edition }
    static func markSeen(_ defaults: UserDefaults = .standard) { defaults.set(edition, forKey: seenKey) }

    static let pages: [Page] = [
        .init(title: "What changed", symbol: "sparkles",
              lead: "A lot moved in the last few versions. This is the short tour of the new shape of OpenCam, and of how to plan and finish a video with it.",
              steps: [
                  "Takes live in projects, shown as folders at the top of the Cutting room.",
                  "The editor has three parts you can resize: the words, the video and Footage.",
                  "Footage you drag in either goes in between two parts or lies on top.",
                  "Notes are how you plan. Write them while you record or after.",
                  "Make Overlays turns your notes into layers on the take. Then you review and say what to change.",
                  "Captions come one word at a time, in five styles, in your colors, or one you design.",
              ],
              picture: .map),
        .init(title: "Projects are folders", symbol: "folder",
              lead: "Each take belongs to one project. The projects are folders across the top of the Cutting room.",
              steps: [
                  "All Takes shows every take you filmed, newest first. Each card says its project.",
                  "Click a folder to see only its takes. New Project is at the end of the row.",
                  "Drag a take onto a folder to move it. Select several and drag one to move them all.",
                  "A video that fits two ideas, like a series and a motivational piece, stays in one project. Use tags for the rest.",
                  "Right-click a folder to rename it, show it in Finder or move it to the Trash.",
              ],
              picture: .folders, more: "Projects"),
        .init(title: "The editor, resized", symbol: "rectangle.split.3x1",
              lead: "Open a take and the editor has the words on the left, the video in the middle and Footage on the right.",
              steps: [
                  "Drag the white handles between them to give one more room. The handle above the timeline changes its height.",
                  "Double-click a handle for the usual size. Every take keeps the sizes you picked.",
                  "Fold the side panel to icons with the button beside the name OpenCam, or Ctrl Cmd S. Your video gets more room.",
              ],
              picture: .editor, more: "Resize the editor's parts"),
        .init(title: "Footage and drag and drop", symbol: "film.stack",
              lead: "Click Footage at the top of an open take. Your Library opens beside the video, and stays open from take to take.",
              steps: [
                  "All footage is everything you filmed. Assets is what you added to this project.",
                  "Drag a clip or a picture onto the video. It lies on top, where you dropped it. A picture shows for 10 seconds.",
                  "Drag it onto the timeline to start it at that moment.",
                  "Files from Finder work too. Each one is copied once into the project's assets.",
                  "Nothing fits? The sparkles beside the search makes a clip with AI.",
              ],
              picture: .footage, more: "Footage beside the editor"),
        .init(title: "In between, or on top", symbol: "square.split.2x1",
              lead: "Where you drop on the timeline decides what happens. The timeline tells you before you let go.",
              steps: [
                  "To put a clip in between, press S to split the take where it goes, then drop it on the split.",
                  "A yellow line and Goes in between: the clip plays with its own sound, and everything after it plays later.",
                  "The start and the end of the take work the same way.",
                  "Anywhere else, a dashed outline and Lies on top: the clip covers the picture and your voice goes on.",
                  "Undo takes either one out.",
              ],
              picture: .between, more: "Drop between two parts"),
        .init(title: "The archive stays apart", symbol: "archivebox",
              lead: "Your archive drive is never mixed in with your footage.",
              steps: [
                  "It has its own line above the clips, in All footage, the Footage panel and Import. Click it to see what is in it.",
                  "Unplugged, it says Not connected and can't be opened. Nothing on it shows, also not in search or in the counts.",
                  "Plug it in and it comes back by itself. Your main library drive still mixes in as before.",
              ],
              picture: .archive, more: "Archives"),
        .init(title: "Versions of a film", symbol: "square.stack.3d.up",
              lead: "Keep the film as it is, try something else, and go back whenever you want.",
              steps: [
                  "Press Cmd S, or click Save version at the top of an open take, and name it if you like.",
                  "It keeps everything: cuts, notes, layers, color, sound, the frame and added parts.",
                  "The menu beside it lists your versions. Click one to switch. What you changed since is saved first, so nothing is lost.",
                  "A take with versions says how many, like 3 versions, on its card.",
              ],
              picture: .versions, more: "Save a version"),
        .init(title: "Notes while you record", symbol: "pencil.and.scribble",
              lead: "Had an idea in the middle of a take? Write it on the picture right then. Recording goes on.",
              steps: [
                  "Double-click the picture where the note should go, type, and press Enter.",
                  "The note starts at the moment you double-clicked, however long you type.",
                  "Click End now on its small label when the moment is over. Or leave it and end it later.",
                  "A long note stops growing at under half the picture. Drag its corner or side to make it smaller, and scroll inside it. Drag it by its edge or the white grip at its top, even while you type.",
                  "In the editor, End here is on the note's card. Play to where it should stop and click it.",
              ],
              picture: .recordNote, more: "Add a note while recording"),
        .init(title: "Plan an edit with notes", symbol: "list.bullet.rectangle",
              lead: "Notes are your plan. Each note asks for one thing, at one moment. Claude makes only what your notes ask for.",
              steps: [
                  "1. Cut first: retakes, pauses, color and sound. Overlays come last.",
                  "2. Go to a moment, press W, and say what should be there, like \u{201C}the tweet where Sam says this\u{201D}.",
                  "3. Pick a tag: Photo, Screenshot, Logo, Graphic, Headline, Text, B-roll, Sound, Zoom or Transition.",
                  "4. Pick where it goes: Full screen, Beside me or On me. Add a link for a real post or article.",
                  "5. Play to where it should stop and click End here. The note's length is the overlay's length.",
                  "6. Right-click Note, Notes for the Whole Video: the style, the captions and the music, once for the film.",
              ],
              picture: .plan, more: "Add a note, step by step"),
        .init(title: "Make Overlays", symbol: "wand.and.stars",
              lead: "Open the Overlays tab and click Make Overlays. Before anything starts, you see exactly what Claude will get.",
              steps: [
                  "What Claude will get lists every note with its time, tag, words, link and place. Empty notes, and notes in a part you cut, are marked and not sent.",
                  "Click Start. Claude works in the background, and a line at the top opens the job in Jobs.",
                  "Transition notes become Bar door, Fade, Blur or Push in, drawn by OpenCam to the frame.",
                  "Ask for a tweet or a post and Claude takes a sharp picture of the real one. Ask for a GIF and you get the real, moving one.",
                  "Ask for a sound in a note, like \u{201C}Shia LaBeouf saying just do it\u{201D}, or tag it Sound. Claude finds the real clip, checks the words, evens out the volume and lays it at the note's time.",
                  "Jobs can open any public page and download pictures, videos and sounds with your Claude. Uploads, posts, forms and logins are refused, and your recordings can't be changed.",
                  "A job can't finish before it looks at your video with the overlays on it, at its real size.",
              ],
              picture: .overlays, more: "Overlays"),
        .init(title: "Review and change", symbol: "eye",
              lead: "Each overlay lands on your take as a layer, and the note it was made for goes away. A note Claude couldn't do stays, with the reason.",
              steps: [
                  "The job's page plays your take with the overlays on it. Open in Cutting room goes to the take.",
                  "Click any layer to move it, trim it, resize it or delete it.",
                  "Not right? Type it in Say what to change at the bottom of the job's page. Claude changes that, on your take, and leaves the rest.",
                  "Take back all, in Items, removes everything one job added in one step.",
              ],
              picture: .review, more: "Change what a job made"),
        .init(title: "Captions, one word at a time", symbol: "captions.bubble",
              lead: "Captions never show a sentence. One word at a time, as you say it, or up to five rows of one word each.",
              steps: [
                  "In the Overlays tab, pick Show, Size and Style, then click Add Captions. It captions everything you say.",
                  "Styles: Editorial, Magazine, Soft pill, Warm serif and Fun, each with its own fonts. Color changes the colors of any of them.",
                  "Numbers and power words come out larger by themselves. Put stars around a word, like *this*, to pick it.",
                  "Change All gives every caption another look in one click.",
                  "Place puts every caption in one spot: Smart, Bottom, Middle, Top, Left of me or Right of me. Smart finds your face and keeps the words under your chin or beside your head.",
                  "Or drag one caption where you want it, right-click it and choose Put All Captions Here.",
                  "Your own style: design it on your caption designer page, click Copy my design, and paste it to Claude. It comes back as a style in the app.",
              ],
              picture: .captions, more: "Captions"),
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
    let page: WhatsNewGuide.Page
    /// The narrowest a picture is laid out.
    private static let drawn = 590.0

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(page.title).font(.system(size: 24, weight: .light))
            Text(page.lead).font(.system(size: 15)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            // Drawn for the big window, and the whole drawing gets smaller in a small one.
            GeometryReader { g in
                GuidePicture(kind: page.picture)
                    .frame(width: max(g.size.width, Self.drawn), height: 190)
                    .scaleEffect(min(1, g.size.width / Self.drawn))
                    .position(x: g.size.width / 2, y: g.size.height / 2)
            }
            .frame(height: 190)
                .padding(14)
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
        case .map: map
        case .folders: folders
        case .editor: editor(footage: false)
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
                pane("Words", lines: true).frame(width: 110)
                handle
                pane(footage ? "" : "Video", lines: false)
                    .overlay {
                        if footage {
                            RoundedRectangle(cornerRadius: 6).strokeBorder(.white.opacity(0.8), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                                .frame(width: 70, height: 44).overlay(Text("Lies on top").font(.system(size: 9)))
                                .offset(x: 30, y: -14)
                        }
                    }
                handle
                VStack(spacing: 4) {
                    Text("Footage").font(.system(size: 10, weight: .semibold))
                    HStack(spacing: 4) { tile(on: footage); tile(on: false) }
                    HStack(spacing: 4) { tile(on: false); tile(on: false) }
                }
                .padding(6).frame(width: 110).frame(maxHeight: .infinity, alignment: .top)
                .background(Kit.fill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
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
