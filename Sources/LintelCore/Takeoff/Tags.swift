import Foundation

/// A door mark such as D1, SD2 or FD-03A.
public struct DoorTag: Hashable, Sendable {
    public var name: String
    public var at: Point
    public var height: Double
}

/// One row of the door schedule printed on the sheet.
public struct ScheduleRow: Hashable, Codable, Sendable {
    public var tag: String
    public var width: Double
    public var height: Double
    public var quantity: Int?

    public init(tag: String, width: Double, height: Double, quantity: Int? = nil) {
        self.tag = tag; self.width = width; self.height = height; self.quantity = quantity
    }
}

public enum TagReader {
    /// D1, D-1, D 01, SD1, MD2A, FD.3 … but not W1 (window), V1 (ventilator) or grid letters.
    static let pattern = #"^(?:D|DR|DN|SD|FD|MD|ED|TD|GD|PD|BD|KD|CD|DD|WD|RD|FRD|SLD)[-. ]?\d{1,3}[A-Z]?$"#

    public static func name(_ text: String) -> String? {
        let s = text.trimmingCharacters(in: CharacterSet(charactersIn: " ()[]{}<>⬡.,:;")).uppercased()
        guard s.count <= 7, s.range(of: pattern, options: .regularExpression) != nil else { return nil }
        let letters = s.prefix { $0.isLetter }
        let rest = s.dropFirst(letters.count).drop { !$0.isNumber }
        let digits = rest.prefix { $0.isNumber }
        return letters + String(Int(digits) ?? 0) + rest.dropFirst(digits.count)
    }

    public static func tags(_ d: Drawing) -> [DoorTag] {
        d.texts.compactMap { t in name(t.text).map { DoorTag(name: $0, at: t.center, height: t.height) } }
    }

    /// Reads schedule rows: a tag with a size beside it on the same line.
    public static func schedule(_ d: Drawing) -> [ScheduleRow] {
        var rows: [ScheduleRow] = []
        for t in d.texts {
            // Some schedules are written as single notes: "D1 1000 x 2100".
            if let first = t.text.split(separator: " ").first, let tag = name(String(first)), first.count < t.text.count,
               let (w, h) = Dimension.size(String(t.text.dropFirst(first.count)).trimmingCharacters(in: CharacterSet(charactersIn: " =:-"))),
               let row = row(tag, w, h, nil) {
                rows.append(row)
                continue
            }
            guard let tag = name(t.text) else { continue }
            let right = d.texts.filter {
                abs($0.center.y - t.center.y) < 0.8 * max($0.height, t.height) && $0.box.minX >= t.box.maxX - 0.2 * t.height && $0.box.minX - t.box.maxX < 60 * t.height
            }.sorted { $0.box.minX < $1.box.minX }.prefix(5)
            var size: (Dimension.Value, Dimension.Value)?
            var last: Int?
            for (k, r) in right.enumerated() {
                if let s = Dimension.size(r.text) { size = s; last = k; break }
            }
            if size == nil, right.count >= 2 {
                // Width and height in columns of their own.
                let v = right.prefix(3).map { Dimension.parse($0.text) }
                for k in 0..<(v.count - 1) { if let a = v[k], let b = v[k + 1], row(tag, a, b, nil) != nil { size = (a, b); last = k + 1; break } }
            }
            guard let size, let last else { continue }
            let quantity = right.dropFirst(last + 1).lazy.compactMap { r -> Int? in
                let digits = r.text.prefix { $0.isNumber }
                let tail = r.text.dropFirst(digits.count).trimmingCharacters(in: CharacterSet(charactersIn: " .")).uppercased()
                return ["", "NO", "NOS", "PCS", "EA"].contains(tail) ? Int(digits) : nil
            }.first
            if let row = row(tag, size.0, size.1, quantity) { rows.append(row) }
        }
        var seen = Set<String>()
        return rows.filter { seen.insert($0.tag).inserted }
    }

    /// Accepts a size only in a unit that makes it a plausible door.
    private static func row(_ tag: String, _ w: Dimension.Value, _ h: Dimension.Value, _ q: Int?) -> ScheduleRow? {
        for u in [Dimension.Unit.millimetres, .metres, .centimetres, .inches] {
            let a = w.millimetres(assuming: u), b = h.millimetres(assuming: u)
            if (500...6000).contains(a), (1800...4500).contains(b) { return ScheduleRow(tag: tag, width: a, height: b, quantity: q) }
        }
        return nil
    }

    /// Gives each door its nearest tag, closest pairs first, each tag used once.
    static func assign(_ tags: [DoorTag], to doors: [Door], millimetresPerUnit mm: Double) -> (byDoor: [Int: DoorTag], unused: [DoorTag]) {
        var pairs: [(d: Int, t: Int, cost: Double)] = []
        for (i, door) in doors.enumerated() {
            let reach = max(1500, door.width * mm * 1.1) / mm
            for (j, tag) in tags.enumerated() {
                let gap = min(door.opening.distance(to: tag.at), door.bounds.center.distance(to: tag.at) * 0.9)
                if gap < reach { pairs.append((i, j, gap)) }
            }
        }
        pairs.sort { $0.cost < $1.cost }
        var byDoor: [Int: DoorTag] = [:], used = Set<Int>()
        for p in pairs where byDoor[doors[p.d].id] == nil && !used.contains(p.t) {
            byDoor[doors[p.d].id] = tags[p.t]
            used.insert(p.t)
        }
        return (byDoor, tags.indices.filter { !used.contains($0) }.map { tags[$0] })
    }
}
