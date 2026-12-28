import AppKit
import Document
import Interop
import SwiftUI

/// Hold the sheets, each in its own view.
struct ImportSheets: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Color.clear.sheet(isPresented: $model.showFootage) { FootageSheet(model: model).kitSheet() }
            .background { Color.clear.sheet(item: $model.lineUp, onDismiss: nil) { LineUpSheet(model: model, line: $0).kitSheet() } }
    }
}

struct ImportMenu: View {
    let model: AppModel

    var body: some View {
        Button("Import Video...") { model.askImport() }.help(HelpCatalog.tip("Import a video"))
        if model.hasFootage { Button("Import from Footage...") { model.showFootage = true }.help(HelpCatalog.tip("Import from Footage")) }
    }
}

/// For the take that's open, or a take in the list.
struct PictureMenu: View {
    @ObservedObject var model: AppModel
    @ObservedObject var edit: EditorModel
    /// Fix Stretched Picture is a rare repair: only on the picture itself, never in the take's menu.
    var shape = true

    var body: some View {
        // On the picture only, like Fix Stretched Picture: a take without a transcript has no words to drop a clip on.
        if shape { Button("Footage...") { edit.openFootage() }.help(HelpCatalog.tip("Footage beside the editor")) }
        Toggle("Flip Picture", isOn: Binding(get: { edit.timeline.flipped == true }, set: { _ in edit.flip() })).help(HelpCatalog.tip("Flip the picture"))
        Button("Replace Picture with Camera File...") { model.startLineUp(edit.take) }.help(HelpCatalog.tip("Replace the picture"))
        Button("Add Second Camera...") { model.startLineUp(edit.take, second: true) }.help(HelpCatalog.tip("Second camera"))
        if edit.take.podcast || !edit.guests.isEmpty { GuestItems(model: model, edit: edit) }
        if edit.podcast, edit.hasLayouts { Menu("Layout") { LayoutChoicesMenu(edit: edit, time: edit.head.recorded) }.help(HelpCatalog.tip("Layout row")) }
        if edit.hasSecondCamera { Button("Remove Second Camera") { edit.removeSecondCamera() }.help(HelpCatalog.tip("Second camera")) }
        if shape { ShapeMenu(edit: edit) }
        if edit.timeline.pictures != nil {
            Button(edit.cameraSound ? "Use OpenCam's Sound" : "Use the Camera's Sound") { edit.toggleCameraSound() }
            Button("Use Original Picture") { model.useOriginalPicture() }
        }
    }
}

/// The other people in a podcast take, and what can be changed about them. Nothing here changes your own voice.
struct GuestItems: View {
    @ObservedObject var model: AppModel
    @ObservedObject var edit: EditorModel

    var body: some View {
        ForEach(edit.guests) { g in
            Menu(g.name) {
                Button("Rename...") { edit.renaming = g }
                Divider()
                Toggle("Voice Off", isOn: Binding(get: { g.muted == true }, set: { on in edit.changeGuest(g.id, on ? "Guest's Voice Off" : "Guest's Voice On") { $0.muted = on ? true : nil } }))
                Menu("Volume") {
                    ForEach([25, 50, 75, 100, 125, 150, 200], id: \.self) { n in
                        Toggle("\(n)%", isOn: Binding(get: { Int((g.gain * 100).rounded()) == n }, set: { _ in edit.changeGuest(g.id, "Guest's Volume") { $0.volume = n == 100 ? nil : Double(n) / 100 } }))
                    }
                }
                Button("Silence in Selected Part") { edit.silenceGuest(g.id) }.disabled({ if case .clip? = edit.selection { false } else { true } }())
                Toggle("Remove Noise", isOn: Binding(get: { g.clean == true }, set: { on in edit.changeGuest(g.id, "Guest's Remove Noise") { $0.clean = on ? true : nil } }))
                Menu("Sound") {
                    Toggle("None", isOn: Binding(get: { g.voiceChoice.sound == nil }, set: { _ in edit.changeGuest(g.id, "Guest's Sound") { $0.sound = nil } }))
                    ForEach(Sound.builtIn.compactMap { s in s.name.map { (name: $0, sound: s) } }, id: \.name) { one in
                        Toggle(one.name, isOn: Binding(get: { g.voiceChoice.sound?.name == one.name }, set: { _ in edit.changeGuest(g.id, "Guest's Sound") { $0.sound = one.sound; $0.clean = true } }))
                    }
                }
                Divider()
                Button("Remove Guest") { edit.removeGuest(g.id) }
            }
            .help(HelpCatalog.tip("Your guest's voice"))
        }
        Button("Add Guest...") { model.startLineUp(edit.take, guest: true) }.help(HelpCatalog.tip("Add a guest"))
    }
}

