import Foundation
import LintelCore

extension Bench {
    /// Many of these drawings carry door codes such as M1021, which stands for a door 1000 wide and 2100 high.
    /// The code was typed by the architect and is never shown to the detector, so it is a fair check of measured widths.
    static func sizes(_ folder: String, part: LabelledDrawing.Part, limit: Int?, list: Bool) throws {
        let files = try LabelledDrawing.files(folder, part: part, limit: limit)
        let results = parallelMap(files) { url -> [(Double, Double, String)] in
            guard let l = try? LabelledDrawing(url), l.millimetresPerUnit == LabelledDrawing.statedScale else { return [] }
            let mm = l.millimetresPerUnit
            let codes = l.drawing.texts.compactMap { t in code(t.text).map { (width: $0, at: t.center) } }
            let frame = l.drawing.bounds.insetBy(0.3)
            let doors = DoorDetector().doors(in: l.drawing, millimetresPerUnit: mm).filter { $0.swings && $0.confidence >= Opening.sureness && frame.contains(Point($0.bounds.minX, $0.bounds.minY)) && frame.contains(Point($0.bounds.maxX, $0.bounds.maxY)) }
            // Pair a code with a door only when each is clearly the other's nearest. Guessing pairs would blur the result.
            var out: [(Double, Double, String)] = []
            for c in codes {
                let near = doors.map { ($0, $0.bounds.center.distance(to: c.at) * mm) }.sorted { $0.1 < $1.1 }
                guard let first = near.first, first.1 < 1300, near.count < 2 || near[1].1 > first.1 * 1.6 else { continue }
                let rivals = codes.map { $0.at.distance(to: first.0.bounds.center) * mm }.sorted()
                guard abs(rivals[0] - first.1) < 1e-6, rivals.count < 2 || rivals[1] > first.1 * 1.6 else { continue }
                out.append((c.width, first.0.width * mm, String(format: "%@ %.1f %.1f", l.name, c.at.x, c.at.y)))
            }
            return out
        }.flatMap { $0 }
        let errors = results.map { abs($0.0 - $0.1) }.sorted()
        guard !errors.isEmpty else { return print("No door codes found.") }
        func within(_ v: Double) -> String { String(format: "%.1f%%", 100 * Double(errors.filter { $0 <= v }.count) / Double(errors.count)) }
        print("\(errors.count) doors with a size code beside them (\(part.rawValue))")
        print("median difference \(Int(errors[errors.count / 2].rounded())) mm; within 10 mm \(within(10)), within 25 mm \(within(25)), within 50 mm \(within(50)), within 100 mm \(within(100))")
        let signed = results.map { $0.1 - $0.0 }.sorted()
        print("middle half of the differences: \(Int(signed[signed.count / 4].rounded())) to \(Int(signed[signed.count * 3 / 4].rounded())) mm")
        if list { for r in results where abs(r.0 - r.1) > 50 { print(Int(r.0), Int(r.1), r.2) } }
    }

    static func code(_ s: String) -> Double? {
        // M1021, FM乙1221, FM丙0818, M-0921: the letter M, perhaps a fire class, then two pairs of digits.
        guard s.count <= 12, let r = s.range(of: #"M[^0-9A-Z]{0,2}(\d{2})(\d{2})(?!\d)"#, options: .regularExpression) else { return nil }
        let digits = s[r].filter { $0.isASCII && $0.isNumber }
        guard digits.count == 4, let w = Double(digits.prefix(2)), let h = Double(digits.suffix(2)), (5...30).contains(w), (17...30).contains(h) else { return nil }
        return w * 100
    }
}
