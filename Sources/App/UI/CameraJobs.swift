import Capture
import Document
import SwiftUI

/// The second camera, in the Picture panel: which one, what it is for, and how a desk or a board is looked at.
struct SecondCameraRows: View {
    @ObservedObject var model: AppModel
    @ObservedObject var scene: SceneModel

    private var idle: Bool { model.state == .idle }
    /// An iPhone that is camera 1 can be the second one too, for the desk.
    private var twice: JobCamera? { model.jobCamera.flatMap { $0.id == model.cameraID && !model.inPodcast ? $0 : nil } }

    var body: some View {
        if idle { picker } else if let camera = model.secondID.flatMap({ id in model.cameras.first { $0.id == id } }) {
            HStack { Text("Second camera"); Spacer(); Text(camera.name).foregroundStyle(.quiet).lineLimit(1) }
        }
        if idle, let camera = model.jobCamera, !model.inPodcast {
            CameraJobs(camera: camera, first: model.cameraID, picked: model.jobPicked) { model.pick($0) }
            if let words = advice(camera) { small(words) }
        }
        if model.secondID != nil, model.jobNow == .angle {
            small("Records a second picture at the same time, with no sound. It is added to the take as camera 2. Press 1 or 2 in the editor to switch.")
        }
        if let one = scene.filmed {
            if scene.filmSize == nil, model.cameraOn { small("Waiting for its picture. A phone has to be locked, close to the Mac, and not in a call.", Kit.amber) }
            FilmControls(scene: scene, look: one)
            if idle, let camera = model.jobCamera, model.jobNow.usesDeskView(camera) {
                Button("Line up the phone...") { model.lineUpDesk() }.howTo("Film your desk from above", "Opens Apple's Desk View window, which shows which part of the desk is filmed.")
            }
        }
    }

    private var picker: some View {
        HStack {
            Text("Second camera")
            Spacer()
            Picker("Second camera", selection: Binding(get: { model.secondID ?? "" }, set: { id in
                if let twice, twice.id == id { model.pick(.desk) } else { model.selectSecond(id.isEmpty ? nil : id) }
            })) {
                Text("None").tag("")
                ForEach(model.cameras.filter { $0.id != model.cameraID }) { Text($0.name).tag($0.id) }
                if let twice { Text("\(twice.name), its desk picture").tag(twice.id) }
            }
            .labelsHidden().frame(width: 190)
        }
        .howTo("Second camera while recording")
    }

    private func advice(_ camera: JobCamera) -> String? {
        if model.jobPicked == nil, camera.id != model.cameraID { return "\(camera.name) is connected. Pick what it films." }
        return CameraJob.advice(model.jobPicked, camera, first: model.cameraID)
    }

    private func small(_ text: String, _ color: Color = Kit.quiet) -> some View {
        Text(text).font(.system(size: 13)).foregroundStyle(color).fixedSize(horizontal: false, vertical: true)
    }
}

/// Another angle, Desk from above, Whiteboard: a small drawing and a name for each.
struct CameraJobs: View {
    let camera: JobCamera, first: String?, picked: CameraJob?
    let pick: (CameraJob) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            ForEach(CameraJob.allCases, id: \.self) { job in
                let on = picked == job, works = job.works(camera, first: first)
                Button { pick(job) } label: {
                    VStack(spacing: 6) {
                        JobDrawing(job: job).frame(height: 46)
                        Text(job.label).font(.kit(.small)).multilineTextAlignment(.center).lineLimit(2, reservesSpace: true).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(8).frame(maxWidth: .infinity)
                    .background(on ? Kit.on : Kit.fill, in: RoundedRectangle(cornerRadius: Kit.Corner.tile, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Kit.Corner.tile, style: .continuous).strokeBorder(on ? .white : Kit.line, lineWidth: on ? 2 : 1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle()).focusable(false).disabled(!works).opacity(works ? 1 : 0.4)
                .accessibilityLabel(job.label).accessibilityAddTraits(on ? .isSelected : [])
                .howTo(job == .angle ? "Second camera while recording" : job == .desk ? "Film your desk from above" : "Film a whiteboard")
            }
        }
    }
}

/// The same three in the camera's menu, which has room for them in any window.
struct JobItems: View {
    @ObservedObject var model: AppModel

    var body: some View {
        if let camera = model.jobCamera, !model.inPodcast {
            Section("Second camera: \(camera.name)") {
                ForEach(CameraJob.allCases, id: \.self) { job in
                    Toggle(job.label, isOn: Binding(get: { model.jobPicked == job }, set: { on in if on { model.pick(job) } else { model.selectSecond(nil) } }))
                        .disabled(!job.works(camera, first: model.cameraID))
                }
            }
        }
    }
}

/// What the camera sees, in a few lines.
struct JobDrawing: View {
    let job: CameraJob

