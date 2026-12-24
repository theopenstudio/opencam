import AppKit
import CoreAudio
import SwiftUI
import XCTest
@testable import Capture
@testable import Recorder

/// Which mic records, with made-up mics: a mic of its own, an Osmo's, a display's, the Mac's and a headset.
final class MicChoiceTests: XCTestCase {
    private let rode = MicFacts(id: "usb-rode", name: "RØDE PodMic USB", transport: kAudioDeviceTransportTypeUSB)
    private let osmo = MicFacts(id: "usb-osmo", name: "OsmoPocket3", transport: kAudioDeviceTransportTypeUSB, ofCamera: true)
    private let display = MicFacts(id: "usb-display", name: "Studio Display Microphone", transport: kAudioDeviceTransportTypeUSB, ofCamera: true)
    private let mac = MicFacts(id: "built-in", name: "MacBook Pro Microphone", transport: kAudioDeviceTransportTypeBuiltIn)
    private let pods = MicFacts(id: "bt", name: "AirPods", transport: kAudioDeviceTransportTypeBluetooth)
    private let rodeInfo = DeviceInfo(id: "usb-rode", name: "RØDE PodMic USB")

    private let rodeChosen = MicChosen(id: "usb-rode", name: "RØDE PodMic USB", own: true)
    private let osmoChosen = MicChosen(id: "usb-osmo", name: "OsmoPocket3", own: false)

    private func pick(_ all: [MicFacts], _ chosen: MicChosen = MicChosen()) -> String? { MicChoice.pick(all, chosen: chosen)?.name }

    /// What went wrong on 2026-12-23: with the chosen mic not found, an Osmo's own mic came before every other mic.
    func testAMicOfItsOwnComesBeforeACameras() {
        XCTAssertEqual(pick([osmo, rode, mac, pods]), "RØDE PodMic USB")
        XCTAssertEqual(pick([display, osmo, rode]), "RØDE PodMic USB")
        XCTAssertEqual(pick([osmo, mac, pods]), "OsmoPocket3", "a camera's mic before the Mac's, as it was")
        XCTAssertEqual(pick([pods, mac]), "MacBook Pro Microphone")
        XCTAssertEqual(pick([pods]), "AirPods", "Bluetooth only when nothing else is there")
        XCTAssertNil(pick([]))
    }

    func testTheMicThatWasChosenWins() {
        XCTAssertEqual(pick([rode, osmo, mac], osmoChosen), "OsmoPocket3")
        XCTAssertEqual(pick([rode, pods], MicChosen(id: "bt", name: "AirPods", own: false)), "AirPods")
        // The same mic at another plug can have another id.
        let moved = MicFacts(id: "usb-rode-2", name: "RØDE PodMic USB", transport: kAudioDeviceTransportTypeUSB)
        let yeti = MicFacts(id: "usb-yeti", name: "Yeti", transport: kAudioDeviceTransportTypeUSB)
        XCTAssertEqual(MicChoice.pick([yeti, moved], chosen: rodeChosen)?.id, "usb-rode-2")
        XCTAssertEqual(pick([yeti, moved], MicChosen(id: "usb-rode")), "Yeti", "chosen before names were kept: the first mic of its own")
        // Away: the best of what is left.
        XCTAssertEqual(pick([osmo, mac], rodeChosen), "OsmoPocket3")
    }

    /// A USB mic that was chosen before names were kept has its name in its id.
    func testTheNameInAnID() {
        XCTAssertEqual(MicChoice.name(inID: "AppleUSBAudioEngine:RØDE:RØDE PodMic USB:1B2C3D:1"), "RØDE PodMic USB")
        XCTAssertEqual(MicChoice.name(inID: "AppleUSBAudioEngine:Unknown Manufacturer:USB PnP Sound Device:14140000:1"), "USB PnP Sound Device")
        XCTAssertNil(MicChoice.name(inID: "BuiltInMicrophoneDevice"))
        XCTAssertNil(MicChoice.name(inID: "AA-BB-CC-DD-EE-FF:input"))
        XCTAssertNil(MicChoice.name(inID: "AppleUSBAudioEngine:::"))
        XCTAssertNil(MicChoice.name(inID: nil))
    }

