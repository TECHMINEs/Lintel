import Foundation

/// Works out a drawing's scale from the doors themselves.
///
/// People are the same size everywhere, so door leaves are too: nearly all fall between 600 and 1100 mm.
/// This is the last resort, used when a drawing states no units and has no readable dimensions.
public enum ScaleFromDoors {
    /// The usual leaf width this method lines up with.
    public static let typicalLeaf = 850.0

    /// Millimetres per unit, or nil when too few clear swings are found.
    public static func estimate(_ drawing: Drawing) -> Double? {
        let radii = clearSwings(drawing)
        guard radii.count >= 2 else { return nil }
        // The band of leaf sizes, a factor of 1.45 wide, that holds the most swings.
        let sorted = radii.sorted()
        var best = 0..<0
        var lo = 0
        for hi in sorted.indices {
            while sorted[hi] > sorted[lo] * 1.45 { lo += 1 }
            if hi + 1 - lo > best.count { best = lo..<(hi + 1) }
        }
        return typicalLeaf / sorted[best.lowerBound + best.count / 2]
    }

    /// Radii of quarter-turn arcs whose hinge end carries a leaf line of exactly the same length.
    static func clearSwings(_ drawing: Drawing) -> [Double] {
        var lines: [Segment] = []
        for case .line(let l) in drawing.strokes.map(\.shape) { lines.append(l) }
        let index = SpatialIndex(boxes: lines.map { Box([$0.a, $0.b]) })
        var out: [Double] = []
        for case .arc(let a) in drawing.strokes.map(\.shape) where abs(a.sweep) > Angle.radians(70) && abs(a.sweep) < Angle.radians(100) {
            let r = a.radius
            guard r < drawing.bounds.diagonal / 6 else { continue }
            let found = [a.startPoint, a.endPoint].contains { tip in
                let u = (tip - a.center).angle
                return index.query(around: tip, radius: 0.06 * r).contains { i in
                    let l = lines[i]
                    guard abs(l.length - r) < 0.08 * r, Angle.betweenLines(l.angle, u) < Angle.radians(4) else { return false }
                    return min(l.a.distance(to: tip) + l.b.distance(to: a.center), l.b.distance(to: tip) + l.a.distance(to: a.center)) < 0.2 * r
                }
            }
            if found { out.append(r) }
        }
        return out
    }
}
