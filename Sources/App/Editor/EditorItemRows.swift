import AppKit
import Document
import SwiftUI

/// The rows under the Layout row, one for each person and each screen. A bar: in the video. Empty: recorded, and hidden. Stripes: nothing of it was recorded there.
/// What the rows say is worked out in `ItemRows`, and what a click does is in `EditorModel+Cards`.
extension EditTimeline {
    /// People and screens each have one color, which no layer has. The Layout row is gray, so color says who.
    static let person = Color(red: 0.69, green: 0.43, blue: 0.18), screen = Color(red: 0.30, green: 0.40, blue: 0.78)
    static let itemHeight = blurRow - 2

    /// None when they are folded away.
    var shownRows: [EditorModel.ItemRow] { itemsOpen ? edit.itemRows : [] }
    var itemsHeight: Double { Double(shownRows.count) * Self.blurRow }
    var itemsTop: Double { layoutTop + Self.blurRow }

    private func row(at p: CGPoint) -> EditorModel.ItemRow? {
        let rows = shownRows
        guard !rows.isEmpty, p.y >= itemsTop, p.y < itemsTop + itemsHeight else { return nil }
        return rows[min(Int((p.y - itemsTop) / Self.blurRow), rows.count - 1)]
    }

    /// What is under the mouse on the rows: a moment of one, or an end of a bar that can be dragged.
    /// An end can be dragged only where the Layout row has one at the same place, and dragging it does the same as there.
    func item(at p: CGPoint, _ per: Double) -> Drag? {
        guard let row = row(at: p) else { return nil }
        let t = edit.recorded(at: edit.left + p.x * per), slack = 6 * per
        if case let .layoutEnd(part, start)? = layout(at: CGPoint(x: p.x, y: layoutTop + 1), per) {
            let end = start ? part.range.start : part.range.end
            for s in row.stretches where s.state == .shown {
                if abs(s.range.start - end) < 0.01, abs(t - end) <= slack { return .itemEnd(row.source, min(end + 0.01, s.range.end), part, start) }
                if abs(s.range.end - end) < 0.01, abs(t - end) <= slack { return .itemEnd(row.source, max(end - 0.01, s.range.start), part, start) }
            }
        }
        return .item(row.source, t)
    }

    /// A press without a drag. A bar is picked, an empty stretch gets what its outline said, and on stripes only the playhead moves.
    func clickItem(at p: CGPoint, _ per: Double) {
        switch item(at: p, per) {
        // By an end, it is the bar that is meant, on either side of it.
        case let .itemEnd(source, t, _, _)?:
            edit.scrub(to: edit.axis.view(t))
            edit.pickBar(source, at: t)
        case let .item(source, t)?:
            edit.scrub(to: edit.left + p.x * per)
            if ItemRows.bar(source, at: t, edit.itemData.stretches) != nil { edit.pickBar(source, at: t) } else { edit.takeOffer(source, at: t) }
        default: break
        }
    }

    private static func clock(_ t: Double) -> String { String(format: "%d:%02d", Int(t) / 60, Int(t) % 60) }

    // MARK: Drawing

