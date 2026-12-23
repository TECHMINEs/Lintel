import Foundation

/// What the written sizes on a sheet say about its scale, including the ones that disagree.
///
/// Dividing a written size by the length of the line it sits on gives a scale. True dimensions all give the same one.
/// Stray numbers beside stray lines give any answer at all, so agreement has to be more than a few numbers falling
/// together by luck, and clearly more than any other scale can show.
public struct ScaleEvidence: Codable, Hashable, Sendable {
    /// One written size, the line it appears to measure, and the scale it would mean by itself.
    public struct Sighting: Codable, Hashable, Sendable {
        public var text: String
        public var from: Point
        public var to: Point
        public var millimetresPerUnit: Double
        public var length: Double { from.distance(to: to) }
        /// Runs up the sheet and not across it.
        public var isUpright: Bool { abs(to.y - from.y) > abs(to.x - from.x) }
    }

    /// A scale, with every independent size that supports it.
    public struct Option: Codable, Hashable, Sendable {
        public var millimetresPerUnit: Double
        public var sightings: [Sighting]
        /// How far one size is from the scale the group agrees on: 0.01 is one per cent.
        public func error(of s: Sighting) -> Double { s.millimetresPerUnit / millimetresPerUnit - 1 }
        public var region: Box { Box(sightings.flatMap { [$0.from, $0.to] }) }
    }

    /// Why the leading scale can't be relied on.
    public enum Doubt: String, Codable, Sendable, CaseIterable {
        case tooFew, chance, contested, stretched, uneven

        public var text: String {
            switch self {
            case .tooFew: "Too few written sizes agree"
            case .chance: "So few sizes agree that it could be luck"
            case .contested: "Another scale has nearly as much support"
            case .stretched: "Sizes across the sheet and up it give different scales, so it may be stretched"
            case .uneven: "The written sizes agree only roughly, so what they measure may have been misread"
            }
        }
    }

    /// Written sizes found. One printed twice in the same place counts once.
    public var read: Int
    /// Best supported first.
    public var options: [Option]
    public var doubts: [Doubt]
    /// Well-supported sizes elsewhere on the sheet that belong to another scale, such as an enlarged detail.
    public var secondScale: Option?

    public var isSure: Bool { doubts.isEmpty && !options.isEmpty }
    /// Two or more written sizes agree with this scale to within a per cent or so.
    public func supports(_ k: Double) -> Bool { options.contains { $0.sightings.count >= 2 && abs(log($0.millimetresPerUnit / k)) < 0.012 } }

    // MARK: - Weighing

    /// A possible reading of one written size. `size` says which: several readings of one size are never several votes.
    struct Vote { var size: Int; var sighting: Sighting }

    /// Scales within 3% are the same scale, measured by different hands.
    static let sameness = 0.03
    /// The most an agreement may owe to luck before it is doubted.
    static let luck = 0.01
    /// How many times the support of the next best scale the leader needs.
    static let lead = 2

    /// Weighs readings that all assume one unit. `range` is how wide a span of scales is believable, as a logarithm, and `blur` is how
    /// far the ends of a line may be from where they were drawn: a pixel or two on a scan, nothing otherwise.
    static func weigh(_ votes: [Vote], read: Int, range: Double, blur: Double = 0, fits: (Double) -> Bool) -> ScaleEvidence? {
        let all = votes.filter { $0.sighting.millimetresPerUnit > 0 && $0.sighting.millimetresPerUnit.isFinite }.sorted { $0.sighting.millimetresPerUnit < $1.sighting.millimetresPerUnit }
        let believable = all.filter { fits($0.sighting.millimetresPerUnit) }
        guard let first = leader(believable, apartFrom: []) else { return nil }
        var options = [first]
        while options.count < 4, let next = leader(believable, apartFrom: options.map(\.millimetresPerUnit)) { options.append(next) }

        var doubts: [Doubt] = []
        let count = first.sightings.count, next = options.dropFirst().map(\.sightings.count).max() ?? 0
        if count < 3 { doubts.append(.tooFew) }
        else if odds(of: count, votes: believable.count, range: range) > luck { doubts.append(.chance) }
        // A page stretched one way splits its sizes into two groups, one for each direction.
        let rival = options.dropFirst().first
        if let rival, first.sightings.count >= 2, rival.sightings.count >= 2, let a = direction(first.sightings), let b = direction(rival.sightings), a != b, abs(log(first.millimetresPerUnit / rival.millimetresPerUnit)) < 0.25 { doubts.append(.stretched) }
        else if count < lead * next { doubts.append(.contested) }
        let up = first.sightings.filter(\.isUpright), across = first.sightings.filter { !$0.isUpright }
        if up.count >= 2, across.count >= 2, abs(log(mean(up) / mean(across))) > 0.012, !doubts.contains(.stretched) { doubts.append(.stretched) }

        // Real sizes agree to within the last figure that was written. A group that agrees only roughly has the same mistake in it.
        if count >= 3, isUneven(first, blur: blur) { doubts.append(.uneven) }

        var second = leader(all, apartFrom: options.map(\.millimetresPerUnit))
        if let s = second, s.sightings.count < 3 || odds(of: s.sightings.count, votes: all.count, range: 7) > luck { second = nil }
        return ScaleEvidence(read: read, options: options, doubts: doubts, secondScale: second)
    }

