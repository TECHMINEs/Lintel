import CoreGraphics
import Foundation
import PDFKit

/// Reads the vector content of a PDF page by running its drawing commands.
///
/// Nothing is rasterised: a door swing in the file arrives here as the curve the plotter wrote.
public enum PDFReader {
    public struct Page: Sendable {
        public var index: Int
        public var label: String
        public var size: CGSize
    }

    public static func pages(of data: Data) throws -> [Page] {
        let doc = try open(data)
        return (0..<doc.pageCount).compactMap { i in
            guard let p = doc.page(at: i) else { return nil }
            let box = p.bounds(for: .cropBox)
            let turned = p.rotation % 180 != 0
            return Page(index: i, label: p.label ?? "\(i + 1)", size: turned ? CGSize(width: box.height, height: box.width) : box.size)
        }
    }

    private static func open(_ data: Data) throws -> PDFDocument {
        guard let doc = PDFDocument(data: data) else { throw ImportError.unreadable("This PDF is damaged and can't be opened.") }
        guard !doc.isLocked else { throw ImportError.locked }
        return doc
    }

    /// Page space to upright display space, with the origin at the bottom left.
    public static func displayTransform(_ page: CGPDFPage) -> Transform {
        let box = page.getBoxRect(.cropBox)
        let toOrigin = Transform.translation(Point(-box.minX, -box.minY))
        switch ((page.rotationAngle % 360) + 360) % 360 {
        case 90: return toOrigin.then(Transform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: box.width))
        case 180: return toOrigin.then(Transform(a: -1, b: 0, c: 0, d: -1, tx: box.width, ty: box.height))
        case 270: return toOrigin.then(Transform(a: 0, b: 1, c: -1, d: 0, tx: box.height, ty: 0))
        default: return toOrigin
        }
    }

    public static func read(_ data: Data, page index: Int = 0) throws -> Drawing {
        let doc = try open(data)
        guard let page = doc.page(at: index), let cg = page.pageRef else {
            throw ImportError.unreadable("This PDF has no page \(index + 1).")
        }
        let display = displayTransform(cg)
        let interpreter = Interpreter(base: display, clip: Self.box(cg.getBoxRect(.cropBox), display))
        interpreter.run(CGPDFContentStreamCreateWithPage(cg))
        let crop = cg.getBoxRect(.cropBox)
        let size = cg.rotationAngle % 180 == 0 ? crop.size : CGSize(width: crop.height, height: crop.width)
        // A scan inside a PDF has a picture and next to no lines of its own.
        if interpreter.pictures > 0, interpreter.marks < 60, let picture = rasterise(cg, size) { return try ImageReader.read(picture, size: size) }
        interpreter.builder.texts = words(on: page, display)
        var drawing = interpreter.builder.finish(bounds: Box(minX: 0, minY: 0, maxX: size.width, maxY: size.height))
        drawing.isPaper = true
        return drawing
    }

    /// The page as a picture, at 300 dots to the inch or as close as memory sensibly allows.
    private static func rasterise(_ page: CGPDFPage, _ size: CGSize) -> CGImage? {
        let k = min(300.0 / 72, 7000 / max(size.width, size.height)), w = Int(size.width * k), h = Int(size.height * k)
        guard w > 0, h > 0, let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        c.setFillColor(gray: 1, alpha: 1)
        c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        c.scaleBy(x: k, y: k)
        let t = displayTransform(page)
        c.concatenate(CGAffineTransform(a: t.a, b: t.b, c: t.c, d: t.d, tx: t.tx, ty: t.ty))
        c.interpolationQuality = .high
        c.drawPDFPage(page)
        return c.makeImage()
    }

    private static func box(_ r: CGRect, _ t: Transform) -> Box {
        Box([Point(r.minX, r.minY), Point(r.maxX, r.minY), Point(r.maxX, r.maxY), Point(r.minX, r.maxY)].map(t.apply))
    }

    // MARK: - Words

    /// Groups PDFKit's characters into runs by where they sit, since plans scatter words in every direction.
    ///
    /// Positions come from one-character selections. `characterBounds(at:)` would be the obvious choice, but it
    /// drifts by one character after every line break and is wrong for text turned on its side.
    private static func words(on page: PDFPage, _ display: Transform) -> [TextRun] {
        guard let string = page.string, !string.isEmpty else { return [] }
        let ns = string as NSString
        var runs: [TextRun] = []
        var text = "", boxes: [Box] = [], angle: Double?

        func flush() {
            defer { text = ""; boxes = []; angle = nil }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            var all = Box.empty
            for b in boxes { all.add(b) }
            let a = angle ?? 0
            // The boxes are as tall as a line of type. Capitals fill about two thirds of that.
            let line = boxes.map { abs(sin(a)) > 0.7 ? $0.width : $0.height }.max() ?? 0
            runs.append(TextRun(trimmed, box: all, height: line * 0.65, angle: a))
        }

        var i = 0, drift = 0
        while i < ns.length {
            let range = ns.rangeOfComposedCharacterSequence(at: i)
            defer { i = range.location + range.length }
            let piece = ns.substring(with: range)
            if piece.unicodeScalars.allSatisfy(CharacterSet.newlines.contains) { flush(); continue }
            if piece.unicodeScalars.allSatisfy(CharacterSet.whitespaces.contains) { text += " "; continue }
            guard var r = page.selection(for: range)?.bounds(for: page), r.width > 0, r.height > 0 else { continue }
            // Words level with something tall can inherit a line box the height of the page. The tight box round the
            // letter itself is right for these, but its index runs behind by an amount that changes from file to file,
            // so it is found by its place along the line.
            if r.height > 7 * r.width || r.width > 7 * r.height || r.height > 60 {
                func fits(_ j: Int) -> CGRect? {
                    guard j >= 0, j < page.numberOfCharacters else { return nil }
                    let t = page.characterBounds(at: j)
                    return t.width > 0 && t.height > 0 && t.height < 0.4 * r.height && abs(t.minX - r.minX) < 0.3 * t.height && t.midY > r.minY && t.midY < r.maxY ? t : nil
                }
                let near = range.location
                if let j = fits(near - drift) != nil ? near - drift : (0..<400).lazy.map({ near - $0 }).first(where: { fits($0) != nil }), let t = fits(j) {
                    drift = near - j
                    let line = t.height / 0.65
                    // The last letter of a line can be given all the space after it too.
                    r = CGRect(x: t.minX, y: t.midY - line / 2, width: min(t.width, t.height * 1.2), height: line)
                }
            }
            let b = box(r, display)
            if let last = boxes.last {
                let step = b.center - last.center
                let turned = angle.map { abs(sin($0)) > 0.7 } ?? (abs(step.y) > abs(step.x))
                let line = turned ? max(b.width, last.width) : max(b.height, last.height)
                let along = turned ? abs(step.y) - (b.height + last.height) / 2 : abs(step.x) - (b.width + last.width) / 2
                let aside = turned ? abs(step.x) : abs(step.y)
                if along > line * 0.75 || along < -line || aside > line * 0.5 { flush() }
                else if angle == nil { angle = turned ? (step.y > 0 ? .pi / 2 : -.pi / 2) : (step.x >= 0 ? 0 : .pi) }
            }
            text += piece
            boxes.append(b)
        }
        flush()
        return runs
    }
}

