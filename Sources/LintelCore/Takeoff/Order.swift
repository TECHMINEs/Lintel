import Foundation

/// How a supplier writes down which way a door is hung.
public enum HandNaming: String, Codable, Sendable, CaseIterable, Identifiable {
    /// 5 closes clockwise, 6 anticlockwise.
    case indian
    /// Seen from the side the door opens towards: hinges on the left are DIN links.
    case din
    /// Seen from the side you push: hinges on the left are LH.
    case american

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .indian: "IS 4043 / ISO"
        case .din: "DIN"
        case .american: "US"
        }
    }

    public func label(_ c: Closing) -> String {
        switch self {
        case .indian: c == .clockwise ? "5 (clockwise)" : "6 (anticlockwise)"
        case .din: c == .clockwise ? "DIN right" : "DIN left"
        case .american: c == .clockwise ? "LH" : "RH"
        }
    }

    /// A sentence a carpenter can check at the opening.
    public static func plain(_ c: Closing) -> String {
        c == .clockwise ? "Push it open: the hinges are on your left." : "Push it open: the hinges are on your right."
    }
}

/// The workshop's own numbers. Every firm differs, so all of them can be changed.
public struct ShopRules: Codable, Hashable, Sendable {
    /// Frame section, in millimetres.
    public var frameFace = 65.0
    public var frameDepth = 100.0
    /// How far the leaf sits into the frame.
    public var rebate = 12.0
    /// Gap around the leaf, and under it.
    public var gap = 3.0
    public var floorGap = 6.0
    public var leafThickness = 35.0
    /// Used where neither the schedule nor a person gives a height.
    public var usualHeight = 2100.0
    /// Drawn widths snap to the nearest multiple, since nobody orders a 897 mm door.
    public var widthStep = 25.0
    /// Timber lengths the yard sells, in millimetres: 8, 10, 12 and 14 feet.
    public var stock = [2440.0, 3050, 3660, 4270]
    /// Lost to the saw at each cut.
    public var kerf = 4.0
    /// Added to each post, to be trimmed on site.
    public var postExtra = 50.0
    /// Prices in rupees. Zero leaves the price out.
    public var leafRate = 0.0        // per square foot
    public var frameRate = 0.0       // per running foot
    public var hingeRate = 0.0       // each

    public init() {}
}

/// A line of the order: identical doors, counted.
public struct OrderLine: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public var tag: String?
    public var kind: Door.Kind
    public var width: Double
    public var height: Double
    /// True when nobody has given a height and the usual one was used.
    public var heightAssumed: Bool
    public var clockwise = 0
    public var anticlockwise = 0
    /// Doors with no hand: pairs, sliders and leaves that swing both ways.
    public var unhanded = 0
    public var openings: [Int] = []

    public var quantity: Int { clockwise + anticlockwise + unhanded }

    /// Leaf sizes, one entry per leaf.
    public func leaves(_ r: ShopRules, split: Double = 0.5) -> [(width: Double, height: Double)] {
        let clear = width - 2 * r.frameFace + 2 * r.rebate
        let tall = height - r.frameFace + r.rebate - r.gap - r.floorGap
        switch kind {
        case .single: return [(clear - 2 * r.gap, tall)]
        case .double, .unequal, .sliding, .lift:
            let both = clear - 3 * r.gap
            return [(both * split, tall), (both * (1 - split), tall)]
        }
    }

    /// Sliding and lift doors are bought in, frame and all, so they add nothing to the workshop's own work or price.
    public var isBoughtIn: Bool { kind == .sliding || kind == .lift }

    public func leafArea(_ r: ShopRules) -> Double { isBoughtIn ? 0 : leaves(r).reduce(0) { $0 + $1.width * $1.height } * Double(quantity) / 1e6 }
    /// Running metres of frame: two posts and a head.
    public func frameLength(_ r: ShopRules) -> Double { isBoughtIn ? 0 : (2 * height + width) * Double(quantity) / 1000 }
    /// Three hinges to a leaf, four above 2.4 m.
    public func hinges() -> Int { isBoughtIn ? 0 : quantity * (kind == .single ? 1 : 2) * (height > 2400 ? 4 : 3) }

    /// The price of one door to the rupee. Rounding the unit and not the total means quantity times rate is always the amount.
    public func rate(_ r: ShopRules) -> Double {
        guard quantity > 0 else { return 0 }
        return ((leafArea(r) * 10.7639 * r.leafRate + frameLength(r) * 3.28084 * r.frameRate + Double(hinges()) * r.hingeRate) / Double(quantity)).rounded()
    }

    public func price(_ r: ShopRules) -> Double { rate(r) * Double(quantity) }
}

public struct Order: Sendable {
    public var lines: [OrderLine]
    public var rules: ShopRules

    public init(_ openings: [Opening], schedule: [ScheduleRow] = [], rules: ShopRules = ShopRules()) {
        self.rules = rules
        let rows = Dictionary(schedule.map { ($0.tag, $0) }, uniquingKeysWith: { a, _ in a })
        var lines: [String: OrderLine] = [:]
        for o in openings where o.isOrdered {
            // A person's figure wins, then the schedule, then the drawing.
            let drawn = (o.drawnWidth / rules.widthStep).rounded() * rules.widthStep
            let width = o.widthOverride ?? o.tag.flatMap { rows[$0]?.width } ?? drawn
            let height = o.height ?? rules.usualHeight
            let key = [o.tag ?? "~", o.door.kind.rawValue, String(Int(width.rounded())), String(Int(height.rounded()))].joined(separator: "|")
            var line = lines[key] ?? OrderLine(id: key, tag: o.tag, kind: o.door.kind, width: width, height: height, heightAssumed: o.height == nil)
            switch o.closing {
            case .clockwise: line.clockwise += 1
            case .anticlockwise: line.anticlockwise += 1
            case nil: line.unhanded += 1
            }
            line.openings.append(o.id)
            lines[key] = line
        }
        self.lines = lines.values.sorted { a, b in
            if (a.tag == nil) != (b.tag == nil) { return a.tag != nil }
            if a.tag != b.tag { return (a.tag ?? "").localizedStandardCompare(b.tag ?? "") == .orderedAscending }
            return a.width != b.width ? a.width > b.width : a.id < b.id
        }
    }

    public var cutList: CutList { CutList.plan(CutList.pieces(self, extra: rules.postExtra), stock: rules.stock, kerf: rules.kerf) }
    public var quantity: Int { lines.reduce(0) { $0 + $1.quantity } }
    public var leafArea: Double { lines.reduce(0) { $0 + $1.leafArea(rules) } }
    public var frameLength: Double { lines.reduce(0) { $0 + $1.frameLength(rules) } }
    public var hinges: Int { lines.reduce(0) { $0 + $1.hinges() } }
    public var price: Double { lines.reduce(0) { $0 + $1.price(rules) } }
    /// Timber in cubic feet, the unit it is bought in.
    public var frameTimber: Double { frameLength * rules.frameFace * rules.frameDepth / 1e6 * 35.3147 }
}
