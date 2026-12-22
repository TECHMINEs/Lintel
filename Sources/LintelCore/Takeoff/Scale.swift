import Foundation

/// How many millimetres one drawing unit stands for, and how Lintel knows.
public struct Scale: Codable, Sendable, Hashable {
    public enum Source: Codable, Sendable, Hashable {
        /// The file states its own units.
        case file
        /// Written dimensions agree with the lines they measure. A doubt means they don't agree well enough to rely on.
        case dimensions(agreeing: Int, read: Int, doubt: ScaleEvidence.Doubt?)
        /// The printed scale, borne out by sizes on the sheet.
        case confirmedNote(String, agreeing: Int)
        /// Room sizes written inside rooms agree with the walls around them.
        case rooms(agreeing: Int, read: Int)
        /// A note such as "Scale 1:100".
        case note(String)
        /// Borrowed from another sheet of the same set. `confirmed` counts dimensions on this sheet that agree with it.
        case sibling(sheet: String, confirmed: Int)
        /// Judged from the usual size of doors, for want of anything better.
        case doors(Int)
        /// Nothing on the sheet gives its size, so no measurement from it means anything.
        case unknown
        /// Set by a person.
        case manual
    }

    public var millimetresPerUnit: Double
    public var source: Source

    public init(millimetresPerUnit: Double, source: Source) {
        self.millimetresPerUnit = millimetresPerUnit
        self.source = source
    }

    /// The scale from two points and the real distance between them, or nil when that can't give a usable answer.
    public static func measured(from a: Point, to b: Point, millimetres: Double) -> Scale? {
        let d = a.distance(to: b)
        guard d.isFinite, millimetres.isFinite, millimetres >= 1, millimetres <= 10_000_000, d > 1e-6 else { return nil }
        let k = millimetres / d
        guard k.isFinite, k > 1e-6, k < 1e9 else { return nil }
        return Scale(millimetresPerUnit: k, source: .manual)
    }

    /// Sizes from this scale can go on an order without checking one by hand first.
    public var isTrusted: Bool {
        switch source {
        case .file, .manual, .rooms, .confirmedNote: true
        case .dimensions(_, _, let doubt): doubt == nil
        case .sibling(_, let confirmed): confirmed > 0
        case .note, .doors, .unknown: false
        }
    }

    /// "1:50" when the drawing is on paper at a round scale. `paperUnit` is the drawing's own.
    public func ratio(paperUnit: Double?) -> String? {
        guard let paperUnit, paperUnit > 0 else { return nil }
        let r = millimetresPerUnit / paperUnit
        return abs(r - r.rounded()) < 0.005 * r && r >= 5 ? "1:\(Int(r.rounded()))" : nil
    }

    public var explanation: String {
        switch source {
        case .file: "Units stated in the file"
        case .dimensions(let a, let n, let doubt): "\(a) of \(n) written dimensions agree" + (doubt.map { ". \($0.text). Check one." } ?? "")
        case .confirmedNote(let s, let n): "The note “\(s)” and \(n) written dimension\(n == 1 ? "" : "s") agree"
        case .rooms(let a, let n): "\(a) of \(n) room sizes agree with their walls"
        case .note(let s): "From the note “\(s)”. Check one dimension."
        case .sibling(let s, let n): n > 0 ? "Same as \(s), and \(n) size\(n == 1 ? "" : "s") here agree\(n == 1 ? "s" : "")" : "Taken from \(s). Check one dimension."
        case .doors(let n): "Guessed from \(n) door\(n == 1 ? "" : "s"). Set the scale before ordering."
        case .unknown: "No scale found. Set it by measuring something you know."
        case .manual: "Set by you"
        }
    }
}

public enum ScaleReader {
    /// One PDF point in millimetres of paper.
    static let paperPoint = 25.4 / 72
    /// Metric scales, then the usual feet-and-inches ones: 1/2", 3/8", 1/4", 3/16", 1/8", 3/32" and 1/16" to the foot.
    static let plotScales: [Double] = [10, 20, 25, 50, 75, 100, 125, 150, 200, 250, 300, 400, 500, 24, 32, 48, 64, 96, 128, 192]

    /// Leaf widths that make sense, in millimetres.
    static let sane = 480.0...1350.0

