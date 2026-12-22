import Foundation

/// Opens any drawing Lintel understands.
public enum DrawingFile {
    public static let extensions = ["pdf", "dxf", "svg"] + ImageReader.extensions

    public static func read(_ url: URL, page: Int = 0) throws -> Drawing {
        let data: Data
        do { data = try Data(contentsOf: url, options: .mappedIfSafe) }
        catch { throw ImportError.unreadable("\(url.lastPathComponent) can't be read: \(error.localizedDescription)") }
        return try read(data, fileExtension: url.pathExtension, page: page)
    }

    public static func read(_ data: Data, fileExtension: String, page: Int = 0) throws -> Drawing {
        switch fileExtension.lowercased() {
        case "pdf": return try PDFReader.read(data, page: page)
        case "dxf": return try DXFReader.read(data)
        case "svg": return try SVGReader.read(data)
        case let e where ImageReader.extensions.contains(e): return try ImageReader.read(data)
        default: throw ImportError.unsupported(fileExtension)
        }
    }
}
