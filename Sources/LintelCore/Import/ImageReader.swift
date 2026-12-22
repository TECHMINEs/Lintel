import CoreGraphics
import Foundation
import ImageIO
import Vision

/// Reads scans and photographs: lines and arcs by tracing, words by Apple's on-device text recognition.
public enum ImageReader {
    public static let extensions = ["png", "jpg", "jpeg", "heic", "tif", "tiff"]

    public static func read(_ data: Data) throws -> Drawing {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { throw ImportError.unreadable("This picture is damaged and can't be opened.") }
        // Phone photos carry their rotation as a note, so ask for the picture the right way up.
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 9000] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { throw ImportError.unreadable("This picture can't be opened.") }
        return try read(image)
    }

    public static func image(_ data: Data) -> CGImage? {
        CGImageSourceCreateWithData(data as CFData, nil).flatMap {
            CGImageSourceCreateThumbnailAtIndex($0, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 9000] as CFDictionary)
        }
    }

    /// One drawing unit is one pixel of the traced picture unless `size` says otherwise.
    static func read(_ image: CGImage, size: CGSize? = nil, words: Bool = true) throws -> Drawing {
        guard let tracer = RasterTracer(image) else { throw ImportError.empty("This picture is too small to read. Use one at least 1000 pixels wide.") }
        let k = size.map { $0.width / Double(tracer.width) } ?? 1
        let traced = tracer.trace()
        var strokes: [Stroke] = []
        for l in traced.lines { strokes.append(Stroke(.line(Segment(l.a * k, l.b * k)), sources: [Int32(strokes.count)])) }
        for a in traced.arcs { strokes.append(Stroke(.arc(Arc(center: a.center * k, radius: a.radius * k, start: a.start, sweep: a.sweep)), sources: [Int32(strokes.count)])) }
        guard !strokes.isEmpty else { throw ImportError.empty("No lines were found in this picture.") }
        let w = Double(tracer.width) * k, h = Double(tracer.height) * k
        var d = Drawing(strokes: strokes, texts: words ? text(in: image, width: w, height: h) : [], bounds: Box(minX: 0, minY: 0, maxX: w, maxY: h))
        d.isTraced = true
        d.isPaper = size != nil
        return d
    }

    /// Reads words in overlapping tiles, because small lettering is lost when a whole sheet is read at once.
    static func text(in image: CGImage, width: Double, height: Double) -> [TextRun] {
        let tile = 1100, step = 850
        var out: [TextRun] = []
        let columns = max(1, Int((Double(max(0, image.width - tile)) / Double(step)).rounded(.up)) + 1)
        let rows = max(1, Int((Double(max(0, image.height - tile)) / Double(step)).rounded(.up)) + 1)
        let kx = width / Double(image.width), ky = height / Double(image.height)
        // Every tile is read on its own, so they can go side by side.
        struct Job { var turned: Bool, area: CGRect }
        var jobs: [Job] = []
        for turned in [false, true] { for r in 0..<rows { for c in 0..<columns {
            let area = CGRect(x: c * step, y: r * step, width: min(tile, image.width - c * step), height: min(tile, image.height - r * step))
            if area.width > 20, area.height > 20 { jobs.append(Job(turned: turned, area: area)) }
        } } }
        nonisolated(unsafe) let picture = image
        nonisolated(unsafe) var results = [[TextRun]](repeating: [], count: jobs.count)
        let lock = NSLock(), list = jobs
        DispatchQueue.concurrentPerform(iterations: list.count) { n in
            let found = autoreleasepool { read(picture, list[n].area, turned: list[n].turned, kx: kx, ky: ky, height: height) }
            lock.withLock { results[n] = found }
        }
        // Tiles overlap, so the same words can turn up twice, sometimes cut short by the edge. Keep the longer reading.
        for t in results.flatMap({ $0 }).sorted(by: { $0.text.count > $1.text.count }) where !out.contains(where: { $0.box.overlap(t.box) > 0.2 || $0.box.insetBy(-0.2 * t.height).contains(t.center) }) { out.append(t) }
        return out
    }

    private static func read(_ image: CGImage, _ area: CGRect, turned: Bool, kx: Double, ky: Double, height: Double) -> [TextRun] {
        guard let piece = image.cropping(to: area) else { return [] }
        var out: [TextRun] = []
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.minimumTextHeight = 0.008
        // Dimensions up the side of a plan read bottom to top, so read the tile again turned on its side.
        try? VNImageRequestHandler(cgImage: piece, orientation: turned ? .right : .up).perform([request])
        for o in request.results ?? [] {
            guard let best = o.topCandidates(1).first, best.confidence > 0.3 else { continue }
            var b = o.boundingBox
            if turned {
                guard b.width * area.height > b.height * area.width * 0.8, best.string.count > 1 else { continue }
                b = CGRect(x: 1 - b.maxY, y: b.minX, width: b.height, height: b.width)
            }
            let x0 = (area.minX + b.minX * area.width) * kx, x1 = (area.minX + b.maxX * area.width) * kx
            let y0 = height - (area.minY + (1 - b.minY) * area.height) * ky, y1 = height - (area.minY + (1 - b.maxY) * area.height) * ky
            let box = Box(minX: x0, minY: y0, maxX: x1, maxY: y1)
            out.append(TextRun(best.string, box: box, height: (turned ? box.width : box.height) * 0.72, angle: turned ? .pi / 2 : 0))
        }
        return out
    }
}

/// Lets the benchmark trace a picture it has just drawn, without reading words.
public enum ImageReaderAccess {
    public static func read(_ image: CGImage) throws -> Drawing { try ImageReader.read(image, words: false) }
}
