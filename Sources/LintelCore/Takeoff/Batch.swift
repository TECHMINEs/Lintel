import CoreGraphics
import Foundation

/// Doors that ought to look alike, to be looked over together.
///
/// Going through a building door by door is slow, and accepting all of them unseen is no check. Side by side and turned the same way up, the
/// one that is hung the other way, or is no door at all, stands out among a dozen that are right.
public struct Batch: Identifiable, Hashable, Sendable {
    public var id: String
    public var tag: String?
    public var kind: Door.Kind
    public var width: Double
    public var height: Double
    public var hand: Closing?
    /// Finds that might not be doors. They come first, because everything else rests on what is a door.
    public var isDoubtful: Bool
    /// The least certain first.
    public var openings: [Int]
}

extension Takeoff {
    /// Every door nobody has checked yet, a dozen or so at a time.
    public func batches(of most: Int = 12) -> [Batch] {
        let r = setup.rules, todo = openings.filter { ($0.isOrdered && !$0.isAccepted) || $0.isUnsure }
        var groups: [String: Batch] = [:], sure: [Int: Double] = [:]
        for o in todo {
            let z = o.size(r), doubtful = o.isUnsure
            let id = doubtful ? "?|\(o.door.kind.rawValue)" : [o.tag ?? "~", o.door.kind.rawValue, "\(Int(z.width.rounded()))x\(Int(z.height.rounded()))", o.hand?.rawValue ?? (o.door.doubleAction ? "both" : "none")].joined(separator: "|")
            groups[id, default: Batch(id: id, tag: doubtful ? nil : o.tag, kind: o.door.kind, width: z.width, height: z.height, hand: doubtful ? nil : o.hand, isDoubtful: doubtful, openings: [])].openings.append(o.id)
            sure[o.id] = o.read.confidence
        }
        let sorted = groups.values.sorted { a, b in
            if a.isDoubtful != b.isDoubtful { return a.isDoubtful }
            if (a.tag == nil) != (b.tag == nil) { return a.tag == nil }
            let t = (a.tag ?? "").localizedStandardCompare(b.tag ?? "")
            return t == .orderedSame ? (a.width, a.id) > (b.width, b.id) : t == .orderedAscending
        }
        return sorted.flatMap { g -> [Batch] in
            let all = g.openings.sorted { (sure[$0] ?? 0, $0) < (sure[$1] ?? 0, $1) }
            // A last page with one or two doors on it is no use for comparing, so the pages are made nearly even.
            let pages = max(1, Int((Double(all.count) / Double(max(1, most))).rounded(.up)))
            return (0..<pages).map { n in
                var b = g
                b.id = "\(g.id)|\(n)"; b.openings = Array(all[(all.count * n / pages)..<(all.count * (n + 1) / pages)])
                return b
            }
        }
    }
}

extension Takeoff {
    /// The same, a page at a time. Groups of one or two doors share a page, since a page to each would be no quicker than going door by door.
    public func pages(of most: Int = 12) -> [[Batch]] {
        var out: [[Batch]] = []
        for b in batches(of: most) {
            if let last = out.last, !last[0].isDoubtful, !b.isDoubtful, last.reduce(0, { $0 + $1.openings.count }) + b.openings.count <= most { out[out.count - 1].append(b) } else { out.append([b]) }
        }
        return out
    }
}

extension PlanRenderer {
    /// A door cut out of the drawing with what is round it, turned so that it opens upwards. What Lintel took for the door is drawn over it.
    ///
    /// The lines come from what was read and not from the page, so a door shows the way the detector saw it.
    public func picture(of d: Door, side: Int, dark: Bool) -> CGImage? {
        let up = d.opensToward ?? d.opening.direction.perpendicular, deep = d.swings ? d.leaves.map(\.width).max() ?? d.width : 0
        let across = max(d.width * 1.75, d.width + 60), middle = d.opening.midpoint + up * (deep * 0.42)
        guard side > 8, across > 0, let c = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let k = Double(side) / across, half = across * 0.75
        c.setFillColor(gray: 1, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: side, height: side))
        c.saveGState()
        c.translateBy(x: Double(side) / 2, y: Double(side) / 2); c.rotate(by: .pi / 2 - up.angle); c.scaleBy(x: k, y: k); c.translateBy(x: -middle.x, y: -middle.y)
        outline(in: c, hairline: 1 / k, visible: Box(minX: middle.x - half, minY: middle.y - half, maxX: middle.x + half, maxY: middle.y + half))
        c.restoreGState()
        // White lines on black are the same picture the other way round.
        if dark { c.saveGState(); c.setBlendMode(.difference); c.setFillColor(gray: 1, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: side, height: side)); c.restoreGState() }
        c.translateBy(x: Double(side) / 2, y: Double(side) / 2); c.rotate(by: .pi / 2 - up.angle); c.scaleBy(x: k, y: k); c.translateBy(x: -middle.x, y: -middle.y)
        let red = CGColor(srgbRed: 1, green: 0.149, blue: 0.149, alpha: 1), line = Double(side) / 55 / k
        c.setLineCap(.butt); c.setStrokeColor(red)
        for l in d.leaves {
            if d.swings { c.addPath(Self.wedge(l)); c.setFillColor(red.copy(alpha: 0.2)!); c.fillPath(); c.addPath(Self.wedge(l)); c.setLineWidth(line * 0.4); c.strokePath() }
            c.setLineWidth(line); c.move(to: l.hinge.cg); c.addLine(to: d.swings ? l.tip.cg : l.latch.cg); c.strokePath()
        }
        return c.makeImage()
    }
}