    /// Whether more than a third of the sizes are further out than writing and drawing them explains.
    private static func isUneven(_ o: Option, blur: Double) -> Bool {
        let off = o.sightings.filter { s in
            // Sizes are written to the nearest 5 mm or so, and those in feet to the nearest half inch.
            let written = s.millimetresPerUnit * s.length, rounding = s.text.contains(where: { "'\"′″’”".contains($0) }) ? 13.0 : 6
            return abs(o.error(of: s)) > 0.0015 + rounding / max(written, 1) + 2 * blur / max(s.length, 1e-9)
        }.count
        return off * 3 > o.sightings.count
    }

    /// The scale most sizes agree on, leaving out those already spoken for.
    private static func leader(_ votes: [Vote], apartFrom taken: [Double]) -> Option? {
        let list = votes.filter { v in taken.allSatisfy { abs(log(v.sighting.millimetresPerUnit / $0)) > sameness } }
        var best: Option?, lo = 0
        for hi in list.indices {
            while log(list[hi].sighting.millimetresPerUnit / list[lo].sighting.millimetresPerUnit) > sameness { lo += 1 }
            var seen = Set<Int>(), group: [Sighting] = []
            for v in list[lo...hi] where seen.insert(v.size).inserted { group.append(v.sighting) }
            if group.count > best?.sightings.count ?? 0 { best = Option(millimetresPerUnit: mean(group), sightings: group) }
        }
        return best
    }

    /// Long dimensions fix the scale better than short ones, where a pixel or a rounded inch counts for more.
    private static func mean(_ s: [Sighting]) -> Double {
        let w = s.reduce(0) { $0 + $1.length * $1.length }
        return exp(s.reduce(0) { $0 + log($1.millimetresPerUnit) * $1.length * $1.length } / max(w, 1e-12))
    }

    /// True for up, false for across, nil for a mixture.
    private static func direction(_ s: [Sighting]) -> Bool? {
        s.allSatisfy(\.isUpright) ? true : s.allSatisfy { !$0.isUpright } ? false : nil
    }

    /// Roughly how often `count` readings out of `votes` would land on one scale by luck alone.
    static func odds(of count: Int, votes: Int, range: Double) -> Double {
        let slots = max(1, range / sameness), rate = Double(votes) / slots
        var term = exp(-rate), below = 0.0
        for k in 0..<count { below += term; term *= rate / Double(k + 1) }
        return min(1, slots * max(0, 1 - below))
    }
}

