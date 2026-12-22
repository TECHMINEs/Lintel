import Foundation

/// Turns measurements into a probability that a swing is a real door.
///
/// A small set of shallow decision trees, each correcting the ones before it (gradient boosting).
/// It weighs the same fifteen measurements a person would look at, and is fitted by `lintel train`
/// on the tuning half of FloorPlanCAD. There is no neural network and nothing leaves the Mac.
///
/// The labels it was fitted on may not be used commercially, so a build can leave it out: with `RULES_ONLY` defined, the
/// fitted numbers aren't compiled in at all, and hand-written rules score the swings. See docs/MODEL.md.
public struct SwingModel: Sendable {
    /// Where the numbers come from.
    public enum Origin: String, Sendable, Codable {
        /// Fitted on FloorPlanCAD, whose labels are licensed CC BY-NC 4.0. The published accuracy is for this one.
        case research
        /// Written by hand from what a door looks like. Never fitted, and never measured on real drawings.
        case rules
        /// Fitted by someone else with `lintel train`.
        case own
    }

    /// Three questions deep: nodes 0...6 ask, leaves 0...7 answer.
    struct Tree: Sendable {
        var feature: [Int]
        var threshold: [Double]
        var leaf: [Double]

        @inline(__always) func value(_ x: [Double]) -> Double {
            var n = 0
            for _ in 0..<3 { n = 2 * n + (x[feature[n]] < threshold[n] ? 1 : 2) }
            return leaf[n - 7]
        }
    }

    var bias: Double
    var trees: [Tree]
    public var origin = Origin.own

    public func probability(_ f: SwingFeatures) -> Double { probability(f.vector) }

    public func probability(_ x: [Double]) -> Double {
        var z = bias
        if origin == .rules { z += Self.weigh(x) }
        for t in trees { z += t.value(x) }
        return 1 / (1 + exp(-z))
    }

    /// The scoring in this build. There is exactly one, and nothing to fall back on: a build whose model can't be read stops
    /// at once, where one that quietly scored every curve a half would order basins as doors.
    public static let standard: SwingModel = {
        #if RULES_ONLY
        return .rules
        #else
        guard var m = SwingModel(encoded: SwingModelData.trees), !m.trees.isEmpty else { preconditionFailure("The scoring model in this build is damaged.") }
        m.origin = .research
        return m
        #endif
    }()

    /// What a door looks like, in numbers chosen by hand: a leaf that runs from its hinge to where the arc starts, something
    /// solid at both sides of the gap, a wall in line with it, clear floor under it, and a size a person fits through.
    public static let rules: SwingModel = { var m = SwingModel(bias: -4.2, trees: []); m.origin = .rules; return m }()

    private static func weigh(_ x: [Double]) -> Double {
        let width = x[1] * 1000, tooSmall = max(0, 575 - width) / 70, tooLarge = max(0, width - 1300) / 200
        let shape = 3.0 * x[2] + 0.6 * x[3] + 1.6 * x[12] - 1.6 * x[11] - 0.8 * x[14]
        let place = 1.2 * (x[5] + x[6]) + 0.9 * (x[7] + x[8]) + 0.5 * x[13]
        return shape + place - 1.6 * x[9] - 1.8 * x[10] - tooSmall - tooLarge
    }

    // MARK: - Storage: one line per tree

    public init?(encoded: String) {
        let rows = encoded.split(separator: "\n").map { $0.split(separator: " ").compactMap { Double($0) } }
        guard let b = rows.first?.first, rows.dropFirst().allSatisfy({ $0.count == 22 }) else { return nil }
        bias = b
        trees = rows.dropFirst().map { r in
            Tree(feature: r[0..<7].map { Int($0) }, threshold: Array(r[7..<14]), leaf: Array(r[14..<22]))
        }
    }

    init(bias: Double, trees: [Tree]) { self.bias = bias; self.trees = trees }

    public var encoded: String {
        func short(_ v: Double) -> String {
            let s = String(format: "%.4f", v)
            return s.contains(".") ? String(s.reversed().drop { $0 == "0" }.drop { $0 == "." }.reversed()) : s
        }
        return ([short(bias)] + trees.map { t in
            (t.feature.map(String.init) + t.threshold.map(short) + t.leaf.map(short)).joined(separator: " ")
        }).joined(separator: "\n")
    }

    // MARK: - Fitting

    public struct Row: Sendable {
        public var features: [Double]
        public var isDoor: Bool
        public init(features: [Double], isDoor: Bool) { self.features = features; self.isDoor = isDoor }
    }

