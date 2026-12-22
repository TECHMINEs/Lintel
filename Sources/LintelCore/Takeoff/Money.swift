import Foundation

/// An amount in whole paise.
///
/// Money is never a floating-point number here: 0.1 + 0.2 is not 0.3 in one of those, and a quotation has to add up on
/// a pocket calculator. Halves of a paisa round away from zero, which is what an accountant expects.
public struct Money: Hashable, Comparable, Codable, Sendable {
    public var paise: Int64

    public init(paise: Int64) { self.paise = paise }

    /// Nil when the amount can't be held exactly enough to trust.
    public init?(rupees: Decimal) {
        guard !rupees.isNaN, abs(rupees) < 10_000_000_000_000 else { return nil }
        self.init(paise: Money.halfUp(rupees * 100))
    }

    public static let zero = Money(paise: 0)

    /// Stored as a plain whole number of paise.
    public init(from decoder: Decoder) throws { paise = try decoder.singleValueContainer().decode(Int64.self) }
    public func encode(to encoder: Encoder) throws { var c = encoder.singleValueContainer(); try c.encode(paise) }

    public static func < (a: Money, b: Money) -> Bool { a.paise < b.paise }
    public static func + (a: Money, b: Money) -> Money { Money(paise: a.paise + b.paise) }
    public static func - (a: Money, b: Money) -> Money { Money(paise: a.paise - b.paise) }
    public static func * (a: Money, n: Int) -> Money { Money(paise: a.paise * Int64(n)) }

    public var rupees: Decimal { Decimal(paise) / 100 }

    /// This many per cent of the amount, to the nearest paisa.
    public func percent(_ p: Decimal) -> Money { Money(paise: Money.halfUp(Decimal(paise) * p / 100)) }

    static func halfUp(_ d: Decimal) -> Int64 {
        var v = d, out = Decimal()
        NSDecimalRound(&out, &v, 0, .plain)
        return NSDecimalNumber(decimal: out).int64Value
    }

    /// "₹1,23,405.50", grouped the Indian way whatever the Mac's region. Paise are left out only when there are none and `short` is asked for.
    public func text(short: Bool = false) -> String {
        let whole = paise.magnitude / 100, part = paise.magnitude % 100
        var digits = String(whole), groups: [String] = []
        if digits.count > 3 {
            groups = [String(digits.suffix(3))]
            digits.removeLast(3)
            while digits.count > 2 { groups.insert(String(digits.suffix(2)), at: 0); digits.removeLast(2) }
        }
        groups.insert(digits, at: 0)
        return (paise < 0 ? "−" : "") + "₹" + groups.joined(separator: ",") + (short && part == 0 ? "" : String(format: ".%02d", Int(part)))
    }

    /// "One lakh twenty three thousand four hundred and five rupees and fifty paise only", as a quotation needs it.
    public var words: String {
        guard paise >= 0, paise < 1_000_000_000_000_000 else { return "" }
        let whole = Int(paise / 100), part = Int(paise % 100)
        var say: [String] = []
        if whole > 0 || part == 0 { say.append(Money.number(whole) + (whole == 1 ? " rupee" : " rupees")) }
        if part > 0 { say.append(Money.number(part) + (part == 1 ? " paisa" : " paise")) }
        let s = say.joined(separator: " and ") + " only"
        return s.prefix(1).uppercased() + s.dropFirst()
    }

