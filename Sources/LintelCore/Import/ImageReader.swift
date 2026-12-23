import CoreGraphics
import Foundation
import ImageIO
import Vision

/// Reads scans and photographs: lines and arcs by tracing, words by Apple's on-device text recognition.
public enum ImageReader {
    public static let extensions = ["png", "jpg", "jpeg", "heic", "tif", "tiff"]

    /// The most pixels that are opened. An A0 sheet at 300 dots to the inch has 140 million.
    static let mostPixels = 250_000_000

    /// One drawing unit is one pixel, up to pictures this large. Beyond it the sheet stays this many units long, whatever size it is traced at,
    /// because saved projects remember the places of doors in these units.
    static let mostUnits = 4200.0
    static func unit(_ width: Int, _ height: Int) -> Double { min(1, mostUnits / Double(max(width, height))) }

    public static func read(_ data: Data) throws -> Drawing {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0 else { throw ImportError.unreadable("This picture is damaged and can't be opened.") }
        // A small file can unpack to billions of pixels, so look at its size before unpacking it.
        if let about = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any], let w = about[kCGImagePropertyPixelWidth] as? Int, let h = about[kCGImagePropertyPixelHeight] as? Int {
            let (all, over) = w.multipliedReportingOverflow(by: h)
            guard !over, all <= mostPixels else { throw ImportError.tooLarge("This picture is \(w.formatted()) by \(h.formatted()) pixels, which is more than Lintel opens. 10,000 pixels across is plenty for a floor plan. Save a smaller copy and open that.") }
        }
        // Phone photos carry their rotation as a note, so ask for the picture the right way up.
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 9000] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { throw ImportError.unreadable("This picture can't be opened.") }
        // A phone notes the lens it used, in the terms of 35 mm film. That helps to undo a photo taken from the side.
        var d = try read(image, focal: PhotoShape.film(source).map { $0 / 36 * Double(max(image.width, image.height)) })
        d.isPhoto = PhotoShape.isPhoto(source) || d.remarks.contains { $0.contains("from the side") }
        // A scanner notes how many dots it took to the inch, and that makes the picture a sheet of known size. Cameras and screens
        // write 72, 96 or 144 whatever they show. A sheet photographed from the side has no one size, and has been straightened.
        if let about = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any], let dpi = about[kCGImagePropertyDPIWidth] as? Double, let up = about[kCGImagePropertyDPIHeight] as? Double,
           abs(dpi - up) < 1, [100, 120, 150, 200, 240, 300, 360, 400, 500, 600, 1200].contains(where: { abs($0 - dpi) < 1 }), !d.remarks.contains(where: { $0.contains("from the side") }),
           let w = about[kCGImagePropertyPixelWidth] as? Int, let h = about[kCGImagePropertyPixelHeight] as? Int {
            let long = Double(max(image.width, image.height)), unit = unit(image.width, image.height)
            d.paperUnit = 25.4 / dpi * Double(max(w, h)) / long / unit
        }
        return d
    }

    public static func image(_ data: Data) -> CGImage? {
        CGImageSourceCreateWithData(data as CFData, nil).flatMap {
            CGImageSourceCreateThumbnailAtIndex($0, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 9000] as CFDictionary)
        }
    }

    /// One drawing unit is one pixel of the picture, or of the reduced one if it was very large, unless `size` says otherwise.
    ///
    /// A picture that is turned or leaning is straightened and read again, and the drawing then carries the straight one.
    static func read(_ original: CGImage, size: CGSize? = nil, words: Bool = true, focal: Double? = nil) throws -> Drawing {
        guard var tracer = RasterTracer(original) else { throw ImportError.empty("This picture is too small to read. Use one at least 1000 pixels wide.") }
        try Stopper.check()
        var traced = tracer.trace(), image = original, turned = 0.0, leaned = 0.0
        // Twice, because the walls of a badly leaning picture are only roughly right the first time.
        for _ in 0..<2 {
            try Stopper.check()
            let k = Double(image.width) / Double(tracer.width)
            guard let s = Straightener(traced.lines.map { Segment($0.a * k, $0.b * k) }, width: Double(image.width), height: Double(image.height), focal: focal), s.isNeeded,
                  let better = s.apply(to: image), let again = RasterTracer(better) else { break }
            image = better; tracer = again; turned += s.turn; leaned = max(leaned, s.lean)
            traced = tracer.trace()
        }
        try Stopper.check()
        // Straightening makes the page a little larger, and a picture is traced at whatever size suits its pen. One unit stays one
        // pixel of the picture that was given, or of the largest that is traced if it was larger still.
        let unit = size.map { $0.width / Double(original.width) } ?? unit(original.width, original.height)
        let k = Double(image.width) / Double(tracer.width) * unit
        func strokes(_ t: RasterTracer.Traced) -> [Stroke] {
            var out: [Stroke] = []
            for l in t.lines { out.append(Stroke(.line(Segment(l.a * k, l.b * k)), sources: [Int32(out.count)])) }
            for a in t.arcs { out.append(Stroke(.arc(Arc(center: a.center * k, radius: a.radius * k, start: a.start, sweep: a.sweep)), sources: [Int32(out.count)])) }
            return out
        }
        let bold = tracer.bolder().map { strokes($0.trace()) } ?? []
        let w = Double(tracer.width) * k, h = Double(tracer.height) * k
        var texts: [TextRun] = [], failed = false
        if words {
            (texts, failed) = text(in: image, width: w, height: h)
            try Stopper.check()
            // Once recognition has failed, looking closer would only mean waiting for it to fail again.
            if !failed { texts = ShortMarks.refine(texts, ink: tracer.ink, width: tracer.width, height: tracer.height, image: image, k: k) }
        }
        var d = Drawing(strokes: strokes(traced), texts: texts, bounds: Box(minX: 0, minY: 0, maxX: w, maxY: h))
        d.isTraced = true
        d.bold = bold
        d.wordsAreMissing = failed
        if size != nil { d.paperUnit = ScaleReader.paperPoint }
        if image !== original { d.picture = image }
        if leaned > 0.02 { d.remarks.append("This picture was taken from the side, and one edge of the sheet is about \(Int((leaned * 100).rounded()))% smaller than the other. It has been straightened, which leaves sizes good to a few per cent. Measure one door on site before you rely on them.") }
        else if abs(turned) > 1 { d.remarks.append(String(format: "This picture was crooked by %.1f degrees and has been straightened.", abs(turned))) }
        return d
    }

    /// Reads words in overlapping tiles, because small lettering is lost when a whole sheet is read at once.
    static func text(in image: CGImage, width: Double, height: Double) -> (words: [TextRun], failed: Bool) {
        let tile = 1100, step = 850
        var out: [TextRun] = []
        let columns = max(1, Int((Double(max(0, image.width - tile)) / Double(step)).rounded(.up)) + 1)
        let rows = max(1, Int((Double(max(0, image.height - tile)) / Double(step)).rounded(.up)) + 1)
        let kx = width / Double(image.width), ky = height / Double(image.height)
        // Every tile is read on its own, so a few can go side by side.
        struct Job: Sendable { var turned: Bool, area: CGRect }
        var jobs: [Job] = []
        for turned in [false, true] { for r in 0..<rows { for c in 0..<columns {
            let area = CGRect(x: c * step, y: r * step, width: min(tile, image.width - c * step), height: min(tile, image.height - r * step))
            if area.width > 20, area.height > 20 { jobs.append(Job(turned: turned, area: area)) }
        } } }
        let list = jobs, stop = Stopper.current, broken = pretendRecognitionFails
        let results = TileThreads.run(list.count) { n -> [TextRun]? in stop?.isStopped == true ? [] : broken ? nil : read(image, list[n].area, turned: list[n].turned, kx: kx, ky: ky, height: height) }
        // Tiles overlap, so the same words can turn up twice, sometimes cut short by the edge. Keep the longer reading.
        for t in results.compactMap({ $0 }).flatMap({ $0 }).sorted(by: { $0.text.count > $1.text.count }) where !out.contains(where: { $0.box.overlap(t.box) > 0.2 || $0.box.insetBy(-0.2 * t.height).contains(t.center) }) { out.append(t) }
        return (out, results.contains { $0 == nil })
    }

    /// For tests: as when the system's text recognition doesn't answer, which it doesn't for some minutes after an update.
    @TaskLocal static var pretendRecognitionFails = false

    /// Nil when the words couldn't be read at all, which is not the same as there being none.
    private static func read(_ image: CGImage, _ area: CGRect, turned: Bool, kx: Double, ky: Double, height: Double) -> [TextRun]? {
        guard let piece = image.cropping(to: area) else { return [] }
        var out: [TextRun] = []
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.minimumTextHeight = 0.008
        // Dimensions up the side of a plan read bottom to top, so read the tile again turned on its side.
        do { try VNImageRequestHandler(cgImage: piece, orientation: turned ? .right : .up).perform([request]) } catch { return nil }
        for o in request.results ?? [] {
            guard let best = o.topCandidates(1).first, best.confidence > 0.3 else { continue }
            var b = o.boundingBox, up = 0.0
            // Lettering that runs up the sheet is often read in the upright tile too, and then only its corners say which way it runs.
            let run = CGVector(dx: (o.topRight.x - o.topLeft.x) * area.width, dy: (o.topRight.y - o.topLeft.y) * area.height)
            if !turned, abs(run.dy) > 1.7 * abs(run.dx) { up = run.dy > 0 ? .pi / 2 : -.pi / 2 }
            if turned {
                guard b.width * area.height > b.height * area.width * 0.8, best.string.count > 1 else { continue }
                b = CGRect(x: 1 - b.maxY, y: b.minX, width: b.height, height: b.width)
            }
            let x0 = (area.minX + b.minX * area.width) * kx, x1 = (area.minX + b.maxX * area.width) * kx
            let y0 = height - (area.minY + (1 - b.minY) * area.height) * ky, y1 = height - (area.minY + (1 - b.maxY) * area.height) * ky
            let box = Box(minX: x0, minY: y0, maxX: x1, maxY: y1)
            out.append(TextRun(best.string, box: box, height: (turned || up != 0 ? box.width : box.height) * 0.72, angle: turned ? .pi / 2 : up))
        }
        return out
    }
}

