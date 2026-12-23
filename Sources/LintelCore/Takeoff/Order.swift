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

    /// "3 anticlockwise (6)", "1 DIN left": a number of doors of one hand, for a line of words.
    public func count(_ n: Int, _ c: Closing) -> String { self == .indian ? "\(n) \(c.rawValue) (\(c.symbol))" : "\(n) \(label(c))" }

    /// A sentence a carpenter can check at the opening.
    public static func plain(_ c: Closing) -> String {
        c == .clockwise ? "Push it open: the hinges are on your left." : "Push it open: the hinges are on your right."
    }
}

/// What one door's price is made of. Multiplying these figures out by hand gives the price.
public struct RateParts: Hashable, Sendable {
    public var leafSqFt: Decimal
    public var frameFt: Decimal
    public var hinges: Int
}

/// A line of the order: identical doors, counted.
public struct OrderLine: Identifiable, Hashable, Sendable {
    /// The same for the same doors whatever order they were read in.
    public var id: String
    public var tag: String?
    public var kind: Door.Kind
    public var width: Double
    public var height: Double
    /// Material and finish.
    public var make: String?
    /// The wide leaf's share of an unequal pair. A half otherwise.
    public var share: Double
    public var clockwise = 0
    public var anticlockwise = 0
    public var unhanded = 0
    /// How many of those are hung as the building decides.
    public var hungOnSite = 0
    public var bothWays = false
    public var openings: [Int] = []
    /// How many of each opening there are, across the floors its sheet stands for.
    public var each: [Int: Int] = [:]
    /// True when nobody has given a height for at least one of these and the usual one was used.
    public var heightAssumed: Bool
    /// What one costs, and how that was worked out when it comes from the workshop's rates.
    public var rate = Price.missing("No price yet")
    public var parts: RateParts?
    public var supplier: String?

    public var quantity: Int { clockwise + anticlockwise + unhanded }
    public var amount: Money? { rate.known.map { $0 * quantity } }
    /// How many have a hand, one way or the other.
    public var handed: Int { clockwise + anticlockwise }
    /// What to say of the rest. Nil when every door has a hand, or is of a kind that has none.
    public var withoutHand: String? {
        guard unhanded > 0, kind == .single || kind == .unequal else { return nil }
        if bothWays { return "swings both ways" }
        return (handed > 0 ? "\(unhanded) " : "") + (hungOnSite == unhanded ? "hung on site" : "without a hand")
    }

    /// Leaf sizes in whole millimetres, rounded down so that rounding never makes a leaf too big. The wide leaf comes first.
    public func leaves(_ r: ShopRules) -> [(width: Double, height: Double)] {
        let clear = width - 2 * r.frameFace + 2 * r.rebate
        let tall = (height - r.frameFace + r.rebate - r.gap - r.floorGap).rounded(.down)
        guard kind != .single else { return [((clear - 2 * r.gap).rounded(.down), tall)] }
        let both = clear - 3 * r.gap
        return [((both * share).rounded(.down), tall), ((both * (1 - share)).rounded(.down), tall)]
    }

    /// Sliding and lift doors are bought in, frame and all, so they add nothing to the workshop's own work or price.
    public var isBoughtIn: Bool { kind == .sliding || kind == .lift }
    public var leavesEach: Int { kind == .single ? 1 : 2 }

    public func hingesEach(_ r: ShopRules) -> Int { isBoughtIn ? 0 : leavesEach * Int(max(0, height > r.tallFrom ? r.tallHinges : r.hinges)) }
    /// Square feet of leaf, running feet of frame (two posts and a head) and hinges in one door.
    public func parts(_ r: ShopRules) -> RateParts {
        guard !isBoughtIn else { return RateParts(leafSqFt: 0, frameFt: 0, hinges: 0) }
        return RateParts(leafSqFt: leaves(r).reduce(0) { $0 + Trade.squareFeet(max(0, $1.width), max(0, $1.height)) }, frameFt: Trade.feet(2 * height + width), hinges: hingesEach(r))
    }
    public func leafSqFt(_ r: ShopRules) -> Decimal { parts(r).leafSqFt * Decimal(quantity) }
    public func frameFt(_ r: ShopRules) -> Decimal { parts(r).frameFt * Decimal(quantity) }
    public func hinges(_ r: ShopRules) -> Int { hingesEach(r) * quantity }
}

/// Things that are easily muddled: a pair is one opening, two leaves and one frame.
public struct OrderCounts: Hashable, Sendable {
    public var openings = 0, leaves = 0, frames = 0, boughtIn = 0, hinges = 0
}

public struct Order: Sendable {
    public var lines: [OrderLine]
    public var rules: ShopRules

