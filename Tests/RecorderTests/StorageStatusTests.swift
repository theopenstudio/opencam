@testable import Recorder
import XCTest

final class StorageStatusTests: XCTestCase {
    func testOnlyConfiguredOrRegisteredDisksAreCounted() {
        let mounted = [
            StorageRegistry.Volume(id: "1", name: "Footage", url: URL(fileURLWithPath: "/Volumes/Footage")),
            .init(id: "2", name: "Recordings", url: URL(fileURLWithPath: "/Volumes/Recordings")),
            .init(id: "3", name: "Unrelated", url: URL(fileURLWithPath: "/Volumes/Unrelated")),
            .init(id: "4", name: "Renamed backup", url: URL(fileURLWithPath: "/Volumes/Renamed backup"))
        ]
        let drives = StorageRegistry.drives(recordings: URL(fileURLWithPath: "/Volumes/Recordings/OpenCam"), destinations: [
            .init(name: "Footage", purpose: "Footage library", connected: true),
            .init(name: "Archive", purpose: "Footage archive", connected: false)
        ], mounted: mounted, registered: [.init(id: "1", name: "Footage"), .init(id: "4", name: "Backup"), .init(id: "5", name: "Travel SSD")])
        XCTAssertEqual(drives.map(\.name), ["Footage", "Archive", "Recordings", "Renamed backup", "Travel SSD"])
        XCTAssertEqual(drives.filter(\.connected).count, 3)
        XCTAssertEqual(drives.first?.registration, "1")
        XCTAssertFalse(drives.contains { $0.name == "Unrelated" })
    }

    func testInternalRecordingsFolderDoesNotCountAsExternalStorage() {
        XCTAssertTrue(StorageRegistry.drives(recordings: URL(fileURLWithPath: "/Users/person/Recordings"), destinations: [], mounted: [], registered: []).isEmpty)
    }
}
