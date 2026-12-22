import Foundation

/// The name printed on a sheet, such as "Ground Floor Plan". PDF page labels are seldom any use: AutoCAD calls every page "Model".
public enum SheetTitle {
    public static func read(_ d: Drawing) -> String? {
        let hits = d.texts.filter { t in
            let s = t.text.uppercased()
            guard s.count >= 8, s.count <= 44, s.contains("PLAN") || s.contains("ELEVATION") || s.contains("SECTION") || s.contains("LAYOUT") else { return false }
            // Titles, not notes or list entries: mostly letters, and no sentence marks.
            return !s.contains(where: { ".:;".contains($0) }) && s.filter(\.isLetter).count * 10 > s.count * 7
        }
        // Lettering heights from some files are nonsense, so compare the size of the words on the page instead.
        // Several of one size are a list of the drawings in the set, and say nothing about this one.
        guard let best = hits.max(by: { size($0) < size($1) }), hits.filter({ size($0) > 0.85 * size(best) }).count < 3 else { return nil }
        return best.text == best.text.uppercased() ? best.text.capitalized : best.text
    }

    private static func size(_ t: TextRun) -> Double { max(t.box.width, t.box.height) / Double(max(1, t.text.count)) }
}
