import Foundation

/// Works out a drawing's scale from the doors themselves.
///
/// People are the same size everywhere, so door leaves are too: nearly all fall between 600 and 1100 mm.
/// This is the last resort, used when a drawing states no units and has no readable dimensions.
public enum ScaleFromDoors {
    /// The usual leaf width this method lines up with.
    public static let typicalLeaf = 850.0

    /// Millimetres per unit, or nil when no clear swing is found.
    ///
    /// Sheets are plotted at round scales and doors are made in round sizes, so the guess is the plot scale, or the unit, at
    /// which these doors come out best. It is still a guess, and never presented as anything else.
    public static func estimate(_ drawing: Drawing) -> Double? {
        let radii = clearSwings(drawing).sorted()
        guard !radii.isEmpty else { return nil }
        // The band of leaf sizes, a factor of 1.45 wide, that holds the most swings.
        var best = 0..<0
        var lo = 0
        for hi in radii.indices {
            while radii[hi] > radii[lo] * 1.45 { lo += 1 }
            if hi + 1 - lo > best.count { best = lo..<(hi + 1) }
        }
        let band = Array(radii[best]), plain = typicalLeaf / band[band.count / 2]
        // A picture that doesn't say how finely it was scanned has no plot scale of its own.
        if drawing.isTraced, drawing.paperUnit == nil { return plain }
        let likely = drawing.paperUnit.map { paper in ScaleReader.plotScales.map { $0 * paper } } ?? [1, 10, 25.4, 304.8, 1000]
        /// How far these doors are from round sizes, in millimetres, with a word for sizes that are usual.
        func strain(_ k: Double) -> Double {
            band.reduce(0) { sum, r in
                let w = r * k, metric = abs(w - (w / 50).rounded() * 50), inches = abs(w - (w / 76.2).rounded() * 76.2)
                return sum + min(metric, inches)
            } / Double(band.count) + 40 * abs(log(band[band.count / 2] * k / typicalLeaf)) + rarity(k)
        }
        // Most sheets are plotted at one of a handful of scales, and a sheet lettered in feet at one that suits feet.
        let feet = drawing.texts.filter { $0.text.contains("'") }.count * 3 > drawing.texts.filter { $0.text.contains(where: \.isNumber) }.count
        func rarity(_ k: Double) -> Double {
            guard let paper = drawing.paperUnit else { return k == 1 ? 0 : 4 }
            let s = (k / paper).rounded()
            return feet ? ([48, 96, 192, 24].contains(s) ? 0 : 8) : [50, 100, 200, 25, 20].contains(s) ? 0 : s == 75 ? 2 : 8
        }
        let round = likely.filter { (600...1250).contains(band[band.count / 2] * $0) }.min { strain($0) < strain($1) }
        return round.flatMap { strain($0) < 18 ? $0 : nil } ?? plain
    }

    /// Radii of arcs with a leaf line that runs from the tip of the swing to its hinge: quarter turns, or where an office draws its
    /// doors half open, those.
    ///
    /// The line may carry on a little past the hinge. Many plans draw the leaf and the end of the wall behind it as one
    /// stroke, and tracing a scan joins them whether they were one stroke or not.
    static func clearSwings(_ drawing: Drawing) -> [Double] {
        var lines: [Segment] = []
        for case .line(let l) in drawing.strokes.map(\.shape) { lines.append(l) }
        let index = SpatialIndex(boxes: lines.map { Box([$0.a, $0.b]) })
        var quarter: [Double] = [], part: [Double] = []
        let heights = drawing.texts.map(\.height).sorted(), lettering = heights.isEmpty ? 0 : heights[heights.count / 2], words = drawing.texts.map { $0.box.insetBy(-0.3 * $0.height) }
        for case .arc(let a) in drawing.strokes.map(\.shape) where abs(a.sweep) > Angle.radians(25) && abs(a.sweep) < Angle.radians(100) {
            let r = a.radius
            guard r < drawing.bounds.diagonal / 6 else { continue }
            // On a scan the letter D is a line with an arc on it too, and there is one beside every door.
            if drawing.isTraced, r < 1.3 * lettering || words.contains(where: { $0.contains(a.point(at: 0.5)) && $0.contains(a.center) }) { continue }
            let found = [a.startPoint, a.endPoint].contains { tip in
                let u = (tip - a.center).angle
                return index.query(around: tip, radius: 0.06 * r).contains { i in
                    let l = lines[i]
                    guard l.length > 0.92 * r, l.length < 1.4 * r, Angle.betweenLines(l.angle, u) < Angle.radians(4) else { return false }
                    return min(l.a.distance(to: tip), l.b.distance(to: tip)) < 0.1 * r && l.distance(to: a.center) < 0.1 * r
                }
            }
            if found { if abs(a.sweep) > Angle.radians(70) { quarter.append(r) } else { part.append(r) } }
        }
        return part.count > 2 * quarter.count ? part : quarter
    }
}