/// Beside the frame, in a podcast take.
struct GuestPill: View {
    @ObservedObject var edit: EditorModel

    var body: some View {
        PillMenu { GuestItems(model: .shared, edit: edit) } face: {
            Image(systemName: "person.2")
            Text(edit.guests.first?.name ?? "Guest").lineLimit(1)
        }
        .fixedSize().focusable(false).howTo("Your guest's voice")
        .modifier(GuestNaming(edit: edit))
    }
}

/// Asks for a guest's name.
struct GuestNaming: ViewModifier {
    @ObservedObject var edit: EditorModel
    @State private var name = ""

    func body(content: Content) -> some View {
        content
        .onChange(of: edit.renaming) { name = edit.renaming.map { $0.name == Guest.unnamed ? "" : $0.name } ?? "" }
        .alert("Your guest's name", isPresented: Binding(get: { edit.renaming != nil }, set: { if !$0 { edit.renaming = nil } })) {
            TextField("Name", text: $name)
            Button("Save") { if let g = edit.renaming { edit.renameGuest(g.id, to: name) } }
            Button("Cancel", role: .cancel) {}
        }
    }
}

/// What is being copied, and what went wrong.
struct ImportNotice: View {
    @ObservedObject var model: AppModel
    let importing: AppModel.Importing

    static func text(_ i: AppModel.Importing) -> String {
        if i.running { return "Importing \(i.now ?? "videos")" + (i.count > 1 ? ", \(min(i.made.count + i.problems.count + 1, i.count)) of \(i.count)" : "") }
        let good = i.made.isEmpty ? [] : ["Imported \(i.made.count) \(i.made.count == 1 ? "video" : "videos"). The originals are where they were."]
        return (good + i.problems.map { "Could not import \($0)" }).joined(separator: " ")
    }

    var body: some View {
        if importing.running {
            ProgressView().controlSize(.small)
            Button("Cancel") { model.cancelImport() }.focusable(false).help("Stops. Videos that are done stay.")
        }
    }
}

private struct ClipRow: View {
    let clip: FootageClip

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Color.black
                if let url = clip.picture, let image = NSImage(contentsOf: url) { Image(nsImage: image).resizable().scaledToFit() } else { Image(systemName: "film").foregroundStyle(.quiet) }
            }
            .frame(width: 96, height: 54).clipShape(RoundedRectangle(cornerRadius: 4))
            VStack(alignment: .leading, spacing: 2) {
                Text(clip.name).font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                Text([clip.filmed.map { $0.formatted(date: .abbreviated, time: .shortened) }, clip.length > 0 ? clockText(clip.length) : nil, clip.camera]
                    .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "   "))
                    .font(.system(size: 12)).foregroundStyle(.quiet).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }
}

struct FootageSheet: View {
    @ObservedObject var model: AppModel
    @State private var clips: [FootageClip]?
    @State private var picked: Set<String> = []