/// Runs PDF drawing operators and hands lines and curves to a `DrawingBuilder`.
private final class Interpreter {
    struct State {
        var ctm: Transform
        var clip: Box
    }

    enum Piece {
        case line(Point, Point)
        case curve(Point, Point, Point, Point)
    }

    var builder = DrawingBuilder()
    /// Images placed on the page, and lines drawn on it.
    private(set) var pictures = 0
    private(set) var marks = 0
    private var state: State
    private var saved: [State] = []
    private var pieces: [Piece] = []
    private var pathBox = Box.empty
    private var start = Point.zero
    private var current = Point.zero
    private var clipPending = false
    private var depth = 0
    private var layerStack: [Int32?] = []
    private let table: CGPDFOperatorTableRef

    init(base: Transform, clip: Box) {
        state = State(ctm: base, clip: clip)
        table = CGPDFOperatorTableCreate()!
        install()
    }

    deinit { CGPDFOperatorTableRelease(table) }

    func run(_ stream: CGPDFContentStreamRef) {
        let scanner = CGPDFScannerCreate(stream, table, Unmanaged.passUnretained(self).toOpaque())
        CGPDFScannerScan(scanner)
        CGPDFScannerRelease(scanner)
        CGPDFContentStreamRelease(stream)
    }

    private static func me(_ info: UnsafeMutableRawPointer?) -> Interpreter {
        Unmanaged<Interpreter>.fromOpaque(info!).takeUnretainedValue()
    }

