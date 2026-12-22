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
        interpreter.builder.texts = words(on: page, display)
        let crop = cg.getBoxRect(.cropBox)
        let size = cg.rotationAngle % 180 == 0 ? crop.size : CGSize(width: crop.height, height: crop.width)
        return interpreter.builder.finish(bounds: Box(minX: 0, minY: 0, maxX: size.width, maxY: size.height))
    }

    private static func box(_ r: CGRect, _ t: Transform) -> Box {
        Box([Point(r.minX, r.minY), Point(r.maxX, r.minY), Point(r.maxX, r.maxY), Point(r.minX, r.maxY)].map(t.apply))
    }

    // MARK: - Words

    /// Groups PDFKit's characters into runs by where they sit, since plans scatter words in every direction.
    private static func words(on page: PDFPage, _ display: Transform) -> [TextRun] {
        guard let string = page.string, !string.isEmpty else { return [] }
        let ns = string as NSString
        var runs: [TextRun] = []
        var text = "", boxes: [Box] = []

        func flush() {
            defer { text = ""; boxes = [] }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, let first = boxes.first, let last = boxes.last else { return }
            var all = Box.empty
            for b in boxes { all.add(b) }
            var angle = 0.0
            if boxes.count > 1 {
                let d = last.center - first.center
                // Upright text wobbles as letter heights change, so snap to the nearest right angle.
                angle = d.length > 0 ? (d.angle / (.pi / 2)).rounded() * .pi / 2 : 0
                if abs(Angle.wrap(d.angle - angle)) > Angle.radians(12) { angle = d.angle }
            }
            let across = abs(sin(angle)) > 0.7 ? all.width : all.height
            runs.append(TextRun(trimmed, box: all, height: across, angle: angle))
        }

        for i in 0..<ns.length {
            let c = ns.character(at: i)
            guard let scalar = UnicodeScalar(c) else { continue }
            if CharacterSet.newlines.contains(scalar) { flush(); continue }
            if CharacterSet.whitespaces.contains(scalar) { text.append(" "); continue }
            let r = page.characterBounds(at: i)
            guard r.width > 0 || r.height > 0 else { continue }
            let b = box(r, display)
            if let last = boxes.last {
                let size = max(last.width, last.height, b.width, b.height)
                if b.center.distance(to: last.center) > size * (text.hasSuffix(" ") ? 2.4 : 1.7) { flush() }
            }
            text.unicodeScalars.append(scalar)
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
        guard CGPDFDictionaryGetName(dict, "Subtype", &kind), let kind, String(cString: kind) == "Form" else { return }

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
