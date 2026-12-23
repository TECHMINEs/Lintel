import Foundation
import LintelCore

/// Settings that outlast a plan. A test run gets its own, in memory, so it can't touch a person's.
@MainActor
enum Preferences {
    private static var scratch: [String: Any] = [:]
    /// Set before anything else by a test run, to a folder of its own.
    static var testHome: URL?
    static var isTest: Bool { testHome != nil }
    /// What the system is told about files that were opened, where it keeps such a list.
    static var tellSystem: (URL) -> Void = { _ in }
    static var forgetSystemRecents: () -> Void = {}

    static func object(_ key: String) -> Any? { isTest ? scratch[key] : UserDefaults.standard.object(forKey: key) }
    static func set(_ v: Any?, _ key: String) { if isTest { scratch[key] = v } else { UserDefaults.standard.set(v, forKey: key) } }

    static func load<T: Decodable>(_ key: String) -> T? { (object(key) as? Data).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }
    static func store<T: Encodable>(_ v: T, _ key: String) { if let d = try? JSONEncoder().encode(v) { set(d, key) } }

    /// What a new project starts from: the workshop and the firm as last set. The client, prices and decisions belong to a project.
    static var usual: Setup {
        get {
            var s = Setup()
            s.rules = load("rules") ?? s.rules
            s.widthRules = load("widthRules") ?? s.widthRules
            s.locks = load("locks") ?? s.locks
            s.terms = load("terms") ?? s.terms
            s.naming = (object("naming") as? String).flatMap(HandNaming.init) ?? s.naming
            return s.asStart
        }
        set {
            let s = newValue.asStart
            store(s.rules, "rules"); store(s.widthRules, "widthRules"); store(s.locks, "locks"); store(s.terms, "terms"); set(s.naming.rawValue, "naming")
        }
    }

    /// The suppliers this person sends orders to. A project keeps a copy of the one it goes to.
    static var suppliers: [SupplierProfile] {
        get { load("suppliers") ?? [] }
        set { store(newValue, "suppliers") }
    }

    static var recents: [URL] {
        get { ((object("recents") as? [String]) ?? []).map { URL(fileURLWithPath: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) } }
        set { set(newValue.map(\.path), "recents") }
    }

    /// Where projects are kept. A test run has a folder of its own, beside its pictures.
    static let library: ProjectLibrary = {
        let home = testHome ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Lintel", isDirectory: true)
        return ProjectLibrary(folder: home, store: ProjectStore(app: Lintel.version))
    }()
}

extension Setup {
    /// Without anything that belongs to one job.
    var asStart: Setup {
        var s = self
        s.prices = []; s.settled = []; s.supplier = nil
        s.terms.client = ""; s.terms.number = ""; s.terms.revision = ""; s.terms.discount = 0
        return s
    }
}