    public static func fit(_ rows: [Row], rounds: Int = 260, rate: Double = 0.08, smoothing: Double = 6, leastRows: Double = 12, directions: [Int] = SwingFeatures.directions) -> SwingModel {
        guard let width = rows.first?.features.count else { return SwingModel(bias: 0, trees: []) }
        let share = min(max(Double(rows.filter(\.isDoor).count) / Double(rows.count), 0.01), 0.99)
        var model = SwingModel(bias: log(share / (1 - share)), trees: [])

        // Up to 48 cut points per measurement, spread evenly over the rows.
        let cuts: [[Double]] = (0..<width).map { k in
            let v = rows.map { $0.features[k] }.sorted()
            let values = Array(Set(v)).sorted()
            guard values.count > 1 else { return [] }
            // Cut halfway between neighbouring values. A cut placed on a value can land on its wrong side
            // once the number is shortened for storage.
            let halves = zip(values, values.dropFirst()).map { ($0 + $1) / 2 }
            guard halves.count > 48 else { return halves }
            return Array(Set((1..<48).map { i in let x = v[i * (v.count - 1) / 48]; return halves.first { $0 > x } ?? halves[halves.count - 1] })).sorted()
        }
        let bin: [[Int]] = rows.map { r in
            (0..<width).map { k in cuts[k].firstIndex { r.features[k] < $0 } ?? cuts[k].count }
        }

        var z = [Double](repeating: model.bias, count: rows.count)
        for _ in 0..<rounds {
            var g = z, h = z
            for i in rows.indices {
                let p = 1 / (1 + exp(-z[i]))
                g[i] = p - (rows[i].isDoor ? 1 : 0)
                h[i] = max(p * (1 - p), 1e-6)
            }
            var tree = Tree(feature: Array(repeating: 0, count: 7), threshold: Array(repeating: -1e9, count: 7), leaf: Array(repeating: 0, count: 8))
            var members: [[Int]] = Array(repeating: [], count: 15)
            members[0] = Array(rows.indices)
            // The range each node's answers must stay in, so one-way measurements stay one-way.
            var range = [(lo: Double, hi: Double)](repeating: (-Double.infinity, .infinity), count: 15)
            func answer(_ g: Double, _ h: Double, _ r: (lo: Double, hi: Double)) -> Double { min(max(-g / (h + smoothing), r.lo), r.hi) }
            for n in 0..<7 {
                var best = (gain: 1e-6, k: -1, c: 0)
                let G = members[n].reduce(0) { $0 + g[$1] }, H = members[n].reduce(0) { $0 + h[$1] }
                for k in 0..<width where !cuts[k].isEmpty {
                    var gs = [Double](repeating: 0, count: cuts[k].count + 1), hs = gs, cs = gs
                    for i in members[n] { gs[bin[i][k]] += g[i]; hs[bin[i][k]] += h[i]; cs[bin[i][k]] += 1 }
                    var gl = 0.0, hl = 0.0, cl = 0.0
                    for c in cuts[k].indices {
                        gl += gs[c]; hl += hs[c]; cl += cs[c]
                        guard cl >= leastRows, Double(members[n].count) - cl >= leastRows else { continue }
                        let gr = G - gl, hr = H - hl
                        let way = Double(directions[k])
                        if way != 0, way * (answer(gr, hr, range[n]) - answer(gl, hl, range[n])) < 0 { continue }
                        let gain = gl * gl / (hl + smoothing) + gr * gr / (hr + smoothing) - G * G / (H + smoothing)
                        if gain > best.gain { best = (gain, k, c) }
                    }
                }
                if best.k >= 0 {
                    tree.feature[n] = best.k
                    tree.threshold[n] = cuts[best.k][best.c]
                    range[2 * n + 1] = range[n]; range[2 * n + 2] = range[n]
                    if directions[best.k] != 0 {
                        let low = members[n].filter { bin[$0][best.k] <= best.c }, high = members[n].filter { bin[$0][best.k] > best.c }
                        func value(_ m: [Int]) -> Double { answer(m.reduce(0) { $0 + g[$1] }, m.reduce(0) { $0 + h[$1] }, range[n]) }
                        let middle = (value(low) + value(high)) / 2
                        if directions[best.k] > 0 { range[2 * n + 1].hi = middle; range[2 * n + 2].lo = middle }
                        else { range[2 * n + 1].lo = middle; range[2 * n + 2].hi = middle }
                    }
                    for i in members[n] { members[2 * n + (bin[i][best.k] <= best.c ? 1 : 2)].append(i) }
                } else {
                    range[2 * n + 1] = range[n]; range[2 * n + 2] = range[n]
                    members[2 * n + 2] = members[n]     // threshold of -1e9 sends every row right
                }
            }
            for l in 0..<8 {
                let m = members[7 + l]
                let v = rate * answer(m.reduce(0) { $0 + g[$1] }, m.reduce(0) { $0 + h[$1] }, range[7 + l])
                tree.leaf[l] = v
                for i in m { z[i] += v }
            }
            model.trees.append(tree)
        }
        return model
    }
}
