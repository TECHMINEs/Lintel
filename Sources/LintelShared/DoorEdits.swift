import Foundation
import LintelCore

/// Corrections to one door. They are here, and not in a view, so that a swapped hinge means the same thing in every app.
extension SheetModel {
    func setKind(_ id: Int, _ k: Door.Kind) {
        guard let was = openings.first(where: { $0.id == id }), k != was.door.kind else { return }
        let leaves = was.door.leaves(as: k)
        edit(id, "Change type") { o in
            o.decision.kind = k == o.read.kind ? nil : k
            o.decision.leaves = k == o.read.kind ? nil : leaves
            o.decision.bothWays = nil
        }
    }

    /// Hangs the door on the other jamb. It still opens to the same side of the wall.
    func swapHinge(_ id: Int) { turn(id, "Swap hinge side", alongWall: true) }
    /// Opens the door to the other side of the wall. It stays on the same jamb, and the rooms change places.
    func openOtherWay(_ id: Int) { turn(id, "Open other way", alongWall: false) }

    private func turn(_ id: Int, _ name: String, alongWall: Bool) {
        edit(id, name) { o in
            let d = o.door, u = d.opening.direction, a = d.opening.a
            func turned(_ p: Point) -> Point {
                // End for end along the opening, or across it to the other side of the wall.
                let along = (p - a).dot(u), over = (p - a).cross(u) * -1
                return alongWall ? a + u * (d.opening.length - along) + u.perpendicular * over : a + u * along - u.perpendicular * over
            }
            o.decision.leaves = d.leaves.map { Leaf(hinge: turned($0.hinge), latch: turned($0.latch), tip: turned($0.tip)) }
            if o.decision.leaves == o.read.leaves, o.decision.kind == nil { o.decision.leaves = nil }
            if !alongWall { let was = (o.into, o.from); o.into = was.1; o.from = was.0 }
        }
    }

    /// Drops every correction to a door, and with them its acceptance.
    func forgetCorrections(_ id: Int) { edit(id, "Undo corrections") { $0.decision = Decision() } }
}

extension Opening {
    mutating func settleSite(measured: Bool) {
        guard let s = decision.site else { return }
        if measured { if let w = s.width { decision.width = w }; if let h = s.height { decision.height = h } } else { decision.site?.isOverruled = true }
    }
}

extension OrderedSize {
    /// Where the width comes from, and what else was seen.
    func widthStory(drawn: Double) -> String {
        var out = widthFrom.text
        if widthFrom != .drawing, abs(drawn - width) >= 1 { out += widthFrom == .guess ? "" : ". Drawn at \(Int(drawn.rounded()))" }
        else if widthFrom == .drawing, abs(drawn - width) >= 1 { out += " at \(Int(drawn.rounded())), rounded" }
        return out + "."
    }
}

/// Lengths as people type them: 900, 2'-6", 3 ft.
enum Typed {
    static func length(_ s: String, _ range: ClosedRange<Double>) -> Double? {
        Dimension.parse(s).map { $0.millimetres(assuming: .millimetres) }.flatMap { range.contains($0) ? $0 : nil }
    }
}