    private static func numbers(_ s: CGPDFScannerRef, _ n: Int) -> [Double]? {
        var out = [Double](repeating: 0, count: n)
        for i in stride(from: n - 1, through: 0, by: -1) {
            var v: CGPDFReal = 0
            guard CGPDFScannerPopNumber(s, &v) else { return nil }
            out[i] = Double(v)
        }
        return out
    }

    private var layer: Int32 { layerStack.last(where: { $0 != nil }) as? Int32 ?? 0 }

    // MARK: - Path building

    private func move(_ p: Point) { start = p; current = p }

    private func line(to p: Point) {
        let a = state.ctm.apply(current), b = state.ctm.apply(p)
        pieces.append(.line(a, b))
        pathBox.add(a); pathBox.add(b)
        current = p
    }

    private func curve(_ c1: Point, _ c2: Point, _ p: Point) {
        let q = [current, c1, c2, p].map(state.ctm.apply)
        pieces.append(.curve(q[0], q[1], q[2], q[3]))
        for x in q { pathBox.add(x) }
        current = p
    }

    private func paint(_ visible: Bool) {
        defer {
            if clipPending, !pathBox.isEmpty {
                let c = state.clip
                state.clip = Box(minX: max(c.minX, pathBox.minX), minY: max(c.minY, pathBox.minY),
                                 maxX: min(c.maxX, pathBox.maxX), maxY: min(c.maxY, pathBox.maxY))
            }
            clipPending = false
            pieces.removeAll(keepingCapacity: true)
            pathBox = .empty
        }
        guard visible, !pathBox.isEmpty, !state.clip.isEmpty, pathBox.intersects(state.clip) else { return }
        let id = builder.newSource(), layer = layer
        marks += pieces.count
        for piece in pieces {
            switch piece {
            case .line(let a, let b):
                if Box([a, b]).intersects(state.clip) { builder.line(a, b, layer: layer, source: id) }
            case .curve(let a, let b, let c, let d):
                if Box([a, b, c, d]).intersects(state.clip) { builder.bezier(a, b, c, d, layer: layer, source: id) }
            }
        }
    }

    private func close() {
        if current != start { line(to: start) }
        current = start
    }

    // MARK: - Operators

