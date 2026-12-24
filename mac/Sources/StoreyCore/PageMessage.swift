import Foundation

/// What Storey's page may ask of the app around it. The page is part of the app, and still nothing is taken on trust: whatever isn't exactly one of these is dropped.
public enum PageMessage: Equatable, Sendable {
    /// The person wants to open a project.
    case open
    /// A file for the person.
    case save(SavedFile)

    public init?(_ body: Any) {
        guard let m = body as? [String: Any] else { return nil }
        switch m["do"] as? String {
        case "open": self = .open
        case "save":
            guard let f = SavedFile(m) else { return nil }
            self = .save(f)
        default: return nil
        }
    }
}

/// A file that the page wants to hand over: a name and its content.
public struct SavedFile: Equatable, Sendable {
    public let name: String
    public let data: Data
    /// The number of the project that this file is, so that saving it again can go into the same place. A drawing or a picture has none.
    public let project: Int?
    /// Whether to ask for a new place even so.
    public let anew: Bool
    /// The kinds of file that the planner makes.
    public static let kinds: Set<String> = ["storey", "pdf", "xlsx", "dxf", "svg", "png", "glb", "html"]
    static let most = 280_000_000

    init?(_ m: [String: Any]) {
        guard let raw = m["name"] as? String, let text = m["data"] as? String, text.utf8.count <= Self.most, let data = Data(base64Encoded: text), !data.isEmpty else { return nil }
        // A name is a name and never a path.
        let kept = raw.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) && !"/:\\".unicodeScalars.contains($0) }
        let clean = String(String.UnicodeScalarView(kept)).trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        let kind = (clean as NSString).pathExtension.lowercased()
        guard !clean.isEmpty, clean.count <= 160, Self.kinds.contains(kind) else { return nil }
        name = clean
        self.data = data
        // Only a project is ever written over without a question.
        project = kind == "storey" ? m["project"] as? Int : nil
        anew = m["anew"] as? Bool ?? false
    }
}
