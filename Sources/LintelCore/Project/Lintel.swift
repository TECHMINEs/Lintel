import Foundation

public enum Lintel {
    /// The same as the VERSION file, which a test makes sure of.
    public static let version = "1.1.0"

    /// How this build tells a door from a curve, in a sentence that can stand by itself.
    public static var scoring: String {
        switch SwingModel.standard.origin {
        case .research: "Doors are scored by a model fitted on the FloorPlanCAD research set, whose labels are for non-commercial use (CC BY-NC 4.0)."
        case .rules: "Doors are scored by hand-written rules. They were not fitted to any drawings, and the published accuracy figures don't apply to them."
        case .own: "Doors are scored by a model fitted with lintel train."
        }
    }
}

/// Names of files made from names people typed.
public enum FileName {
    /// Keeps a file inside its folder and openable everywhere: no slashes, colons, control characters or leading dots, and not too long.
    public static func safe(_ s: String, otherwise: String = "Untitled") -> String {
        let bad = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters).union(.newlines)
        let clean = String(s.unicodeScalars.map { bad.contains($0) ? " " : Character($0) }).split(separator: " ").joined(separator: " ")
        var out = String(clean.drop { $0 == "." || $0 == " " })
        // Finder and most disks allow 255 bytes. This leaves room for an ending and a number.
        while out.utf8.count > 180 { out.removeLast() }
        out = out.trimmingCharacters(in: .whitespaces)
        return out.isEmpty ? otherwise : out
    }
}
