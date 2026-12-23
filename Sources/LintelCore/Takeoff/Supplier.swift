import Foundation

/// Somebody who is sent orders, and the words they use for the two hands.
///
/// The same door is "left hand" to one maker and "right hand" to the next. So a word is never looked up or guessed: a person is shown
/// the two doors and types what this supplier calls each of them.
public struct SupplierProfile: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    /// What they call a door that closes clockwise: push it open and its hinges are on your left.
    public var clockwise: String
    /// What they call its mirror image.
    public var anticlockwise: String
    public var contact: String
    public var note: String

    public init(id: UUID = UUID(), name: String = "", clockwise: String = "", anticlockwise: String = "", contact: String = "", note: String = "") {
        self.id = id; self.name = name; self.clockwise = clockwise; self.anticlockwise = anticlockwise; self.contact = contact; self.note = note
    }

    enum CodingKeys: String, CodingKey { case id, name, clockwise, anticlockwise, contact, note }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        clockwise = try c.decodeIfPresent(String.self, forKey: .clockwise) ?? ""
        anticlockwise = try c.decodeIfPresent(String.self, forKey: .anticlockwise) ?? ""
        contact = try c.decodeIfPresent(String.self, forKey: .contact) ?? ""
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
    }

    private static func tidy(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Why these words can't be used yet, or nil. Two hands with one word would be worse than none.
    public var fault: String? {
        let a = Self.tidy(clockwise), b = Self.tidy(anticlockwise)
        if Self.tidy(name).isEmpty { return "Give the supplier a name." }
        if a.isEmpty || b.isEmpty { return "Type what they call each of the two doors." }
        if a.caseInsensitiveCompare(b) == .orderedSame { return "Both doors have the same name, so an order couldn't tell them apart." }
        return nil
    }
    public func word(_ c: Closing) -> String { Self.tidy(c == .clockwise ? clockwise : anticlockwise) }
}

/// The words for the two hands on a document: a standard's, or a supplier's own.
public struct HandWords: Hashable, Sendable {
    public var naming: HandNaming
    /// Only a profile without a fault gets this far.
    public let supplier: SupplierProfile?

    public init(_ naming: HandNaming, supplier: SupplierProfile? = nil) { self.naming = naming; self.supplier = supplier.flatMap { $0.fault == nil ? $0 : nil } }

    /// As it stands in a table. A supplier's word always has the symbol of IS 4043 beside it, which means the same everywhere.
    public func label(_ c: Closing) -> String { supplier.map { "\($0.word(c)) (\(c.symbol))" } ?? naming.label(c) }
    /// As short as can be, for a plan or a sticker.
    public func mark(_ c: Closing) -> String { supplier?.word(c) ?? (naming == .indian ? "\(c.symbol)" : naming.label(c)) }
    /// A number of doors of one hand, for a line of words.
    public func count(_ n: Int, _ c: Closing) -> String { supplier.map { "\(n) \($0.word(c)) (\(c.symbol))" } ?? naming.count(n, c) }
    /// Under the picture of a door, where there is room to say whose word it is.
    public func full(_ c: Closing) -> String {
        if let s = supplier { return "\(s.word(c)) at \(s.name), IS 4043 symbol \(c.symbol)" }
        return naming == .indian ? naming.label(c) : "\(naming.label(c)), IS 4043 symbol \(c.symbol)"
    }
    public var title: String { supplier.map { "In the words of \($0.name)" } ?? naming.title }
}

extension Setup {
    /// What the hands are called on everything made from this order.
    public var hands: HandWords { HandWords(naming, supplier: supplier) }
}
