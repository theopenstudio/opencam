import SwiftUI

/// Everything in the window fits at any size. Text, buttons and panels get smaller first. Then rows of controls go onto more lines.
enum Fit {
    static let smallest = CGSize(width: 800, height: 600)

    /// 1 in a window with room to spare, less in a smaller one.
    static func of(_ size: CGSize) -> Double { min(1, max(0.6, min(size.width / 1400, size.height / 860))) }
}

private struct FitKey: EnvironmentKey { static let defaultValue = 1.0 }
private struct StubKey: EnvironmentKey { static let defaultValue: UserDefaults? = nil }
private struct StackedKey: EnvironmentKey { static let defaultValue = false }
private struct TallKey: EnvironmentKey { static let defaultValue = false }
private struct IconsKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// Icon over name, the way every button in a `ButtonRow` looks.
    var stackedControls: Bool {
        get { self[StackedKey.self] }
        set { self[StackedKey.self] = newValue }
    }
    /// Only the icon: the name is its tooltip. For a row with little room.
    var iconControls: Bool {
        get { self[IconsKey.self] }
        set { self[IconsKey.self] = newValue }
    }
    /// No button in this row has a key, so none keeps room for one.
    var keylessControls: Bool {
        get { self[KeylessControls.self] }
        set { self[KeylessControls.self] = newValue }
    }

    /// The editor's bar, whose buttons are taller.
    var tallControls: Bool {
        get { self[TallKey.self] }
        set { self[TallKey.self] = newValue }
    }
}

extension EnvironmentValues {
    /// Set only for pictures of Settings: everything that would look at this Mac says Ready, and settings come from here, not from the person's.
    var stubbed: UserDefaults? {
        get { self[StubKey.self] }
        set { self[StubKey.self] = newValue }
    }
}

extension EnvironmentValues {
    var fit: Double {
        get { self[FitKey.self] }
        set { self[FitKey.self] = newValue }
    }
}

/// Side by side, on as many lines as it takes.
struct Flow: Layout {
    var spacing = 8.0, line = 6.0

    private func place(_ views: Subviews, _ width: Double) -> (frames: [CGRect], size: CGSize) {
        var rows: [[(Int, CGSize)]] = [[]], x = 0.0
        for (i, view) in views.enumerated() {
            var size = view.sizeThatFits(.unspecified)
            if size.width > width { size = view.sizeThatFits(.init(width: width, height: nil)) }
            if x > 0, x + size.width > width { rows.append([]); x = 0 }
            rows[rows.count - 1].append((i, size))
            x += size.width + spacing
        }
        var frames = Array(repeating: CGRect.zero, count: views.count), y = 0.0, widest = 0.0
        for row in rows where !row.isEmpty {
            let height = row.map(\.1.height).max() ?? 0
            if y > 0 { y += line }
            var x = 0.0
            for (i, size) in row {
                frames[i] = CGRect(x: x, y: y + (height - size.height) / 2, width: size.width, height: size.height)
                x += size.width + spacing
            }
            widest = max(widest, x - spacing)
            y += height
        }
        return (frames, CGSize(width: widest, height: y))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        place(subviews, proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, place(subviews, bounds.width + 0.5).frames) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: .init(frame.size))
        }
    }
}

/// Buttons that are all the same size. Put a button in a `ButtonRow` and it gets an equal share: never give one its own width.
struct ButtonRow<Content: View>: View {
    var spacing = 6.0
    /// The narrowest a button gets before there is another line, and how many lines there can be.
    var least = 60.0, most = 2
    @ViewBuilder let content: Content

    var body: some View {
        EvenRow(spacing: spacing, least: least, most: most) { content }.environment(\.stackedControls, true)
    }
}

/// Every view gets the same width. Below `least` for each, they go onto a second line, still all the same width.
struct EvenRow: Layout {
    var spacing = 6.0, least = 60.0, most = 2

    func grid(_ count: Int, _ width: Double) -> (columns: Int, rows: Int, cell: Double) {
        guard count > 0, width.isFinite else { return (max(1, count), 1, least) }
        let room = max(1, Int(min(Double(count), (width + spacing) / (least + spacing))))
        let rows = min(most, (count + room - 1) / room), columns = (count + rows - 1) / rows
        return (columns, rows, max(0, (width - spacing * Double(columns - 1)) / Double(columns)))
    }

    private func height(_ views: Subviews, _ cell: Double) -> Double {
        views.map { $0.sizeThatFits(.init(width: cell, height: nil)).height }.max() ?? 0
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width.map { Double($0) } ?? Double(subviews.count) * (least + spacing) - spacing
        let (_, rows, cell) = grid(subviews.count, width + 0.5)  // as in placing, or it can be as high as two rows with one in it
        return CGSize(width: width, height: Double(rows) * height(subviews, cell) + Double(rows - 1) * spacing)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (columns, _, cell) = grid(subviews.count, bounds.width + 0.5), tall = height(subviews, cell)
        for (i, view) in subviews.enumerated() {
            view.place(at: CGPoint(x: bounds.minX + Double(i % columns) * (cell + spacing), y: bounds.minY + Double(i / columns) * (tall + spacing)),
                       proposal: .init(width: cell, height: tall))
        }
    }
}

/// A name that can be clicked and changed. Return or clicking away keeps it, Esc does not.
struct NameField: View {
    @Binding var text: String?
    let done: () -> Void
    @FocusState private var focused: Bool
    @State private var clicks: Any?

    var body: some View {
        TextField("Name", text: Binding(get: { text ?? "" }, set: { if text != nil { text = $0 } }))
            .textFieldStyle(.kitBox).focused($focused).frame(minWidth: 80, idealWidth: 220, maxWidth: 260)
            .onSubmit { done() }
            .onExitCommand { text = nil }
            .onChange(of: focused) { _, now in if !now { done() } }
            .onAppear {
                focused = true
                clicks = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
                    let hit = event.window?.contentView.flatMap { $0.hitTest($0.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow) }
                    if !(hit is NSText || hit is NSTextField) { DispatchQueue.main.async { done() } }
                    return event
                }
            }
            .onDisappear { if let clicks { NSEvent.removeMonitor(clicks) } }
    }
}

private struct KeylessControls: EnvironmentKey {
    static let defaultValue = false
}
