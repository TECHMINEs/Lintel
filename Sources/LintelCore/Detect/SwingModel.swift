import Foundation

/// Turns measurements into a probability that a swing is a real door.
///
/// A small set of shallow decision trees, each correcting the ones before it (gradient boosting).
/// It weighs the same fifteen measurements a person would look at, and is fitted by `lintel train`
/// on the tuning half of FloorPlanCAD. There is no neural network and nothing leaves the Mac.
public struct SwingModel: Sendable {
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

    public func probability(_ f: SwingFeatures) -> Double { probability(f.vector) }

    public func probability(_ x: [Double]) -> Double {
        var z = bias
        for t in trees { z += t.value(x) }
        return 1 / (1 + exp(-z))
    }

    public static let standard = SwingModel(encoded: SwingModelData.trees) ?? SwingModel(bias: 0, trees: [])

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

    public static func fit(_ rows: [Row], rounds: Int = 70, rate: Double = 0.18, smoothing: Double = 6, leastRows: Double = 12) -> SwingModel {
        guard let width = rows.first?.features.count else { return SwingModel(bias: 0, trees: []) }
        let share = min(max(Double(rows.filter(\.isDoor).count) / Double(rows.count), 0.01), 0.99)
        var model = SwingModel(bias: log(share / (1 - share)), trees: [])

        // Up to 48 cut points per measurement, spread evenly over the rows.
        let cuts: [[Double]] = (0..<width).map { k in
            let v = rows.map { $0.features[k] }.sorted()
            let unique = Set((1..<48).map { v[$0 * (v.count - 1) / 48] } + [v[0] + 1e-9]).sorted()
            return unique.filter { $0 > v[0] }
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
                        let gain = gl * gl / (hl + smoothing) + gr * gr / (hr + smoothing) - G * G / (H + smoothing)
                        if gain > best.gain { best = (gain, k, c) }
                    }
                }
                if best.k >= 0 {
                    tree.feature[n] = best.k
                    tree.threshold[n] = cuts[best.k][best.c]
                    for i in members[n] { members[2 * n + (bin[i][best.k] <= best.c ? 1 : 2)].append(i) }
                } else {
                    members[2 * n + 2] = members[n]     // threshold of -1e9 sends every row right
                }
            }
            for l in 0..<8 {
                let m = members[7 + l]
                let v = -rate * m.reduce(0) { $0 + g[$1] } / (m.reduce(0) { $0 + h[$1] } + smoothing)
                tree.leaf[l] = v
                for i in m { z[i] += v }
            }
            model.trees.append(tree)
        }
        return model
    }
}