    private static func number(_ n: Int) -> String {
        guard n > 0 else { return "zero" }
        let ones = ["", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"]
        let tens = ["", "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]
        func small(_ n: Int) -> String { n < 20 ? ones[n] : tens[n / 10] + (n % 10 > 0 ? " " + ones[n % 10] : "") }
        func say(_ n: Int) -> [String] {
            var out: [String] = [], left = n
            if left >= 10_000_000 { out += say(left / 10_000_000) + ["crore"]; left %= 10_000_000 }
            for (size, name) in [(100_000, "lakh"), (1000, "thousand"), (100, "hundred")] where left >= size { out += [small(left / size), name]; left %= size }
            if left > 0 { out += (out.isEmpty ? [] : ["and"]) + [small(left)] }
            return out
        }
        return say(n).joined(separator: " ")
    }

    /// Reads what a person types: 8340, 8,340.50 or ₹ 1,23,405. Nil for anything else, so a slip is never taken as zero.
    public static func parse(_ text: String) -> Money? {
        let s = text.replacingOccurrences(of: "₹", with: "").replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces)
        guard s.range(of: #"^\d{1,12}(\.\d{1,2})?$"#, options: .regularExpression) != nil, let d = Decimal(string: s, locale: Locale(identifier: "en_US_POSIX")) else { return nil }
        return Money(rupees: d)
    }
}

/// What one door costs. "Not known yet" and "free" are different answers, and neither of them is a blank.
public enum Price: Hashable, Sendable {
    case amount(Money)
    /// Someone decided to charge nothing.
    case free
    /// Nobody has given a price. The reason says what is missing.
    case missing(String)

    public var known: Money? {
        switch self {
        case .amount(let m): m
        case .free: .zero
        case .missing: nil
        }
    }

    public var text: String {
        switch self {
        case .amount(let m): m.text()
        case .free: "free"
        case .missing: "no price yet"
        }
    }
}

/// A price given for one line of the order: a supplier's, for a slider, or a fixed one that replaces the workshop's rates.
///
/// It belongs to that exact door. If the size or the finish changes, it is another line, and the old price doesn't follow it.
public struct LinePrice: Codable, Hashable, Sendable, Identifiable {
    public var id: String { line }
    /// The `id` of the order line.
    public var line: String
    public var supplier: String
    /// Nil until someone has answered.
    public var price: Money?
    /// Agreed to be charged at nothing, which is not the same as having no price.
    public var isFree: Bool
    /// The last day the price holds.
    public var validUntil: Date?

    public init(line: String, supplier: String = "", price: Money? = nil, isFree: Bool = false, validUntil: Date? = nil) {
        self.line = line; self.supplier = supplier; self.price = price; self.isFree = isFree; self.validUntil = validUntil
    }
}

/// Where the paise are rounded when tax is worked out. Both are used in practice and can differ by a few paise.
public enum TaxRounding: String, Codable, Sendable, CaseIterable, Identifiable {
    case invoice, line
    public var id: String { rawValue }
    public var title: String { self == .invoice ? "On the total" : "On each line" }
}

/// The arithmetic of a quotation, kept apart from how it is printed. Every writer shows these figures and works out none.
public struct QuoteSum: Hashable, Sendable {
    public struct Line: Hashable, Sendable, Identifiable {
        public var id: String
        public var quantity: Int
        public var rate: Price
        /// Quantity times rate, always exactly. Nil while the rate is missing.
        public var amount: Money? { rate.known.map { $0 * quantity } }
        public init(id: String, quantity: Int, rate: Price) { self.id = id; self.quantity = quantity; self.rate = rate }
    }

    public var lines: [Line]
    /// The lines that have a price.
    public var goods: Money
    public var discount: Money
    public var net: Money
    public var tax: Money
    public var payable: Money
    public var missing: [Line] { lines.filter { $0.amount == nil } }
    /// False while any line has no price. Then the figures are a part of the answer and must be shown as one.
    public var isComplete: Bool { !lines.isEmpty && missing.isEmpty }

    /// Discount comes off before tax. Nil when a percentage makes no sense.
    public init?(_ lines: [Line], discountPercent: Decimal = 0, taxPercent: Decimal, rounding: TaxRounding = .invoice) {
        guard (0...100).contains(discountPercent), (0...100).contains(taxPercent), lines.allSatisfy({ $0.quantity >= 0 }) else { return nil }
        self.lines = lines
        let amounts = lines.compactMap(\.amount)
        goods = amounts.reduce(.zero, +)
        discount = goods.percent(discountPercent)
        net = goods - discount
        switch rounding {
        case .invoice: tax = net.percent(taxPercent)
        case .line:
            // Each line carries its share of the discount, and the shares add up to it exactly.
            tax = zip(amounts, QuoteSum.share(discount, over: amounts)).reduce(.zero) { $0 + ($1.0 - $1.1).percent(taxPercent) }
        }
        payable = net + tax
    }

    /// Splits an amount in proportion, giving the odd paise to the largest remainders.
    static func share(_ m: Money, over parts: [Money]) -> [Money] {
        let whole = parts.reduce(0) { $0 + $1.paise }
        guard whole > 0, m.paise > 0 else { return parts.map { _ in .zero } }
        let exact = parts.map { Decimal(m.paise) * Decimal($0.paise) / Decimal(whole) }
        var out = exact.map { d -> Int64 in var v = d, r = Decimal(); NSDecimalRound(&r, &v, 0, .down); return NSDecimalNumber(decimal: r).int64Value }
        let left = Int(m.paise - out.reduce(0, +))
        for i in exact.indices.sorted(by: { exact[$0] - Decimal(out[$0]) > exact[$1] - Decimal(out[$1]) }).prefix(left) { out[i] += 1 }
        return out.map { Money(paise: $0) }
    }
}
