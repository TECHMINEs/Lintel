import Foundation

/// Which way a leaf turns as it closes, seen from above.
///
/// IS 4043:1969 and ISO 5226 name doors this way because "left hand" and "right hand" mean opposite
/// things in different countries. Lintel stores this and translates it only when it prints an order.
public enum Closing: String, Codable, Sendable, CaseIterable {
    case clockwise
    case anticlockwise

    public var reversed: Closing { self == .clockwise ? .anticlockwise : .clockwise }

    /// Symbol 5 or 6 of IS 4043, clause 4.1.
    public var symbol: Int { self == .clockwise ? 5 : 6 }
}

/// One hinged leaf, in drawing units.
public struct Leaf: Hashable, Codable, Sendable {
    public var hinge: Point
    /// Where the free edge rests when the door is shut.
    public var latch: Point
    /// Where the free edge is drawn, standing open.
    public var tip: Point

    public init(hinge: Point, latch: Point, tip: Point) {
        self.hinge = hinge
        self.latch = latch
        self.tip = tip
    }

    public var width: Double { hinge.distance(to: latch) }

    /// Turning from open to shut: a negative angle is clockwise when y points up.
    public var closing: Closing {
        Angle.wrap((latch - hinge).angle - (tip - hinge).angle) < 0 ? .clockwise : .anticlockwise
    }
}

public struct Door: Identifiable, Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        case single, double, unequal, sliding, lift

        public var title: String {
            switch self {
            case .single: "Single"
            case .double: "Double"
            case .unequal: "Unequal double"
            case .sliding: "Sliding"
            case .lift: "Lift door"
            }
        }
    }

    /// One thing the drawing shows that supports, or weakens, the claim that this is a door.
    public struct Evidence: Codable, Sendable, Hashable {
        public var text: String
        public var supports: Bool
        public init(_ text: String, _ supports: Bool) { self.text = text; self.supports = supports }
    }

    public var id: Int
    public var kind: Kind
    public var leaves: [Leaf]
    /// The two jambs, end to end across the opening.
    public var opening: Segment
    /// 0 to 1.
    public var confidence: Double
    public var evidence: [Evidence]
    /// The elements of the file that make up the symbol.
    public var sources: [Int32]
    /// The leaf swings both ways.
    public var doubleAction = false

    public init(id: Int, kind: Kind, leaves: [Leaf], opening: Segment, confidence: Double, evidence: [Evidence], sources: [Int32], doubleAction: Bool = false) {
        self.id = id
        self.kind = kind
        self.leaves = leaves
        self.opening = opening
        self.confidence = confidence
        self.evidence = evidence
        self.sources = sources
        self.doubleAction = doubleAction
    }

    /// Opening width in drawing units.
    public var width: Double { opening.length }

    /// The hand of a single leaf. Pairs and sliders have none.
    public var closing: Closing? {
        kind == .single && !doubleAction ? leaves.first?.closing : nil
    }

    /// The leaf that opens first: the only one, or the wide one of an unequal pair.
    public var active: Leaf? {
        switch kind {
        case .single: leaves.first
        case .unequal: leaves.max { $0.width < $1.width }
        default: nil
        }
    }

    /// The hand to order. For an unequal pair it is the hand of the wide leaf, without which half of them would be made mirrored.
    public var hand: Closing? { doubleAction ? nil : active?.closing }

    /// The active leaf's share of the two, a half for an even pair.
    public var share: Double {
        guard kind == .unequal, let wide = active?.width, case let all = leaves.reduce(0, { $0 + $1.width }), all > 0 else { return 0.5 }
        return wide / all
    }

    public var swings: Bool { kind != .sliding && kind != .lift }

    /// The side of the wall the leaves open into, as a unit vector.
    public var opensToward: Point? {
        guard swings, let leaf = leaves.first else { return nil }
        let across = opening.direction.perpendicular
        return across.dot(leaf.tip - leaf.hinge) >= 0 ? across : across * -1
    }

    /// The leaves this opening would have as another type, opening to the same side.
    public func leaves(as k: Kind) -> [Leaf] {
        let u = opening.direction, side = opensToward ?? u.perpendicular, w = opening.length
        func leaf(_ hinge: Point, _ way: Point, _ r: Double) -> Leaf { Leaf(hinge: hinge, latch: hinge + way * r, tip: hinge + side * r) }
        switch k {
        case .single: return leaves.count == 1 && swings ? leaves : [leaf(opening.a, u, w)]
        case .double: return [leaf(opening.a, u, w / 2), leaf(opening.b, u * -1, w / 2)]
        case .unequal: return leaves.count == 2 && kind == .unequal ? leaves : [leaf(opening.a, u, w * 2 / 3), leaf(opening.b, u * -1, w / 3)]
        case .sliding, .lift: return swings ? [] : leaves
        }
    }

    public var bounds: Box {
        var b = Box([opening.a, opening.b])
        for l in leaves { b.add(l.hinge); b.add(l.latch); b.add(l.tip) }
        return b
    }
}
