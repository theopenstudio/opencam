import SwiftUI

/// One drag session per grid. A drop can only use the takes captured here, never a path supplied by another app.
@MainActor
final class TakeOrganizer: ObservableObject {
    enum Naming { case project, stack }
    @Published var naming: Naming?
    @Published var name = ""
    private(set) var pending: [TakeItem] = []
    @Published private(set) var dragging: [TakeItem] = []
    private var monitor: Task<Void, Never>?

    func ask(_ kind: Naming, _ takes: [TakeItem]) {
        guard !takes.isEmpty else { return }
        pending = takes
        name = kind == .stack ? takes[0].title : ""
        naming = kind
    }

    func save(_ kind: Naming, model: AppModel) {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        switch kind {
        case .project:
            model.attempt {
                let project = try model.library.addProject(title, open: false)
                model.move(pending, to: project)
                model.footageRoom.pickNone()
            }
        case .stack:
            let stack = TakeProgress.Stack(id: UUID(), title: title)
            model.review(pending) { $0.stack = stack }
        }
        pending = []
    }

    func capture(_ take: TakeItem, selection: [TakeItem]) {
        cancel()
        dragging = selection.contains(where: { $0.id == take.id }) ? selection : [take]
    }

    func begin(_ take: TakeItem, selection: [TakeItem]) -> NSItemProvider {
        capture(take, selection: selection)
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: TakesList.dragged, visibility: .ownProcess) {
            $0(Data(take.id.utf8), nil)
            return nil
        }
        // SwiftUI onDrag has no end callback for Esc or drops outside this window.
        let board = NSPasteboard(name: .drag)
        let before = board.changeCount
        monitor = Task { [weak self] in
            var active: Int?
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled else { return }
                if let active, board.changeCount != active { break }
                if board.changeCount != before { active = board.changeCount }
                if NSEvent.pressedMouseButtons & 1 == 0 || CGEventSource.keyState(.combinedSessionState, key: 53) { break }
            }
            if !Task.isCancelled { self?.cancel() }
        }
        return provider
    }

    func cancel() {
        monitor?.cancel()
        monitor = nil
        dragging = []
    }

    func pair(with target: TakeItem) {
        let sources = dragging
        cancel()
        guard !sources.isEmpty, !sources.contains(where: { $0.id == target.id }) else { return }
        ask(.project, sources + [target])
    }
}

struct OrganizeGrid: ViewModifier {
    @ObservedObject var organizer: TakeOrganizer
    let model: AppModel

    func body(content: Content) -> some View {
        content.environmentObject(organizer)
            .onDisappear { organizer.cancel() }
            .alert(organizer.naming == .stack ? "Stack as alternate takes" : "New project",
                   isPresented: Binding(get: { organizer.naming != nil }, set: { if !$0 { organizer.naming = nil } }),
                   presenting: organizer.naming) { kind in
                TextField("Name", text: $organizer.name)
                Button(kind == .stack ? "Stack" : "Create and move") { organizer.save(kind, model: model) }
                    .disabled(organizer.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("Cancel", role: .cancel) {}
            } message: { kind in
                Text(kind == .stack ? "Group \(organizer.pending.count) recordings under one title. Each keeps its name, files, edits and versions." : "Move \(organizer.pending.count) takes into a new project with their edits and versions.")
            }
    }
}

struct TakeDropTray: View {
    @ObservedObject var organizer: TakeOrganizer
    let model: AppModel
    @ObservedObject var library: TakeLibrary

    var body: some View {
        if !organizer.dragging.isEmpty {
            HStack {
                Text("Move \(organizer.dragging.count)").font(.kit(.row))
                ScrollView(.vertical) {
                    Flow {
                        target(TakeLibrary.unsorted, "tray") { model.move($0, to: nil) }
                        ForEach(model.filingProjects, id: \.self) { project in
                            target(project, "folder") { model.move($0, to: project) }
                        }
                    }
                }.frame(maxHeight: 96)
                target("Trash…", "trash") { model.askTrash($0) }
            }.padding(8).plate()
        }
    }

    private func target(_ name: String, _ icon: String, action: @escaping ([TakeItem]) -> Void) -> some View {
        Label(name, systemImage: icon).font(.kit(.row)).lineLimit(1)
            .padding(.horizontal, 12).frame(height: 36).plate()
            .modifier(TakeTarget(organizer: organizer) {
                let takes = organizer.dragging
                organizer.cancel()
                action(takes)
                model.footageRoom.pickNone()
            })
    }
}

struct TakeTarget: ViewModifier {
    let organizer: TakeOrganizer
    let accept: () -> Void
    @State private var over = false

    func body(content: Content) -> some View {
        content.overlay {
            if over { RoundedRectangle(cornerRadius: Kit.Corner.card).strokeBorder(Kit.green, lineWidth: 3).allowsHitTesting(false) }
        }.onDrop(of: [TakesList.dragged], isTargeted: $over) { _ in
            guard !organizer.dragging.isEmpty else { return false }
            accept()
            return true
        }
    }
}

struct GridProjectMenu: View {
    let model: AppModel
    let takes: [TakeItem]
    @EnvironmentObject private var organizer: TakeOrganizer

    var body: some View {
        Button(TakeLibrary.unsorted) { model.move(takes, to: nil); model.footageRoom.pickNone() }
        ForEach(model.filingProjects, id: \.self) { project in
            Button(project) { model.move(takes, to: project); model.footageRoom.pickNone() }
        }
        Divider()
        Button("New project…") { organizer.ask(.project, takes) }
    }
}

struct TakeCorners: View {
    let model: AppModel
    let take: TakeItem
    let hover: Bool

    var body: some View {
        let pinned = take.progress.pinned == true
        HStack(spacing: 4) {
            Button { model.review([take]) { $0.pinned = pinned ? nil : true } } label: {
                Image(systemName: pinned ? "pin.fill" : "pin")
            }.buttonStyle(.round(26)).accessibilityLabel(pinned ? "Unpin" : "Pin").help(pinned ? "Unpin" : "Pin")
                .opacity(hover || pinned ? 1 : 0)
            Menu { GridProjectMenu(model: model, takes: [take]) } label: { Image(systemName: "folder.badge.plus") }
                .menuStyle(.button).buttonStyle(.round(26)).menuIndicator(.hidden)
                .accessibilityLabel("Move to project").help("Move to project").opacity(hover ? 1 : 0)
        }.foregroundStyle(.white)
    }
}
