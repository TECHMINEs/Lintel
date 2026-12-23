import Foundation

/// What a tape measure said at the opening itself.
public struct SiteSize: Codable, Hashable, Sendable {
    public var width: Double?
    public var height: Double?
    public var on: Date
    /// It differs, and a person chose to order the other size all the same.
    public var isOverruled = false
    public init(width: Double? = nil, height: Double? = nil, on: Date = .now) { self.width = width; self.height = height; self.on = on }

    /// Less than this is plaster and the thickness of a pencil line.
    public static let slack = 5.0
}

/// What a person has said about one door.
///
/// Nil means nobody has said anything, so whatever was read still stands. An empty string is an answer: it means "none".
public struct Decision: Codable, Hashable, Sendable {
    public var review: Opening.Review = .pending
    /// The door as it stood when it was accepted. If it changes afterwards, the acceptance no longer covers it.
    public var accepted: Facts?
    /// Why it was left out.
    public var reason: String?
    public var width: Double?
    public var height: Double?
    public var tag: String?
    public var into: String?
    public var from: String?
    /// Material and finish.
    public var make: String?
    public var lock: String?
    public var note: String?
    public var kind: Door.Kind?
    public var leaves: [Leaf]?
    public var bothWays: Bool?
    /// How many floors have this door, when that differs from the rest of its sheet.
    public var copies: Int?
    /// Measured in the building.
    public var site: SiteSize?

    public init() {}
    public var isEmpty: Bool { self == Decision() }

    enum CodingKeys: String, CodingKey { case review, accepted, reason, width, height, tag, into, from, make, lock, note, kind, leaves, bothWays, copies, site }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        review = try c.decodeIfPresent(Opening.Review.self, forKey: .review) ?? .pending
        accepted = try c.decodeIfPresent(Facts.self, forKey: .accepted)
        reason = try c.decodeIfPresent(String.self, forKey: .reason)
        width = try c.decodeIfPresent(Double.self, forKey: .width)
        height = try c.decodeIfPresent(Double.self, forKey: .height)
        tag = try c.decodeIfPresent(String.self, forKey: .tag)
        into = try c.decodeIfPresent(String.self, forKey: .into)
        from = try c.decodeIfPresent(String.self, forKey: .from)
        make = try c.decodeIfPresent(String.self, forKey: .make)
        lock = try c.decodeIfPresent(String.self, forKey: .lock)
        note = try c.decodeIfPresent(String.self, forKey: .note)
        kind = try c.decodeIfPresent(Door.Kind.self, forKey: .kind)
        leaves = try c.decodeIfPresent([Leaf].self, forKey: .leaves)
        bothWays = try c.decodeIfPresent(Bool.self, forKey: .bothWays)
        copies = try c.decodeIfPresent(Int.self, forKey: .copies)
        site = try c.decodeIfPresent(SiteSize.self, forKey: .site)
    }
}

/// The facts an order depends on.
public struct Facts: Codable, Hashable, Sendable {
    public var tag: String?
    public var kind: Door.Kind
    public var width: Double
    public var height: Double?
    public var hand: Closing?

    /// Widths and heights closer than this are the same size measured twice.
    static let sameSize = 5.0

    /// What is different now, in words. Empty when an acceptance still holds.
    public func changes(to now: Facts) -> [String] {
        var out: [String] = []
        if tag != now.tag { out.append("the tag was \(tag ?? "missing")") }
        if kind != now.kind { out.append("it was a \(kind.title.lowercased()) door") }
        if abs(width - now.width) > Facts.sameSize { out.append("it was \(Int(width.rounded())) mm wide") }
        if height == nil ? now.height != nil : now.height.map({ abs($0 - height!) > Facts.sameSize }) ?? true { out.append(height.map { "it was \(Int($0.rounded())) mm high" } ?? "it had no height") }
        if hand != now.hand { out.append("it hung the other way") }
        return out
    }
}

/// Who says what size a door is.
public enum SizeSource: String, Codable, Sendable, CaseIterable {
    case typed, schedule, list, drawing, guess, usual

    public var text: String {
        switch self {
        case .typed: "Set by you"
        case .schedule: "From the door schedule"
        case .list: "From your list"
        case .drawing: "Measured on the drawing"
        case .guess: "Measured, but the scale isn't certain"
        case .usual: "Your usual height. The drawing gives none"
        }
    }
    /// Good enough to make a door by.
    public var isSure: Bool { self != .guess && self != .usual }
}

/// The size a door is ordered at.
public struct OrderedSize: Codable, Hashable, Sendable {
    public var width: Double
    public var widthFrom: SizeSource
    public var height: Double
    public var heightFrom: SizeSource
}

/// Why a door that was found isn't on the order.
public enum Exclusion: Hashable, Sendable {
    case rejected(String), doubtful, lift, noFloors, otherScale(String)

    public var text: String {
        switch self {
        case .rejected(let why): why
        case .doubtful: "Might not be a door. Accept it to include it"
        case .lift: "Lift doors come with the lift"
        case .noFloors: "On none of the floors"
        case .otherScale(let s): "In a part of the sheet drawn at \(s), so its size can't be read here"
        }
    }
    /// Offered when a door is left out.
    public static let reasons = ["Not a door", "By others", "Already there", "Opening without a door"]
}

/// A door with everything the sheet says about it, and everything a person has said since.
///
/// The two are kept apart. What was read never changes, so a correction can always be told from a reading, and taken back.
public struct Opening: Identifiable, Hashable, Sendable {
    public enum Review: String, Codable, Sendable { case pending, accepted, rejected }

