import Foundation

/// How many millimetres one drawing unit stands for, and how Lintel knows.
public struct Scale: Codable, Sendable, Hashable {
    public enum Source: Codable, Sendable, Hashable {
        /// The file states its own units.
        case file
        /// Written dimensions agree with the lines they measure.
        case dimensions(agreeing: Int, read: Int)
        /// A note such as "Scale 1:100".
        case note(String)
        /// Judged from the usual size of doors, for want of anything better.
        case doors(Int)
        /// Set by a person.
        case manual
    }

    public var millimetresPerUnit: Double
    public var source: Source

    public init(millimetresPerUnit: Double, source: Source) {
        self.millimetresPerUnit = millimetresPerUnit
        self.source = source
    }

    /// Sizes from this scale can go on an order without checking one by hand first.
    public var isTrusted: Bool {
        switch source {
        case .file, .manual, .dimensions: true
        case .note, .doors: false
        }
    }

    /// "1:50" when the drawing is on paper at a round scale.
    public func ratio(onPaper: Bool) -> String? {
        let r = millimetresPerUnit / ScaleReader.paperPoint
        return onPaper && abs(r - r.rounded()) < 0.005 * r && r >= 5 ? "1:\(Int(r.rounded()))" : nil
    }

    public var explanation: String {
        switch source {
        case .file: "Units stated in the file"
        case .dimensions(let a, let n): "\(a) of \(n) written dimensions agree"
        case .note(let s): "From the note “\(s)”. Check one dimension."
        case .doors(let n): "Guessed from \(n) door\(n == 1 ? "" : "s"). Set the scale before ordering."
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

    public static func read(_ drawing: Drawing) -> Scale? {
        let leaves = ScaleFromDoors.clearSwings(drawing).sorted()
        let typical = leaves.isEmpty ? nil : leaves[leaves.count / 2]
        func fits(_ mm: Double) -> Bool { typical.map { sane.contains($0 * mm) } ?? true }

        if let u = drawing.millimetresPerUnit, fits(u) { return Scale(millimetresPerUnit: u, source: .file) }
        if var s = fromDimensions(drawing, fits: fits) {
            // Sheets are plotted at round scales. When the dimensions land within half a percent of one, that is the scale.
            if drawing.isPaper, let round = plotScales.map({ $0 * paperPoint }).first(where: { abs($0 / s.millimetresPerUnit - 1) < 0.005 }) { s.millimetresPerUnit = round }
            return s
        }
        if let s = fromNote(drawing), fits(s.millimetresPerUnit) { return s }
        if let u = drawing.millimetresPerUnit, typical == nil { return Scale(millimetresPerUnit: u, source: .file) }
        return ScaleFromDoors.estimate(drawing).map { Scale(millimetresPerUnit: $0, source: .doors(leaves.count)) }
    }

    /// Every written dimension votes with its value divided by the length of the line it sits on.
    ///
    /// A stray number next to a stray line votes at random. True dimensions all vote for the same answer.
    static func fromDimensions(_ d: Drawing, fits: (Double) -> Bool) -> Scale? {
        var lines: [Segment] = []
        for case .line(let l) in d.strokes.map(\.shape) { lines.append(l) }
        let index = SpatialIndex(boxes: lines.map { Box([$0.a, $0.b]) })

        var votes: [(value: Dimension.Value, length: Double, text: Int)] = []
        var read = 0
        for (n, t) in d.texts.enumerated() {
            guard let value = Dimension.parse(t.text) else { continue }
            if case .bare(let v) = value, v < 1 { continue }
            read += 1
            let u = Point.polar(1, t.angle), n1 = u.perpendicular, c = t.center
            let reach = t.height * 2.2
            var pieces: [(Double, Double, Double)] = []      // offset, from, to
            for i in index.query(around: c, radius: reach + t.box.diagonal / 2) {
                let l = lines[i]
                guard l.length > t.height * 0.8, Angle.betweenLines(l.angle, t.angle) < Angle.radians(2) else { continue }
                let off = (l.midpoint - c).dot(n1)
                guard abs(off) < reach else { continue }
                let a = (l.a - c).dot(u), b = (l.b - c).dot(u)
                pieces.append((off, min(a, b), max(a, b)))
                // The usual case: one unbroken line with the words at its middle.
                if abs(a + b) < 0.16 * l.length { votes.append((value, l.length, n)) }
            }
            // A line broken to make room for the words.
            for p in pieces where p.2 < 0 {
                for q in pieces where q.1 > 0 && abs(q.0 - p.0) < t.height * 0.1 {
                    let whole = q.2 - p.1
                    if abs(q.2 + p.1) < 0.16 * whole { votes.append((value, whole, n)) }
                }
            }
        }
        guard votes.count >= 3 else { return nil }

        var best: (texts: Int, scale: Double)?
        for unit in Dimension.Unit.allCases {
            let logs = votes.map { (log($0.value.millimetres(assuming: unit) / $0.length), $0.text, $0.length) }.sorted { $0.0 < $1.0 }
            var lo = 0
            for hi in logs.indices {
                while logs[hi].0 - logs[lo].0 > 0.03 { lo += 1 }
                // Long dimensions fix the scale better than short ones, where a pixel or a rounded inch counts for more.
                let group = logs[lo...hi], weight = group.reduce(0) { $0 + $1.2 * $1.2 }
                let mid = exp(group.reduce(0) { $0 + $1.0 * $1.2 * $1.2 } / weight)
                guard fits(mid) else { continue }
                let texts = Set(logs[lo...hi].map(\.1)).count
                if texts > best?.texts ?? 0 { best = (texts, mid) }
            }
        }
        // At least three must agree, and be more than chance would give.
        guard let best, best.texts >= 3, Double(best.texts) >= 0.12 * Double(read) else { return nil }
        return Scale(millimetresPerUnit: best.scale, source: .dimensions(agreeing: best.texts, read: read))
    }

    /// "SCALE 1:100" on a sheet plotted at full size: one PDF point is 1/72 inch of paper.
    static func fromNote(_ d: Drawing) -> Scale? {
        for t in d.texts {
            let s = t.text.replacingOccurrences(of: " ", with: "")
            guard let r = s.range(of: #"1:(\d{2,4})(?!\d)"#, options: .regularExpression), let ratio = Double(s[r].dropFirst(2)), ratio >= 10 else { continue }
            return Scale(millimetresPerUnit: ratio * paperPoint, source: .note("1:\(Int(ratio))"))
        }
        return nil
    }
}
