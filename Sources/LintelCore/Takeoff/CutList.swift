import Foundation

/// How to cut the frame pieces for an order from lengths of timber with the least left over.
///
/// For every bar: its length = the pieces + one saw cut for each piece + the trimmed end + what is left over.
/// The one exception is a piece exactly as long as the bar, which needs no cut at all.
public struct CutList: Sendable {
    public struct Piece: Hashable, Sendable {
        public var length: Double
        /// "post" or "head".
        public var name: String
        /// The section and timber it must be cut from. Pieces only share a bar with the same.
        public var profile: String
        /// The door it is for.
        public var door: Int?
        public var tag: String?
        public init(length: Double, name: String, profile: String = "", door: Int? = nil, tag: String? = nil) {
            self.length = length; self.name = name; self.profile = profile; self.door = door; self.tag = tag
        }
    }

    /// A length of timber. With no count, as many as needed can be bought.
    public struct Bar: Hashable, Codable, Sendable {
        public var length: Double
        public var available: Int?
        public var profile: String
        public init(length: Double, available: Int? = nil, profile: String = "") { self.length = length; self.available = available; self.profile = profile }
    }

    /// One bar and everything cut from it, in cutting order.
    public struct Cut: Sendable {
        public var stock: Double
        public var profile: String
        /// Already in the workshop.
        public var owned: Bool
        public var pieces: [Piece]
        public var sawn: Double
        public var trim: Double
        public var offcut: Double
    }

    /// Bars cut alike, counted.
    public struct Pattern: Identifiable, Sendable {
        public var id: Int
        public var cuts: [Cut]
        public var count: Int { cuts.count }
        public var stock: Double { cuts[0].stock }
        public var profile: String { cuts[0].profile }
        public var owned: Bool { cuts[0].owned }
        public var pieces: [Piece] { cuts[0].pieces }
        public var offcut: Double { cuts[0].offcut }
    }

    public var patterns: [Pattern]
    /// Pieces longer than any bar of their section.
    public var tooLong: [Piece]
    /// Pieces that would fit, had there been enough bars.
    public var short: [Piece]
    /// No plan can use less timber than this: every piece and its saw cut, with nothing left over.
    public var leastPossible: Double

    public var cuts: [Cut] { patterns.flatMap(\.cuts) }
    public var isComplete: Bool { tooLong.isEmpty && short.isEmpty }
    public var bars: Int { patterns.reduce(0) { $0 + $1.count } }
    public var bought: Double { cuts.filter { !$0.owned }.reduce(0) { $0 + $1.stock } }
    public var total: Double { cuts.reduce(0) { $0 + $1.stock } }
    public var used: Double { cuts.reduce(0) { $0 + $1.pieces.reduce(0) { $0 + $1.length } } }
    public var waste: Double { total > 0 ? 1 - used / total : 0 }

    /// Two posts and a head for every hinged door, on every floor. Sliders come with their own frames.
    public static func pieces(_ order: Order) -> [Piece] {
        order.lines.filter { !$0.isBoughtIn }.flatMap { l -> [Piece] in
            let doors = l.openings.flatMap { Array(repeating: $0, count: l.each[$0] ?? 1) }
            return doors.flatMap { d in
                let post = Piece(length: l.height + order.rules.postExtra, name: "post", door: d, tag: l.tag)
                return [post, post, Piece(length: l.width, name: "head", door: d, tag: l.tag)]
            }
        }
    }

    // MARK: - Planning

    private typealias Filled = (bar: Int, pieces: [Piece])

