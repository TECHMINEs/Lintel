import Foundation

/// Reads ASCII DXF, the open exchange format every CAD program can save.
///
/// Handles nested blocks, mirrored inserts, bulged polylines and AutoCAD's flipped "extrusion" coordinates,
/// because doors are nearly always blocks and half of them are mirrored.
public struct DXFReader {
    private struct Tag { var code: Int; var value: Substring }

    /// One entity: its type and its group codes in file order.
    private struct Entity {
        var type: String
        var tags: [Tag]
        var vertices: [Entity] = []

        func string(_ code: Int) -> String? { tags.first { $0.code == code }.map { String($0.value) } }
        func number(_ code: Int) -> Double? { tags.first { $0.code == code }.flatMap { DXFReader.finite($0.value) } }
        func int(_ code: Int) -> Int { Int(max(-1e9, min(1e9, number(code) ?? 0))) }
        func point(_ x: Int = 10) -> Point { Point(number(x) ?? 0, number(x + 10) ?? 0) }
        /// Entities drawn on a mirrored plane have an extrusion of -1, which flips x.
        var flipped: Bool { (number(230) ?? 1) < 0 }
        var layer: String { string(8) ?? "0" }
        var isPaperSpace: Bool { int(67) == 1 }
    }

    private struct Block { var base: Point; var entities: [Entity] }

    /// Damaged files hold "nan", "inf" and 1e308. None of them is a place on a drawing.
    static func finite(_ s: Substring) -> Double? {
        guard let v = Double(s), v.isFinite, abs(v) < 1e12 else { return nil }
        return v
    }

    private var builder = DrawingBuilder()
    private var blocks: [String: Block] = [:]
    private var hiddenLayers: Set<String> = []
    /// Marks left out because their layer is off or frozen, by layer.
    private var skipped: [String: Int] = [:]
    private var budget = Budget()
    private var units: Double?

    public static func read(_ data: Data) throws -> Drawing {
        if data.starts(with: Array("AutoCAD Binary DXF".utf8)) {
            throw ImportError.unreadable("This is a binary DXF. Save it again as an ASCII DXF, which is AutoCAD's default.")
        }
        var reader = DXFReader()
        return try reader.parse(String(decoding: data, as: UTF8.self))
    }