extension ScaleReader {
    /// Every written size, paired with the lines it might be measuring. The unit of bare numbers is left open.
    ///
    /// A size is measured from mark to mark: from the tick, arrowhead or witness line at one end of it to that at the other. The line
    /// itself often runs on past them, and a row of sizes is often one long line with ticks on it.
    static func sightings(_ d: Drawing) -> (found: [(size: Int, value: Dimension.Value, text: String, line: Segment)], read: Int) {
        var lines: [Segment] = []
        for case .line(let l) in d.strokes.map(\.shape) { lines.append(l) }
        let index = SpatialIndex(boxes: lines.map { Box([$0.a, $0.b]) })

        var out: [(size: Int, value: Dimension.Value, text: String, line: Segment)] = []
        var sizes: [(value: Dimension.Value, at: Point, height: Double)] = []
        for t in d.texts {
            guard let value = Dimension.parse(t.text) else { continue }
            if case .bare(let v) = value, v < 1 { continue }
            let c = t.center, h = t.height
            // Some files hold every word twice, once as text and once as an invisible copy. That is still one size.
            if sizes.contains(where: { $0.value == value && $0.at.distance(to: c) < 0.8 * max($0.height, h) }) { continue }
            let n = sizes.count
            sizes.append((value, c, h))
            let u = Point.polar(1, t.angle), n1 = u.perpendicular, reach = h * 2.2
            var pieces: [(off: Double, from: Double, to: Double)] = []
            func at(_ x: Double, _ off: Double) -> Point { c + u * x + n1 * off }

            /// Where something is drawn across the line at `off`, between `lo` and `hi`: a witness line or a wall square to it, or a tick.
            func marks(_ off: Double, _ lo: Double, _ hi: Double) -> [Double] {
                index.query(Box([at(lo, off), at(hi, off)]).insetBy(-0.2 * h)).compactMap { i in
                    let l = lines[i], turn = Angle.betweenLines(l.angle, t.angle), y0 = (l.a - c).dot(n1) - off, y1 = (l.b - c).dot(n1) - off
                    guard turn > Angle.radians(25), l.length > 0.4 * h, min(y0, y1) < 0.15 * h, max(y0, y1) > -0.15 * h else { return nil }
                    let k = abs(y1 - y0) > 1e-9 ? min(1, max(0, -y0 / (y1 - y0))) : 0.5, x = (l.a + (l.b - l.a) * k - c).dot(u)
                    guard x > lo - 0.3 * h, x < hi + 0.3 * h else { return nil }
                    // Something at a slant is a tick only if it is short and crosses at its middle.
                    if turn < Angle.radians(86), l.length > 4 * h || abs(k - 0.5) > 0.3 { return nil }
                    return x
                }.sorted()
            }
            /// The two marks this size stands midway between, or the ends of the line where there are no marks near them.
            func measure(_ off: Double, _ lo: Double, _ hi: Double) {
                let m = marks(off, lo, hi)
                // The nearest pair that fits. Pairs further out span its neighbours as well.
                var best: (a: Double, b: Double)?
                let left = m.filter { $0 < 0 }.suffix(4), right = m.filter { $0 > 0 }.prefix(4)
                for a in left { for b in right {
                    let long = b - a
                    if long > 0.8 * h, abs(a + b) < 0.08 * long, long < best.map({ $0.b - $0.a }) ?? .infinity { best = (a, b) }
                } }
                if let best { out.append((n, value, t.text, Segment(at(best.a, off), at(best.b, off)))) }
                // The usual case without marks: one unbroken line with the words at its middle.
                let bare = !m.contains { abs($0 - lo) < 2.5 * h || abs($0 - hi) < 2.5 * h }
                if bare, best == nil, abs(lo + hi) < 0.16 * (hi - lo) { out.append((n, value, t.text, Segment(at(lo, off), at(hi, off)))) }
            }
            for i in index.query(around: c, radius: reach + t.box.diagonal / 2) {
                let l = lines[i]
                guard l.length > h * 0.8, Angle.betweenLines(l.angle, t.angle) < Angle.radians(2) else { continue }
                let off = (l.midpoint - c).dot(n1)
                guard abs(off) < reach else { continue }
                let a = (l.a - c).dot(u), b = (l.b - c).dot(u)
                pieces.append((off, min(a, b), max(a, b)))
                if min(a, b) < 0, max(a, b) > 0 { measure(off, min(a, b), max(a, b)) }
            }
            // A line broken to make room for the words.
            for p in pieces where p.to < 0 {
                for q in pieces where q.from > 0 && abs(q.off - p.off) < h * 0.1 { measure(p.off, p.from, q.to) }
            }
        }
        return (out, sizes.count)
    }

    /// Whether these sizes could be those of a building when bare numbers are read in this unit.
    ///
    /// Rooms are metres long. So the larger sizes on a plan, the one a quarter of the way down from the largest, lie between half a
    /// metre and 25 metres, and that is true in only one unit: 9.60 is no size in millimetres, and 3600 is none in centimetres.
    static func makesSense(_ sizes: [Dimension.Value], in unit: Dimension.Unit) -> Bool {
        let bare = sizes.compactMap { v -> Double? in if case .bare = v { v.millimetres(assuming: unit) } else { nil } }.sorted()
        // Inches are written with their marks. Bare ones only turn up beside sizes in feet.
        if unit == .inches, !bare.isEmpty, bare.count == sizes.count { return false }
        guard bare.count > 1 else { return true }
        return (450...25_000).contains(bare[bare.count * 3 / 4])
    }

    /// Weighs the written sizes, trying each unit that bare numbers might be in.
    static func evidence(_ d: Drawing, typicalLeaf: Double?) -> ScaleEvidence? {
        let (found, read) = sightings(d)
        guard !found.isEmpty else { return nil }
        func fits(_ k: Double) -> Bool { typicalLeaf.map { sane.contains($0 * k) } ?? true }
        let range = typicalLeaf == nil ? 7.0 : log(sane.upperBound / sane.lowerBound)
        var best: ScaleEvidence?
        for unit in Dimension.Unit.allCases where makesSense(found.map(\.value), in: unit) {
            let votes = found.filter { $0.line.length > 0 }.map { f in
                ScaleEvidence.Vote(size: f.size, sighting: .init(text: f.text, from: f.line.a, to: f.line.b, millimetresPerUnit: f.value.millimetres(assuming: unit) / f.line.length))
            }
            guard let e = ScaleEvidence.weigh(votes, read: read, range: range, blur: d.isTraced ? d.bounds.diagonal / 5000 : 0, fits: fits) else { continue }
            if e.options[0].sightings.count > best?.options[0].sightings.count ?? 0 { best = e }
        }
        return best
    }
}
