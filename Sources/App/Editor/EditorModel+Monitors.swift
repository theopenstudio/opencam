import AVFoundation
import Document
import Editing
import Render
import SwiftUI

/// Several monitors recorded at the same time: how they show in the whole take, and which one is the main one at a moment.
/// Every one is whole in its own file, so all of this only changes layouts.
extension EditorModel {
    /// There is a choice about monitors to make. A take with one screen has the menus it always had.
    var hasMonitors: Bool { !podcast && laid.contains { s in s.media.screenSources.count > 1 && s.media.screenSources.filter { s.media.layouts(timeline).names[$0] == nil }.count > 1 } }
    /// More than one screen, where a desk or a board that a camera filmed counts too.
    var hasSeveral: Bool { !podcast && laid.contains { $0.media.screenSources.count > 1 } }

    /// The pictures of the monitors beside the first one at `local` of a recording. One that was unplugged has none after that.
    func monitorSizes(_ media: EditMedia, _ scene: SceneLayout, at local: Double) -> [CardSource: CGSize] {
        var out: [CardSource: CGSize] = [:]
        for n in media.monitors.indices.map({ $0 + 1 }) {
            if let file = media.file(of: n, in: scene), file.range.containsTime(EditMedia.time(local)) { out[.screen(n)] = media.layouts(timeline).filmed(n)?.size(of: file.size) ?? file.size }
        }
        return out
    }

    /// The shape of each monitor's picture there, for the small drawings of the layouts. Empty with one screen that isn't a desk or a board.
    func screenShapes(at t: Double) -> [CardSource: CGSize] {
        guard !podcast, let s = layout(at: t), hasSeveral || s.media.layouts(timeline).filmed != nil else { return [:] }
        var out: [CardSource: CGSize] = [:]
        for source in s.media.screenSources {
            guard let n = source.screenNumber, let size = s.media.file(of: n, in: s.scene)?.size else { continue }
            out[source] = s.media.layouts(timeline).filmed(n)?.size(of: size) ?? s.scene.visible(size, of: source).size
        }
        return out
    }

    private var monitorLayouts: [SceneLayout] {
        laid.filter { $0.media.screenSources.count > 1 }.flatMap { $0.media.layouts(timeline).changes.map(\.scene) }
    }

    /// The way the whole take shows its monitors. nil: not one way everywhere, or nowhere.
    var monitorWay: MonitorWay? {
        let ways = Set(monitorLayouts.compactMap(\.way))
        return ways.count == 1 ? ways.first : nil
    }
    /// Somewhere a monitor shows, so there is something to change.
    var canSetMonitorWay: Bool { monitorLayouts.contains { $0.way != nil } }

    /// The whole take the other way, in one undo step. When each monitor was the main one stays.
    func setMonitorWay(_ way: MonitorWay) {
        guard hasMonitors, canSetMonitorWay, monitorWay != way else { return }
        selection = nil
        change(way.menuTitle) { new in
            for s in laid where s.media.screenSources.count > 1 {
                let has = cards(s.media, new), camera = s.media.uprightSize(new)
                relayout(&new, s.media.movie.lastPathComponent) { file in
                    file.show(way, has: has, in: frameSize) { source in
                        guard let n = source.screenNumber else { return camera }
                        let size = s.media.files(of: n).lazy.compactMap { $0 }.first?.size, look = s.media.layouts(timeline).filmed(n)
                        return size.map { look?.size(of: $0) ?? $0 }
                    }
                }
            }
        }
    }

    /// The monitors that can be the main one at `t`. Empty: there is no choice there.
    func monitorsToShow(at t: Double) -> [CardSource] {
        guard hasSeveral, layoutPart(at: t) != nil, let s = layout(at: t), s.scene.arrangement != nil, s.scene.way != nil, let main = s.scene.mainScreen else { return [] }
        var there = Set(monitorSizes(s.media, s.scene, at: t - s.offset).keys)
        if let first = s.media.file(of: 0, in: s.scene), first.range.containsTime(EditMedia.time(t - s.offset)) { there.insert(.screen(0)) }
        let all = s.media.screenSources.filter { $0 == main || there.contains($0) }
        return all.count > 1 ? all : []
    }

    /// The part at `t` is about another monitor.
    func showMonitor(_ source: CardSource, at t: Double) {
        guard monitorsToShow(at: t).contains(source), let part = layoutPart(at: t), layout(at: t)?.scene.mainScreen != source else { return }
        selection = nil
        change("Show \(SceneLayout.name(source, names))") { relayout(&$0, part.file) { $0.change(part.shown) { $0.turned(to: source) } } }
    }
}

/// In the layout menus, only with several monitors.
struct MonitorItems: View {
    @ObservedObject var edit: EditorModel
    let time: Double

    var body: some View {
        if edit.hasSeveral {
            let way = edit.monitorWay, main = edit.layout(at: time)?.scene.mainScreen, there = edit.monitorsToShow(at: time), monitors = edit.hasMonitors, names = edit.names
            if monitors { Section("Monitors, Whole Take") {
                ForEach(MonitorWay.allCases) { one in
                    Toggle(one.menuTitle, isOn: Binding(get: { way == one }, set: { _ in edit.setMonitorWay(one) })).disabled(!edit.canSetMonitorWay)
                }
            } }
            if !there.isEmpty {
                Section(monitors ? "Main Monitor, This Part" : "Main Screen, This Part") {
                    ForEach(there, id: \.self) { one in
                        Toggle("Show \(SceneLayout.name(one, names))", isOn: Binding(get: { main == one }, set: { _ in edit.showMonitor(one, at: time) }))
                    }
                }
            }
        }
        if edit.hasRecordedMouse {
            Button("Follow Recorded Mouse") { edit.followRecordedMouse() }
        }
        FilmedItems(edit: edit, time: time)
    }
}
