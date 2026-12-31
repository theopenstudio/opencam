import AppKit
import Assist
import Combine
import Interop
import SwiftUI

/// Storage selected in OpenCam or Footage, plus disks explicitly registered by the person.
@MainActor
final class StorageRegistry: ObservableObject {
    static let shared = StorageRegistry(defaults: NSClassFromString("XCTestCase") == nil ? .standard : UserDefaults(suiteName: "storage-tests-" + UUID().uuidString)!)
    static let key = "registeredStorage"

    struct Volume: Equatable, Sendable {
        let id: String, name: String, url: URL
    }

    struct Registration: Codable, Equatable, Identifiable {
        let id: String, name: String
    }

    struct Destination: Equatable {
        let name: String, purpose: String, connected: Bool
    }

    struct Drive: Identifiable, Equatable {
        let id: String, name: String
        var connected: Bool
        var purposes: [String]
        var registration: String?
        var status: String { "\(name): \(connected ? "connected" : "not connected")" }
    }

    @Published private(set) var mounted: [Volume] = []
    @Published private(set) var registered: [Registration]
    private let defaults: UserDefaults
    private var observing: AnyCancellable?
    private var scans = 0

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        registered = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([Registration].self, from: $0) } ?? []
        guard NSClassFromString("XCTestCase") == nil else { return }
        let center = NSWorkspace.shared.notificationCenter
        observing = center.publisher(for: NSWorkspace.didMountNotification)
            .merge(with: center.publisher(for: NSWorkspace.didUnmountNotification), center.publisher(for: NSWorkspace.didRenameVolumeNotification))
            .receive(on: RunLoop.main).sink { [weak self] _ in self?.refresh() }
        refresh()
    }

    private func refresh() {
        scans += 1
        let scan = scans
        Task {
            let found = await Task.detached(priority: .utility) {
                let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: Array(Self.keys), options: [.skipHiddenVolumes]) ?? []
                return urls.compactMap(Self.volume).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            }.value
            guard scan == scans else { return }
            if mounted != found { mounted = found }
        }
    }

    private nonisolated static let keys: Set<URLResourceKey> = [.volumeIsInternalKey, .volumeLocalizedNameKey, .volumeUUIDStringKey, .volumeURLKey]

    private nonisolated static func volume(_ url: URL) -> Volume? {
        guard let values = try? url.resourceValues(forKeys: keys), values.volumeIsInternal == false, let root = values.volume else { return nil }
        return Volume(id: values.volumeUUIDString ?? root.path, name: values.volumeLocalizedName ?? root.lastPathComponent, url: root)
    }

    func register(_ url: URL) throws {
        guard let volume = Self.volume(url) else { throw Trouble("Choose a connected external drive.") }
        if !registered.contains(where: { $0.id == volume.id }) {
            registered.append(.init(id: volume.id, name: volume.name))
            save()
        }
        refresh()
    }

    func forget(_ id: String) {
        registered.removeAll { $0.id == id }
        save()
    }

    private func save() { if let data = try? JSONEncoder().encode(registered) { defaults.set(data, forKey: Self.key) } }

    func drives(recordings: URL, footage: LibraryModel) -> [Drive] {
        var destinations = footage.drives.compactMap { drive -> Destination? in
            switch drive.role {
            case .library: return .init(name: drive.name, purpose: "Footage library", connected: drive.mounted)
            case .archive: return .init(name: drive.name, purpose: "Footage archive", connected: drive.mounted)
            case .card, .drive: return nil
            }
        }
        for (name, connected, purpose) in [(footage.now.libraryName, footage.now.libraryIn, "Footage library"), (footage.now.archiveName, footage.now.archiveIn, "Footage archive")] {
            if let name, !destinations.contains(where: { $0.purpose == purpose }) { destinations.append(.init(name: name, purpose: purpose, connected: connected)) }
        }
        return Self.drives(recordings: recordings, destinations: destinations, mounted: mounted, registered: registered)
    }

    /// The mounted list is used only to resolve a configured or registered disk.
    nonisolated static func drives(recordings: URL, destinations: [Destination], mounted: [Volume], registered: [Registration]) -> [Drive] {
        var known = destinations
        let parts = recordings.standardizedFileURL.pathComponents
        if parts.count > 2, parts[1] == "Volumes" {
            let name = parts[2]
            let connected = mounted.contains { $0.url.lastPathComponent == name }
            known.append(.init(name: name, purpose: "Recordings", connected: connected))
        }
        var rows: [Drive] = []
        for destination in known {
            if let index = rows.firstIndex(where: { $0.name == destination.name }) {
                rows[index].purposes.append(destination.purpose)
                rows[index].connected = rows[index].connected || destination.connected
            } else {
                rows.append(.init(id: "destination-" + destination.name, name: destination.name, connected: destination.connected, purposes: [destination.purpose]))
            }
        }
        for registration in registered {
            let volume = mounted.first { $0.id == registration.id }
            let name = volume?.name ?? registration.name
            if let index = rows.firstIndex(where: { $0.registration == nil && ($0.name == name || $0.name == registration.name) }) {
                rows[index].registration = registration.id
                rows[index].connected = rows[index].connected || volume != nil
            } else {
                rows.append(.init(id: registration.id, name: name, connected: volume != nil, purposes: ["Registered"], registration: registration.id))
            }
        }
        return rows
    }
}

/// The status count opens this page directly. A registration only monitors availability.
struct StorageSettings: View {
    @ObservedObject var recordings: TakeLibrary
    @ObservedObject var library: LibraryModel
    @ObservedObject var registry = StorageRegistry.shared
    let backup: BackupModel
    @StateObject var tour = TourModel()
    var showLibrary: () -> Void = {}
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                BackupSettings(backup: backup, root: recordings.root)
                KitLine()
                drivesForm
            }.padding(24)
        }
        .frame(width: 640).frame(idealHeight: 600)
        .tourLayer(tour, hidden: false) { AppModel.shared.openHowTo($0) }
        .onAppear { if !backup.busy() { tour.startIfDue(.storage) } }
        .onDisappear { tour.cancel() }
    }

    private var drivesForm: some View {
        Form {
            Text("Storage").font(.headline).accessibilityAddTraits(.isHeader)
            Text("Recording destinations and the Footage library and archive are tracked automatically. Register other drives you use with OpenCam.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            let drives = registry.drives(recordings: recordings.root, footage: library)
            if drives.isEmpty { Text("No external storage registered").foregroundStyle(.secondary) }
            ForEach(drives) { drive in
                LabeledContent {
                    HStack(spacing: 8) {
                        Label(drive.connected ? "Connected" : "Not connected", systemImage: drive.connected ? "checkmark.circle.fill" : "exclamationmark.circle").foregroundStyle(drive.connected ? Kit.green : Kit.amber)
                        if let id = drive.registration { Button("Forget") { registry.forget(id) }.help("Remove this drive from the registered list.") }
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(drive.name)
                        Text(drive.purposes.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Button("Register drive...") { choose() }.howTo("Registered storage")
            Button("Recording location") { SettingsTab.general.pick() }.buttonStyle(.link)
            if library.hasFootage { Button("Library drives and cards", action: showLibrary).buttonStyle(.link) }
            if let error { Text(error).foregroundStyle(Kit.amber) }
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.directoryURL = URL(fileURLWithPath: "/Volumes", isDirectory: true)
        panel.prompt = "Register"
        if panel.runModal() == .OK, let url = panel.url {
            do { try registry.register(url); error = nil } catch { self.error = error.localizedDescription }
        }
    }
}
