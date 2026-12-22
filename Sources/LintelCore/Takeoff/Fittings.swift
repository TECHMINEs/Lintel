import Foundation

/// Which lock a door gets, by the room it serves.
public struct LockRule: Codable, Hashable, Sendable {
    /// Matched against room names, so "Bath" covers "Bathroom 2". Empty means every other room.
    public var room: String
    public var lock: String
    public init(_ room: String, _ lock: String) { self.room = room; self.lock = lock }

    public static let usual = [
        LockRule("Toilet", "Bathroom latch"), LockRule("Bath", "Bathroom latch"), LockRule("Powder", "Bathroom latch"), LockRule("WC", "Bathroom latch"),
        LockRule("Entrance", "Main door lock"), LockRule("Kitchen", "Lever latch"), LockRule("Store", "Lever latch"), LockRule("", "Mortice lock"),
    ]
}

/// One kind of fitting, counted across the order.
public struct Fitting: Identifiable, Hashable, Sendable {
    public var id: String { name }
    public var name: String
    public var quantity: Int
    public var openings: [Int]
}

public enum FittingList {
    /// Hinges, a lock, a stopper to each leaf, and bolts for the leaf of a pair that normally stays shut.
    public static func list(_ openings: [Opening], order: Order, locks: [LockRule] = LockRule.usual) -> [Fitting] {
        var found: [String: Fitting] = [:], names: [String] = []
        func add(_ name: String, _ n: Int, _ id: Int) {
            guard n > 0, !name.isEmpty else { return }
            if found[name] == nil { found[name] = Fitting(name: name, quantity: 0, openings: []); names.append(name) }
            found[name]!.quantity += n
            found[name]!.openings.append(id)
        }
        let line = Dictionary(order.lines.flatMap { l in l.openings.map { ($0, l) } }, uniquingKeysWith: { a, _ in a })
        for o in openings where o.isOrdered && o.door.swings {
            let leaves = o.door.leaves.count
            add("Hinge", leaves * ((line[o.id]?.height ?? 2100) > 2400 ? 4 : 3), o.id)
            if o.door.doubleAction { add("Pull handle", leaves, o.id) } else { add(lock(o, locks), 1, o.id) }
            add("Door stopper", leaves, o.id)
            if leaves == 2, !o.door.doubleAction { add("Tower bolt", 2, o.id) }
        }
        return names.map { found[$0]! }
    }

    /// A bathroom needs its own kind of lock whichever way the door swings, so both rooms are looked at.
    /// Rules are read top to bottom.
    static func lock(_ o: Opening, _ rules: [LockRule]) -> String {
        let rooms = [o.into, o.from].compactMap { $0 }
        for r in rules where !r.room.isEmpty && rooms.contains(where: { $0.localizedCaseInsensitiveContains(r.room) }) { return r.lock }
        return rules.first { $0.room.isEmpty }?.lock ?? "Lock"
    }
}

/// Money in the Indian style.
public enum Rupees {
    public static func text(_ v: Double, paise: Bool = false) -> String {
        v.formatted(.currency(code: "INR").precision(.fractionLength(paise ? 2 : 0)).locale(Locale(identifier: "en_IN")))
    }

    /// "One lakh twenty three thousand four hundred and five rupees only", as a quotation needs it.
    public static func words(_ amount: Double) -> String {
        guard amount.isFinite, amount >= 0, amount < 1e13 else { return "" }
        let total = Int(amount.rounded())
        guard total > 0 else { return "Zero rupees only" }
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
        let s = say(total).joined(separator: " ")
        return s.prefix(1).uppercased() + s.dropFirst() + (total == 1 ? " rupee only" : " rupees only")
    }
}