    /// `spans`: where a stretch of the recording is on the row, at a height. More than one place if it was copied.
    func drawItems(_ c: inout GraphicsContext, _ width: Double, spans: (Timeline.Range, Double) -> [CGRect]) {
        let picked = edit.pickedBar
        for (i, row) in shownRows.enumerated() {
            let y = itemsTop + Double(i) * Self.blurRow, color = row.screen ? Self.screen : Self.person
            c.fill(Path(roundedRect: CGRect(x: 0, y: y, width: width, height: Self.itemHeight), cornerRadius: 4), with: .color(.white.opacity(0.06)))
            for (n, s) in row.stretches.enumerated() where s.state != .hidden {
                for r in spans(s.range, y) {
                    let box = r.width > 3 ? r.insetBy(dx: 0.5, dy: 0) : r, path = Path(roundedRect: box, cornerRadius: min(4, box.width / 2))
                    if s.state == .shown {
                        c.fill(path, with: .color(color))
                        continue
                    }
                    var stripes = c
                    stripes.clip(to: path)
                    var lines = Path(), x = max(box.minX, -Self.itemHeight) - Self.itemHeight
                    while x < min(box.maxX, width) {
                        lines.move(to: CGPoint(x: x, y: box.maxY))
                        lines.addLine(to: CGPoint(x: x + Self.itemHeight, y: box.minY))
                        x += 7
                    }
                    stripes.stroke(lines, with: .color(.white.opacity(0.16)), lineWidth: 2)
                    // Before the first of its recording, it is still to come.
                    words(&c, n == 0 && row.stretches.count > 1 ? ["Not here yet", "No recording"] : ["No recording"], in: box, width, color: .white.opacity(0.75), back: .black.opacity(0.55))
                }
            }
            if let picked, picked.source == row.source {
                for r in spans(picked.range, y) {
                    c.stroke(Path(roundedRect: r.insetBy(dx: 2.5, dy: 2.5), cornerRadius: 2.5), with: .color(.black.opacity(0.55)), lineWidth: 1)
                    c.stroke(Path(roundedRect: r.insetBy(dx: 1, dy: 1), cornerRadius: 4), with: .color(.white), lineWidth: 2)
                }
            }
            // What a click here would do, as long as what would change.
            if drag == nil, case let .item(source, t)? = held, source == row.source, let offer = edit.offer(source, at: t) {
                for r in spans(offer.range, y) {
                    let path = Path(roundedRect: r.insetBy(dx: 1, dy: 1), cornerRadius: 4)
                    c.fill(path, with: .color(color.opacity(0.35)))
                    c.stroke(path, with: .color(.white.opacity(0.95)), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    words(&c, [edit.offerName(source, offer.move)], in: r, width, color: .white, back: nil)
                }
            }
        }
        if drag == nil, case let .itemEnd(source, _, part, start)? = held, let i = shownRows.firstIndex(where: { $0.source == source }) {
            for r in spans(start ? .init(start: part.range.start, end: part.range.start + 0.01) : .init(start: part.range.end - 0.01, end: part.range.end), itemsTop + Double(i) * Self.blurRow) {
                c.fill(Path(roundedRect: CGRect(x: (start ? r.minX : r.maxX) - 3, y: r.minY, width: 6, height: r.height), cornerRadius: 3), with: .color(.yellow))
            }
        }
    }

    /// The first of `choices` that fits in what is seen of `box`, in its middle. None fits: nothing, never a cut off word.
    private func words(_ c: inout GraphicsContext, _ choices: [String], in box: CGRect, _ width: Double, color: Color, back: Color?) {
        let seen = box.intersection(CGRect(x: 0, y: box.minY, width: width, height: box.height))
        guard !seen.isNull else { return }
        for text in choices {
            let drawn = c.resolve(Text(text).font(.system(size: 10.5, weight: .semibold)).foregroundColor(color)), size = drawn.measure(in: CGSize(width: 1000, height: 100))
            guard seen.width >= size.width + 12 else { continue }
            let at = CGPoint(x: seen.midX, y: box.midY)
            if let back { c.fill(Path(roundedRect: CGRect(x: at.x - size.width / 2 - 4, y: at.y - 7, width: size.width + 8, height: 14), cornerRadius: 4), with: .color(back)) }
            c.draw(drawn, at: at)
            return
        }
    }

    // MARK: Words

    /// Over the rows while the mouse is on one.
    func itemHint(_ source: CardSource, at t: Double) -> String {
        let name = edit.itemName(source)
        if ItemRows.bar(source, at: t, edit.itemData.stretches) != nil {
            return edit.canHideBar(source, at: t) ? "\(name): click to select, right-click to hide" : "\(name): the only thing in the video here"
        }
        if let offer = edit.offer(source, at: t) { return "Click to \(offer.move == .switchTo ? "switch to" : offer.move == .show ? "show" : "add") \(name)" }
        return "No recording of \(name) here"
    }

    @ViewBuilder func itemMenu(_ source: CardSource, at t: Double) -> some View {
        let name = edit.itemName(source)
        if ItemRows.bar(source, at: t, edit.itemData.stretches) != nil {
            Button("Hide \(name)") { edit.hideBar(source, at: t) }.disabled(!edit.canHideBar(source, at: t))
            if let all = edit.allScreens(with: source, at: t) {
                Button(all.title.capitalized) {
                    edit.pickBar(source, at: t)
                    edit.showOtherScreens()
                }
            }
        } else if let offer = edit.offer(source, at: t) {
            Button(edit.offerName(source, offer.move)) { edit.takeOffer(source, at: t) }
        } else {
            Button("No Recording of \(name) Here") {}.disabled(true)
        }
        Button("Split View Here") {
            edit.scrub(to: edit.axis.view(t))
            edit.splitScreen()
        }.disabled(!edit.canSplitScreen(at: t)).howTo("Split")
    }

    // MARK: Labels

    /// The View row's name, with the arrow that folds the rows under it away.
    var layoutLabel: some View {
        HStack(spacing: 4) {
            if !edit.itemRows.isEmpty {
                Button { itemsOpen.toggle() } label: {
                    Image(systemName: itemsOpen ? "chevron.down" : "chevron.right").font(.system(size: 9, weight: .bold)).frame(width: 12, height: Self.blurRow).contentShape(Rectangle())
                }
                .buttonStyle(.plain).focusable(false)
                .howTo("Timeline rows", itemsOpen ? "Hide the rows of people and screens." : "A row for each person and screen.")
                .accessibilityLabel(itemsOpen ? "Hide the rows of people and screens" : "Show a row for each person and screen")
            }
            Text("View").howTo("View row").tourStop(.view)
        }
    }

    private func dot(_ row: EditorModel.ItemRow) -> some View { Circle().fill(row.screen ? Self.screen : Self.person).frame(width: 7, height: 7) }

    /// S for Sam, 2 for Screen 2.
    static func short(_ row: EditorModel.ItemRow) -> String {
        if row.screen, let n = row.name.split(separator: " ").last, Int(n) != nil { return String(n) }
        return row.name.first.map { String($0).uppercased() } ?? ""
    }

    private func isPicked(_ source: CardSource) -> Bool { edit.selection == .card(source) }

    var itemLabels: some View {
        ForEach(shownRows, id: \.source) { row in
            HStack(spacing: 5) {
                dot(row)
                Text(row.name).lineLimit(1).truncationMode(.tail).fontWeight(isPicked(row.source) ? .bold : .regular)
            }
            .font(.system(size: 11)).padding(.leading, 16)
            .frame(height: Self.blurRow)
            .howTo("Timeline rows", row.name)
        }
    }

    /// The same on a narrow timeline: the arrow, and a letter or number for each.
    @ViewBuilder var itemMarks: some View {
        Group {
            if edit.itemRows.isEmpty {
                Image(systemName: "rectangle.split.2x1").font(.system(size: 11)).foregroundStyle(.quiet).frame(width: Self.iconsWidth, height: Self.blurRow).howTo("View row").accessibilityLabel("View")
            } else {
                Button { itemsOpen.toggle() } label: {
                    Image(systemName: itemsOpen ? "chevron.down" : "chevron.right").font(.system(size: 10, weight: .bold)).frame(width: Self.iconsWidth, height: Self.blurRow).contentShape(Rectangle())
                }
                .howTo("Timeline rows", itemsOpen ? "View. Hide the rows of people and screens." : "View. A row for each person and screen.")
                .accessibilityLabel(itemsOpen ? "Hide the rows of people and screens" : "Show a row for each person and screen")
            }
        }
        ForEach(shownRows, id: \.source) { row in
            // Its first letter, or a screen's number.
            Text(Self.short(row)).font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                .frame(width: 16, height: 14).background(row.screen ? Self.screen : Self.person, in: RoundedRectangle(cornerRadius: 4))
                .frame(width: Self.iconsWidth, height: Self.blurRow).howTo("Timeline rows", row.name).accessibilityLabel(row.name)
        }
    }

    // MARK: VoiceOver

    /// The bars are drawn, so this is what there is to read and do: each row by name, and each bar with its times.
    func itemAccess(_ width: Double, _ per: Double) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(shownRows.enumerated()), id: \.element.source) { i, row in
                ZStack(alignment: .topLeading) {
                    ForEach(row.stretches, id: \.range.start) { s in
                        if let r = edit.views(s.range, edit.axis).first {
                            bar(row, s)
                                .frame(width: max(1, r.length / per), height: Self.itemHeight)
                                .offset(x: (r.start - edit.left) / per, y: itemsTop + Double(i) * Self.blurRow)
                        }
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(row.name)
            }
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .allowsHitTesting(false)
    }

    private func bar(_ row: EditorModel.ItemRow, _ s: ItemRows.Stretch) -> some View {
        let middle = (s.range.start + s.range.end) / 2, state = s.state == .shown ? "in the video" : s.state == .hidden ? "hidden" : "no recording"
        return Color.clear
            .accessibilityElement()
            .accessibilityLabel("\(row.name), \(state) from \(Self.clock(s.range.start)) to \(Self.clock(s.range.end))")
            .accessibilityAddTraits(isPicked(row.source) && edit.pickedBar?.range == s.range ? .isSelected : [])
            .accessibilityActions {
                if s.state == .shown {
                    Button("Select") { edit.pickBar(row.source, at: middle) }
                    if edit.canHideBar(row.source, at: middle) { Button("Hide") { edit.hideBar(row.source, at: middle) } }
                } else if let offer = edit.offer(row.source, at: middle) {
                    Button(edit.offerName(row.source, offer.move)) { edit.takeOffer(row.source, at: middle) }
                }
            }
    }
}
