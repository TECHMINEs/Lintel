import CoreGraphics
import LintelCore
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// The plans kept on this device, in Lintel's folder in the Files app.
///
/// A drawing is copied in once. The work done on it is saved apart from it and found again by the drawing's contents, so renaming a
/// file or bringing the same one in twice loses nothing.
@MainActor @Observable
final class PlanShelf {
    /// What was true of a plan when it was last put away.
    struct Note: Codable, Hashable { var opened: Date, doors: Int, toSettle: Int, isFinal: Bool }
    struct Item: Identifiable, Hashable {
        var url: URL
        var note: Note?
        var id: String { url.lastPathComponent }
        var name: String { url.deletingPathExtension().lastPathComponent }
    }

    private(set) var items: [Item] = []
    /// Grows when a picture of a plan has been made, so that lists show it.
    private(set) var pictures = 0
    let folder: URL
    private let thumbs: URL
    private var notes: [String: Note]
    private var book: URL { folder.deletingLastPathComponent().appendingPathComponent(".shelf.json") }

    static let kinds: [UTType] = [.pdf, .svg, .png, .jpeg, .heic, .tiff, .plainText, .commaSeparatedText, .tabSeparatedText, UTType(filenameExtension: "dxf") ?? .data, UTType(filenameExtension: ProjectFile.fileExtension) ?? .data]

    init() {
        let f = FileManager.default, home = Preferences.testHome ?? f.urls(for: .documentDirectory, in: .userDomainMask)[0]
        folder = home.appendingPathComponent("Plans", isDirectory: true)
        thumbs = (Preferences.testHome ?? f.urls(for: .cachesDirectory, in: .userDomainMask)[0]).appendingPathComponent("Pictures of plans", isDirectory: true)
        try? f.createDirectory(at: folder, withIntermediateDirectories: true)
        try? f.createDirectory(at: thumbs, withIntermediateDirectories: true)
        notes = [:]
        notes = (try? JSONDecoder().decode([String: Note].self, from: Data(contentsOf: book))) ?? [:]
        refresh()
    }

    func refresh() {
        let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey], options: .skipsHiddenFiles)) ?? []
        func date(_ u: URL) -> Date { notes[u.lastPathComponent]?.opened ?? (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast }
        items = all.filter { Self.canOpen($0) }.sorted { date($0) > date($1) }.map { Item(url: $0, note: notes[$0.lastPathComponent]) }
    }

    static func canOpen(_ u: URL) -> Bool { let e = u.pathExtension.lowercased(); return DrawingFile.extensions.contains(e) || e == ProjectFile.fileExtension }

    // MARK: - Bringing plans in

    /// Copies a file in from wherever it is. The one that was chosen is only read.
    func take(_ u: URL) throws -> URL {
        if u.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL { return u }
        let mayRead = u.startAccessingSecurityScopedResource()
        defer { if mayRead { u.stopAccessingSecurityScopedResource() } }
        guard Self.canOpen(u) else { throw ImportError.unsupported(u.pathExtension) }
        // A file in iCloud may have to be fetched first, and another app may be writing it.
        var trouble: NSError?, read: Result<Data, Error>?
        NSFileCoordinator().coordinate(readingItemAt: u, options: [], error: &trouble) { at in read = Result { try Data(contentsOf: at) } }
        if let trouble { throw trouble }
        guard let data = try read?.get() else { throw ImportError.unreadable("\(u.lastPathComponent) couldn't be read.") }
        return try take(data, named: u.lastPathComponent)
    }

    func take(_ data: Data, named name: String) throws -> URL {
        guard Self.canOpen(URL(fileURLWithPath: name)) else { throw ImportError.unsupported((name as NSString).pathExtension) }
        guard !data.isEmpty else { throw ImportError.empty("\(name) is empty.") }
        // The same drawing again is the same plan.
        for i in items where i.url.pathExtension.lowercased() == (name as NSString).pathExtension.lowercased() {
            if (try? i.url.resourceValues(forKeys: [.fileSizeKey]).fileSize) == data.count, (try? Data(contentsOf: i.url)) == data { return i.url }
        }
        let base = FileName.safe((name as NSString).deletingPathExtension), ext = (name as NSString).pathExtension.lowercased()
        var u = folder.appendingPathComponent("\(base).\(ext)"), n = 1
        while FileManager.default.fileExists(atPath: u.path) { n += 1; u = folder.appendingPathComponent("\(base) \(n).\(ext)") }
        try data.write(to: u, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        refresh()
        return u
    }

    func takeSample() throws -> URL {
        guard let u = Bundle.main.url(forResource: "Sample flat", withExtension: "pdf") else { throw ImportError.unreadable("The sample is missing from this copy of the app.") }
        return try take(Data(contentsOf: u), named: "Sample flat.pdf")
    }

    /// Removes the drawing. The work on it stays in Lintel's library, so bringing the same drawing back brings the work back.
    func remove(_ i: Item) {
        try? FileManager.default.removeItem(at: i.url)
        notes[i.id] = nil; keep()
        try? FileManager.default.removeItem(at: picture(i.id))
        refresh()
    }

    // MARK: - What is known of each

    func note(_ p: ProjectModel) {
        guard let u = p.url, u.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL, p.sheet?.state == .ready else { return }
        let t = p.takeoff
        notes[u.lastPathComponent] = Note(opened: .now, doors: t.quantity, toSettle: t.blocking(.order).count, isFinal: t.isFinal(.order))
        keep()
        // The drawing itself never changes, so its picture is made once.
        if let r = p.sheet?.renderer, let d = p.sheet?.drawing, !FileManager.default.fileExists(atPath: picture(u.lastPathComponent).path) { draw(r, d.bounds, u.lastPathComponent) }
        refresh()
    }
    private func keep() { if let d = try? JSONEncoder().encode(notes) { try? d.write(to: book, options: .atomic) } }

    private func picture(_ name: String) -> URL { thumbs.appendingPathComponent("\(name).png") }
    func picture(of i: Item) -> UIImage? { _ = pictures; return UIImage(contentsOfFile: picture(i.id).path) }

    private func draw(_ r: PlanRenderer, _ b: Box, _ name: String) {
        let to = picture(name)
        Task.detached(priority: .utility) {
            let side = 300.0, k = side / max(b.width, b.height, 1e-9), w = max(1, Int(b.width * k)), h = max(1, Int(b.height * k))
            guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
            c.setFillColor(gray: 1, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
            c.scaleBy(x: k, y: k); c.translateBy(x: -b.minX, y: -b.minY)
            r.draw(in: c, hairline: 1 / k)
            guard let i = c.makeImage(), let png = UIImage(cgImage: i).pngData() else { return }
            try? png.write(to: to, options: .atomic)
            await MainActor.run { self.pictures += 1 }
        }
    }
}
