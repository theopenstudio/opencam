import SwiftUI

@MainActor
final class BackupModel: ObservableObject {
    enum Place: String, CaseIterable, Codable {
        case disk = "External disk", drive = "Google Drive", custom = "Custom"
    }

    private let defaults: UserDefaults
    @Published private(set) var targets: [Place: LibraryBackup.Target] = [:]
    @Published private(set) var log: [String] = []
    @Published private(set) var status: String?
    @Published var automatic: Bool { didSet { defaults.set(automatic, forKey: "libraryBackupAfterSave") } }
    private var batch: Task<Void, Never>?
    private(set) var pending: Task<Void, Never>?
    var busy: () -> Bool = { false }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        automatic = defaults.bool(forKey: "libraryBackupAfterSave")
        log = defaults.stringArray(forKey: "libraryBackupLog") ?? []
        if let data = defaults.data(forKey: "libraryBackupTargets"),
           let saved = try? JSONDecoder().decode([Place: LibraryBackup.Target].self, from: data) { targets = saved }
    }

    func set(_ place: Place, _ url: URL?) {
        do {
            targets[place] = try url.map(LibraryBackup.Target.init)
            defaults.set(try JSONEncoder().encode(targets), forKey: "libraryBackupTargets")
            if targets.isEmpty { automatic = false }
        } catch { record(place, error.localizedDescription) }
    }

    private func record(_ place: Place, _ outcome: String) {
        log.insert("\(Date().formatted()) · \(place.rawValue) · \(outcome)", at: 0)
        log = Array(log.prefix(50))
        defaults.set(log, forKey: "libraryBackupLog")
    }

    func saved(_ root: URL) {
        guard automatic, !targets.isEmpty else { return }
        pending?.cancel()
        pending = Task { [weak self] in
            // Several saves can belong to one take. Let placement and sidecars finish.
            repeat {
                do { try await Task.sleep(for: .seconds(3)) } catch { return }
                guard let self, self.automatic else { return }
                if !self.busy(), self.batch == nil {
                    self.start(root)
                    return
                }
            } while true
        }
    }

    func cancel() {
        batch?.cancel()
        pending?.cancel()
    }

    func start(_ root: URL, only: Place? = nil) {
        guard batch == nil else { return }
        let selected = Place.allCases.filter { targets[$0] != nil && (only == nil || only == $0) }
        guard !busy() else {
            for place in selected { record(place, "Finish recording before backing up.") }
            return
        }
        status = "Preparing backup"
        batch = Task {
            defer { status = nil; batch = nil }
            for place in selected {
                guard !Task.isCancelled, !busy(), let target = targets[place] else { break }
                status = "\(place.rawValue) · Copying"
                let worker = Task.detached(priority: .utility) { [weak self] in
                    try LibraryBackup.run(source: root, target: target) { message in
                        Task { @MainActor [weak self] in
                            if self?.status != nil { self?.status = "\(place.rawValue) · \(message)" }
                        }
                    }
                }
                do {
                    let result = try await withTaskCancellationHandler {
                        try await worker.value
                    } onCancel: { worker.cancel() }
                    let size = ByteCountFormatter.string(fromByteCount: result.bytes, countStyle: .file)
                    record(place, "Verified \(result.files) files (\(size)) in \(target.folder.lastPathComponent) / \(result.folder.lastPathComponent)")
                } catch is CancellationError {
                    record(place, "Cancelled. No snapshot published.")
                } catch { record(place, "Failed. \(error.localizedDescription)") }
            }
        }
    }
}

struct BackupSettings: View {
    @ObservedObject var backup: BackupModel
    let root: URL
    @State private var expanded = false
    static let guide = "Back up your library, step by step"

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Library backups").font(.headline)
                Spacer()
                Button("How to back up and restore") { AppModel.shared.openHowTo(Self.guide) }.buttonStyle(.kitLink)
            }.tourStop(.backup)
            Text("Each run makes a full copy in OpenCam Backups. Choose a synced folder for Drive or a mounted folder for R2. Check cloud sync separately.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ForEach(BackupModel.Place.allCases, id: \.self) { place in
                HStack {
                    Text(place.rawValue).frame(width: 105, alignment: .leading)
                    if let target = backup.targets[place] {
                        Text(target.folder.lastPathComponent).lineLimit(1).truncationMode(.middle).help(target.folder.path)
                        Spacer()
                        Button("Back up") { backup.start(root, only: place) }
                        Button("Forget") { backup.set(place, nil) }.help("Stop using this folder. Copies stay in place.")
                    } else { Spacer() }
                    Button("Choose...") { choose(place) }
                }.disabled(backup.status != nil)
            }
            HStack {
                Toggle("After each saved recording", isOn: $backup.automatic).disabled(backup.targets.isEmpty)
                Spacer()
                if let status = backup.status {
                    Text(status).font(.caption)
                    Button("Cancel") { backup.cancel() }
                } else {
                    Button("Back up all") { backup.start(root) }.disabled(backup.targets.isEmpty).howTo(Self.guide)
                }
            }
            if let last = backup.log.first {
                DisclosureGroup("Backup log", isExpanded: $expanded) {
                    ForEach(backup.log.indices, id: \.self) { i in
                        Text(backup.log[i]).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled).padding(.vertical, 3)
                    }
                }
                if !expanded { Text(last).lineLimit(2).truncationMode(.middle).textSelection(.enabled) }
            }
        }.font(.callout)
    }

    private func choose(_ place: BackupModel.Place) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.resolvesAliases = false
        panel.prompt = "Choose"
        panel.message = "Choose the parent folder for OpenCam Backups (\(place.rawValue))."
        if panel.runModal() == .OK, let url = panel.url { backup.set(place, url) }
    }
}
