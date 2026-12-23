import Foundation

/// The commercial side of an order.
public struct QuoteTerms: Codable, Hashable, Sendable {
    // The same for every project.
    public var firm = ""
    public var address = ""
    public var gstin = ""
    // This quotation.
    public var client = ""
    public var number = ""
    public var revision = ""
    /// Per cent off the goods, before tax.
    public var discount: Decimal = 0
    /// Per cent. 18 is only where Lintel starts: which rate applies is for the firm to say, and `gstConfirmed` records that it has.
    public var gst: Decimal = 18
    public var gstConfirmed = false
    public var rounding = TaxRounding.invoice
    public var validDays = 30
    public var notes = QuoteTerms.usualNotes
    public static let usualNotes = "Fitting, polish and transport are not included unless stated."
    public init() {}

    /// "12", or "12, revision B".
    public var label: String { number.isEmpty ? "" : revision.isEmpty ? number : "\(number), revision \(revision)" }

    enum CodingKeys: String, CodingKey { case firm, address, gstin, client, number, revision, discount, gst, gstConfirmed, rounding, validDays, notes }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func word(_ k: CodingKeys) throws -> String { try c.decodeIfPresent(String.self, forKey: k) ?? "" }
        firm = try word(.firm); address = try word(.address); gstin = try word(.gstin); client = try word(.client); number = try word(.number); revision = try word(.revision)
        discount = try c.decodeIfPresent(Decimal.self, forKey: .discount) ?? 0
        gst = try c.decodeIfPresent(Decimal.self, forKey: .gst) ?? 18
        gstConfirmed = try c.decodeIfPresent(Bool.self, forKey: .gstConfirmed) ?? false
        rounding = try c.decodeIfPresent(TaxRounding.self, forKey: .rounding) ?? .invoice
        validDays = Int(min(max(try c.decodeIfPresent(Double.self, forKey: .validDays) ?? 30, 1), 3650))
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? QuoteTerms.usualNotes
    }
}

/// A quotation as it went out. Later changes to rates or the drawing don't touch it.
public struct IssuedQuote: Codable, Hashable, Sendable, Identifiable {
    public struct Line: Codable, Hashable, Sendable {
        public var name: String, size: String, quantity: Int, rate: Money, amount: Money
    }
    public var id = UUID()
    public var label: String
    public var client: String
    public var date: Date
    public var lines: [Line]
    public var goods: Money, discount: Money, net: Money, tax: Money, payable: Money

    /// The same offer, whenever it was printed.
    public func isSame(as other: IssuedQuote) -> Bool {
        client == other.client && lines == other.lines && goods == other.goods && discount == other.discount && tax == other.tax && payable == other.payable
    }
}

extension Order {
    /// The arithmetic of the quotation. Nil when a percentage makes no sense.
    public func quote(_ t: QuoteTerms) -> QuoteSum? {
        QuoteSum(lines.map { QuoteSum.Line(id: $0.id, quantity: $0.quantity, rate: $0.rate) }, discountPercent: t.discount, taxPercent: t.gst, rounding: t.rounding)
    }
}

extension OrderLine {
    /// "D1, single door"
    public var name: String {
        let kind = "\(self.kind.title.lowercased())\(self.kind == .lift ? "" : " door")"
        return tag.map { "\($0), \(kind)" } ?? kind.prefix(1).uppercased() + kind.dropFirst()
    }
    public var sizeText: String { "\(Int(width.rounded())) x \(Int(height.rounded()))" }
}

extension IssuedQuote {
    /// What has changed on an order since this quotation went out, line by line, for the person who has to send the next one.
    public func changes(to now: IssuedQuote) -> [String] {
        func key(_ l: Line) -> String { "\(l.name)|\(l.size)" }
        var was = Dictionary(lines.map { (key($0), $0) }, uniquingKeysWith: { a, _ in a }), out: [String] = []
        for l in now.lines {
            guard let w = was.removeValue(forKey: key(l)) else { out.append("\(l.name), \(l.size): new, \(l.quantity) of them"); continue }
            if w.quantity != l.quantity { out.append("\(l.name), \(l.size): \(w.quantity) then, \(l.quantity) now") }
            if w.rate != l.rate { out.append("\(l.name), \(l.size): \(w.rate.text(short: true)) each then, \(l.rate.text(short: true)) now") }
        }
        for l in lines where was[key(l)] != nil { out.append("\(l.name), \(l.size): no longer on it, \(l.quantity) then") }
        if payable != now.payable { out.append("The total was \(payable.text(short: true)) and is \(now.payable.text(short: true))") }
        return out
    }
}