    func testWhichMicsAreACameras() {
        let usb = kAudioDeviceTransportTypeUSB
        XCTAssertTrue(MicChoice.isCameraMic(name: "OsmoPocket3", transport: usb, linked: false, cameras: ["OsmoPocket3"]))
        XCTAssertTrue(MicChoice.isCameraMic(name: "OsmoPocket3", transport: usb, linked: false, cameras: []), "also when its picture is not there")
        XCTAssertTrue(MicChoice.isCameraMic(name: "Studio Display Microphone", transport: usb, linked: false, cameras: ["Studio Display Camera"]))
        XCTAssertTrue(MicChoice.isCameraMic(name: "Anything", transport: usb, linked: true, cameras: []), "macOS says they are one device")
        XCTAssertFalse(MicChoice.isCameraMic(name: "RØDE PodMic USB", transport: usb, linked: false, cameras: ["OsmoPocket3", "FaceTime HD Camera"]))
        XCTAssertFalse(MicChoice.isCameraMic(name: "DJI Mic 2", transport: usb, linked: false, cameras: ["OsmoPocket3"]), "a wireless mic is a mic of its own")
        XCTAssertFalse(MicChoice.isCameraMic(name: "MacBook Pro Microphone", transport: kAudioDeviceTransportTypeBuiltIn, linked: true, cameras: ["MacBook Pro Camera"]), "the Mac's mic is the Mac's")
        XCTAssertEqual(MicChoice.bare("Studio Display Camera"), "studio display")
        XCTAssertEqual(MicChoice.bare("OsmoPocket3"), "osmopocket3")
        XCTAssertTrue(rode.isOwn)
        XCTAssertFalse(osmo.isOwn)
        XCTAssertFalse(mac.isOwn)
        XCTAssertFalse(pods.isOwn)
        XCTAssertTrue(osmo.likeCamera)
        XCTAssertFalse(display.likeCamera, "its name says that it is a mic")
        XCTAssertFalse(rode.likeCamera)
        XCTAssertEqual(osmo.said, "OsmoPocket3, the camera's own mic")
        XCTAssertEqual(display.said, "Studio Display Microphone")
    }

    func testSaysWhenTheChosenMicIsAway() {
        let advice = MicChoice.advice([osmo, mac], using: "usb-osmo", chosen: rodeChosen)
        XCTAssertEqual(advice, .missing(chosen: "RØDE PodMic USB", using: "OsmoPocket3, the camera's own mic"))
        XCTAssertEqual(advice?.text, "RØDE PodMic USB is not connected. Your voice is recorded by OsmoPocket3, the camera's own mic.")
        XCTAssertNil(advice?.offer, "there is nothing better to offer")
        // Chosen in an older version, which kept only the id. What it is, is not known, so it is said.
        XCTAssertEqual(MicChoice.advice([mac], using: "built-in", chosen: MicChosen(id: "old"))?.text,
                       "The mic you chose is not connected. Your voice is recorded by MacBook Pro Microphone.")
        // Another mic of its own records: nothing to worry about.
        let yeti = MicFacts(id: "usb-yeti", name: "Yeti", transport: kAudioDeviceTransportTypeUSB)
        XCTAssertNil(MicChoice.advice([yeti, osmo], using: "usb-yeti", chosen: rodeChosen))
        // A headset that was chosen is away: the Mac's mic is no worse, so nothing is said.
        XCTAssertNil(MicChoice.advice([mac], using: "built-in", chosen: MicChosen(id: "bt", name: "AirPods", own: false)))
        // Nothing was ever chosen, and nothing better is there.
        XCTAssertNil(MicChoice.advice([osmo, mac], using: "usb-osmo", chosen: MicChosen()))
        XCTAssertNil(MicChoice.advice([], using: nil, chosen: rodeChosen), "no mic at all has its own message")
    }