    public var id: Int { read.id }
    /// The door as the drawing shows it.
    public var read: Door
    public var readTag: String?
    public var readInto: String?
    public var readFrom: String?
    /// Where the tag is written on the plan, and how tall its letters are.
    public var tagSpot: Point?
    public var tagHeight = 0.0
    /// Opening width in millimetres, as measured on the drawing.
    public var drawnWidth: Double
    /// False when the scale of the sheet is a guess, which makes `drawnWidth` one too.
    public var scaleIsSure = true
    /// The scale of the part of the sheet it is in, such as "1:10", when that isn't the scale of the sheet.
    public var otherScale: String?
    /// What else its tag might say, when it was hard to read on a scan.
    public var tagDoubts: [String] = []
    /// The line of the door schedule for its tag.
    public var scheduled: ScheduleRow?
    /// It comes from a list of sizes, and `scheduled` is its line there.
    public var isListed = false
    /// Which side it hinges on is settled in the building, so nobody is asked for it here.
    public var isHungOnSite = false
    public var decision = Decision()
    public var addedByHand = false
    /// The sheet it is on, counted from 0, and how many floors that sheet stands for.
    public var sheet = 0
    public var copies = 1

    public init(door: Door, tag: String? = nil, drawnWidth: Double, height: Double? = nil, into: String? = nil, from: String? = nil) {
        read = door; readTag = tag; self.drawnWidth = drawnWidth; readInto = into; readFrom = from
        decision.height = height
    }

    // MARK: - What stands, after any corrections

    private static func chosen(_ said: String?, _ read: String?) -> String? { said.map { $0.isEmpty ? nil : $0 } ?? read }

    public var door: Door {
        get {
            var d = read
            if let k = decision.kind { d.kind = k }
            if let l = decision.leaves { d.leaves = l }
            if let b = decision.bothWays { d.doubleAction = b }
            return d
        }
        set { read = newValue; decision.kind = nil; decision.leaves = nil; decision.bothWays = nil }
    }
    public var tag: String? { get { Self.chosen(decision.tag, readTag) } set { decision.tag = newValue ?? "" } }
    public var into: String? { get { Self.chosen(decision.into, readInto) } set { decision.into = newValue ?? "" } }
    public var from: String? { get { Self.chosen(decision.from, readFrom) } set { decision.from = newValue ?? "" } }
    /// Material and finish, from a person or the remarks in the schedule.
    public var make: String? { get { Self.chosen(decision.make, scheduled?.make) } set { decision.make = newValue ?? "" } }
    /// Width as far as this sheet goes: set by a person, or measured.
    public var width: Double { decision.width ?? drawnWidth }
    public var height: Double? { decision.height ?? scheduled?.height }
    public var closing: Closing? { door.closing }
    public var hand: Closing? { door.hand }
    /// How many of this door there are, across the floors its sheet stands for.
    public var count: Int { max(0, decision.copies ?? copies) }

    /// The size to order. A person's figure wins, then the schedule, then the drawing, rounded the way the workshop rounds.
    public func size(_ r: ShopRules) -> OrderedSize {
        let w: (Double, SizeSource) = decision.width.map { ($0, .typed) } ?? scheduled.map { ($0.width, isListed ? .list : .schedule) } ?? (r.stepped(drawnWidth), scaleIsSure ? .drawing : .guess)
        let h: (Double, SizeSource) = decision.height.map { ($0, .typed) } ?? scheduled.map { ($0.height, isListed ? .list : .schedule) } ?? (r.usualHeight, .usual)
        return OrderedSize(width: w.0, widthFrom: w.1, height: h.0, heightFrom: h.1)
    }

    // MARK: - Review

    public var review: Review { get { decision.review } set { decision.review = newValue; decision.accepted = newValue == .accepted ? facts : nil } }
    public var facts: Facts { Facts(tag: tag, kind: door.kind, width: decision.width ?? scheduled?.width ?? drawnWidth, height: height, hand: hand) }
    /// What has changed since a person accepted it.
    public var lapse: [String] { decision.review == .accepted ? decision.accepted?.changes(to: facts) ?? [] : [] }
    /// Accepted by a person, and still as it was then.
    public var isAccepted: Bool { decision.review == .accepted && lapse.isEmpty }

    public static let sureness = 0.75
    /// Too doubtful to order until a person says yes or no.
    public var isUnsure: Bool { decision.review == .pending && read.confidence < Opening.sureness && door.kind != .lift }
    /// Nil when it belongs on the order.
    public var exclusion: Exclusion? {
        if decision.review == .rejected { return .rejected(decision.reason ?? Exclusion.reasons[0]) }
        if door.kind == .lift { return .lift }
        if isUnsure { return .doubtful }
        if let s = otherScale, decision.review != .accepted { return .otherScale(s) }
        return count == 0 ? .noFloors : nil
    }
    public var isOrdered: Bool { exclusion == nil }
}

extension Opening {
    /// How what was measured in the building differs from what would be ordered, in words, or nil when it agrees or wasn't measured.
    public func siteGap(_ r: ShopRules) -> String? {
        guard let s = decision.site, !s.isOverruled else { return nil }
        let z = size(r)
        var out: [String] = []
        if let w = s.width, abs(w - z.width) > SiteSize.slack { out.append("\(Int(w.rounded())) mm wide on site, and \(Int(z.width.rounded())) is ordered") }
        if let h = s.height, abs(h - z.height) > SiteSize.slack { out.append("\(Int(h.rounded())) mm high on site, and \(Int(z.height.rounded())) is ordered") }
        return out.isEmpty ? nil : out.joined(separator: ". ")
    }
    public var isMeasured: Bool { decision.site?.width != nil }
}