    private var ready: [URL] { (clips ?? []).filter { picked.contains($0.id) }.compactMap(\.file) }
    /// The archive that is open.
    @State private var inside: String?
    private var here: [FootageClip] { (clips ?? []).filter { $0.file != nil && ($0.archived ? $0.drive : nil) == inside } }
    /// Archives, and drives that aren't plugged in.
    private var apart: [(name: String, kind: String, count: Int?)] {
        Dictionary(grouping: (clips ?? []).filter { $0.drive != nil && ($0.archived || $0.file == nil) }, by: { $0.drive ?? "" }).map { name, all in
            let open = all.count { $0.file != nil }
            return (name, all[0].archived ? "Archive" : "Drive", open == 0 ? nil : open)
        }
        .sorted { $0.name < $1.name }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Import from Footage").font(.system(size: 17, weight: .bold))
            Text("Pick clips to copy into \(model.library.shownName). Footage keeps its own.").foregroundStyle(.quiet)
            if let inside {
                Button { self.inside = nil } label: { Label("All clips", systemImage: "chevron.left") }.buttonStyle(.pill).help("Leaves \(inside).")
            } else {
                ForEach(apart, id: \.name) { d in DriveRow(name: d.name, kind: d.kind, count: d.count.map { "\($0) clip\($0 == 1 ? "" : "s")" }, icon: d.kind == "Archive" ? "archivebox" : "externaldrive", small: true) { inside = $0 } }
            }
            if let clips {
                if clips.isEmpty { Text("Footage has no clips yet.").frame(maxWidth: .infinity, maxHeight: .infinity) } else {
                    ScrollView {
                        LazyVStack(spacing: 4) {
                            ForEach(here) { clip in
                                let on = picked.contains(clip.id)
                                Button { if on { picked.remove(clip.id) } else { picked.insert(clip.id) } } label: {
                                    HStack { Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? Color.white : Kit.quiet); ClipRow(clip: clip) }
                                        .padding(6).background(on ? Kit.on : .clear, in: RoundedRectangle(cornerRadius: 6)).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(on ? .isSelected : [])
                            }
                        }
                    }
                }
            } else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            HStack {
                Spacer()
                Button("Cancel") { model.showFootage = false }.keyboardShortcut(.cancelAction)
                Button(ready.count > 1 ? "Import \(ready.count) Clips" : "Import") {
                    model.showFootage = false
                    model.importVideos(ready)
                }
                .buttonStyle(.pillMain).keyboardShortcut(.defaultAction).disabled(ready.isEmpty)
            }
        }
        .padding(18).frame(width: 540, height: 500)
        .task {
            let here = Set(model.library.takes.map(\.name))
            // Not what is here already.
            let found = await Task.detached { FootageLibrary.clips().filter { !here.contains(($0.name as NSString).deletingPathExtension) } }.value
            let new = Set(model.newClips.map(\.id))
            clips = found
            picked = new
            model.sawFootage()
        }
    }
}

/// A take from before each part between pauses was lined up by itself.
struct MisfitNotice: View {
    let model: AppModel
    @ObservedObject var library: TakeLibrary
    var visible = true

    var body: some View {
        if let take = library.takes.first(where: { $0.misfit != nil }) {
            NoticeRow(message: "You paused during \(take.title), so its camera picture is out of sync.", kind: .careful, identity: take.id, visible: visible,
                      extra: Button("Line Up Again") { model.lineUpAgain(take) }.focusable(false).howTo("Attach the camera file", "Finds each part between your pauses. You check it before anything changes."))
        }
    }
}

/// Ten seconds of both sounds, one over the other. Drag the lower one.
private struct WavePair: View {
    @ObservedObject var line: LineUpModel
    @State private var from: Int?
    private static let seconds = 10.0

    var body: some View {
        GeometryReader { g in
            Canvas { c, size in
                let n = max(1, Int(size.width / 3)), both = line.waves(Self.seconds, n), half = size.height / 2
                for (row, bars) in [both.mine, both.theirs].enumerated() {
                    for (i, v) in bars.enumerated() {
                        let h = max(1, Double(v) * (half - 4))
                        c.fill(Path(CGRect(x: Double(i) * 3, y: half * Double(row) + (half - h) / 2, width: 2, height: h)), with: .color(row == 0 ? .blue : .purple))
                    }
                }
                c.fill(Path(CGRect(x: size.width / 2, y: 0, width: 1, height: size.height)), with: .color(.white.opacity(0.5)))
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 1)
                .onChanged { d in
                    if from == nil { from = line.nudge }
                    line.slide(Double(d.translation.width / max(g.size.width, 1)) * Self.seconds, from: from ?? 0)
                }
                .onEnded { _ in from = nil })
        }
        .frame(height: 64)
        .help("This take above, your guest below. Drag until they fit.")
        .accessibilityLabel("The sound of this take and of your guest")
    }
}

