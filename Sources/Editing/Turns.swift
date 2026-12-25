import Document

/// Who talks when, from how loud each person is. A list to edit by later: nothing is cut or switched by it.
package enum Turns {
    /// A breath inside a sentence doesn't end a turn, and a click doesn't start one.
    static let gap = 0.7, shortest = 0.3

    /// `voices`: the loudest sample in every step, `rate` steps a second, all from the same moment. Two people can talk at once.
    package static func find(_ voices: [(who: String, peaks: [Float])], rate: Double) -> [Turn] {
        let levels = voices.map { v -> [Float] in
            let usual = usual(v.peaks)
            return usual > 0.01 ? v.peaks.map { $0 / usual } : []  // a voice that never says anything
        }
        func level(_ n: Int, _ i: Int) -> Float { i < levels[n].count ? levels[n][i] : 0 }
        var out: [Turn] = []
        for (n, v) in voices.enumerated() {
            var runs: [(from: Int, to: Int)] = []
            for i in levels[n].indices where levels[n][i] > 0.15 {
                // Much louder in another voice just now: it's their sound in this mic.
                let near = max(0, i - 5)...i + 5
                let others = voices.indices.filter { $0 != n }.flatMap { o in near.map { level(o, $0) } }.max() ?? 0
                guard levels[n][i] > others * 0.35 else { continue }
                if let last = runs.last, Double(i - last.to) / rate <= gap { runs[runs.count - 1].to = i + 1 } else { runs.append((i, i + 1)) }
            }
            out += runs.filter { Double($0.to - $0.from) / rate >= shortest }.map { Turn(who: v.who, start: Double($0.from) / rate, end: Double($0.to) / rate) }
        }
        return out.sorted { ($0.start, $0.who) < ($1.start, $1.who) }
    }

    /// How loud they are when they talk: the loud tenth of what isn't silence.
    private static func usual(_ peaks: [Float]) -> Float {
        let heard = peaks.filter { $0 > 0.005 }.sorted()
        return heard.isEmpty ? 0 : heard[min(heard.count - 1, heard.count * 9 / 10)]
    }
}
