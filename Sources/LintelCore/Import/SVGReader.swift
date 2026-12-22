import Foundation

/// Reads the geometry and words of an SVG file.
///
/// The file is taken in whole first, because a symbol can be used before it is defined.
public final class SVGReader {
    /// One element and what is inside it.
    fileprivate final class Node {
        let tag: String
        let at: [String: String]
        var children: [Node] = []
        /// Words directly inside, each with how many children came before it.
        var words: [(after: Int, text: String)] = []
        init(_ tag: String, _ at: [String: String]) { self.tag = tag; self.at = at }
    }

    /// What an element takes from those around it.
    private struct Look {
        var transform = Transform.identity
        var layer: Int32 = 0
        var isHidden = false
        var stroke: String?, fill: String?
        var size = 12.0, anchor = "start"
    }

    private var builder = DrawingBuilder()
    private var viewBox: Box?
    private var byID: [String: Node] = [:]
    /// Rules from <style>, for ".name" and "#name" only, which is all that drawing programs write.
    private var rules: [String: [String: String]] = [:]
    private var look = Look()
    private var budget = Budget()
    private var skipped: [String] = []
    private var skippedMarks = 0
    /// Called for every drawn element with its id and its attributes. The benchmark reads labels this way.
    private let onElement: ((Int32, [String: String]) -> Void)?

    private init(onElement: ((Int32, [String: String]) -> Void)?) { self.onElement = onElement }

    public static func read(_ data: Data, onElement: ((Int32, [String: String]) -> Void)? = nil) throws -> Drawing {
        let tree = Tree(), parser = XMLParser(data: data)
        parser.delegate = tree
        // Nothing outside the file is ever fetched.
        parser.shouldResolveExternalEntities = false
        guard parser.parse(), let root = tree.root else {
            if let e = tree.error { throw e }
            throw ImportError.unreadable("This SVG is damaged: \(parser.parserError?.localizedDescription ?? "it could not be read").")
        }
        guard root.tag == "svg" else { throw ImportError.unreadable("This file isn't an SVG drawing.") }
        let reader = SVGReader(onElement: onElement)
        reader.byID = tree.byID
        for s in tree.styles { reader.learn(s) }
        try reader.walk(root, inUse: 0)
        // SVG's y axis points down; every other part of Lintel has it pointing up.
        var drawing = reader.builder.finish(bounds: reader.viewBox)
        if reader.skippedMarks > 0 {
            let names = reader.skipped
            drawing.remarks.append("\(names.isEmpty ? "Some hidden parts" : names.count == 1 ? "One hidden layer" : "\(names.count) hidden layers") of this file \(names.count == 1 ? "was" : "were") left out\(names.isEmpty ? "" : ": " + names.prefix(5).joined(separator: ", ")).")
        }
        return drawing
    }

