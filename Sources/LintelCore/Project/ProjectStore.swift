import CryptoKit
import Foundation

/// The few things saving needs from a disk. Tests put a failing one in its place.
public protocol FileAccess: Sendable {
    func read(_ u: URL) throws -> Data
    func exists(_ u: URL) -> Bool
    /// Writes and waits until the disk has it.
    func write(_ d: Data, to u: URL) throws
    /// Puts one file in the place of another in a single step, so there is never a moment without either.
    func replace(_ u: URL, with new: URL) throws
    func copy(_ u: URL, to v: URL) throws
    func remove(_ u: URL)
    func makeFolder(_ u: URL) throws
}

public struct Disk: FileAccess {
    public init() {}
    public func read(_ u: URL) throws -> Data { try Data(contentsOf: u) }
    public func exists(_ u: URL) -> Bool { FileManager.default.fileExists(atPath: u.path) }
    public func write(_ d: Data, to u: URL) throws {
        try d.write(to: u)
        let h = try FileHandle(forWritingTo: u)
        defer { try? h.close() }
        try h.synchronize()
    }
    public func replace(_ u: URL, with new: URL) throws {
        guard rename(new.path, u.path) == 0 else { throw CocoaError(.fileWriteUnknown, userInfo: [NSLocalizedDescriptionKey: String(cString: strerror(errno))]) }
    }
    public func copy(_ u: URL, to v: URL) throws { try FileManager.default.copyItem(at: u, to: v) }
    public func remove(_ u: URL) { try? FileManager.default.removeItem(at: u) }
    public func makeFolder(_ u: URL) throws { try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true) }
}

/// Saves and opens projects without ever leaving half a file or losing the one before.
public struct ProjectStore: Sendable {
    /// What a file held when it was last read or written, to notice when something else has changed it.
    public struct Stamp: Hashable, Sendable {
        let sum: String
        init(_ d: Data) { sum = Project.fingerprint(d) }
    }

    public var files: FileAccess
    /// Written into each file, to say who made it.
    public var app: String
    public init(files: FileAccess = Disk(), app: String = "") { self.files = files; self.app = app }

    public func load(_ u: URL) throws -> (project: Project, stamp: Stamp) {
        let d: Data
        do { d = try files.read(u) } catch { throw ProjectError.damaged }
        return (try ProjectFile.decode(d), Stamp(d))
    }

    /// Writes beside the old file, then swaps the two in one step. If anything goes wrong before the swap, the old file is
    /// still there and whole. The version being replaced is kept at `backup`.
    @discardableResult
    public func save(_ p: Project, to u: URL, over stamp: Stamp? = nil, backup: URL? = nil) throws -> Stamp {
        var p = p
        p.saved = .now
        let d = try ProjectFile.encode(p, by: app)
        let part = u.deletingLastPathComponent().appendingPathComponent(".\(u.lastPathComponent).\(UUID().uuidString.prefix(8)).part")
        do {
            try files.makeFolder(u.deletingLastPathComponent())
            if files.exists(u) {
                if let stamp, let now = try? files.read(u), Stamp(now) != stamp { throw ProjectError.changedElsewhere }
                if let backup {
                    // The backup is swapped in the same way, so it is never half written either.
                    let spare = backup.deletingLastPathComponent().appendingPathComponent(".\(backup.lastPathComponent).part")
                    try files.makeFolder(backup.deletingLastPathComponent())
                    files.remove(spare)
                    try files.copy(u, to: spare)
                    try files.replace(backup, with: spare)
                }
            }
            try files.write(d, to: part)
            try files.replace(u, with: part)
        } catch let e as ProjectError { files.remove(part); throw e }
        catch { files.remove(part); throw ProjectError.notSaved(error.localizedDescription) }
        return Stamp(d)
    }
}

/// Lintel's own shelf of projects, one for each drawing, found by what the drawing contains and not by its name.
public struct ProjectLibrary: Sendable {
    public var folder: URL
    public var store: ProjectStore
    public init(folder: URL, store: ProjectStore = ProjectStore()) { self.folder = folder; self.store = store }

    public func place(_ fingerprint: String) -> URL { folder.appendingPathComponent("Projects", isDirectory: true).appendingPathComponent("\(fingerprint).\(ProjectFile.fileExtension)") }
    public func backup(_ fingerprint: String) -> URL { folder.appendingPathComponent("Earlier versions", isDirectory: true).appendingPathComponent("\(fingerprint).\(ProjectFile.fileExtension)") }
    /// Where Lintel 1.0 kept its marks.
    func oldPlace(_ fingerprint: String) -> URL { folder.appendingPathComponent("\(fingerprint.prefix(32)).json") }

    public enum Found: Sendable {
        case nothing
        case project(Project, ProjectStore.Stamp)
        /// Marks from version 1, to be settled against a fresh reading. The old file is left where it is.
        case old([SheetRecord])
        /// Something is there and can't be used. Nothing will be written over it.
        case unusable(ProjectError, earlier: Project?)
    }

    public func find(_ source: Project.Source) -> Found {
        let u = place(source.fingerprint)
        if store.files.exists(u) {
            do { let (p, s) = try store.load(u); return .project(p, s) }
            catch { return .unusable(error as? ProjectError ?? .damaged, earlier: try? store.load(backup(source.fingerprint)).project) }
        }
        let old = oldPlace(source.fingerprint)
        if store.files.exists(old) {
            if let d = try? store.files.read(old), let sheets = try? ProjectFile.decodeOld(d) { return .old(sheets) }
            return .unusable(.damaged, earlier: nil)
        }
        return .nothing
    }

    @discardableResult
    public func save(_ p: Project, over stamp: ProjectStore.Stamp?) throws -> ProjectStore.Stamp {
        var p = p
        p.drawing = nil
        return try store.save(p, to: place(p.source.fingerprint), over: stamp, backup: backup(p.source.fingerprint))
    }

    /// Moves an unusable file out of the way, under a name that says what it is, so that new work can be saved.
    @discardableResult
    public func setAside(_ fingerprint: String) throws -> URL {
        let u = place(fingerprint), stamp = ISO8601DateFormatter().string(from: .now).replacingOccurrences(of: ":", with: "-")
        let aside = folder.appendingPathComponent("Set aside", isDirectory: true).appendingPathComponent("\(fingerprint.prefix(12)) \(stamp).\(ProjectFile.fileExtension)")
        try store.files.makeFolder(aside.deletingLastPathComponent())
        try store.files.replace(aside, with: u)
        return aside
    }
}
