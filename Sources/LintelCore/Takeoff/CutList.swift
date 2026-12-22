import Foundation

/// How to cut the frame pieces for an order from stock lengths of timber with the least left over.
public struct CutList: Sendable {
    public struct Piece: Hashable, Sendable {
        public var length: Double
        /// "post" or "head". Tags are left out on purpose: two posts of one length are the same cut whoever they are for.
        public var name: String
        public init(length: Double, name: String) { self.length = length; self.name = name }
    }

    /// Identical bars, counted.
    public struct Pattern: Identifiable, Sendable {
        public var id: Int
        public var stock: Double
        public var pieces: [Piece]
        public var count: Int
        public var offcut: Double
    }

    public var patterns: [Pattern]
    /// Pieces longer than any stock length.
    public var tooLong: [Piece]
    /// Bars needed if every size were bought by dividing total length by bar length: no plan can use fewer.
    public var leastPossible: Double
    public var bars: Int { patterns.reduce(0) { $0 + $1.count } }
    public var bought: Double { patterns.reduce(0) { $0 + $1.stock * Double($1.count) } }
    public var used: Double { patterns.reduce(0) { $0 + $1.pieces.reduce(0) { $0 + $1.length } * Double($1.count) } }
    public var waste: Double { bought > 0 ? 1 - used / bought : 0 }

    /// Two posts and a head for every hinged door. Sliders come with their own frames.
    public static func pieces(_ order: Order, extra: Double) -> [Piece] {
        order.lines.filter { $0.kind != .sliding && $0.kind != .lift }.flatMap { l -> [Piece] in
            let posts = Piece(length: l.height + extra, name: "post"), head = Piece(length: l.width, name: "head")
            return Array(repeating: posts, count: 2 * l.quantity) + Array(repeating: head, count: l.quantity)
        }
    }

    /// Fills one bar at a time with the fullest combination of the pieces still to be cut, trying several orders
    /// of work and keeping the plan that buys the least timber.
    ///
    /// Finding the true optimum is a famously hard problem. On orders of this size the result is compared with
    /// the least length that could possibly do, so the gap is always known.
    public static func plan(_ pieces: [Piece], stock: [Double], kerf: Double) -> CutList {
        let sizes = Array(Set(stock.filter { $0 > 0 })).sorted()
        guard let longest = sizes.last else { return CutList(patterns: [], tooLong: pieces, leastPossible: 0) }
        let fits = pieces.filter { $0.length <= longest }, long = pieces.filter { $0.length > longest }
        var best: [(stock: Double, pieces: [Piece])]?
        func cost(_ p: [(stock: Double, pieces: [Piece])]) -> Double { p.reduce(0) { $0 + $1.stock } }
        // Each round prefers long pieces first by a different amount, which breaks different ties.
        for lean in [0.0, 0.02, 0.05, 0.1, 0.2, 0.4] {
            let p = fill(fits, sizes, kerf, lean)
            if best == nil || cost(p) < cost(best!) - 0.5 { best = p }
        }
        var grouped: [String: Pattern] = [:], order: [String] = []
        for bar in best ?? [] {
            let sorted = bar.pieces.sorted { $0.length != $1.length ? $0.length > $1.length : $0.name < $1.name }
            let key = "\(bar.stock)|" + sorted.map { "\($0.length)\($0.name)" }.joined(separator: "|")
            if grouped[key] != nil { grouped[key]!.count += 1 } else {
                let used = sorted.reduce(0) { $0 + $1.length } + kerf * Double(sorted.count - 1)
                grouped[key] = Pattern(id: 0, stock: bar.stock, pieces: sorted, count: 1, offcut: max(0, bar.stock - used))
                order.append(key)
            }
        }
        var patterns = order.map { grouped[$0]! }.sorted { $0.count != $1.count ? $0.count > $1.count : $0.offcut < $1.offcut }
        for i in patterns.indices { patterns[i].id = i + 1 }
        return CutList(patterns: patterns, tooLong: long, leastPossible: fits.reduce(0) { $0 + $1.length })
    }

    private static func fill(_ pieces: [Piece], _ sizes: [Double], _ kerf: Double, _ lean: Double) -> [(stock: Double, pieces: [Piece])] {
        // Work with distinct lengths and counts: a hundred identical posts are one choice, not a hundred.
        var left = Dictionary(grouping: pieces, by: \.length)
        var bars: [(stock: Double, pieces: [Piece])] = []
        while !left.isEmpty {
            let lengths = left.keys.sorted(by: >)
            var best: (score: Double, stock: Double, take: [Double])?
            for size in sizes {
                // The longest piece left must go somewhere, so start with it and fill the rest exactly.
                guard lengths[0] <= size else { continue }
                let take = [lengths[0]] + pack(lengths, left.mapValues(\.count), room: size - lengths[0] - kerf, kerf: kerf, first: lengths[0])
                let used = take.reduce(0, +), share = used / size
                let score = share + lean * lengths[0] / size
                if score > (best?.score ?? 0) + 1e-9 { best = (score, size, take) }
            }
            guard let best else { break }
            var bar: [Piece] = []
            for l in best.take {
                bar.append(left[l]!.removeLast())
                if left[l]!.isEmpty { left[l] = nil }
            }
            bars.append((best.stock, bar))
        }
        return bars
    }

    /// The set of pieces that comes closest to filling `room`, by dynamic programming to the millimetre.
    private static func pack(_ lengths: [Double], _ counts: [Double: Int], room: Double, kerf: Double, first: Double) -> [Double] {
        let size = Int(room + kerf)
        guard size > 0 else { return [] }
        var from = [Int](repeating: -1, count: size + 1)       // which length reached this total
        var value = [Double](repeating: -1, count: size + 1)   // timber used at this total, without saw cuts
        value[0] = 0
        for (n, l) in lengths.enumerated() {
            let step = Int((l + kerf).rounded(.up)), available = (counts[l] ?? 0) - (l == first ? 1 : 0)
            guard step <= size, available > 0 else { continue }
            var used = [Int](repeating: 0, count: size + 1)
            for t in step...size where value[t - step] >= 0 && used[t - step] < available && value[t - step] + l > value[t] {
                // Only totals built from earlier lengths or this one can be extended, which keeps counts honest.
                value[t] = value[t - step] + l
                from[t] = n
                used[t] = used[t - step] + 1
            }
        }
        guard var t = value.indices.max(by: { value[$0] < value[$1] }), value[t] > 0 else { return [] }
        var take: [Double] = [], have = counts
        have[first]! -= 1
        while t > 0, from[t] >= 0 {
            let l = lengths[from[t]]
            guard have[l]! > 0 else { break }
            have[l]! -= 1
            take.append(l)
            t -= Int((l + kerf).rounded(.up))
        }
        return take
    }
}
