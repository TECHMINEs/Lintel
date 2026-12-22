import Foundation

/// Reads the geometry and words of an SVG file.
public final class SVGReader: NSObject, XMLParserDelegate {
    private var builder = DrawingBuilder()
    private var stack: [(transform: Transform, layer: Int32)] = [(.identity, 0)]
    private var viewBox: Box?
    private var pendingText: (at: Point, size: Double, layer: Int32)?
    private var textBuffer = ""
    /// Called for every drawn element with its id and its attributes. The benchmark reads labels this way.
    private let onElement: ((Int32, [String: String]) -> Void)?
    private var depthOfDefs = 0

    private init(onElement: ((Int32, [String: String]) -> Void)?) {
        self.onElement = onElement
    }

    public static func read(_ data: Data, onElement: ((Int32, [String: String]) -> Void)? = nil) throws -> Drawing {
        let reader = SVGReader(onElement: onElement)
        let parser = XMLParser(data: data)
        parser.delegate = reader
        parser.shouldResolveExternalEntities = false
        guard parser.parse() else {
            throw ImportError.unreadable("This SVG is damaged: \(parser.parserError?.localizedDescription ?? "it could not be read").")
        }
        // SVG's y axis points down; every other part of Lintel has it pointing up.
        let drawing = reader.builder.finish(bounds: reader.viewBox)
        guard !drawing.strokes.isEmpty else { throw ImportError.empty("There are no lines in this SVG.") }
        return drawing
    }

    private var current: Transform { stack[stack.count - 1].transform }

    private func place(_ p: Point) -> Point {
        let q = current.apply(p)
        return Point(q.x, -q.y)
    }