    func testOffersTheBetterMic() {
        // The Osmo's mic was chosen by hand at some time, and the RØDE is connected.
        let advice = MicChoice.advice([osmo, rode], using: "usb-osmo", chosen: osmoChosen)
        XCTAssertEqual(advice?.text, "Your voice is recorded by OsmoPocket3, the camera's own mic. RØDE PodMic USB is connected too.")
        XCTAssertEqual(advice?.offer, rodeInfo)
        // Closing the notice keeps the Osmo's.
        XCTAssertNil(MicChoice.advice([osmo, rode], using: "usb-osmo", chosen: MicChosen(id: "usb-osmo", name: "OsmoPocket3", own: false, kept: "usb-osmo")))
        // So does choosing it by hand while the RØDE is connected.
        XCTAssertTrue(MicChoice.keeps("usb-osmo", in: [osmo, rode]))
        XCTAssertTrue(MicChoice.keeps("built-in", in: [mac, rode]))
        XCTAssertFalse(MicChoice.keeps("usb-osmo", in: [osmo, mac]), "nothing better is there")
        XCTAssertFalse(MicChoice.keeps("usb-rode", in: [osmo, rode]))
        XCTAssertFalse(MicChoice.keeps("gone", in: [osmo, rode]))
        XCTAssertNil(MicChoice.advice([osmo, rode], using: "usb-rode", chosen: rodeChosen), "the RØDE records")
        XCTAssertNil(MicChoice.advice([osmo, rode], using: "usb-rode", chosen: MicChosen(kept: "usb-osmo")))
    }

    func testATakeStaysOnItsMic() {
        // The RØDE is plugged in during a take that began on the Osmo's mic.
        let chosen = MicChoice.advice([osmo, rode], using: "usb-osmo", chosen: rodeChosen)
        XCTAssertEqual(chosen?.text, "This take is recorded by OsmoPocket3, the camera's own mic. RØDE PodMic USB takes over when it ends.")
        XCTAssertNil(chosen?.offer, "a take can't change its mic")
        let never = MicChoice.advice([osmo, rode], using: "usb-osmo", chosen: MicChosen())
        XCTAssertEqual(never, .better(using: "OsmoPocket3, the camera's own mic", better: rodeInfo, after: true))
    }

    func testWordsHaveNoDashes() {
        let all: [MicAdvice] = [
            .missing(chosen: nil, using: "A"), .missing(chosen: "B", using: "A"),
            .better(using: "A", better: DeviceInfo(id: "b", name: "B"), after: true), .better(using: "A", better: DeviceInfo(id: "b", name: "B"), after: false),
        ]
        for one in all { XCTAssertNil(one.text.rangeOfCharacter(from: CharacterSet(charactersIn: "\u{2013}\u{2014}"))) }
    }

    // MARK: Pictures to look at

    @MainActor
    func testMicShots() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        _ = NSApplication.shared
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        let better = MicAdvice.better(using: osmo.said, better: rodeInfo, after: false)
        let missing = MicAdvice.missing(chosen: "RØDE PodMic USB", using: osmo.said)
        let views: [(String, AnyView, NSSize)] = [
            ("mic-notice-better", AnyView(NoticeRow(message: better.text, kind: .careful, extra: Button("Use RØDE PodMic USB") {})), NSSize(width: 900, height: 80)),
            ("mic-notice-better-small", AnyView(NoticeRow(message: better.text, kind: .careful, extra: Button("Use RØDE PodMic USB") {})), NSSize(width: 560, height: 110)),
            ("mic-notice-missing", AnyView(NoticeRow(message: missing.text, kind: .careful, extra: EmptyView())), NSSize(width: 900, height: 80)),
            ("mic-audio-line", AnyView(AudioPanel(meter: MeterModel(), mic: "OsmoPocket3", muted: false, ofCamera: true)), NSSize(width: 520, height: 78)),
            ("mic-audio-line-small", AnyView(AudioPanel(meter: MeterModel(), mic: "OsmoPocket3", muted: true, ofCamera: true).environment(\.fit, 0.7)), NSSize(width: 300, height: 55)),
        ]
        for (name, view, size) in views {
            let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height, alignment: .top).preferredColorScheme(.dark).background(Color.black))
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            host.frame.size = size
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .seconds(0.5))
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("\(name).png"))
        }
    }
}
