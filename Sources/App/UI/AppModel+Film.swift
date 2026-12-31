import AppKit
import AVFoundation
import Capture
import CoreMedia
import Document
import SwiftUI

/// The second camera's job: another angle, the desk from above, or a whiteboard.
extension AppModel {
    /// A layout change alone never starts or stops a writer.
    func sourceRecordingStatus(_ source: CardSource) -> String {
        let writing: Bool
        switch source {
        case .guest: return "Remote"
        case .me:
            guard cameraOn else { return "Offline" }
            writing = (engine as? CaptureEngine)?.writingCamera(second: false) == true
        case .camera2:
            guard secondID != nil else { return "Offline" }
            writing = (engine as? CaptureEngine)?.writingCamera(second: true) == true
        case .screen:
            guard let capture = scene.capture(of: source) else { return "Offline" }
            if source == scene.filmed?.source && filmStopped { return "Offline" }
            writing = capture.writingScreen
        }
        guard isTaking else { return "Preview" }
        if state == .paused { return "Paused" }
        return writing ? "REC" : "Waiting"
    }

    /// What it does here and now.
    var jobNow: CameraJob { inPodcast ? .angle : secondJob }
    /// The camera the jobs are about. nil: they are not shown.
    var jobCamera: JobCamera? { ownCard ? nil : CameraJob.candidate(second: secondID, first: cameraID, jobCameras) }
    /// The one that is on. nil: there is no second camera.
    var jobPicked: CameraJob? { secondID == nil || jobCamera?.id != secondID ? nil : secondJob }

    func wireFilm() {
        guard let camera = engine as? CaptureEngine else { return }
        camera.onFilming = { [weak self] on in MainActor.assumeIsolated { self?.filming(on) } }
        scene.onFilmOff = { [weak self] in self?.selectSecond(nil) }
    }

    func canPick(_ job: CameraJob) -> Bool {
        guard let camera = jobCamera, job.works(camera, first: cameraID) else { return false }
        if state == .idle { return true }
        return !inPodcast && job == .angle && (engine as? CaptureEngine)?.canSelectSecond(camera.id, for: job) == true
    }

    /// One click: this camera, for this.
    func pick(_ job: CameraJob) {
        guard canPick(job), let camera = jobCamera else { return }
        secondJob = job
        CameraJob.saved = job
        (engine as? CaptureEngine)?.selectSecond(camera.id, for: inPodcast ? .angle : job)
        syncJob()
        if state == .idle { turnOn() }
    }

    /// The camera, the room or the job changed: the engine and the layouts follow. A take keeps what it started with.
    func syncJob() {
        guard let camera = engine as? CaptureEngine else { return }
        if jobCameras != camera.jobCameras { jobCameras = camera.jobCameras }
        guard camera.state == .idle else { return }
        camera.useJob(jobNow)
        let kind = camera.secondID == nil || camera.ownCard ? nil : jobNow.kind
        let capture = scene.film(kind)
        camera.onFilm = capture.map { capture in { [weak capture] pixels, t in capture?.film(pixels, at: t) } }
        if kind == nil { filmStopped = false }
    }

    /// The pictures of the desk or the board come, or have stopped.
    func filming(_ on: Bool) {
        guard let one = scene.filmed else { return }
        let name = jobCamera?.name ?? "The second camera", said = "\(name) stopped sending its picture."
        if on {
            filmStopped = false
            if problem?.hasPrefix(said) == true { problem = nil }
            return
        }
        let had = scene.filmSize != nil
        scene.capture(number: one.screen)?.filmStopped()
        // Turned off here, or by the Mac going to sleep: nothing to say.
        guard had, cameraOn, secondID != nil else { return }
        filmStopped = true
        problem = said + (isTaking ? " The take goes on, and what it filmed is kept. It is back by itself when the phone is." : " It is back by itself when the camera is.")
    }

    /// Apple's own window, which shows how to put the phone.
    func lineUpDesk() {
        guard state == .idle else { return }
        if deskSetup == nil { deskSetup = DeskSetup() }
        deskSetup?.show { [weak self] why in self?.problem = why }
    }
}

/// Desk View's set-up, by Apple. It draws where the desk is cut out, over the phone's picture.
@MainActor final class DeskSetup {
    private let app = AVCaptureDeskViewApplication()

    func show(_ failed: @escaping @MainActor (String) -> Void) {
        app.present { error in
            guard let error else { return }
            let why = error.localizedDescription
            DispatchQueue.main.async { MainActor.assumeIsolated { failed("Desk View could not open: \(why)") } }
        }
    }
}
