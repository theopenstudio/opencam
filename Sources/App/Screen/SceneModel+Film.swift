import Capture
import CoreMedia
import Document
import Editing
import Render
import SwiftUI

/// Looks for the corners of a board by itself.
enum BoardSearch: Equatable { case off, looking, found, missed }

/// A desk or a board that the second camera films. To the layouts it is one more screen, with a number and files of its own.
extension SceneModel {
    /// What a desk or a board is called in the layouts and menus.
    var names: [CardSource: String] { filmed.map { [$0.source: $0.kind.name] } ?? [:] }
    /// For the mark on the small drawings of the layouts.
    var filmedKinds: [CardSource: FilmedScreen.Kind] { filmed.map { [$0.source: $0.kind] } ?? [:] }
    /// The screens, windows and apps, without a desk or a board.
    var shared: [CardSource] { sources.filter { $0.isScreen && $0 != filmed?.source } }
    /// It sends its picture now.
    var filmSize: CGSize? { filmed.flatMap { size(of: $0.source) } }

    private static func key(_ kind: FilmedScreen.Kind) -> String { "filmed." + kind.rawValue }

    /// As it was looked at the last time. The corners are not kept: the board or the phone has moved since.
    private static func look(_ kind: FilmedScreen.Kind, _ screen: Int) -> FilmedScreen {
        let kept = UserDefaults.standard.dictionary(forKey: key(kind))
        let turns = kept?["turns"] as? Int ?? 0
        return FilmedScreen(screen: screen, kind: kind, turns: turns == 0 ? nil : turns, clear: kept?["clear"] as? Bool ?? (kind == .board) ? true : nil)
    }

    /// The second camera is for a desk or a board now, or no longer. The capture its pictures go to. nil: none.
    @discardableResult func film(_ kind: FilmedScreen.Kind?) -> ScreenCapture? {
        guard let kind else {
            guard let one = filmed else { return nil }
            search(false)
            search = .off
            straightening = false
            // As with a screen: its card goes, and what is left is laid out without it.
            removeMonitor(one.screen)
            filmed = nil
            (filmRaw, away) = (nil, nil)
            return nil
        }
        if let one = filmed {
            if one.kind != kind {
                search(false)
                look(Self.look(kind, one.screen), step: false)
                if filmSize != nil { searchSoon() }
            }
            return capture(number: one.screen)
        }
        let (n, capture) = newFilm()
        filmed = Self.look(kind, n)
        filmView.look = filmed
        capture.develop = { [filmView] in filmView.buffer($0) }
        capture.onChange = { [weak self, weak capture] size, _ in MainActor.assumeIsolated { self?.filmChanged(n, capture, size) } }
        capture.onProblem = { [weak self] why in MainActor.assumeIsolated { self?.onProblem?("\(self?.filmed?.kind.name ?? "Second camera"): \(why) The rest is recorded as before.") } }
        noteFilm()
        return capture
    }

    /// What `file` says about it, so a take that stops by itself has it too.
    func noteFilm() { if time?() != nil, let filmed { note(filmed) } }

    private func filmChanged(_ n: Int, _ capture: ScreenCapture?, _ size: CGSize?) {
        guard let capture, let one = filmed, one.screen == n, self.capture(number: n) === capture else { return }
        guard let size else {
            guard filmSize != nil else { return }
            search(false)
            let was = scene
            filmLeft(n)
            away = (was, scene)
            return
        }
        let first = filmSize == nil, size1 = one.size(of: size)
        filmCame(n, size1, raw: size)
        if first {
            if let away, away.left.look == scene.look {
                // Back as it was, unless you picked something else since.
                arrange(away.was)
            } else if away == nil, time?() == nil {
                // Big, with you in the corner. During a take it waits for a number key: nothing changes under your hands.
                let big = scene.arranged(.round, has: sources, main: one.source, frame)
                arrange(isMode(.camera) || scene.shows(.me) ? big : big.hiding(.me, has: sources, frame))
            }
            away = nil
            if search == .off { searchSoon() }
        }
    }

    // MARK: How it is looked at

    /// `step`: something to undo. `dragging`: one drag is one step.
    func look(_ new: FilmedScreen, step: Bool = true, dragging: Bool = false) {
        guard let old = filmed, new != old else { return }
        if step { willChange?(dragging) }
        filmed = new
        filmView.look = new
        UserDefaults.standard.set(["turns": new.quarter, "clear": new.clear == true], forKey: Self.key(new.kind))
        if let filmRaw, filmSize != nil { filmCame(new.screen, new.size(of: filmRaw), raw: filmRaw) }
        capture(number: new.screen)?.showAgain()
        noteFilm()
        onLayout?()
    }

    func turnFilm() {
        guard var one = filmed else { return }
        one.turn(by: 1)
        look(one)
    }

    func clearFilm(_ on: Bool) {
        guard var one = filmed else { return }
        one.clear = on ? true : nil
        look(one)
    }

    /// Dragged by hand, or nil for all of the picture. It is not looked for again after that.
    func setCorners(_ corners: [CGPoint]?, dragging: Bool = false) {
        guard var one = filmed else { return }
        search(false)
        one.corners = corners == FilmedScreen.whole ? nil : corners
        look(one, dragging: dragging)
    }

    // MARK: Finding the board

    private func searchSoon() { if filmed?.kind == .board, filmed?.corners == nil { search(true) } }

    /// Looks once a second, until it has found the same corners twice.
    func search(_ on: Bool) {
        searching?.cancel()
        searching = nil
        guard on, let one = filmed, let capture = capture(number: one.screen) else {
            if search == .looking { search = .off }
            return
        }
        search = .looking
        searching = Task { [weak self] in
            var last: [CGPoint]?
            for _ in 0..<Self.searches {
                let found = await Self.corners(capture)
                guard !Task.isCancelled, let self, self.filmed?.screen == one.screen else { return }
                if BoardFinder.agree(last, found), var now = self.filmed {
                    now.corners = found
                    self.searching = nil
                    self.search = .found
                    self.look(now, step: false)
                    return
                }
                last = found
                try? await Task.sleep(for: .seconds(Self.searchPause))
            }
            guard !Task.isCancelled, let self else { return }
            self.searching = nil
            self.search = .missed
        }
    }

    private nonisolated static func corners(_ capture: ScreenCapture) async -> [CGPoint]? {
        await withCheckedContinuation { done in
            capture.lastFilmed { pixels in
                nonisolated(unsafe) let pixels = pixels
                DispatchQueue.global(qos: .userInitiated).async { done.resume(returning: pixels.flatMap { BoardFinder.corners(in: $0) }) }
            }
        }
    }

    /// The last picture as filmed, small, for whoever drags the corners.
    func filmStill(_ width: Double = 1000) async -> CGImage? {
        guard let one = filmed, let capture = capture(number: one.screen) else { return nil }
        return await withCheckedContinuation { done in
            capture.lastFilmed { pixels in
                nonisolated(unsafe) let pixels = pixels
                DispatchQueue.global(qos: .userInitiated).async { done.resume(returning: pixels.flatMap { FilmedPicture.still($0, width: width) }) }
            }
        }
    }
}
