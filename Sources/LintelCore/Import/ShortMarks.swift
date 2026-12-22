import CoreGraphics
import CoreText
import Foundation
import Vision

/// Reads the short marks on a scan that text recognition misses or muddles, such as D1, SD2 and W3.
///
/// Recognition is made for sentences. Two characters by themselves are often skipped, and D3 comes back as 03. Printed after
/// a few words of its own kind they are read rightly, so every short mark is cut out, set behind the words "TAG D9" on a
/// fresh page, and read again there.
struct ShortMarks {
    /// A few characters side by side, in pixels of the traced picture with y pointing down.
    struct Group {
        var box: CGRect
        /// Reads from bottom to top.
        var isTurned: Bool
    }

    /// What a mark is set behind, and how tall its letters are made. What one page misreads the next often gets right.
    private struct Page { var lead: String, letter: Double }
    private static let tries = [Page(lead: "TAG D9", letter: 26), Page(lead: "TAG D9", letter: 36), Page(lead: "DOOR D9", letter: 30)]
    private static let rows = 14, most = 280

    // MARK: - Finding them

    /// Pieces of ink the size of a letter, gathered into groups of two to five that stand in a row.
    static func groups(_ ink: [UInt8], _ w: Int, _ h: Int) -> [Group] {
        var label = [Int32](repeating: -1, count: w * h), stack: [Int] = [], boxes: [CGRect] = []
        let largest = max(24, min(110, max(w, h) / 24))
        for start in ink.indices where ink[start] == 1 && label[start] < 0 {
            var x0 = start % w, x1 = x0, y0 = start / w, y1 = y0, isBig = false
            let id = Int32(boxes.count)
            stack.append(start); label[start] = id
            while let i = stack.popLast() {
                let x = i % w, y = i / w
                x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y)
                if x1 - x0 > largest || y1 - y0 > largest { isBig = true }
                for dy in -1...1 { for dx in -1...1 {
                    let u = x + dx, v = y + dy
                    guard u >= 0, v >= 0, u < w, v < h else { continue }
                    let j = v * w + u
                    if ink[j] == 1, label[j] < 0 { label[j] = id; stack.append(j) }
                } }
            }
            boxes.append(isBig ? .null : CGRect(x: x0, y: y0, width: x1 - x0 + 1, height: y1 - y0 + 1))
        }
        let letters = boxes.filter { !$0.isNull && max($0.width, $0.height) >= 9 }
        // Text up the side of a sheet is the same thing turned a quarter, so look for that with x and y exchanged.
        return row(letters.filter { $0.height >= 9 && $0.width <= 1.5 * $0.height }).map { Group(box: $0, isTurned: false) }
            + row(letters.filter { $0.width >= 9 && $0.height <= 1.5 * $0.width }.map { CGRect(x: $0.minY, y: $0.minX, width: $0.height, height: $0.width) })
                .map { Group(box: CGRect(x: $0.minY, y: $0.minX, width: $0.height, height: $0.width), isTurned: true) }
    }

    /// Letters of one height on one line, close together and with nothing more of their kind on either side.
    private static func row(_ letters: [CGRect]) -> [CGRect] {
        let sorted = letters.sorted { $0.minX != $1.minX ? $0.minX < $1.minX : $0.minY < $1.minY }
        let index = SpatialIndex(boxes: sorted.map { Box(minX: $0.minX, minY: $0.minY, maxX: $0.maxX, maxY: $0.maxY) })
        /// The nearest letter on the right that belongs to the same word.
        func next(_ i: Int) -> Int? {
            let a = sorted[i], reach = 0.75 * a.height
            return index.query(Box(minX: a.midX, minY: a.minY, maxX: a.maxX + reach, maxY: a.maxY)).filter { j in
                let b = sorted[j]
                return j != i && b.midX > a.midX && b.minX - a.maxX < reach && b.minX > a.maxX - 0.25 * a.height && abs(b.minY - a.minY) < 0.22 * a.height && abs(b.maxY - a.maxY) < 0.22 * a.height
            }.min { sorted[$0].minX < sorted[$1].minX }
        }
        var after = sorted.indices.map(next), isAfter = Set<Int>()
        for i in after.indices { if let j = after[i] { if isAfter.contains(j) { after[i] = nil } else { isAfter.insert(j) } } }
        var out: [CGRect] = []
        for i in sorted.indices where !isAfter.contains(i) {
            var chain = [i]
            while let j = after[chain[chain.count - 1]], chain.count < 9 { chain.append(j) }
            if (2...5).contains(chain.count) { out.append(chain.map { sorted[$0] }.reduce(.null) { $0.union($1) }) }
        }
        return out
    }

    // MARK: - Reading them

    /// Reads again whatever is short and isn't already plain, and corrects the words found the first time.
    ///
    /// `k` turns pixels of the traced picture into drawing units, and `height` is its height in pixels.
    static func refine(_ words: [TextRun], ink: [UInt8], width w: Int, height h: Int, image: CGImage, k: Double) -> [TextRun] {
        func placed(_ g: Group) -> Box { Box(minX: g.box.minX * k, minY: (Double(h) - g.box.maxY) * k, maxX: g.box.maxX * k, maxY: (Double(h) - g.box.minY) * k) }
        func isPlain(_ t: String) -> Bool { t.count > 5 || TagReader.name(t) != nil || Dimension.parse(t).map { $0.millimetres(assuming: .millimetres) >= 100 } ?? false }
        let index = SpatialIndex(boxes: words.map(\.box))
        var ask: [(group: Group, box: Box, old: Int?)] = []
        for g in groups(ink, w, h) {
            let box = placed(g), old = index.query(box).filter { words[$0].box.overlap(box) > 0.15 || words[$0].box.contains(box.center) }.min { words[$0].box.center.distance(to: box.center) < words[$1].box.center.distance(to: box.center) }
            if let old, isPlain(words[old].text) { continue }
            ask.append((g, box, old))
        }
        guard !ask.isEmpty else { return words }
        // The likeliest first, should there be more than can sensibly be read: those the size of the lettering on the sheet.
        let usual = words.map(\.height).sorted(), middle = usual.isEmpty ? 0 : usual[usual.count / 2]
        if ask.count > most { ask = Array(ask.sorted { abs($0.box.height - middle) < abs($1.box.height - middle) }.prefix(most)) }

        var read = [[String]](repeating: [], count: ask.count), left = Array(ask.indices)
        for (turn, how) in tries.enumerated() {
            let list = left.map { ask[$0].group }, stop = Stopper.current, pages = stride(from: 0, to: list.count, by: rows).map { Array(list[$0..<min(list.count, $0 + rows)]) }
            let said = TileThreads.run(pages.count) { n in stop?.isStopped == true ? pages[n].map { _ in [] } : page(pages[n], how, image, Double(image.width) / Double(w)) }.flatMap { $0 }
            for (i, x) in zip(left, said) { read[i] += x }
            // Plain words need no second look. What gave nothing, or something that is nearly a mark, does.
            left = left.filter { i in !read[i].contains { plainMark($0) != nil } && (read[i].isEmpty || read[i].contains { likeness($0) != nil }) }
            if left.isEmpty || turn == tries.count - 1 { break }
        }
        var out = words, gone = Set<Int>()
        for (a, said) in zip(ask, read) {
            guard let mark = said.lazy.compactMap(plainMark).first ?? said.lazy.compactMap(likeness).first else { continue }
            // Another reading is worth keeping only if it would be another door. What was guessed from a likeness always says so.
            var others = said.compactMap { plainMark($0) ?? likeness($0) }.filter { $0 != mark }
            if !said.contains(where: { plainMark($0) == mark }), let first = said.first { others.append(first.uppercased().filter { !$0.isWhitespace }) }
            if let old = a.old {
                if let was = likeness(words[old].text), was != mark { others.append(was) }
                // The first reading may have taken in something beside the mark, so it is replaced and not patched.
                gone.insert(old)
            }
            let tall = a.group.isTurned ? a.box.width : a.box.height
            var t = TextRun(mark, box: a.box, height: tall, angle: a.group.isTurned ? .pi / 2 : 0)
            t.others = Array(Set(others)).sorted()
            out.append(t)
        }
        return out.enumerated().filter { !gone.contains($0.offset) }.map(\.element)
    }

    /// A door or window mark, tidied. Nil for anything else, since only marks are looked for here.
    private static func plainMark(_ s: String) -> String? {
        let t = s.uppercased().filter { !$0.isWhitespace && $0 != "." }
        guard (2...5).contains(t.count) else { return nil }
        return TagReader.name(t) ?? (t.range(of: #"^(W|V|KW|SW|FW|GW|CW)-?\d{1,2}[A-Z]?$"#, options: .regularExpression) != nil ? t : nil)
    }

    /// A door mark behind the usual muddles: 0 or O for D at the front, and letters that look like figures after it.
    static func likeness(_ s: String) -> String? {
        let t = Array(s.uppercased().filter { !$0.isWhitespace && $0 != "." })
        guard (2...3).contains(t.count), "D0OQ".contains(t[0]) else { return nil }
        let like: [Character: Character] = ["O": "0", "Q": "0", "D": "0", "I": "1", "L": "1", "|": "1", "T": "1", "J": "1", "!": "1", "Z": "2", "S": "5", "G": "6", "B": "8"]
        let rest = t.dropFirst().map { $0.isNumber ? $0 : like[$0] ?? $0 }
        guard rest.allSatisfy(\.isNumber), rest.contains(where: { $0 != "0" }) else { return nil }
        return TagReader.name("D" + String(rest))
    }

    /// Sets the marks on a fresh page, one below the other, and gives back what each was read as, best first.
    private static func page(_ marks: [Group], _ how: Page, _ image: CGImage, _ scale: Double) -> [[String]] {
        let letter = how.letter, row = 2.4 * letter, w = 480, h = Int(row) * marks.count + 40, edge = 250.0
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return marks.map { _ in [] } }
        c.setFillColor(gray: 1, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        c.interpolationQuality = .high
        let font = CTFontCreateWithName("Helvetica" as CFString, letter / 0.717, nil)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: how.lead, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]))
        let wide = CTLineGetTypographicBounds(line, nil, nil, nil)
        for (n, m) in marks.enumerated() {
            let y = Double(h) - 20 - row * Double(n + 1) + 0.7 * letter
            c.setFillColor(gray: 0, alpha: 1)
            c.textPosition = CGPoint(x: edge - wide - 0.35 * letter, y: y); CTLineDraw(line, c)
            let tall = m.isTurned ? m.box.width : m.box.height, pad = 0.16 * tall, area = m.box.insetBy(dx: -pad, dy: -pad)
            guard let piece = image.cropping(to: CGRect(x: area.minX * scale, y: area.minY * scale, width: area.width * scale, height: area.height * scale)) else { continue }
            let z = letter / tall
            c.saveGState()
            c.translateBy(x: edge, y: y - pad * z)
            if m.isTurned { c.translateBy(x: 0, y: area.width * z); c.rotate(by: -.pi / 2) }
            c.draw(piece, in: CGRect(x: 0, y: 0, width: area.width * z, height: area.height * z))
            c.restoreGState()
        }
        guard let made = c.makeImage() else { return marks.map { _ in [] } }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.minimumTextHeight = 0
        try? VNImageRequestHandler(cgImage: made).perform([request])
        var out = [[String]](repeating: [], count: marks.count)
        for o in request.results ?? [] {
            let y = o.boundingBox.midY * Double(h), n = Int(((Double(h) - 20 - y) / row).rounded(.down))
            guard out.indices.contains(n) else { continue }
            for t in o.topCandidates(4) {
                // "TAG D9 D3", or "TAG 09D3". What follows the nine is the mark.
                guard let nine = t.string.firstIndex(of: "9"), t.string.distance(from: t.string.startIndex, to: nine) < 9 else { continue }
                out[n].append(String(t.string[t.string.index(after: nine)...]))
            }
        }
        return out
    }
}