    public func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes at: [String: String]) {
        let tag = name.split(separator: ":").last.map(String.init) ?? name
        var top = stack[stack.count - 1]
        if let t = at["transform"] { top.transform = Self.transform(t).then(top.transform) }
        if tag == "g", let label = at["inkscape:label"] ?? at["id"], !label.isEmpty { top.layer = builder.layer(label) }
        stack.append(top)

        func num(_ k: String) -> Double { at[k].flatMap(Self.number) ?? 0 }
        switch tag {
        case "svg":
            if let v = at["viewBox"].map(Self.numbers), v.count == 4 {
                viewBox = Box(minX: v[0], minY: -(v[1] + v[3]), maxX: v[0] + v[2], maxY: -v[1])
            }
        case "defs", "clipPath", "mask", "symbol", "pattern", "marker":
            depthOfDefs += 1
        default: break
        }
        guard depthOfDefs == 0 else { return }

        let layer = top.layer
        switch tag {
        case "path":
            let id = note(at)
            path(at["d"] ?? "", layer, id)
        case "line":
            builder.line(place(Point(num("x1"), num("y1"))), place(Point(num("x2"), num("y2"))), layer: layer, source: note(at))
        case "polyline", "polygon":
            let v = Self.numbers(at["points"] ?? "")
            var pts = stride(from: 0, to: v.count - 1, by: 2).map { place(Point(v[$0], v[$0 + 1])) }
            if tag == "polygon", let first = pts.first { pts.append(first) }
            let id = note(at)
            for (a, b) in zip(pts, pts.dropFirst()) { builder.line(a, b, layer: layer, source: id) }
        case "rect":
            let x = num("x"), y = num("y"), w = num("width"), h = num("height")
            let c = [Point(x, y), Point(x + w, y), Point(x + w, y + h), Point(x, y + h), Point(x, y)].map(place)
            let id = note(at)
            for (a, b) in zip(c, c.dropFirst()) { builder.line(a, b, layer: layer, source: id) }
        case "circle", "ellipse":
            let c = Point(num("cx"), num("cy"))
            let rx = tag == "circle" ? num("r") : num("rx"), ry = tag == "circle" ? rx : num("ry")
            let id = note(at)
            guard rx > 0, ry > 0 else { break }
            if abs(rx - ry) < 1e-3 * rx, current.keepsCircles {
                builder.arc(Arc(center: place(c), radius: rx * current.meanScale, start: 0, sweep: 2 * .pi), layer: layer, source: id)
            } else {
                builder.curve((0...36).map { i in
                    let t = Double(i) / 36 * 2 * .pi
                    return place(Point(c.x + rx * cos(t), c.y + ry * sin(t)))
                }, layer: layer, source: id)
            }
        case "text":
            pendingText = (Point(num("x"), num("y")), at["font-size"].flatMap(Self.number) ?? 12, layer)
            textBuffer = ""
        default: break
        }
    }

    private func note(_ at: [String: String]) -> Int32 {
        let id = builder.newSource()
        onElement?(id, at)
        return id
    }

    public func parser(_ parser: XMLParser, foundCharacters string: String) {
        if pendingText != nil { textBuffer += string }
    }

    public func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        let tag = name.split(separator: ":").last.map(String.init) ?? name
        if tag == "text", let t = pendingText {
            let words = textBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
            if !words.isEmpty {
                let w = t.size * 0.55 * Double(words.count)
                let corners = [Point(t.at.x, t.at.y), Point(t.at.x + w, t.at.y), Point(t.at.x + w, t.at.y - t.size * 0.8), Point(t.at.x, t.at.y - t.size * 0.8)]
                let dir = place(corners[1]) - place(corners[0])
                builder.texts.append(TextRun(words, box: Box(corners.map(place)), height: t.size * 0.8 * current.meanScale, angle: dir.angle))
            }
            pendingText = nil
        }
        if ["defs", "clipPath", "mask", "symbol", "pattern", "marker"].contains(tag) { depthOfDefs -= 1 }
        stack.removeLast()
    }

    // MARK: - Path data

    private func path(_ d: String, _ layer: Int32, _ id: Int32) {
        var scan = PathScanner(d)
        var cur = Point.zero, start = Point.zero, lastControl: Point?
        var cmd: Character = "M"
        while let c = scan.command(default: cmd) {
            cmd = c
            let rel = c.isLowercase
            func pt() -> Point? {
                guard let x = scan.number(), let y = scan.number() else { return nil }
                return rel ? Point(cur.x + x, cur.y + y) : Point(x, y)
            }
            switch Character(c.lowercased()) {
            case "m":
                guard let p = pt() else { return }
                cur = p; start = p
                cmd = rel ? "l" : "L"
                lastControl = nil
            case "l":
                guard let p = pt() else { return }
                builder.line(place(cur), place(p), layer: layer, source: id)
                cur = p; lastControl = nil
            case "h":
                guard let x = scan.number() else { return }
                let p = Point(rel ? cur.x + x : x, cur.y)
                builder.line(place(cur), place(p), layer: layer, source: id)
                cur = p; lastControl = nil
            case "v":
                guard let y = scan.number() else { return }
                let p = Point(cur.x, rel ? cur.y + y : y)
                builder.line(place(cur), place(p), layer: layer, source: id)
                cur = p; lastControl = nil
            case "c":
                guard let a = pt(), let b = pt(), let p = pt() else { return }
                builder.bezier(place(cur), place(a), place(b), place(p), layer: layer, source: id)
                cur = p; lastControl = b
            case "s":
                guard let b = pt(), let p = pt() else { return }
                let a = lastControl.map { cur + (cur - $0) } ?? cur
                builder.bezier(place(cur), place(a), place(b), place(p), layer: layer, source: id)
                cur = p; lastControl = b
            case "q":
                guard let q = pt(), let p = pt() else { return }
                builder.bezier(place(cur), place(cur + (q - cur) * (2 / 3)), place(p + (q - p) * (2 / 3)), place(p), layer: layer, source: id)
                cur = p; lastControl = nil
            case "a":
                guard let rx = scan.number(), let ry = scan.number(), let rot = scan.number(),
                      let large = scan.flag(), let sweep = scan.flag(), let p = pt() else { return }
                arc(from: cur, to: p, rx: abs(rx), ry: abs(ry), rotation: Angle.radians(rot), large: large, sweep: sweep, layer, id)
                cur = p; lastControl = nil
            case "z":
                builder.line(place(cur), place(start), layer: layer, source: id)
                cur = start; lastControl = nil
                cmd = "M"
            default: return
            }
        }
    }

    /// SVG's endpoint form of an arc, turned into centre form (SVG 1.1, appendix F.6).
    private func arc(from p1: Point, to p2: Point, rx: Double, ry: Double, rotation: Double, large: Bool, sweep: Bool, _ layer: Int32, _ id: Int32) {
        guard rx > 0, ry > 0, p1 != p2 else { return builder.line(place(p1), place(p2), layer: layer, source: id) }
        var rx = rx, ry = ry
        let h = (p1 - p2) * 0.5
        let q = Point(cos(rotation) * h.x + sin(rotation) * h.y, -sin(rotation) * h.x + cos(rotation) * h.y)
        let over = q.x * q.x / (rx * rx) + q.y * q.y / (ry * ry)
        if over > 1 { rx *= over.squareRoot(); ry *= over.squareRoot() }
        let top = rx * rx * ry * ry - rx * rx * q.y * q.y - ry * ry * q.x * q.x
        let bottom = rx * rx * q.y * q.y + ry * ry * q.x * q.x
        let k = (large == sweep ? -1.0 : 1.0) * max(0, top / bottom).squareRoot()
        let c = Point(k * rx * q.y / ry, -k * ry * q.x / rx)
        let m = Point.midpoint(p1, p2)
        let center = Point(cos(rotation) * c.x - sin(rotation) * c.y + m.x, sin(rotation) * c.x + cos(rotation) * c.y + m.y)
        let a0 = atan2((q.y - c.y) / ry, (q.x - c.x) / rx)
        let a1 = atan2((-q.y - c.y) / ry, (-q.x - c.x) / rx)
        var turn = a1 - a0
        if sweep, turn < 0 { turn += 2 * .pi }
        if !sweep, turn > 0 { turn -= 2 * .pi }
        func at(_ t: Double) -> Point {
            let a = a0 + turn * t
            let e = Point(rx * cos(a), ry * sin(a))
            return Point(cos(rotation) * e.x - sin(rotation) * e.y + center.x, sin(rotation) * e.x + cos(rotation) * e.y + center.y)
        }
        if abs(rx - ry) < 5e-3 * rx, current.keepsCircles {
            let c = place(center), r = (rx + ry) / 2 * current.meanScale
            builder.arc(.through(place(p1), place(at(0.5)), place(p2), center: c, radius: r), layer: layer, source: id)
        } else {
            builder.curve((0...24).map { place(at(Double($0) / 24)) }, layer: layer, source: id)
        }
    }

    // MARK: - Small parsers

    static func number(_ s: String) -> Double? {
        Double(s) ?? Double(s.prefix { "0123456789.-+eE".contains($0) })
    }

    static func numbers(_ s: String) -> [Double] {
        var scan = PathScanner(s)
        var out: [Double] = []
        while let n = scan.number() { out.append(n) }
        return out
    }

    static func transform(_ s: String) -> Transform {
        var result = Transform.identity
        for part in s.split(separator: ")") {
            let bits = part.split(separator: "(")
            guard bits.count == 2 else { continue }
            let v = numbers(String(bits[1]))
            let step: Transform
            switch bits[0].trimmingCharacters(in: CharacterSet(charactersIn: " ,\n\t")) {
            case "translate": step = .translation(Point(v.first ?? 0, v.count > 1 ? v[1] : 0))
            case "scale": step = .scale(v.first ?? 1, v.count > 1 ? v[1] : v.first ?? 1)
            case "rotate":
                let r = Transform.rotation(Angle.radians(v.first ?? 0))
                step = v.count == 3
                    ? Transform.translation(Point(-v[1], -v[2])).then(r).then(.translation(Point(v[1], v[2]))) : r
            case "matrix" where v.count == 6: step = Transform(a: v[0], b: v[1], c: v[2], d: v[3], tx: v[4], ty: v[5])
            default: continue
            }
            result = step.then(result)
        }
        return result
    }
}

