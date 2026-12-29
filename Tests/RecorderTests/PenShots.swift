import AppKit
@testable import Recorder
import SwiftUI
import XCTest

/// Pictures of the pen, when RECORDER_SHOTS names a folder. Drawn in memory, like the rest of Present.
extension PresentShots {
    /// A wave of each color, the thin ones on the left and the thick ones on the right, and a straight one under them.
    private func waves(in r: CGRect) -> [PenStroke] {
        var strokes: [PenStroke] = []
        for (i, color) in PenColor.allCases.enumerated() {
            for (j, width) in PenWidth.allCases.enumerated() {
                let x = r.minX + CGFloat(j) * r.width / 2, y = r.maxY - CGFloat(i) * r.height / 5 - 20
                let points = stride(from: 0.0, through: r.width / 2 - 40, by: 9).map { CGPoint(x: x + $0, y: y + sin($0 / 26) * 16) }
                strokes.append(.init(id: strokes.count + 1, monitor: 91, color: color, width: width, points: points))
            }
        }
        for (j, color) in [PenColor.red, .blue].enumerated() {
            let x = r.minX + CGFloat(j) * r.width / 2
            strokes.append(.init(id: strokes.count + 1, monitor: 91, color: color, width: .thick, points: [CGPoint(x: x, y: r.minY), CGPoint(x: x + r.width / 2 - 40, y: r.minY + 30)]))
        }
        strokes.append(.init(id: 99, monitor: 91, color: .yellow, width: .thick, points: [CGPoint(x: r.maxX - 8, y: r.minY + 60)]))
        return strokes
    }

    /// The lines as the pen's window draws them.
    private func drawn(_ strokes: [PenStroke], _ size: CGSize, _ pen: PenModel) throws -> CGImage {
        let canvas = PenCanvas(91, pen)
        canvas.frame = CGRect(origin: .zero, size: size)
        canvas.show(strokes)
        let root = try XCTUnwrap(canvas.layer)
        func sharp(_ layer: CALayer) {
            layer.contentsScale = 2
            layer.sublayers?.forEach(sharp)
        }
        sharp(root)
        return try draw(root, scale: 2)
    }

    func testPen() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        _ = NSApplication.shared
        let folder = URL(fileURLWithPath: out), model = AppModel(engine: PretendEngine()), pen = model.present.pen
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        // Every color and width, on a light page and on a dark one.
        let half = CGSize(width: 640, height: 420)
        for (name, kind) in [("pen-lines-light", Desk.white), ("pen-lines-dark", .dark), ("pen-lines-busy", .busy)] {
            let lines = try drawn(waves(in: CGRect(x: 30, y: 30, width: 580, height: 360)), half, pen)
            let back = try desk(kind, half)
            try save(try canvas(CGSize(width: back.width, height: back.height)) { c in
                let all = CGRect(x: 0, y: 0, width: back.width, height: back.height)
                c.draw(back, in: all)
                c.draw(lines, in: all)
            }, name, folder)
        }

        let normal = CGSize(width: 1100, height: 760), small = CGSize(width: 800, height: 600)
        let shots: [(String, CGSize, Desk, Bool, Bool, PenColor, PenWidth)] = [
            ("pen-off", normal, .busy, false, false, .red, .thin), ("pen-on-above", normal, .busy, false, true, .red, .thin),
            ("pen-on-below", normal, .white, true, true, .yellow, .thick), ("pen-on-dark", normal, .dark, false, true, .blue, .thick),
            ("pen-on-800", small, .white, false, true, .green, .thin)]
        for (name, screen, kind, high, on, color, width) in shots {
            let room = CGRect(origin: .zero, size: screen), back = try desk(kind, screen), d: CGFloat = screen.width < 1000 ? 150 : 200
            let face = CGRect(x: screen.width - d - 40, y: high ? screen.height - d - 30 : 40, width: d, height: d)
            let pill = PillPlaces.pill(PillPlaces.size(chat: true), face: face, guests: [], in: room)
            let strip = PillPlaces.strip(pill: pill, face: face, in: room)
            XCTAssertTrue(room.contains(strip), name)
            XCTAssertFalse(strip.intersects(pill), name)
            let lines = try drawn(on ? waves(in: CGRect(x: 40, y: 200, width: min(600, screen.width - 80), height: 260)) : [], screen, pen)
            let clock = ClockModel()
            clock.time = 134
            func put(_ view: some View, _ r: CGRect) -> some View {
                view.padding(.leading, r.minX).padding(.top, screen.height - r.maxY).frame(width: screen.width, height: screen.height, alignment: .topLeading)
            }
            let me = try person(hue: 0.58)
            let whole = ZStack(alignment: .topLeading) {
                Image(decorative: back, scale: 2)
                Image(decorative: lines, scale: 2)
                put(Image(decorative: me, scale: 1).resizable().scaledToFill().frame(width: d, height: d).clipShape(Circle()).overlay(Circle().strokeBorder(.white.opacity(0.7), lineWidth: 2)), face)
                put(PresentPill(chat: true, new: 1, pen: on, clock: clock).padding(Icy.shadow), pill.insetBy(dx: -Icy.shadow, dy: -Icy.shadow))
                if on { put(PenStrip(color: color, width: width, undo: true, clear: true, key: .pen), strip.insetBy(dx: -Icy.shadow, dy: -Icy.shadow)) }
            }
            .frame(width: screen.width, height: screen.height)
            .coordinateSpace(name: Icy.desk)
            .environment(\.icyStandIn, try behind(back))
            let image = try await self.screen(whole, screen)
            let around = pill.union(on ? strip : pill).union(face).insetBy(dx: -24, dy: -24).intersection(room)
            try save(try XCTUnwrap(image.cropping(to: CGRect(x: around.minX * 2, y: (screen.height - around.maxY) * 2, width: around.width * 2, height: around.height * 2))), name, folder)
            if name == "pen-on-800" || name == "pen-on-above" { try save(image, name + "-whole", folder) }
        }
    }
}