    /// The scale of a sheet and, where sizes are written on it, how they voted.
    public static func examine(_ drawing: Drawing) -> (scale: Scale?, evidence: ScaleEvidence?) {
        let leaves = ScaleFromDoors.clearSwings(drawing).sorted()
        let typical = leaves.isEmpty ? nil : leaves[leaves.count / 2]
        func fits(_ mm: Double) -> Bool { typical.map { sane.contains($0 * mm) } ?? true }
        let evidence = evidence(drawing, typicalLeaf: typical)
        /// Sheets are plotted at round scales. When an answer lands within half a percent of one, that is the scale.
        func rounded(_ s: Scale) -> Scale {
            guard let paper = drawing.paperUnit, let round = plotScales.map({ $0 * paper }).first(where: { abs($0 / s.millimetresPerUnit - 1) < 0.005 }) else { return s }
            return Scale(millimetresPerUnit: round, source: s.source)
        }

        if let u = drawing.millimetresPerUnit, fits(u) { return (Scale(millimetresPerUnit: u, source: .file), evidence) }
        let sizes = evidence.flatMap { e in e.options.first.map { o in rounded(Scale(millimetresPerUnit: o.millimetresPerUnit, source: .dimensions(agreeing: o.sightings.count, read: e.read, doubt: e.doubts.first))) } }
        if let sizes, sizes.isTrusted { return (sizes, evidence) }
        if let rooms = fromRooms(drawing, fits: fits) { return (rounded(rooms), evidence) }
        if let note = fromNote(drawing), fits(note.millimetresPerUnit), case .note(let words) = note.source {
            // A printed scale is right only if the sheet was plotted at full size. Two sizes that agree settle that.
            let agree = evidence?.options.first { abs(log($0.millimetresPerUnit / note.millimetresPerUnit)) < 0.008 }?.sightings.count ?? 0
            if agree >= 2, evidence?.doubts.contains(.stretched) != true { return (Scale(millimetresPerUnit: note.millimetresPerUnit, source: .confirmedNote(words, agreeing: agree)), evidence) }
            if (evidence?.options.first?.sightings.count ?? 0) < 3 { return (note, evidence) }
        }
        // Two or more sizes that agree are a better start than a guess, as long as nobody is told it is certain.
        if let sizes, let o = evidence?.options.first, o.sightings.count >= 2 { return (sizes, evidence) }
        if let u = drawing.millimetresPerUnit, typical == nil { return (Scale(millimetresPerUnit: u, source: .file), evidence) }
        return (ScaleFromDoors.estimate(drawing).map { Scale(millimetresPerUnit: $0, source: .doors(leaves.count)) }, evidence)
    }

    public static func read(_ drawing: Drawing) -> Scale? { examine(drawing).scale }

    /// Every way this sheet offers of working out its scale, so that a disagreement can be seen and settled by a person.
    public static func alternatives(_ drawing: Drawing) -> [Scale] {
        let leaves = ScaleFromDoors.clearSwings(drawing).sorted(), typical = leaves.isEmpty ? nil : leaves[leaves.count / 2]
        var out: [Scale] = []
        if let u = drawing.millimetresPerUnit { out.append(Scale(millimetresPerUnit: u, source: .file)) }
        if let e = evidence(drawing, typicalLeaf: typical) {
            for (n, o) in e.options.prefix(3).enumerated() { out.append(Scale(millimetresPerUnit: o.millimetresPerUnit, source: .dimensions(agreeing: o.sightings.count, read: e.read, doubt: n == 0 ? e.doubts.first : .contested))) }
        }
        if let r = fromRooms(drawing, fits: { k in typical.map { sane.contains($0 * k) } ?? true }) { out.append(r) }
        if let n = fromNote(drawing) { out.append(n) }
        if let d = ScaleFromDoors.estimate(drawing) { out.append(Scale(millimetresPerUnit: d, source: .doors(leaves.count))) }
        return out
    }

    /// The scale of a neighbouring sheet, if this one looks as though it was plotted the same way.
    public static func borrow(_ other: Scale, from sheet: String, for d: Drawing) -> Scale? {
        let k = other.millimetresPerUnit, leaves = ScaleFromDoors.clearSwings(d).sorted()
        // Doors here must come out door-sized, or the sheet is something else: a detail, or a site plan.
        if !leaves.isEmpty, !(650.0...1150.0).contains(leaves[leaves.count / 2] * k) { return nil }
        let agree = Set(sightings(d).found.filter { f in Dimension.Unit.allCases.contains { abs(f.value.millimetres(assuming: $0) / f.line.length / k - 1) < 0.008 } }.map(\.size)).count
        return Scale(millimetresPerUnit: k, source: .sibling(sheet: sheet, confirmed: agree))
    }

    /// The best scale to take from the rest of a set for a sheet that could only guess: from one of the same paper size that was sure of its own.
    public static func shared(with p: Plan, among others: [(name: String, plan: Plan)]) -> Scale? {
        let b = p.drawing.bounds
        let donor = others.first { o in
            if case .sibling = o.plan.scale.source { return false }
            let a = o.plan.drawing.bounds
            return o.plan.scale.isTrusted && abs(a.width - b.width) < 0.02 * a.width && abs(a.height - b.height) < 0.02 * a.height
        }
        return donor.flatMap { borrow($0.plan.scale, from: $0.name, for: p.drawing) }.flatMap { $0 == p.scale ? nil : $0 }
    }