    private final class Tree: NSObject, XMLParserDelegate {
        var root: Node?, byID: [String: Node] = [:], styles: [String] = [], error: Error?
        private var open: [Node] = [], count = 0

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes at: [String: String]) {
            count += 1
            guard count <= Budget.most, open.count < 400 else { error = ImportError.tooLarge("This SVG has too many parts to open. Save just the floor plan to a file of its own and open that."); return parser.abortParsing() }
            let n = Node(name.split(separator: ":").last.map(String.init) ?? name, at)
            if let id = at["id"], byID[id] == nil { byID[id] = n }
            if let p = open.last { p.children.append(n) } else if root == nil { root = n }
            open.append(n)
        }
        func parser(_ parser: XMLParser, foundCharacters s: String) {
            guard let n = open.last, ["text", "tspan", "style", "a"].contains(n.tag) else { return }
            if n.words.last?.after == n.children.count { n.words[n.words.count - 1].text += s } else { n.words.append((n.children.count, s)) }
        }
        func parser(_ parser: XMLParser, foundCDATA d: Data) { if let s = String(data: d, encoding: .utf8) { self.parser(parser, foundCharacters: s) } }
        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            if let n = open.popLast(), n.tag == "style" { styles.append(n.words.map(\.text).joined()) }
        }
    }

    private func learn(_ css: String) {
        let plain = css.replacingOccurrences(of: #"/\*[\s\S]*?\*/"#, with: "", options: .regularExpression)
        for part in plain.split(separator: "}") {
            let bits = part.split(separator: "{", maxSplits: 1)
            guard bits.count == 2 else { continue }
            let says = Self.style(String(bits[1]))
            for name in bits[0].split(separator: ",") { rules[name.trimmingCharacters(in: .whitespacesAndNewlines), default: [:]].merge(says) { _, new in new } }
        }
    }

    static func style(_ s: String) -> [String: String] {
        Dictionary(s.split(separator: ";").compactMap { p in
            let kv = p.split(separator: ":", maxSplits: 1)
            return kv.count == 2 ? (kv[0].trimmingCharacters(in: .whitespacesAndNewlines), kv[1].trimmingCharacters(in: .whitespacesAndNewlines)) : nil
        }, uniquingKeysWith: { _, b in b })
    }

    private var current: Transform { look.transform }

    private func place(_ p: Point) -> Point {
        let q = current.apply(p)
        return Point(q.x, -q.y)
    }

    /// `inUse` counts how many symbols deep we are, since one may be drawn inside another.
    private func walk(_ n: Node, inUse: Int, asUsed: Bool = false) throws {
        try budget.spend()
        if budget.spent % 5000 == 0 { try Stopper.check() }
        let at = n.at, before = look
        defer { look = before }

        // An attribute is the weakest, then a rule for the class or the name, then the element's own style.
        var says: [String: String] = [:]
        for c in (at["class"] ?? "").split(separator: " ") { says.merge(rules[".\(c)"] ?? [:]) { _, b in b } }
        if let id = at["id"], let r = rules["#\(id)"] { says.merge(r) { _, b in b } }
        if let own = at["style"] { says.merge(Self.style(own)) { _, b in b } }
        func says_(_ k: String) -> String? { says[k] ?? at[k] }

        if let t = at["transform"] { look.transform = Self.transform(t).then(look.transform) }
        if let v = says_("stroke") { look.stroke = v }
        if let v = says_("fill") { look.fill = v }
        if let v = says_("font-size").flatMap(Self.number), v > 0 { look.size = v }
        if let v = says_("text-anchor") { look.anchor = v }
        if let v = says_("visibility") { look.isHidden = v == "hidden" || v == "collapse" }
        let label = at["inkscape:label"] ?? at["id"]
        if n.tag == "g", let label, !label.isEmpty { look.layer = builder.layer(label) }
        if says_("display") == "none" || says_("opacity").flatMap(Self.number) == 0 {
            skippedMarks += 1
            if n.tag == "g", let label, !label.isEmpty { skipped.append(label) }
            return
        }

        func num(_ k: String) -> Double { at[k].flatMap(Self.number) ?? 0 }
        let layer = look.layer
        // Seen only if it has a line or a filling. Many files leave both unsaid, and those are taken as drawn.
        let isDrawn = !look.isHidden && !(look.stroke == "none" && (look.fill == "none" || n.tag == "line"))
        switch n.tag {
        case "svg":
            if inUse == 0, viewBox == nil, let v = at["viewBox"].map(Self.numbers), v.count == 4, v[2] > 0, v[3] > 0 {
                viewBox = Box(minX: v[0], minY: -(v[1] + v[3]), maxX: v[0] + v[2], maxY: -v[1])
            }
        case "defs", "clipPath", "mask", "pattern", "marker", "style", "title", "desc", "metadata", "script", "foreignObject": return
        case "symbol": guard asUsed else { return }
        case "use":
            guard let name = at["href"] ?? at["xlink:href"], name.hasPrefix("#"), let target = byID[String(name.dropFirst())], inUse < 12 else { return }
            look.transform = Transform.translation(Point(num("x"), num("y"))).then(look.transform)
            return try walk(target, inUse: inUse + 1, asUsed: true)
        case "text": return words(n)
        case "path" where isDrawn:
            let d = at["d"] ?? ""
            try budget.spend(d.utf8.count / 24)
            path(d, layer, note(at))
        case "line" where isDrawn:
            builder.line(place(Point(num("x1"), num("y1"))), place(Point(num("x2"), num("y2"))), layer: layer, source: note(at))
        case "polyline" where isDrawn, "polygon" where isDrawn:
            let v = Self.numbers(at["points"] ?? "")
            try budget.spend(v.count / 2)
            var pts = stride(from: 0, to: v.count - 1, by: 2).map { place(Point(v[$0], v[$0 + 1])) }
            if n.tag == "polygon", let first = pts.first { pts.append(first) }
            let id = note(at)
            for (a, b) in zip(pts, pts.dropFirst()) { builder.line(a, b, layer: layer, source: id) }
        case "rect" where isDrawn:
            let x = num("x"), y = num("y"), w = num("width"), h = num("height")
            let c = [Point(x, y), Point(x + w, y), Point(x + w, y + h), Point(x, y + h), Point(x, y)].map(place)
            let id = note(at)
            for (a, b) in zip(c, c.dropFirst()) { builder.line(a, b, layer: layer, source: id) }
        case "circle" where isDrawn, "ellipse" where isDrawn:
            let c = Point(num("cx"), num("cy"))
            let rx = n.tag == "circle" ? num("r") : num("rx"), ry = n.tag == "circle" ? rx : num("ry")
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
        default:
            if look.isHidden, n.children.isEmpty { skippedMarks += 1 }
        }
        for c in n.children { try walk(c, inUse: inUse) }
    }

    /// Words, and the pieces of a line that are placed on their own.
    private func words(_ n: Node) {
        var cursor = Point.zero, line = "", at = Point.zero, size = look.size, anchor = look.anchor
        func flush() {
            let t = line.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            line = ""
            guard !t.isEmpty, !look.isHidden, look.fill != "none" || look.stroke != nil else { return }
            let w = size * 0.55 * Double(t.count), x = at.x - (anchor == "middle" ? w / 2 : anchor == "end" ? w : 0)
            let corners = [Point(x, at.y), Point(x + w, at.y), Point(x + w, at.y - size * 0.8), Point(x, at.y - size * 0.8)]
            builder.texts.append(TextRun(t, box: Box(corners.map(place)), height: size * 0.8 * current.meanScale, angle: (place(corners[1]) - place(corners[0])).angle))
        }
        func piece(_ n: Node, _ isFirst: Bool) {
            let own = Self.style(n.at["style"] ?? "")
            func num(_ k: String) -> Double? { n.at[k].flatMap(Self.numbers)?.first }
            let hidden = own["display"] == "none" || n.at["display"] == "none"
            guard !hidden else { return }
            if isFirst || num("x") != nil || num("y") != nil || num("dy") != nil {
                flush()
                cursor = Point(num("x") ?? cursor.x, (num("y") ?? cursor.y) + (num("dy") ?? 0))
                at = cursor
                size = (own["font-size"] ?? n.at["font-size"]).flatMap(Self.number) ?? look.size
                anchor = own["text-anchor"] ?? n.at["text-anchor"] ?? look.anchor
            }
            for i in 0...n.children.count {
                line += n.words.filter { $0.after == i }.map(\.text).joined()
                if i < n.children.count { piece(n.children[i], false) }
            }
        }
        piece(n, true)
        flush()
    }

    private func note(_ at: [String: String]) -> Int32 {
        let id = builder.newSource()
        onElement?(id, at)
        return id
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