    var body: some View {
        Canvas { c, size in
            let s = min(size.width / 64, size.height / 46)
            c.translateBy(x: (size.width - 64 * s) / 2, y: (size.height - 46 * s) / 2)
            c.scaleBy(x: s, y: s)
            func box(_ r: CGRect, _ corner: Double, _ fill: Color) { c.fill(Path(roundedRect: r, cornerRadius: corner), with: .color(fill)) }
            func line(_ points: [CGPoint], _ color: Color, _ width: Double = 2) {
                c.stroke(Path { $0.addLines(points) }, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            }
            let ink = Color(hex: 0x2b3a55), paper = Color(hex: 0xf4f1ea)
            switch job {
            case .angle:
                box(CGRect(x: 0, y: 0, width: 64, height: 46), 5, Color(hex: 0x3d5a80))
                // From the side: the head looks to the left.
                c.fill(Path(ellipseIn: CGRect(x: 26, y: 8, width: 17, height: 19)), with: .color(Color(hex: 0xf2c9a1)))
                c.fill(Path { p in p.move(to: CGPoint(x: 27, y: 16)); p.addLine(to: CGPoint(x: 22, y: 20)); p.addLine(to: CGPoint(x: 28, y: 21)) }, with: .color(Color(hex: 0xf2c9a1)))
                c.fill(Path { p in p.move(to: CGPoint(x: 18, y: 46)); p.addQuadCurve(to: CGPoint(x: 36, y: 29), control: CGPoint(x: 20, y: 30)); p.addQuadCurve(to: CGPoint(x: 54, y: 46), control: CGPoint(x: 53, y: 31)) }, with: .color(paper))
            case .desk:
                box(CGRect(x: 0, y: 0, width: 64, height: 46), 5, Color(hex: 0x9a6b43))
                box(CGRect(x: 9, y: 7, width: 27, height: 33), 2, paper)
                for y in [14.0, 20, 26] { line([CGPoint(x: 13, y: y), CGPoint(x: y == 26 ? 24 : 31, y: y)], ink.opacity(0.6), 1.6) }
                line([CGPoint(x: 27, y: 33), CGPoint(x: 41, y: 21)], Color(hex: 0xffc46b), 3)
                c.fill(Path(ellipseIn: CGRect(x: 45, y: 7, width: 13, height: 13)), with: .color(.white))
                c.fill(Path(ellipseIn: CGRect(x: 47.5, y: 9.5, width: 8, height: 8)), with: .color(Color(hex: 0x5b3a22)))
            case .board:
                box(CGRect(x: 0, y: 0, width: 64, height: 46), 5, Color(hex: 0x66717f))
                box(CGRect(x: 6, y: 5, width: 52, height: 34), 2, .white)
                line([CGPoint(x: 12, y: 30), CGPoint(x: 21, y: 22), CGPoint(x: 28, y: 26), CGPoint(x: 38, y: 13)], Color(hex: 0x2f6fde))
                line([CGPoint(x: 33, y: 12.5), CGPoint(x: 38.5, y: 12.5), CGPoint(x: 38.5, y: 18)], Color(hex: 0x2f6fde))
                for y in [15.0, 21, 27] { line([CGPoint(x: 44, y: y), CGPoint(x: 52, y: y)], Kit.stop, 1.8) }
            }
        }
        .accessibilityHidden(true)
    }
}

/// Rotate, Straighten and Easier to read. They change the finished picture, never the file, so they work during a take.
struct FilmControls: View {
    @ObservedObject var scene: SceneModel
    let look: FilmedScreen

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button { scene.turnFilm() } label: { Label("Rotate", systemImage: "rotate.right") }.howTo("Straighten a whiteboard", "Turns the picture a quarter to the right.")
                Button { scene.straightening = true } label: { Label("Straighten...", systemImage: "skew") }.disabled(scene.filmSize == nil).howTo("Straighten a whiteboard")
            }
            .buttonStyle(.pill).focusable(false)
            Toggle("Easier to read: whiter paper, darker ink", isOn: Binding(get: { look.clear == true }, set: { scene.clearFilm($0) }))
                .howTo("Straighten a whiteboard", "Lifts the white and darkens what is written. It adds nothing that isn't there.")
            if let words = Self.words(scene.search) { Text(words).font(.system(size: 13)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true) }
        }
    }

    static func words(_ search: BoardSearch) -> String? {
        switch search {
        case .off: nil
        case .looking: "Looking for the corners of the board..."
        case .found: "Straightened by itself. Straighten lets you move the corners."
        case .missed: "No clear corners found. Straighten lets you drag them."
        }
    }
}

/// The same, in the menu of the screens.
struct FilmItems: View {
    @ObservedObject var scene: SceneModel

    var body: some View {
        if let one = scene.filmed {
            Section(one.kind.name) {
                Button("Rotate") { scene.turnFilm() }
                Button("Straighten...") { scene.straightening = true }.disabled(scene.filmSize == nil)
                Toggle("Easier to read", isOn: Binding(get: { one.clear == true }, set: { scene.clearFilm($0) }))
            }
        }
    }
}

/// The corners, over the live picture.
struct LiveCorners: View {
    @ObservedObject var scene: SceneModel

    var body: some View {
        if scene.straightening, let one = scene.filmed {
            CornersPanel(look: one, still: { await scene.filmStill() }, set: { new, done in
                scene.setCorners(new, dragging: !done)
            }, close: { scene.straightening = false })
        }
    }
}