    private mutating func parse(_ text: String) throws -> Drawing {
        var tags: [Tag] = []
        var code: Int?
        text.enumerateLinesFast { line in
            if let c = code {
                tags.append(Tag(code: c, value: c == 1 || c == 3 ? line : line.trimmed))
                code = nil
            } else {
                code = Int(line.trimmed)
            }
        }
        guard tags.contains(where: { $0.code == 0 && $0.value == "SECTION" }) else {
            throw ImportError.unreadable("This file isn't a DXF drawing.")
        }

        var i = 0
        var model: [Entity] = []
        while i < tags.count {
            guard tags[i].code == 0, tags[i].value == "SECTION", i + 1 < tags.count else { i += 1; continue }
            let name = tags[i + 1].value
            var end = i + 2
            while end < tags.count, !(tags[end].code == 0 && tags[end].value == "ENDSEC") { end += 1 }
            let body = tags[(i + 2)..<end]
            switch name {
            case "HEADER": readHeader(body)
            case "TABLES": readLayers(body)
            case "BLOCKS": readBlocks(Self.entities(body))
            case "ENTITIES": model = Self.entities(body)
            default: break
            }
            i = end + 1
        }

        for (n, e) in model.enumerated() where !e.isPaperSpace {
            if n % 5000 == 0 { try Stopper.check() }
            try draw(e, .identity, inheritedLayer: nil, depth: 0, source: nil)
        }
        var drawing = builder.finish(millimetresPerUnit: units)
        if !skipped.isEmpty {
            let names = skipped.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key)
            drawing.remarks.append("\(names.count == 1 ? "One layer is" : "\(names.count) layers are") switched off in this file and \(names.count == 1 ? "was" : "were") left out: \(names.prefix(5).joined(separator: ", "))\(names.count > 5 ? " and \(names.count - 5) more" : "").")
        }
        let onPaper = model.filter(\.isPaperSpace).count
        if drawing.strokes.isEmpty, onPaper > 0 { drawing.remarks.append("Everything in this file is on a layout sheet and nothing is in model space. In CAD, copy the plan to model space and save it again.") }
        return drawing
    }

    private mutating func readHeader(_ tags: ArraySlice<Tag>) {
        var variable: Substring = ""
        for t in tags {
            if t.code == 9 { variable = t.value }
            else if variable == "$INSUNITS", t.code == 70, let v = Int(t.value) {
                units = [1: 25.4, 2: 304.8, 4: 1, 5: 10, 6: 1000, 14: 100][v]
            }
        }
    }

    private mutating func readLayers(_ tags: ArraySlice<Tag>) {
        for e in Self.entities(tags) where e.type == "LAYER" {
            // Negative colour means switched off, flag 1 means frozen.
            if e.int(62) < 0 || e.int(70) & 1 == 1, let name = e.string(2) { hiddenLayers.insert(name) }
        }
    }

    private mutating func readBlocks(_ entities: [Entity]) {
        var name = "", base = Point.zero, body: [Entity] = []
        for e in entities {
            switch e.type {
            case "BLOCK": name = e.string(2) ?? ""; base = e.point(); body = []
            case "ENDBLK": blocks[name] = Block(base: base, entities: body)
            default: body.append(e)
            }
        }
    }

    private static func entities(_ tags: ArraySlice<Tag>) -> [Entity] {
        var out: [Entity] = []
        var current: Entity?
        var polyline: Entity?
        func isParent(_ t: Substring) -> Bool { t == "POLYLINE" }
        func close() {
            guard let e = current else { return }
            current = nil
            if e.type == "POLYLINE" { polyline = e; return }
            if polyline != nil {
                if e.type == "VERTEX" { polyline!.vertices.append(e); return }
                out.append(polyline!)
                polyline = nil
                if e.type == "SEQEND" { return }
            }
            out.append(e)
        }
        for t in tags {
            if t.code == 0 {
                close()
                current = Entity(type: String(t.value), tags: [])
            } else {
                current?.tags.append(t)
            }
        }
        close()
        if let p = polyline { out.append(p) }
        return out
    }

    // MARK: - Drawing entities

    private mutating func draw(_ e: Entity, _ outer: Transform, inheritedLayer: String?, depth: Int, source: Int32?) throws {
        // Things on layer 0 inside a block take the layer of the insert.
        let layerName = e.layer == "0" ? inheritedLayer ?? "0" : e.layer
        guard e.int(60) != 1, depth < 12 else { return }
        guard !hiddenLayers.contains(layerName) else { skipped[layerName, default: 0] += 1; return }
        try budget.spend()
        let layer = builder.layer(layerName)
        let id = builder.newSource()
        let t = e.flipped ? Transform.scale(-1, 1).then(outer) : outer

        switch e.type {
        case "LINE":
            // LINE is always in world coordinates, whatever its extrusion says.
            builder.line(outer.apply(e.point()), outer.apply(e.point(11)), layer: layer, source: id)
        case "ARC", "CIRCLE":
            let c = e.point(), r = e.number(40) ?? 0
            let a0 = e.type == "ARC" ? Angle.radians(e.number(50) ?? 0) : 0
            var sweep = e.type == "ARC" ? Angle.radians(e.number(51) ?? 0) - a0 : 2 * .pi
            while sweep <= 0 { sweep += 2 * .pi }
            drawArc(Arc(center: c, radius: r, start: a0, sweep: sweep), t, layer, id)
        case "ELLIPSE":
            let c = e.point(), major = e.point(11), ratio = e.number(40) ?? 1
            let from = e.number(41) ?? 0
            var to = e.number(42) ?? 2 * .pi
            if to <= from { to += 2 * .pi }
            let minor = major.perpendicular * ratio
            let pts = (0...32).map { i -> Point in
                let a = from + (to - from) * Double(i) / 32
                return outer.apply(c + major * cos(a) + minor * sin(a))
            }
            for (a, b) in zip(pts, pts.dropFirst()) { builder.line(a, b, layer: layer, source: id) }
        case "LWPOLYLINE":
            var pts: [(Point, Double)] = []
            try budget.spend(e.tags.count / 4)
            for tag in e.tags {
                guard let v = Self.finite(tag.value) else { continue }
                if tag.code == 10 { pts.append((Point(v, 0), 0)) }
                else if tag.code == 20, !pts.isEmpty { pts[pts.count - 1].0.y = v }
                else if tag.code == 42, !pts.isEmpty { pts[pts.count - 1].1 = v }
            }
            polyline(pts, closed: e.int(70) & 1 == 1, t, layer, id)
        case "POLYLINE":
            // Flags 16 and 64 are meshes, not outlines.
            guard e.int(70) & 80 == 0 else { return }
            polyline(e.vertices.map { ($0.point(), $0.number(42) ?? 0) }, closed: e.int(70) & 1 == 1, t, layer, id)
        case "SPLINE":
            var fit: [Point] = [], control: [Point] = []
            for tag in e.tags {
                guard let v = Self.finite(tag.value) else { continue }
                switch tag.code {
                case 10: control.append(Point(v, 0))
                case 20 where !control.isEmpty: control[control.count - 1].y = v
                case 11: fit.append(Point(v, 0))
                case 21 where !fit.isEmpty: fit[fit.count - 1].y = v
                default: break
                }
            }
            builder.curve((fit.isEmpty ? control : fit).map(outer.apply), layer: layer, source: id)
        case "SOLID", "TRACE":
            let c = [e.point(), e.point(11), e.point(13), e.point(12), e.point()].map(t.apply)
            for (a, b) in zip(c, c.dropFirst()) { builder.line(a, b, layer: layer, source: id) }
        case "TEXT", "ATTRIB":
            guard e.int(70) & 1 == 0 || e.type == "TEXT" else { return }
            words(e.string(1) ?? "", at: e.point(), height: e.number(40) ?? 1, angle: Angle.radians(e.number(50) ?? 0), width: nil, anchor: 7, t)
        case "MTEXT":
            let raw = e.tags.filter { $0.code == 3 }.map { String($0.value) }.joined() + (e.string(1) ?? "")
            let dir = e.number(11) != nil ? e.point(11).angle : Angle.radians(e.number(50) ?? 0)
            words(Self.plain(raw), at: e.point(), height: e.number(40) ?? 1, angle: dir, width: nil, anchor: e.int(71), outer)
        case "INSERT", "DIMENSION":
            guard let block = blocks[e.string(2) ?? ""] else { return }
            if e.type == "DIMENSION" {
                for child in block.entities { try draw(child, outer, inheritedLayer: layerName, depth: depth + 1, source: id) }
                return
            }
            let sx = e.number(41) ?? 1, sy = e.number(42) ?? 1
            let columns = max(1, e.int(70)), rows = max(1, e.int(71))
            guard columns * rows <= 10_000 else { return }
            for r in 0..<rows {
                for c in 0..<columns {
                    let shift = Point(Double(c) * (e.number(44) ?? 0), Double(r) * (e.number(45) ?? 0))
                    let place = Transform.translation(block.base * -1)
                        .then(.scale(sx, sy)).then(.translation(shift))
                        .then(.rotation(Angle.radians(e.number(50) ?? 0)))
                        .then(.translation(e.point())).then(t)
                    for child in block.entities where child.type != "ATTDEF" {
                        try draw(child, place, inheritedLayer: layerName, depth: depth + 1, source: id)
                    }
                }
            }
        default: break
        }
    }

    private mutating func drawArc(_ a: Arc, _ t: Transform, _ layer: Int32, _ id: Int32) {
        guard a.radius > 0 else { return }
        if t.keepsCircles {
            let c = t.apply(a.center), r = a.radius * t.meanScale
            if abs(a.sweep) >= 2 * .pi - 1e-9 {
                builder.arc(Arc(center: c, radius: r, start: 0, sweep: 2 * .pi), layer: layer, source: id)
            } else {
                builder.arc(.through(t.apply(a.startPoint), t.apply(a.point(at: 0.5)), t.apply(a.endPoint), center: c, radius: r), layer: layer, source: id)
            }
        } else {
            builder.curve((0...32).map { t.apply(a.point(at: Double($0) / 32)) }, layer: layer, source: id)
        }
    }

    private mutating func polyline(_ pts: [(Point, Double)], closed: Bool, _ t: Transform, _ layer: Int32, _ id: Int32) {
        guard pts.count > 1 else { return }
        for i in 0..<(closed ? pts.count : pts.count - 1) {
            let (a, bulge) = pts[i], b = pts[(i + 1) % pts.count].0
            guard abs(bulge) > 1e-9, a != b else {
                builder.line(t.apply(a), t.apply(b), layer: layer, source: id)
                continue
            }
            // Bulge is the tangent of a quarter of the angle the arc covers.
            let sweep = 4 * atan(bulge)
            let chord = b - a
            let r = chord.length / (2 * abs(sin(sweep / 2)))
            let c = Point.midpoint(a, b) + chord.perpendicular * ((1 - bulge * bulge) / (4 * bulge))
            drawArc(Arc(center: c, radius: r, start: (a - c).angle, sweep: sweep), t, layer, id)
        }
    }

    private mutating func words(_ raw: String, at p: Point, height: Double, angle: Double, width: Double?, anchor: Int, _ t: Transform) {
        let decoded = raw.replacingOccurrences(of: "%%d", with: "°").replacingOccurrences(of: "%%D", with: "°")
            .replacingOccurrences(of: "%%c", with: "Ø").replacingOccurrences(of: "%%C", with: "Ø")
            .replacingOccurrences(of: "%%u", with: "").replacingOccurrences(of: "%%U", with: "")
        for (n, line) in decoded.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            let text = line.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { continue }
            let w = height * 0.72 * Double(text.count)
            // Anchors run 1–9 from top left to bottom right, as in MTEXT.
            let col = Double((max(1, anchor) - 1) % 3), row = Double((max(1, anchor) - 1) / 3)
            let origin = Point(-w * col / 2, -height * (1 - row / 2) - Double(n) * height * 1.6)
            let u = Point.polar(1, angle)
            func at(_ x: Double, _ y: Double) -> Point { t.apply(p + u * (origin.x + x) + u.perpendicular * (origin.y + y)) }
            let box = Box([at(0, 0), at(w, 0), at(w, height), at(0, height)])
            builder.texts.append(TextRun(text, box: box, height: height * t.meanScale, angle: (at(1, 0) - at(0, 0)).angle))
        }
    }

    /// Strips MTEXT formatting codes such as `\fArial|b0;` and `{\H2.5x;…}`.
    static func plain(_ s: String) -> String {
        var out = ""
        var it = s.makeIterator()
        while let c = it.next() {
            switch c {
            case "{", "}": continue
            case "\\":
                guard let k = it.next() else { break }
                switch k {
                case "P": out.append("\n")
                case "~": out.append(" ")
                case "\\", "{", "}": out.append(k)
                case "L", "l", "O", "o", "K", "k": break
                case "S":
                    // Stacked fractions: \S1/2; reads as 1/2.
                    while let f = it.next(), f != ";" { out.append(f == "#" || f == "^" ? "/" : f) }
                default: while let f = it.next(), f != ";" { _ = f }
                }
            default: out.append(c)
            }
        }
        return out
    }
}

extension Substring {
    var trimmed: Substring {
        var s = self
        while let f = s.first, f == " " || f == "\t" || f == "\r" { s.removeFirst() }
        while let l = s.last, l == " " || l == "\t" || l == "\r" { s.removeLast() }
        return s
    }
}

extension String {
    /// Splits on \n or \r\n without the per-line allocations of Foundation's version.
    func enumerateLinesFast(_ body: (Substring) -> Void) {
        var s = self
        s.makeContiguousUTF8()
        let u = s.utf8
        var start = u.startIndex, i = start
        while i < u.endIndex {
            if u[i] == 10 {
                var end = i
                if end > start, u[u.index(before: end)] == 13 { end = u.index(before: end) }
                body(s[start..<end])
                start = u.index(after: i)
            }
            i = u.index(after: i)
        }
        if start < u.endIndex { body(s[start...]) }
    }
}