/// Reads SVG path data byte by byte. Much faster than splitting strings.
struct PathScanner {
    private let bytes: [UInt8]
    private var i = 0

    init(_ s: String) { bytes = Array(s.utf8) }

    private mutating func skip() {
        while i < bytes.count, bytes[i] == 32 || bytes[i] == 44 || (bytes[i] >= 9 && bytes[i] <= 13) { i += 1 }
    }

    /// The next command letter, or `previous` when numbers follow without one.
    mutating func command(default previous: Character) -> Character? {
        skip()
        guard i < bytes.count else { return nil }
        let b = bytes[i]
        if (b >= 65 && b <= 90) || (b >= 97 && b <= 122) {
            i += 1
            return Character(UnicodeScalar(b))
        }
        return previous
    }

    mutating func flag() -> Bool? {
        skip()
        guard i < bytes.count, bytes[i] == 48 || bytes[i] == 49 else { return nil }
        defer { i += 1 }
        return bytes[i] == 49
    }

    mutating func number() -> Double? {
        skip()
        let start = i
        if i < bytes.count, bytes[i] == 43 || bytes[i] == 45 { i += 1 }
        var digits = 0, seenDot = false
        while i < bytes.count {
            if bytes[i] >= 48, bytes[i] <= 57 { digits += 1; i += 1 }
            else if bytes[i] == 46, !seenDot { seenDot = true; i += 1 }
            else { break }
        }
        guard digits > 0 else { i = start; return nil }
        if i < bytes.count, bytes[i] == 101 || bytes[i] == 69 {
            var j = i + 1
            if j < bytes.count, bytes[j] == 43 || bytes[j] == 45 { j += 1 }
            if j < bytes.count, bytes[j] >= 48, bytes[j] <= 57 {
                while j < bytes.count, bytes[j] >= 48, bytes[j] <= 57 { j += 1 }
                i = j
            }
        }
        guard let v = Double(String(decoding: bytes[start..<i], as: UTF8.self)), v.isFinite, abs(v) < 1e12 else { return 0 }
        return v
    }
}