    /// Finding the true optimum is a famously hard problem. This fills one bar at a time with the fullest combination of
    /// the pieces still to be cut, tries that several ways, and keeps the plan that buys the least timber. The pieces on
    /// the bars that come out worst are then planned again, looking at many ways side by side.
    public static func plan(_ pieces: [Piece], bars: [Bar], kerf: Double, trim: Double = 0) -> CutList {
        var cuts: [Cut] = [], long: [Piece] = [], short: [Piece] = [], least = 0.0
        for profile in Set(pieces.map(\.profile)).sorted() {
            let mine = pieces.filter { $0.profile == profile && $0.length > 0 }
            let stock = merged(bars.filter { $0.profile == profile && $0.length > trim && $0.length.isFinite })
            func fits(_ p: Piece) -> Bool { stock.contains { room($0.length, trim, kerf, for: p.length) } }
            long += mine.filter { !fits($0) }
            let work = mine.filter(fits)
            least += work.reduce(0) { $0 + $1.length + kerf }
            var best: (cost: (missing: Double, bought: Double, used: Double), bars: [Filled], left: [Piece])?
            // Each round prefers long pieces first by a different amount, which breaks different ties.
            for lean in [0.0, 0.02, 0.05, 0.1, 0.2, 0.4] {
                let (filled, left) = fill(work, stock, kerf, trim, lean)
                let cost = (left.reduce(0) { $0 + $1.length }, filled.reduce(0) { $0 + (stock[$1.bar].available == nil ? stock[$1.bar].length : 0) }, filled.reduce(0) { $0 + stock[$1.bar].length })
                if best == nil || cost < best!.cost { best = (cost, filled, left) }
            }
            if let found = best, !found.bars.isEmpty { best!.bars = improve(found.bars, stock, kerf, trim) }
            for b in best?.bars ?? [] {
                let bar = stock[b.bar], whole = b.pieces.count == 1 && abs(b.pieces[0].length - bar.length) < 0.5
                let sawn = whole ? 0 : kerf * Double(b.pieces.count), end = whole ? 0 : trim
                cuts.append(Cut(stock: bar.length, profile: profile, owned: bar.available != nil, pieces: b.pieces.sorted(by: before), sawn: sawn, trim: end,
                                offcut: max(0, bar.length - end - sawn - b.pieces.reduce(0) { $0 + $1.length })))
            }
            short += best?.left ?? []
        }
        let alike = Dictionary(grouping: cuts) { c in "\(c.profile)|\(c.stock)|\(c.owned)|" + c.pieces.map { "\($0.length)\($0.name)" }.joined(separator: "|") }
        var patterns = alike.sorted { a, b in
            let x = a.value, y = b.value
            return x.count != y.count ? x.count > y.count : x[0].offcut != y[0].offcut ? x[0].offcut < y[0].offcut : a.key < b.key
        }.map { Pattern(id: 0, cuts: $0.value) }
        for i in patterns.indices { patterns[i].id = i + 1 }
        return CutList(patterns: patterns, tooLong: long.sorted(by: before), short: short.sorted(by: before), leastPossible: least)
    }

    private static func before(_ a: Piece, _ b: Piece) -> Bool {
        a.length != b.length ? a.length > b.length : a.name != b.name ? a.name < b.name : (a.door ?? 0) < (b.door ?? 0)
    }

    /// Bars of one length are one entry, with those already in the workshop ahead of those to be bought.
    private static func merged(_ bars: [Bar]) -> [Bar] {
        var owned: [Double: Int] = [:], bought = Set<Double>()
        for b in bars { if let n = b.available { owned[b.length, default: 0] += max(0, n) } else { bought.insert(b.length) } }
        return owned.filter { $0.value > 0 }.sorted { $0.key < $1.key }.map { Bar(length: $0.key, available: $0.value) } + bought.sorted().map { Bar(length: $0) }
    }

    private static func room(_ bar: Double, _ trim: Double, _ kerf: Double, for piece: Double) -> Bool {
        piece + kerf + trim <= bar + 1e-6 || abs(piece - bar) < 0.5
    }