    /// Uses sizes such as 3700x2770 written in the middle of rooms.
    ///
    /// From each one, the nearest walls are found on all four sides. A guess at the scale counts only if it explains
    /// the width and the depth of the room at once, which chance rarely does.
    static func fromRooms(_ d: Drawing, fits: (Double) -> Bool) -> Scale? {
        var across: [Segment] = [], upright: [Segment] = []
        for case .line(let l) in d.strokes.map(\.shape) {
            if Angle.betweenLines(l.angle, 0) < Angle.radians(1) { across.append(l) }
            else if Angle.betweenLines(l.angle, .pi / 2) < Angle.radians(1) { upright.append(l) }
        }
        let rows = SpatialIndex(boxes: across.map { Box([$0.a, $0.b]) }), columns = SpatialIndex(boxes: upright.map { Box([$0.a, $0.b]) })
        let far = d.bounds.diagonal / 3
        /// Distances from the words to the nearest long lines on one side. It looks along a band and not a single line,
        /// because a door in the wall is a gap exactly where a wall is wanted.
        func walls(_ t: TextRun, _ way: Point) -> [Double] {
            let c = t.center, end = c + way * far, index = way.x == 0 ? rows : columns, lines = way.x == 0 ? across : upright
            var out: [Double] = []
            let band = 10 * t.height, strip = Box([c + way.perpendicular * band, end - way.perpendicular * band])
            for i in index.query(strip) where lines[i].length > 7 * t.height {
                let gap = (lines[i].midpoint - c).dot(way)
                if gap > t.height * 1.5, !out.contains(where: { abs($0 - gap) < 0.004 * far }) { out.append(gap) }
            }
            return Array(out.sorted().prefix(4))
        }

        var votes: [(scale: Double, text: Int)] = [], read = 0
        for (n, t) in d.texts.enumerated() {
            guard let (w, h) = Dimension.size(t.text) else { continue }
            for unit in Dimension.Unit.allCases {
                let a = w.millimetres(assuming: unit), b = h.millimetres(assuming: unit)
                guard (900...30_000).contains(a), (900...30_000).contains(b) else { continue }
                read += 1
                let left = walls(t, Point(-1, 0)), right = walls(t, Point(1, 0)), up = walls(t, Point(0, 1)), down = walls(t, Point(0, -1))
                for x in left.flatMap({ l in right.map { l + $0 } }) {
                    for y in up.flatMap({ u in down.map { u + $0 } }) {
                        for (p, q) in [(a, b), (b, a)] where abs(log(p / x) - log(q / y)) < 0.012 { votes.append(((p / x + q / y) / 2, n)) }
                    }
                }
                break
            }
        }
        guard read >= 3 else { return nil }
        let sorted = votes.filter { fits($0.scale) }.sorted { $0.scale < $1.scale }
        /// The scale most rooms agree on, leaving out any near `other`.
        func leader(apartFrom other: Double?) -> (rooms: Int, scale: Double)? {
            let list = sorted.filter { v in other.map { abs(log(v.scale / $0)) > 0.03 } ?? true }
            var best: (rooms: Int, scale: Double)?, lo = 0
            for hi in list.indices {
                while list[hi].scale > list[lo].scale * 1.015 { lo += 1 }
                let rooms = Set(list[lo...hi].map(\.text)).count
                if rooms > best?.rooms ?? 0 { best = (rooms, list[(lo + hi) / 2].scale) }
            }
            return best
        }
        // A wrong scale that sounds sure is worse than none, so ask for half the rooms and a clear lead.
        guard let best = leader(apartFrom: nil), best.rooms >= 3, Double(best.rooms) >= 0.5 * Double(read),
              best.rooms >= 2 * (leader(apartFrom: best.scale)?.rooms ?? 0) || Double(best.rooms) >= 0.8 * Double(read) else { return nil }
        return Scale(millimetresPerUnit: best.scale, source: .rooms(agreeing: best.rooms, read: read))
    }

    /// "SCALE 1:100" on a sheet plotted at full size: one PDF point is 1/72 inch of paper.
    static func fromNote(_ d: Drawing) -> Scale? {
        guard let paper = d.paperUnit else { return nil }
        for t in d.texts { if let r = plotRatio(t.text) { return Scale(millimetresPerUnit: r * paper, source: .note("1:\(Int(r))")) } }
        return nil
    }

    /// The 100 of "SCALE 1:100", "Scale 1/100", and "1/8\" = 1'-0\"", which is 96.
    static func plotRatio(_ words: String) -> Double? {
        let s = words.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "：", with: ":").lowercased()
        func groups(_ pattern: String) -> [Double]? {
            guard let m = try? NSRegularExpression(pattern: pattern).firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
            return (1..<m.numberOfRanges).compactMap { Range(m.range(at: $0), in: s).flatMap { Double(s[$0]) } }
        }
        if let g = groups(#"(?<!\d)1:(\d{2,4})(?!\d)"#) ?? groups(#"scale\D{0,4}1/(\d{2,4})(?!\d)"#), let r = g.first, r >= 10 { return r }
        // Quarter inch to the foot, and so on: an inch of paper is a foot times twelve over the fraction.
        if let g = groups(#"(\d{1,2})/(\d{1,2})["”″]=1['’′]"#), g.count == 2, g[0] > 0, g[1] > g[0] { return (12 * g[1] / g[0]).rounded() }
        if let g = groups(#"(?<![\d/])1["”″]=(\d{1,3})['’′]"#), let feet = g.first, feet >= 1 { return feet * 12 }
        return nil
    }
}
