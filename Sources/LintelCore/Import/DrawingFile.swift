import Foundation

/// Opens any drawing Lintel understands.
public enum DrawingFile {
    public static let extensions = ["pdf", "dxf", "svg", DoorList.fileExtension] + ImageReader.extensions

    public static func read(_ url: URL, page: Int = 0) throws -> Drawing {
        let data: Data
        do { data = try Data(contentsOf: url, options: .mappedIfSafe) }
        catch { throw ImportError.unreadable("\(url.lastPathComponent) can't be read: \(error.localizedDescription)") }
        return try read(data, fileExtension: url.pathExtension, page: page)
    }

    /// `stop` ends the work early when the result is no longer wanted.
    public static func read(_ data: Data, fileExtension: String, page: Int = 0, stop: Stopper? = nil) throws -> Drawing {
        guard extensions.contains(fileExtension.lowercased()) else { throw ImportError.unsupported(fileExtension) }
        guard !data.isEmpty else { throw ImportError.unreadable("This file is empty. It may not have finished copying or downloading.") }
        return try Stopper.$current.withValue(stop) { try open(data, fileExtension, page) }
    }

    private static func open(_ data: Data, _ fileExtension: String, _ page: Int) throws -> Drawing {
        switch fileExtension.lowercased() {
        case "pdf": return try PDFReader.read(data, page: page)
        case "dxf": return try DXFReader.read(data)
        case "svg": return try SVGReader.read(data)
        case DoorList.fileExtension: return try DoorList(String(decoding: data, as: UTF8.self)).drawing()
        case let e where ImageReader.extensions.contains(e): return try ImageReader.read(data)
        default: throw ImportError.unsupported(fileExtension)
        }
    }
}