struct LineUpSheet: View {
    @ObservedObject var model: AppModel
    @ObservedObject var line: LineUpModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(line.guest ? "Add Guest" : line.second ? "Add Second Camera" : "Replace Picture with Camera File").font(.system(size: 17, weight: .bold))
            switch line.step {
            case .pick: pick
            case .listening: wait("Listening to both to find where they match.")
            case .copying: wait("Copying \(line.guest ? "your guest" : "your camera")'s video into the project. The original stays where it is.")
            case .found: found
            case let .failed(why):
                Text(why).foregroundStyle(Kit.amber)
                Spacer()
            }
            HStack {
                if line.step != .pick, line.step != .copying { Button("Pick Another File") { line.stop(); line.again() } }
                Spacer()
                Button("Cancel") { line.stop(); model.lineUp = nil }.keyboardShortcut(.cancelAction)
                if line.step == .found {
                    Button(line.guest ? "Add Guest" : line.second ? "Use as Camera 2" : "Use This Picture") { model.use(line) }
                    .buttonStyle(.pillMain).keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(18).frame(width: 740, height: 540)
        .interactiveDismissDisabled()
    }

    private func wait(_ text: String) -> some View {
        VStack(spacing: 12) { ProgressView(); Text(text) }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private var pick: some View {
        Text(line.guest ? "Did your guest record themselves? Pick their video. It's lined up with this take by sound, and your cuts stay where they are."
            : "Filmed this with your camera too? Pick its video. It's lined up with this take by sound, and your cuts stay where they are.")
        if line.likely.isEmpty {
            Text("No camera files from the time of this take were found in Footage or on a card. You can pick one yourself.").foregroundStyle(.quiet)
        } else {
            Text("Filmed around the same time:").font(.system(size: 13, weight: .semibold))
        }
        ScrollView {
            VStack(spacing: 4) {
                ForEach(line.likely) { clip in
                    Button { if let file = clip.file { line.use(file, called: clip.name) } } label: { ClipRow(clip: clip).padding(6).contentShape(Rectangle()) }.buttonStyle(.plain)
                }
            }
        }
        Button("Choose a File...") { if let url = model.pickCameraFile() { line.use(url) } }
    }

    private var found: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(line.summary)
            if line.guest {
                HStack(spacing: 8) {
                    TextField("Your guest's name", text: $line.name).textFieldStyle(.roundedBorder).frame(width: 220)
                    Spacer()
                    Button("Line up the clap") { line.alignClap() }.help("Puts the loudest clap in each at the same moment.")
                }
                WavePair(line: line)
            }
            if line.parts.count > 1 { list }
            HStack(spacing: 10) {
                still("This take", line.mine)
                still(line.guest ? "Your guest" : "Your camera", line.theirs)
            }
            Slider(value: $line.time, in: line.range).help("Look at another moment. The two pictures should match.")
            HStack(spacing: 8) {
                Text(line.guest ? "Guest" : "Camera")
                Button("\u{2212}10") { line.move(-10) }.help("Ten frames earlier.")
                Button("\u{2212}1 frame") { line.move(-1) }.help("One frame earlier.")
                Text(line.nudge == 0 ? "As matched" : "\(line.nudge > 0 ? "+" : "\u{2212}")\(abs(line.nudge))").monospacedDigit().frame(width: 84)
                Button("+1 frame") { line.move(1) }.help("One frame later.")
                Button("+10") { line.move(10) }.help("Ten frames later.")
                if line.parts.count > 1 { Toggle("All parts", isOn: $line.together).help("Move every part, not just the one you picked.") }
                Spacer()
                if !line.second, !line.guest { Toggle("Use the camera's sound", isOn: $line.sound).help("Off, you hear the mic OpenCam recorded.") }
            }
        }
    }

    private var list: some View {
        ScrollView {
            VStack(spacing: 2) {
                ForEach(line.parts) { p in
                    Button { line.pick(p.id) } label: {
                        HStack {
                            Text("Part \(p.id + 1)").frame(width: 60, alignment: .leading)
                            Text("\(clockText(p.range.lowerBound)) to \(clockText(p.range.upperBound))").monospacedDigit().foregroundStyle(.quiet)
                            Spacer()
                            if p.nudge != 0 { Text("\(p.nudge > 0 ? "+" : "\u{2212}")\(abs(p.nudge))").monospacedDigit() }
                            if p.offset == nil { Text("No match").foregroundStyle(Kit.warn) }
                            else if p.sure { Text("Matched").foregroundStyle(Kit.green) }
                            else { Text("Check this one").foregroundStyle(Kit.amber) }
                        }
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(p.id == line.picked ? Kit.on : .clear, in: RoundedRectangle(cornerRadius: 5))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(p.offset == nil ? "The camera's video doesn't have this sound, so the old picture stays here." : "Compare the two pictures in this part.")
                }
            }
        }
        .frame(height: 104)
    }

    private func still(_ name: String, _ image: CGImage?) -> some View {
        VStack(spacing: 4) {
            ZStack {
                Color.black
                if let image { Image(decorative: image, scale: 1).resizable().scaledToFit() }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
            Text(name).font(.system(size: 12)).foregroundStyle(.quiet)
        }
    }
}