    private func install() {
        func on(_ op: String, _ f: @escaping CGPDFOperatorCallback) { CGPDFOperatorTableSetCallback(table, op, f) }

        on("q") { _, i in let m = Interpreter.me(i); m.saved.append(m.state) }
        on("Q") { _, i in let m = Interpreter.me(i); if let s = m.saved.popLast() { m.state = s } }
        on("cm") { s, i in
            guard let v = Interpreter.numbers(s, 6) else { return }
            let m = Interpreter.me(i)
            m.state.ctm = Transform(a: v[0], b: v[1], c: v[2], d: v[3], tx: v[4], ty: v[5]).then(m.state.ctm)
        }
        on("m") { s, i in if let v = Interpreter.numbers(s, 2) { Interpreter.me(i).move(Point(v[0], v[1])) } }
        on("l") { s, i in if let v = Interpreter.numbers(s, 2) { Interpreter.me(i).line(to: Point(v[0], v[1])) } }
        on("c") { s, i in
            guard let v = Interpreter.numbers(s, 6) else { return }
            Interpreter.me(i).curve(Point(v[0], v[1]), Point(v[2], v[3]), Point(v[4], v[5]))
        }
        on("v") { s, i in
            guard let v = Interpreter.numbers(s, 4) else { return }
            let m = Interpreter.me(i)
            m.curve(m.current, Point(v[0], v[1]), Point(v[2], v[3]))
        }
        on("y") { s, i in
            guard let v = Interpreter.numbers(s, 4) else { return }
            Interpreter.me(i).curve(Point(v[0], v[1]), Point(v[2], v[3]), Point(v[2], v[3]))
        }
        on("h") { _, i in Interpreter.me(i).close() }
        on("re") { s, i in
            guard let v = Interpreter.numbers(s, 4) else { return }
            let m = Interpreter.me(i)
            m.move(Point(v[0], v[1]))
            m.line(to: Point(v[0] + v[2], v[1]))
            m.line(to: Point(v[0] + v[2], v[1] + v[3]))
            m.line(to: Point(v[0], v[1] + v[3]))
            m.close()
        }
        for op in ["S", "f", "F", "f*", "B", "B*"] { on(op) { _, i in Interpreter.me(i).paint(true) } }
        for op in ["s", "b", "b*"] { on(op) { _, i in let m = Interpreter.me(i); m.close(); m.paint(true) } }
        on("n") { _, i in Interpreter.me(i).paint(false) }
        on("W") { _, i in Interpreter.me(i).clipPending = true }
        on("W*") { _, i in Interpreter.me(i).clipPending = true }
        on("Do") { s, i in Interpreter.me(i).form(s) }
        on("BMC") { _, i in Interpreter.me(i).layerStack.append(nil) }
        on("BDC") { s, i in Interpreter.me(i).beginLayer(s) }
        on("EMC") { _, i in _ = Interpreter.me(i).layerStack.popLast() }
    }

    /// AutoCAD keeps layer names in PDFs as "optional content"; they arrive as `/OC /name BDC`.
    private func beginLayer(_ s: CGPDFScannerRef) {
        var found: Int32?
        var name: UnsafePointer<CChar>?
        if CGPDFScannerPopName(s, &name), let name {
            let stream = CGPDFScannerGetContentStream(s)
            if let object = CGPDFContentStreamGetResource(stream, "Properties", name) {
                var dict: CGPDFDictionaryRef?
                if CGPDFObjectGetValue(object, .dictionary, &dict), let dict {
                    var title: CGPDFStringRef?
                    if CGPDFDictionaryGetString(dict, "Name", &title), let title, let text = CGPDFStringCopyTextString(title) {
                        found = builder.layer(text as String)
                    }
                }
            }
        }
        layerStack.append(found)
    }

    private func form(_ s: CGPDFScannerRef) {
        var name: UnsafePointer<CChar>?
        guard depth < 12, CGPDFScannerPopName(s, &name), let name else { return }
        let parent = CGPDFScannerGetContentStream(s)
        guard let object = CGPDFContentStreamGetResource(parent, "XObject", name) else { return }
        var stream: CGPDFStreamRef?
        guard CGPDFObjectGetValue(object, .stream, &stream), let stream, let dict = CGPDFStreamGetDictionary(stream) else { return }
        var kind: UnsafePointer<CChar>?
        guard CGPDFDictionaryGetName(dict, "Subtype", &kind), String(cString: kind!) == "Form" else {
            if kind.map({ String(cString: $0) == "Image" }) ?? false { pictures += 1 }
            return
        }

        let before = state, savedBefore = saved, layersBefore = layerStack
        saved = []
        var matrix: CGPDFArrayRef?
        if CGPDFDictionaryGetArray(dict, "Matrix", &matrix), let matrix, CGPDFArrayGetCount(matrix) == 6 {
            let v = (0..<6).map { k -> Double in
                var n: CGPDFReal = 0
                CGPDFArrayGetNumber(matrix, k, &n)
                return Double(n)
            }
            state.ctm = Transform(a: v[0], b: v[1], c: v[2], d: v[3], tx: v[4], ty: v[5]).then(state.ctm)
        }
        var resources: CGPDFDictionaryRef?
        _ = CGPDFDictionaryGetDictionary(dict, "Resources", &resources)
        depth += 1
        run(CGPDFContentStreamCreateWithStream(stream, resources ?? dict, parent))
        depth -= 1
        state = before; saved = savedBefore; layerStack = layersBefore
    }
}
