import Foundation

/// The workshop's own numbers. Every firm differs, so all of them can be changed.
///
/// They start at common sizes, which are suggestions. Nothing worked out from them is final until someone says `confirmed`.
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
    /// Lengths already in the workshop, to be used up first.
    public var rack: [CutList.Bar] = []
    /// Lost to the saw for every piece cut.
    public var kerf = 4.0
    /// Cut off one end of every bar to square it, saw cut included.
    public var endTrim = 0.0
    /// Added to each post, to be trimmed on site.
    public var postExtra = 50.0
    public var hinges = 3.0
    public var tallHinges = 4.0
    /// Doors higher than this get the larger number of hinges.
    public var tallFrom = 2400.0
    /// Prices. Nil has not been set, and zero has been set to nothing, for example because the leaf rate covers the frame.
    public var leafRate: Money?        // per square foot
    public var frameRate: Money?       // per running foot
    public var hingeRate: Money?       // each
    /// The price of a door is rounded to this. One rupee, unless changed.
    public var rateStep = Money(paise: 100)
    /// Someone has checked these numbers against how their own workshop builds.
    public var confirmed = false

    public init() {}

    public func stepped(_ mm: Double) -> Double { widthStep > 0 ? (mm / widthStep).rounded() * widthStep : mm.rounded() }

    enum CodingKeys: String, CodingKey {
        case frameFace, frameDepth, rebate, gap, floorGap, leafThickness, usualHeight, widthStep, stock, rack, kerf, endTrim, postExtra, hinges, tallHinges, tallFrom
        case leafRate, frameRate, hingeRate, rateStep, confirmed, moneyInPaise
    }

    /// Reads what older versions saved too. They had no confirmation, and kept rates as rupees with zero for "not set".
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self), usual = ShopRules()
        func number(_ k: CodingKeys, _ otherwise: Double) throws -> Double {
            let v = try c.decodeIfPresent(Double.self, forKey: k) ?? otherwise
            return v.isFinite ? v : otherwise
        }
        frameFace = try number(.frameFace, usual.frameFace); frameDepth = try number(.frameDepth, usual.frameDepth)
        rebate = try number(.rebate, usual.rebate); gap = try number(.gap, usual.gap); floorGap = try number(.floorGap, usual.floorGap)
        leafThickness = try number(.leafThickness, usual.leafThickness); usualHeight = try number(.usualHeight, usual.usualHeight)
        widthStep = try number(.widthStep, usual.widthStep); kerf = try number(.kerf, usual.kerf); endTrim = try number(.endTrim, usual.endTrim)
        postExtra = try number(.postExtra, usual.postExtra); hinges = try number(.hinges, usual.hinges)
        tallHinges = try number(.tallHinges, usual.tallHinges); tallFrom = try number(.tallFrom, usual.tallFrom)
        stock = try c.decodeIfPresent([Double].self, forKey: .stock) ?? usual.stock
        rack = try c.decodeIfPresent([CutList.Bar].self, forKey: .rack) ?? []
        confirmed = try c.decodeIfPresent(Bool.self, forKey: .confirmed) ?? false
        if try c.decodeIfPresent(Bool.self, forKey: .moneyInPaise) == true {
            leafRate = try c.decodeIfPresent(Money.self, forKey: .leafRate)
            frameRate = try c.decodeIfPresent(Money.self, forKey: .frameRate)
            hingeRate = try c.decodeIfPresent(Money.self, forKey: .hingeRate)
            rateStep = try c.decodeIfPresent(Money.self, forKey: .rateStep) ?? usual.rateStep
        } else {
            let old = try [CodingKeys.leafRate, .frameRate, .hingeRate].map { try number($0, 0) }
            let known = old.map { Money(rupees: Decimal(($0 * 100).rounded()) / 100) ?? .zero }
            // Where some rates were given and others left at zero, the zeros were part of the price.
            if known.contains(where: { $0 > .zero }) { (leafRate, frameRate, hingeRate) = (known[0], known[1], known[2]) }
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(frameFace, forKey: .frameFace); try c.encode(frameDepth, forKey: .frameDepth); try c.encode(rebate, forKey: .rebate)
        try c.encode(gap, forKey: .gap); try c.encode(floorGap, forKey: .floorGap); try c.encode(leafThickness, forKey: .leafThickness)
        try c.encode(usualHeight, forKey: .usualHeight); try c.encode(widthStep, forKey: .widthStep); try c.encode(stock, forKey: .stock)
        try c.encode(rack, forKey: .rack); try c.encode(kerf, forKey: .kerf); try c.encode(endTrim, forKey: .endTrim); try c.encode(postExtra, forKey: .postExtra)
        try c.encode(hinges, forKey: .hinges); try c.encode(tallHinges, forKey: .tallHinges); try c.encode(tallFrom, forKey: .tallFrom)
        try c.encodeIfPresent(leafRate, forKey: .leafRate); try c.encodeIfPresent(frameRate, forKey: .frameRate); try c.encodeIfPresent(hingeRate, forKey: .hingeRate)
        try c.encode(rateStep, forKey: .rateStep); try c.encode(confirmed, forKey: .confirmed); try c.encode(true, forKey: .moneyInPaise)
    }

    /// Numbers that can't be right whatever is being made, each named so it can be put right.
    public var problems: [String] {
        var out: [String] = []
        for (name, v) in [("The frame face", frameFace), ("The frame depth", frameDepth), ("The usual height", usualHeight), ("The leaf thickness", leafThickness)] where v <= 0 { out.append("\(name) has to be more than zero.") }
        for (name, v) in [("The rebate", rebate), ("The gap around the leaf", gap), ("The gap at the floor", floorGap), ("The saw cut", kerf), ("The end trim", endTrim), ("The extra on posts", postExtra)] where v < 0 { out.append("\(name) can't be less than zero.") }
        if frameFace > 0, rebate >= frameFace { out.append("The rebate (\(Int(rebate)) mm) is as deep as the frame face (\(Int(frameFace)) mm), which would cut the frame through.") }
        if rebate > 0, gap >= rebate { out.append("The gap around the leaf (\(Int(gap)) mm) is wider than the rebate (\(Int(rebate)) mm), so you could see past the leaf.") }
        return out
    }
}

/// Trade measures, worked out exactly and kept to two decimals, which is how they are billed.
enum Trade {
    static func round(_ d: Decimal, _ places: Int = 2) -> Decimal {
        var v = d, out = Decimal()
        NSDecimalRound(&out, &v, places, .plain)
        return out
    }
    private static func whole(_ v: Double) -> Decimal { Decimal(Int64(v.rounded())) }
    /// A foot is 304.8 mm exactly.
    static func feet(_ mm: Double) -> Decimal { round(whole(mm) * 10 / 3048) }
    static func squareFeet(_ width: Double, _ height: Double) -> Decimal { round(whole(width) * whole(height) * 100 / (3048 * 3048)) }
}

extension Decimal {
    var double: Double { NSDecimalNumber(decimal: self).doubleValue }
    /// "12.50", the same on every Mac.
    func fixed(_ places: Int) -> String { String(format: "%.\(places)f", locale: Locale(identifier: "en_US_POSIX"), Trade.round(self, places).double) }
}
