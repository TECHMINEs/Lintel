import Foundation

/// A file that Roomwright's page wants to hand to the person: a name and its content. The page is part of the app, and still nothing is taken on trust.
/// Anything that isn't exactly this is dropped.
public struct SavedFile: Equatable, Sendable {
    public let name: String
    public let data: Data
    /// The kinds of file that the planner makes.
    public static let kinds: Set<String> = ["roomwright", "pdf", "xlsx", "dxf", "svg", "png", "glb", "html"]
    static let most = 280_000_000

    public init?(_ body: Any) {
        guard let m = body as? [String: Any], m["do"] as? String == "save", let raw = m["name"] as? String, let text = m["data"] as? String,
              text.utf8.count <= Self.most, let data = Data(base64Encoded: text), !data.isEmpty else { return nil }
        // A name is a name and never a path.
        let kept = raw.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) && !"/:\\".unicodeScalars.contains($0) }
        let clean = String(String.UnicodeScalarView(kept)).trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        guard !clean.isEmpty, clean.count <= 160, Self.kinds.contains((clean as NSString).pathExtension.lowercased()) else { return nil }
        name = clean
        self.data = data
    }
}
