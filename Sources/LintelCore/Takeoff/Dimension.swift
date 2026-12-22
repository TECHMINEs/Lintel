import Foundation

/// Reads the ways people write sizes on drawings: 900, 1,200, 3.60, 9'-9", 3'-4½", 4 1/2".
public enum Dimension {
    public enum Unit: String, Codable, Sendable, CaseIterable {
        case millimetres, centimetres, metres, inches

        public var millimetres: Double {
            switch self {
            case .millimetres: 1
            case .centimetres: 10
            case .metres: 1000
            case .inches: 25.4
            }
        }
    }

    public enum Value: Hashable, Sendable {
        /// Feet and inches, which can only mean one thing.
        case exact(millimetres: Double)
        /// A bare number, whose unit the drawing leaves unsaid.
        case bare(Double)

        public func millimetres(assuming unit: Unit) -> Double {
            switch self {
            case .exact(let mm): mm
            case .bare(let v): v * unit.millimetres
            }
        }
    }

    private static let vulgar: [Character: Double] = [
        "½": 0.5, "¼": 0.25, "¾": 0.75, "⅛": 0.125, "⅜": 0.375, "⅝": 0.625, "⅞": 0.875, "⅓": 1.0 / 3, "⅔": 2.0 / 3,
    ]

    static func tidy(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        for (a, b) in [("’", "'"), ("‘", "'"), ("′", "'"), ("`", "'"), ("”", "\""), ("“", "\""), ("″", "\""), ("''", "\""), ("–", "-"), ("—", "-")] {
            t = t.replacingOccurrences(of: a, with: b)
        }
        return t
    }

    public static func parse(_ raw: String) -> Value? {
        let s = tidy(raw)
        guard !s.isEmpty, s.count <= 18, s.contains(where: { $0.isNumber }) else { return nil }
        if s.contains("'") || s.contains("\"") { return feetAndInches(s).map { .exact(millimetres: $0) } }

        var t = s.lowercased()
        var unit: Unit?
        for (suffix, u) in [("mm", Unit.millimetres), ("cm", .centimetres), ("m", .metres)] where t.hasSuffix(suffix) {
            t = String(t.dropLast(suffix.count)).trimmingCharacters(in: .whitespaces)
            unit = u
            break
        }
        // 1,200 is a thousand and more; 3,6 is a decimal comma.
        if let c = t.firstIndex(of: ",") {
            let after = t.distance(from: c, to: t.endIndex) - 1
            t = after == 3 ? t.replacingOccurrences(of: ",", with: "") : t.replacingOccurrences(of: ",", with: ".")
        }
        guard t.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }), let v = Double(t), v > 0 else { return nil }
        if let unit { return .exact(millimetres: v * unit.millimetres) }
        return .bare(v)
    }

    /// Feet, inches and fractions in millimetres.
    static func feetAndInches(_ s: String) -> Double? {
        var feet = 0.0
        var rest = Substring(s)
        if let mark = s.firstIndex(of: "'") {
            guard let f = Double(s[..<mark].trimmingCharacters(in: .whitespaces)) else { return nil }
            feet = f
            rest = s[s.index(after: mark)...]
        }
        var inches = 0.0
        let body = rest.replacingOccurrences(of: "\"", with: "").replacingOccurrences(of: "-", with: " ")
        for part in body.split(separator: " ") {
            var p = part
            if let last = p.last, let f = vulgar[last] { inches += f; p = p.dropLast() }
            if p.isEmpty { continue }
            if p.contains("/") {
                let bits = p.split(separator: "/").compactMap { Double($0) }
                guard bits.count == 2, bits[1] > 0 else { return nil }
                inches += bits[0] / bits[1]
            } else if let v = Double(p) {
                inches += v
            } else {
                return nil
            }
        }
        let mm = (feet * 12 + inches) * 25.4
        return mm > 0 ? mm : nil
    }

    /// A door size such as `1000 x 2100`, `3'-0" X 7'-0"` or `1.0x2.1`.
    public static func size(_ raw: String) -> (width: Value, height: Value)? {
        let s = tidy(raw)
        let parts = s.split(whereSeparator: { "xX×*".contains($0) })
        guard parts.count == 2 || parts.count == 3, let w = parse(String(parts[0])), let h = parse(String(parts[1])) else { return nil }
        return (w, h)
    }

    /// Millimetres written the way people say them.
    public static func feetText(_ mm: Double) -> String {
        let halves = (mm / 25.4 * 2).rounded()
        let feet = Int(halves / 24), left = halves - Double(feet) * 24
        let whole = Int(left / 2)
        return "\(feet)'-\(whole)\(left.truncatingRemainder(dividingBy: 2) == 1 ? "½" : "")\""
    }
}