    private static func fill(_ pieces: [Piece], _ stock: [Bar], _ kerf: Double, _ trim: Double, _ lean: Double) -> (bars: [Filled], left: [Piece]) {
        // Work with distinct lengths and counts: a hundred identical posts are one choice, not a hundred.
        var left = Dictionary(grouping: pieces, by: \.length).mapValues { $0.sorted { ($0.door ?? 0, $0.name) > ($1.door ?? 0, $1.name) } }
        var bars: [Filled] = [], have = stock.map { $0.available ?? .max }, stuck: [Piece] = []
        while !left.isEmpty {
            let lengths = left.keys.sorted(by: >), first = lengths[0]
            var best: (score: Double, bar: Int, take: [Double])?
            for (i, b) in stock.enumerated() where have[i] > 0 && room(b.length, trim, kerf, for: first) {
                // The longest piece left must go somewhere, so start with it and fill the rest exactly.
                let take = [first] + pack(lengths, left.mapValues(\.count), room: b.length - trim - first - kerf, kerf: kerf, first: first)
                // Timber that is already paid for is worth using up.
                let score = take.reduce(0, +) / b.length + lean * first / b.length + (b.available != nil ? 0.15 : 0)
                if score > (best?.score ?? 0) + 1e-9 { best = (score, i, take) }
            }
            guard let best else {
                // No bar left is long enough for this one. Shorter pieces may still have a place.
                stuck.append(left[first]!.removeLast())
                if left[first]!.isEmpty { left[first] = nil }
                continue
            }
            var on: [Piece] = []
            for l in best.take {
                on.append(left[l]!.removeLast())
                if left[l]!.isEmpty { left[l] = nil }
            }
            if stock[best.bar].available != nil { have[best.bar] -= 1 }
            bars.append((best.bar, on))
        }
        return (bars, stuck)
    }

    /// Takes the pieces off the least full bars and plans them afresh. The new plan is kept only when it buys less.
    private static func improve(_ bars: [Filled], _ stock: [Bar], _ kerf: Double, _ trim: Double) -> [Filled] {
        func use(_ b: Filled) -> Double { b.pieces.reduce(0) { $0 + $1.length } / stock[b.bar].length }
        func price(_ list: [Filled]) -> Double { list.reduce(0) { $0 + (stock[$1.bar].available == nil ? stock[$1.bar].length : 0) } }
        var out = bars
        for size in [14, 26] {
            let ranked = out.indices.sorted { use(out[$0]) != use(out[$1]) ? use(out[$0]) < use(out[$1]) : $0 < $1 }
            var pick: [Int] = [], n = 0
            for i in ranked where n + out[i].pieces.count <= size { pick.append(i); n += out[i].pieces.count }
            guard pick.count > 1 else { continue }
            let old = pick.map { out[$0] }, chosen = Set(pick)
            // Only the bars these pieces were on may be used again from the workshop's own.
            var have = stock.map { $0.available == nil ? Int.max : 0 }
            for b in old where stock[b.bar].available != nil { have[b.bar] += 1 }
            guard let new = search(old.flatMap(\.pieces), stock, have, kerf, trim), price(new) < price(old) - 0.5 else { continue }
            out = out.indices.filter { !chosen.contains($0) }.map { out[$0] } + new
        }
        return out
    }

