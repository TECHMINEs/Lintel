import Foundation

/// The projects on an iPad or iPhone: one file each in one folder, which the Files app shows as well. What is deleted lies in a second folder until it is
/// brought back or thirty days have passed.
public struct Library: Sendable {
    public struct Entry: Equatable, Sendable { public let name: String; public let at: Date; public let size: Int }
    let folder: URL, bin: URL
    public init(folder: URL, bin: URL) { self.folder = folder; self.bin = bin }
    private var files: FileManager { .default }

    /// A name is a name and never a path, and it always ends in .storey.
    public static func clean(_ raw: String) -> String? {
        let kept = raw.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) && !"/:\\".unicodeScalars.contains($0) }
        let name = String(String.UnicodeScalarView(kept)).trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        guard name.lowercased().hasSuffix(".storey"), name.count > 7, name.utf8.count <= 200 else { return nil }
        return name
    }
    private func there(_ name: String, in place: URL? = nil) -> Bool { files.fileExists(atPath: (place ?? folder).appendingPathComponent(name).path) }
    /// The first name that is free: Villa, Villa 2, Villa 3. Its own old name counts as free.
    private func free(_ name: String, own: String? = nil) -> String {
        let base = (name as NSString).deletingPathExtension
        var try1 = name, n = 2
        while try1.lowercased() != own?.lowercased() && there(try1) { try1 = "\(base) \(n).storey"; n += 1 }
        return try1
    }
    /// Writes a project and says under which name. It follows the project's own name, but never takes the place of another one.
    public func put(_ text: String, name raw: String, at old: String?) throws -> String {
        guard let want = Self.clean(raw) else { throw CocoaError(.fileWriteInvalidFileName) }
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let own = old.flatMap(Self.clean).flatMap { there($0) ? $0 : nil }
        let name = own.map { free(want, own: $0) } ?? free(want)
        // An iPad tells capitals from small letters in names and a Mac doesn't. Renaming first is right on both.
        if let own, own != name, own.lowercased() == name.lowercased() { _ = rename(folder.appendingPathComponent(own).path, folder.appendingPathComponent(name).path) }
        try Data(text.utf8).write(to: folder.appendingPathComponent(name), options: .atomic)
        // The new file is there before the old one goes.
        if let own, own.lowercased() != name.lowercased() { try? files.removeItem(at: folder.appendingPathComponent(own)) }
        return name
    }
    public func list() -> [Entry] {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]
        let all = (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)) ?? []
        return all.compactMap { u in
            guard Self.clean(u.lastPathComponent) == u.lastPathComponent, let v = try? u.resourceValues(forKeys: keys), v.isRegularFile == true else { return nil }
            return Entry(name: u.lastPathComponent, at: v.contentModificationDate ?? .distantPast, size: v.fileSize ?? 0)
        }
    }
    public func file(_ raw: String) -> URL? { Self.clean(raw).flatMap { there($0) ? folder.appendingPathComponent($0) : nil } }
    public func take(_ raw: String) -> String? { file(raw).flatMap { try? String(contentsOf: $0, encoding: .utf8) } }
    public func drop(_ raw: String) {
        guard let from = file(raw) else { return }
        try? files.createDirectory(at: bin, withIntermediateDirectories: true)
        let to = bin.appendingPathComponent(from.lastPathComponent)
        try? files.removeItem(at: to)
        try? files.moveItem(at: from, to: to)
        try? files.setAttributes([.modificationDate: Date()], ofItemAtPath: to.path)
    }
    public func back(_ raw: String) {
        guard let name = Self.clean(raw), there(name, in: bin) else { return }
        try? files.moveItem(at: bin.appendingPathComponent(name), to: folder.appendingPathComponent(free(name)))
    }
    public func sweep(before: Date = Date(timeIntervalSinceNow: -30 * 86400)) {
        for u in (try? files.contentsOfDirectory(at: bin, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
            if let d = try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, d < before { try? files.removeItem(at: u) }
        }
    }
}