/// A few threads of its own for reading words, one picture at a time.
///
/// Text recognition starts work on the system's shared worker threads and waits for it. Calling it from many of those
/// same threads at once can use them all up, and then every call waits for a worker that will never be free. Two scans
/// read together did exactly that. Threads that belong to nobody else cannot be used up.
enum TileThreads {
    private static let onePictureAtATime = NSLock()

    static func run<T: Sendable>(_ count: Int, _ work: @escaping @Sendable (Int) -> T) -> [T] {
        guard count > 0 else { return [] }
        onePictureAtATime.lock()
        defer { onePictureAtATime.unlock() }
        let shared = Shared<T>(count), threads = min(4, count), finished = DispatchSemaphore(value: 0)
        for _ in 0..<threads {
            let t = Thread {
                while let n = shared.next() { shared.put(n, autoreleasepool { work(n) }) }
                finished.signal()
            }
            t.stackSize = 4 << 20
            t.qualityOfService = .userInitiated
            t.start()
        }
        for _ in 0..<threads { finished.wait() }
        return shared.all
    }

    private final class Shared<T: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var taken = 0
        private var results: [T?]
        init(_ count: Int) { results = Array(repeating: nil, count: count) }
        func next() -> Int? { lock.withLock { guard taken < results.count else { return nil }; defer { taken += 1 }; return taken } }
        func put(_ n: Int, _ v: T) { lock.withLock { results[n] = v } }
        var all: [T] { lock.withLock { results.compactMap { $0 } } }
    }
}

/// Traces a picture without reading its words, which is most of the time a picture takes.
public enum ImageReaderAccess {
    public static func read(_ image: CGImage) throws -> Drawing { try ImageReader.read(image, words: false) }
    public static func read(_ data: Data) throws -> Drawing {
        guard let i = ImageReader.image(data) else { throw ImportError.unreadable("This picture is damaged and can't be opened.") }
        return try read(i)
    }
}