    /// Carries the most promising part-finished plans forward together, a bar at a time, so that a good start isn't lost to a slightly better-looking one.
    private static func search(_ pieces: [Piece], _ stock: [Bar], _ have: [Int], _ kerf: Double, _ trim: Double) -> [Filled]? {
        let lengths = Set(pieces.map(\.length)).sorted(by: >)
        struct State { var left: [Int]; var have: [Int]; var paid = 0.0; var bars: [(bar: Int, take: [Int])] = [] }
        func rest(_ left: [Int]) -> Double { zip(left, lengths).reduce(0) { $0 + Double($1.0) * ($1.1 + kerf) } }
        /// The fullest few ways to fill `room` from what is left. Each is maximal: nothing more would fit.
        func fills(_ left: [Int], _ room: Double) -> [[Int]] {
            var found: [(used: Double, take: [Int])] = [], take = [Int](repeating: 0, count: lengths.count), steps = 0
            func go(_ i: Int, _ room: Double, _ used: Double) {
                steps += 1
                guard steps < 4000 else { return }
                guard let k = (i..<lengths.count).first(where: { left[$0] > take[$0] && lengths[$0] + kerf <= room + 1e-6 }) else {
                    // Something skipped earlier may still fit, and then this isn't maximal.
                    if !(0..<lengths.count).contains(where: { left[$0] > take[$0] && lengths[$0] + kerf <= room + 1e-6 }) { found.append((used, take)) }
                    return
                }
                let most = min(left[k] - take[k], Int((room + 1e-6) / (lengths[k] + kerf)))
                for n in stride(from: most, through: 0, by: -1) {
                    take[k] += n
                    go(k + 1, room - Double(n) * (lengths[k] + kerf), used + Double(n) * lengths[k])
                    take[k] -= n
                }
            }
            go(0, room, 0)
            return found.sorted { $0.used > $1.used }.prefix(6).map(\.take)
        }
        var beam = [State(left: lengths.map { l in pieces.filter { $0.length == l }.count }, have: have)]
        while let first = beam.first?.left, first.contains(where: { $0 > 0 }) || beam.contains(where: { $0.left.contains { $0 > 0 } }) {
            var next: [[Int]: State] = [:]
            for s in beam {
                guard let long = s.left.firstIndex(where: { $0 > 0 }) else { next[s.left + s.have.map { min($0, 99) }] = s; continue }
                var left = s.left
                left[long] -= 1
                for (i, b) in stock.enumerated() where s.have[i] > 0 && room(b.length, trim, kerf, for: lengths[long]) {
                    for var take in fills(left, b.length - trim - lengths[long] - kerf) {
                        var t = s
                        take[long] += 1
                        for k in take.indices { t.left[k] -= take[k] }
                        if b.available == nil { t.paid += b.length } else { t.have[i] -= 1 }
                        t.bars.append((i, take))
                        let key = t.left + t.have.map { min($0, 99) }
                        if next[key].map({ $0.paid <= t.paid }) != true { next[key] = t }
                    }
                }
            }
            guard !next.isEmpty else { return nil }
            beam = Array(next.values.sorted { a, b in
                let x = a.paid + rest(a.left), y = b.paid + rest(b.left)
                return x != y ? x < y : a.left.lexicographicallyPrecedes(b.left)
            }.prefix(60))
        }
        guard let best = beam.min(by: { $0.paid < $1.paid }) else { return nil }
        var pool = Dictionary(grouping: pieces, by: \.length).mapValues { $0.sorted { ($0.door ?? 0, $0.name) > ($1.door ?? 0, $1.name) } }
        return best.bars.map { b in (b.bar, b.take.enumerated().flatMap { k, n in (0..<n).map { _ in pool[lengths[k]]!.removeLast() } }) }
    }

    /// The set of pieces that comes closest to filling `room`, each with its saw cut, by dynamic programming to the millimetre.
    private static func pack(_ lengths: [Double], _ counts: [Double: Int], room: Double, kerf: Double, first: Double) -> [Double] {
        let size = Int((room + 1e-6).rounded(.down))
        guard size > 0 else { return [] }
        var from = [Int](repeating: -1, count: size + 1)       // which length reached this total
        var value = [Double](repeating: -1, count: size + 1)   // timber used at this total, without saw cuts
        value[0] = 0
        for (n, l) in lengths.enumerated() {
            let step = Int((l + kerf - 1e-6).rounded(.up)), available = (counts[l] ?? 0) - (l == first ? 1 : 0)
            guard step > 0, step <= size, available > 0 else { continue }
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
            t -= Int((l + kerf - 1e-6).rounded(.up))
        }
        return take
    }
}