    /// Doors go on one line only when everything a workshop would make differently is the same, not merely the tag.
    public init(_ all: [Opening], schedule: [ScheduleRow] = [], rules: ShopRules = ShopRules(), prices: [LinePrice] = []) {
        self.rules = rules
        let rows = Dictionary(schedule.map { ($0.tag, $0) }, uniquingKeysWith: { a, _ in a })
        var lines: [String: OrderLine] = [:]
        for var o in all where o.isOrdered {
            if let t = o.tag, let row = rows[t] { o.scheduled = row }
            let size = o.size(rules), door = o.door
            // Leaves of an unequal pair are made to the same step as everything else.
            let wide = door.kind == .unequal ? min(max(rules.stepped(size.width * door.share), 1), size.width - 1) : size.width / 2
            let key = [o.tag ?? "~", door.kind.rawValue, String(Int(size.width.rounded())), String(Int(size.height.rounded())), door.kind == .unequal ? String(Int(wide)) : "", (o.make ?? "").lowercased(),
                       door.doubleAction ? "both" : ""].joined(separator: "|")
            var line = lines[key] ?? OrderLine(id: key, tag: o.tag, kind: door.kind, width: size.width, height: size.height, make: o.make, share: door.kind == .single ? 0.5 : wide / max(1, size.width), heightAssumed: false)
            if size.heightFrom == .usual { line.heightAssumed = true }
            switch o.hand {
            case .clockwise: line.clockwise += o.count
            case .anticlockwise: line.anticlockwise += o.count
            case nil: line.unhanded += o.count; if o.isHungOnSite { line.hungOnSite += o.count }
            }
            if door.doubleAction { line.bothWays = true }
            line.openings.append(o.id)
            line.each[o.id] = o.count
            lines[key] = line
        }
        let given = Dictionary(prices.map { ($0.line, $0) }, uniquingKeysWith: { _, b in b })
        self.lines = lines.values.map { l in
            var l = l
            l.openings.sort()
            (l.rate, l.parts) = Order.price(l, rules, given[l.id])
            l.supplier = given[l.id].flatMap { $0.supplier.isEmpty ? nil : $0.supplier }
            return l
        }.sorted { a, b in
            if (a.tag == nil) != (b.tag == nil) { return a.tag != nil }
            if a.tag != b.tag { return (a.tag ?? "").localizedStandardCompare(b.tag ?? "") == .orderedAscending }
            return a.width != b.width ? a.width > b.width : a.id < b.id
        }
    }

    /// A price given for exactly this door comes first. Otherwise the workshop's rates apply, but only to doors it makes.
    static func price(_ l: OrderLine, _ r: ShopRules, _ given: LinePrice?) -> (Price, RateParts?) {
        if let given {
            if given.isFree { return (.free, nil) }
            if let p = given.price { return (p > .zero ? .amount(p) : .missing("Zero needs to be marked as free"), nil) }
            if l.isBoughtIn { return (.missing(given.supplier.isEmpty ? "Ask the supplier" : "\(given.supplier) hasn't given a price"), nil) }
        }
        if l.isBoughtIn { return (.missing("Bought in, so it needs its supplier's price"), nil) }
        guard let leaf = r.leafRate, let frame = r.frameRate, let hinge = r.hingeRate else {
            let left = [("leaf", r.leafRate), ("frame", r.frameRate), ("hinge", r.hingeRate)].filter { $0.1 == nil }.map(\.0)
            return (.missing(left.count == 3 ? "No rates are set" : "The \(left.joined(separator: " and ")) rate isn't set"), nil)
        }
        let p = l.parts(r), exact = p.leafSqFt * leaf.rupees + p.frameFt * frame.rupees + Decimal(p.hinges) * hinge.rupees
        let step = max(1, r.rateStep.paise), steps = Trade.round(exact * 100 / Decimal(step), 0)
        guard let m = Money(rupees: steps * Decimal(step) / 100), m > .zero else { return (.missing("Every rate is zero"), p) }
        return (.amount(m), p)
    }

    public func line(for opening: Int) -> OrderLine? { lines.first { $0.openings.contains(opening) } }
    public var cutList: CutList { CutList.plan(CutList.pieces(self), bars: rules.rack + rules.stock.map { CutList.Bar(length: $0) }, kerf: rules.kerf, trim: rules.endTrim) }
    public var quantity: Int { lines.reduce(0) { $0 + $1.quantity } }
    public var leafSqFt: Decimal { lines.reduce(0) { $0 + $1.leafSqFt(rules) } }
    public var frameFt: Decimal { lines.reduce(0) { $0 + $1.frameFt(rules) } }
    public var hinges: Int { lines.reduce(0) { $0 + $1.hinges(rules) } }
    public var counts: OrderCounts {
        lines.reduce(into: OrderCounts()) { c, l in
            c.openings += l.quantity
            if l.isBoughtIn { c.boughtIn += l.quantity } else { c.leaves += l.leavesEach * l.quantity; c.frames += l.quantity; c.hinges += l.hinges(rules) }
        }
    }
    /// True once anything has a price.
    public var isPriced: Bool { lines.contains { $0.rate.known != nil } }
    /// The prices added up, with nothing taken off and no tax. Lines without a price are left out of it.
    public var goods: Money { lines.compactMap(\.amount).reduce(.zero, +) }
    /// Timber in cubic feet, the unit it is bought in.
    public var frameTimber: Double { frameFt.double * rules.frameFace * rules.frameDepth / (304.8 * 304.8) }
}
