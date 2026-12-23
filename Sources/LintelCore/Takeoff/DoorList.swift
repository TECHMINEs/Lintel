import Foundation

/// An order that arrives as a list of sizes, the way people write one in a message:
///
///     D1 - 3'-6" x 7'-0" - 5 nos, 3 left 2 right, teak
///     900x2100 4 pcs flush
///
/// Each line is read by itself. A line that can mean two things isn't guessed at: it carries a question with the possible answers, and
/// choosing one rewrites the line so that it can only mean that.
public struct DoorList: Hashable, Sendable {
    public struct Answer: Hashable, Sendable {
        public var title: String
        /// The line as it should have been written.
        public var line: String
    }
    public struct Question: Hashable, Sendable {
        public var text: String
        public var answers: [Answer]
    }
    public struct Line: Identifiable, Hashable, Sendable {
        /// Which line of the text it is, from 0.
        public var id = 0
        public var tag: String?
        public var kind = Door.Kind.single
        /// In millimetres.
        public var width = 0.0, height = 0.0
        public var quantity = 1
        /// False when the line gives no number, and one door is taken to be meant.
        public var quantityIsGiven = false
        public var clockwise = 0, anticlockwise = 0
        /// Hands in words that mean opposite doors to different people.
        public var left = 0, right = 0
        public var make: String?
        public var into: String?
        public var question: Question?
        /// A person has said that what looks odd is right.
        var isChecked = false
        public var unhanded: Int { kind == .single || kind == .unequal ? max(0, quantity - clockwise - anticlockwise - left - right) : 0 }
    }

    public private(set) var text: String
    public private(set) var lines: [Line] = []
    /// Titles such as "First floor", by line.
    public private(set) var headings: [Int: String] = [:]
    /// Lines with figures in them that no door could be made of.
    public private(set) var unread: [Int: String] = [:]
    /// "Total 45", when the list says so itself.
    public private(set) var statedTotal: Int?
    /// The door this list means by "left". Nil until somebody has said.
    public private(set) var left: Closing?
    /// The hinge side is settled on site, so no line needs one.
    public private(set) var handsLater = false

    public static let fileExtension = "doorlist"
    /// More than this is no order but a mistake in a number.
    static let most = 5000

    public var quantity: Int { lines.reduce(0) { $0 + $1.quantity } }
    public var usesLeftAndRight: Bool { lines.contains { $0.left + $0.right > 0 } }
    public var unhanded: Int { lines.reduce(0) { $0 + $1.unhanded } }
    /// What has to be answered before an order can be made of it.
    public var open: [String] {
        var out = lines.compactMap(\.question).map(\.text)
        if !unread.isEmpty { out.append(unread.count == 1 ? "One line wasn't understood." : "\(unread.count) lines weren't understood.") }
        if usesLeftAndRight, left == nil { out.append("Say which door the list calls left.") }
        if let t = statedTotal, t != quantity { out.append("The list says \(t) in all, and its lines come to \(quantity).") }
        if quantity > Self.most { out.append("\(quantity) doors are more than one list can hold.") }
        return lines.isEmpty ? ["There is no size on this list yet."] : out
    }

    // MARK: - Changing the list

    /// The list with one line written another way. An empty line takes it out.
    public func replacing(_ line: Int, with new: String) -> DoorList {
        var all = text.components(separatedBy: "\n")
        guard all.indices.contains(line) else { return self }
        if new.isEmpty { all.remove(at: line) } else { all[line] = new }
        return DoorList(all.joined(separator: "\n"))
    }
    public func calling(left c: Closing) -> DoorList { noting("# left = \(c.rawValue)", instead: "# left") }
    public func leavingHands(_ later: Bool) -> DoorList { noting(later ? "# hands on site" : nil, instead: "# hands") }
    private func noting(_ note: String?, instead start: String) -> DoorList {
        let rest = text.components(separatedBy: "\n").filter { !$0.lowercased().hasPrefix(start) }
        return DoorList(([note].compactMap { $0 } + rest).joined(separator: "\n"))
    }
    /// Every line written so that it can only be read one way, which is how a list is kept.
    public var settled: String {
        var out: [String] = []
        if let left { out.append("# left = \(left.rawValue)") }
        if handsLater { out.append("# hands on site") }
        let byID = Dictionary(uniqueKeysWithValues: lines.map { ($0.id, $0) })
        for (n, raw) in text.components(separatedBy: "\n").enumerated() where !raw.hasPrefix("#") { out.append(byID[n].map(Self.write) ?? raw) }
        return out.joined(separator: "\n")
    }

    static func write(_ l: Line) -> String {
        var out = [l.tag, "\(Int(l.width.rounded())) x \(Int(l.height.rounded())) mm", "\(l.quantity) nos"].compactMap { $0 }
        for (n, word) in [(l.left, "left"), (l.right, "right"), (l.clockwise, "clockwise"), (l.anticlockwise, "anticlockwise")] where n > 0 { out.append("\(n) \(word)") }
        if l.kind != .single { out.append(l.kind == .unequal ? "unequal" : l.kind.rawValue) }
        if let m = l.make { out.append(m) }
        if l.isChecked { out.append("(checked)") }
        return out.joined(separator: ", ")
    }

    // MARK: - Reading

    public init(_ text: String) {
        self.text = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        for (n, raw) in self.text.components(separatedBy: "\n").enumerated() {
            let s = raw.trimmingCharacters(in: .whitespaces)
            if s.isEmpty { continue }
            if s.hasPrefix("#") {
                let l = s.lowercased()
                if l.hasPrefix("# left") { left = l.contains("anticlockwise") ? .anticlockwise : l.contains("clockwise") ? .clockwise : nil }
                if l.hasPrefix("# hands") { handsLater = true }
                continue
            }
            var p = Parser(s)
            if let t = p.total() { statedTotal = t; continue }
            if var l = p.line() { l.id = n; lines.append(l) }
            else if s.contains(where: \.isNumber), s.range(of: #"(?i)^\s*(floor|block|wing|tower|flat|date|order|site|phone|mob|no\.?)\b"#, options: .regularExpression) == nil { unread[n] = s }
            else { headings[n] = s }
        }
    }

    /// One line, from which each thing that was understood is taken out until only the description is left.
    private struct Parser {
        var s: String
        var l = Line()

        init(_ raw: String) {
            var t = Dimension.tidy(raw).replacingOccurrences(of: "\u{A0}", with: " ").replacingOccurrences(of: "\t", with: " ; ")
            // "1)" or "-" in front of a line only counts it.
            t = t.replacingOccurrences(of: #"^\s*(?:\(?\d{1,3}[).:]|[-•*·])\s+"#, with: "", options: .regularExpression)
            s = t
        }

        /// Making an expression costs more than using it, and a list is read again after every letter.
        private static func expression(_ p: String) -> NSRegularExpression {
            if let r = made.object(forKey: p as NSString) { return r }
            // swiftlint:disable:next force_try
            let r = try! NSRegularExpression(pattern: "(?i)" + p)
            made.setObject(r, forKey: p as NSString)
            return r
        }
        nonisolated(unsafe) private static let made = NSCache<NSString, NSRegularExpression>()

        /// Takes the first match out and gives its groups.
        private mutating func take(_ pattern: String, leaving gap: String = " ; ") -> [String]? {
            let r = Self.expression(pattern), all = s as NSString
            guard let m = r.firstMatch(in: s, range: NSRange(location: 0, length: all.length)) else { return nil }
            let groups = (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : all.substring(with: m.range(at: $0)) }
            s = all.replacingCharacters(in: m.range, with: gap)
            return groups
        }

        private func each(_ pattern: String) -> [String] {
            let r = Self.expression(pattern), all = s as NSString
            return r.matches(in: s, range: NSRange(location: 0, length: all.length)).map { all.substring(with: $0.range) }
        }

        mutating func total() -> Int? {
            guard s.range(of: #"(?i)^\s*(grand\s+)?total\b"#, options: .regularExpression) != nil, let r = s.range(of: #"\d+"#, options: .regularExpression) else { return nil }
            return Int(s[r])
        }

        private static let fraction = #"(?:\s*[½¼¾⅛⅜⅝⅞]|\s+\d/\d{1,2})?"#
        private static let many = #"(?:nos?\b|numbers?\b|pcs?\b|pieces?\b|doors?\b|sets?\b|units?\b|pairs?\b|qty\b|lhs?\b|rhs?\b|left\b|right\b)"#
        /// The inches after the feet. With their mark they are plain. Without it they stand right against the feet or in front of the "x", since
        /// "7' - 12 nos" is a number of doors.
        private static let inches = "(?:\\s*-?\\s*\\d+(?:\\.\\d+)?\(fraction)\\s*(?:\"|inch(?:es)?\\b|in\\b\\.?)|-?\\d{1,2}\(fraction)(?![\\d.])(?!\\s*\(many))|\\s+\\d{1,2}(?=\\s*(?:x|×|\\*|by\\b))|\\s*-?\\s*0(?![\\d.]))"
        /// 3'-6", 3 ft 6 in, 42", 900 mm, 1,050 or 32½.
        private static let length = "(?:\\d+(?:\\.\\d+)?\\s*(?:'|ft\\b\\.?|feet\\b|foot\\b)\(inches)?|\\d+(?:\\.\\d+)?\(fraction)\\s*(?:\"|inch(?:es)?\\b|in\\b\\.?)|\\d{1,2},\\d{3}\\s*(?:mm\\b)?|\\d+(?:\\.\\d+)?\(fraction)\\s*(?:mm\\b|cm\\b|m\\b)?)"

        mutating func line() -> Line? {
            if take(#"\(checked\)"#) != nil { l.isChecked = true }
            if let t = take("^\\s*(" + TagReader.pattern.dropFirst().dropLast() + #")(?=[\s:;,.)\-]|$)\s*[:.)\-]*"#) { l.tag = t[1].uppercased().replacingOccurrences(of: " ", with: "") }
            // A price is no quantity. It is typed on the order's own page.
            _ = take(#"(?:@|₹|\brs\b\.?|\binr\b)\s*[\d,]+(?:\.\d+)?\s*(?:/-)?(?:\s*(?:each|per\s+\w+))?"#)
            var sized = false
            if let g = take("(?<![\\d.])(\(Self.length))\\s*(?:x|×|\\*|\\bby\\b)\\s*(\(Self.length))(?:\\s*(?:x|×|\\*|\\bby\\b)\\s*(\\d{2})\\s*(?:mm\\b)?)?(?![\\d.])") {
                sized = size(g[1], g[2])
                if !g[3].isEmpty { l.make = "\(g[3]) mm thick" }
                // 3'x7'-2 can be two doors, or two inches.
                if let m = g[2].range(of: #"'\s*-\s*([1-9]|1[01])$"#, options: .regularExpression) { hanging = Int(g[2][m].filter(\.isNumber)) }
            } else if let g = take("(?:^|[;,|])\\s*(\(Self.length))\\s*[;,|]\\s*(\(Self.length))\\s*(?=[;,|]|$)") {
                // Copied out of a table, width and height stand in columns of their own.
                sized = size(g[1], g[2])
            }
            guard sized else { return nil }
            hands(); number(); kind(); rest()
            doubt()
            return l
        }

        // MARK: Size

        private enum Read { case exact(Double), bare(Double, String) }
        private func read(_ raw: String) -> Read? {
            var t = raw.trimmingCharacters(in: .whitespaces).lowercased()
            for (word, mark) in [("feet", "'"), ("foot", "'"), ("ft.", "'"), ("ft", "'"), ("inches", "\""), ("inch", "\""), ("in.", "\""), ("in", "\"")] { t = t.replacingOccurrences(of: word, with: mark) }
            if t.contains("'") || t.contains("\"") { return Dimension.feetAndInches(t).map(Read.exact) }
            if case .exact(let mm)? = Dimension.parse(t) { return .exact(mm) }
            if case .bare(let v)? = Dimension.parse(t) { return .bare(v, t) }
            // 32½ or 32 1/2, which only inches are written in.
            return Dimension.feetAndInches(t + "\"").map(Read.exact)
        }

        private static let units: [(name: String, mm: Double)] = [("mm", 1), ("cm", 10), ("m", 1000), ("inches", 25.4), ("feet", 304.8)]
        /// Sizes that doors have, from a duct's to a wide slider's.
        private static func isDoor(_ w: Double, _ h: Double) -> Bool { (440...4200).contains(w) && (1650...3300).contains(h) }
        private func written(_ mm: Double, _ unit: String) -> String { unit == "feet" || unit == "inches" ? Dimension.feetText(mm) : "\(Int(mm.rounded())) mm" }

        private mutating func ask(_ text: String, _ answers: [(String, Double, Double, Bool)]) {
            guard l.question == nil else { return }
            l.question = Question(text: text, answers: answers.map { a in
                // The size is all that is known yet. The rest of the line is added once it has been read.
                Answer(title: a.0, line: "\(a.1)|\(a.2)|\(a.3)")
            })
        }

        private mutating func size(_ a: String, _ b: String) -> Bool {
            guard let x = read(a), let y = read(b) else { return false }
            switch (x, y) {
            case (.exact(let w), .exact(let h)): (l.width, l.height) = (w, h)
            case (.exact(let w), .bare(let v, _)):
                let fits = Self.units.filter { Self.isDoor(w, v * $0.mm) || Self.isDoor(v * $0.mm, w) }
                (l.width, l.height) = (w, v * (fits.first?.mm ?? 1))
                if fits.count != 1 { odd(); return true }
            case (.bare(let v, _), .exact(let h)):
                let fits = Self.units.filter { Self.isDoor(v * $0.mm, h) || Self.isDoor(h, v * $0.mm) }
                (l.width, l.height) = (v * (fits.first?.mm ?? 1), h)
                if fits.count != 1 { odd(); return true }
            case (.bare(let v, let vs), .bare(let u, let us)):
                let same = Self.units.filter { Self.isDoor(v * $0.mm, u * $0.mm) || Self.isDoor(u * $0.mm, v * $0.mm) }
                if let one = same.first {
                    (l.width, l.height) = (v * one.mm, u * one.mm)
                    if same.count > 1 {
                        ask("“\(vs) x \(us)” could be in \(same.map(\.name).joined(separator: " or ")).", same.map { ("In \($0.name)", v * $0.mm, u * $0.mm, false) })
                    } else if one.name == "feet", let w = Self.points(vs, v), let h = Self.points(us, u), w.count > 1 || h.count > 1 {
                        // 3.6 mostly means 3 feet 6 inches when doors are spoken of, and 3.6 feet when a calculator wrote it.
                        l.width = w[0]; l.height = h[0]
                        ask("Does “\(vs) x \(us)” mean feet and inches?", [("\(Dimension.feetText(w[0])) x \(Dimension.feetText(h[0]))", w[0], h[0], false), ("\(Dimension.feetText(v * 304.8)) x \(Dimension.feetText(u * 304.8))", v * 304.8, u * 304.8, false)])
                    }
                } else {
                    // 36 x 7 is said of inches by feet.
                    let mixed = Self.units.flatMap { p in Self.units.map { (p, $0) } }.filter { $0.0.name != $0.1.name && Self.isDoor(v * $0.0.mm, u * $0.1.mm) }
                    if let m = mixed.first {
                        (l.width, l.height) = (v * m.0.mm, u * m.1.mm)
                        ask("“\(vs) x \(us)” fits no one unit.", mixed.prefix(3).map { ("\(vs) \($0.0.name) by \(us) \($0.1.name)", v * $0.0.mm, u * $0.1.mm, false) })
                    } else {
                        let mm = min(v, u) >= 200 ? 1.0 : min(v, u) >= 12 ? 25.4 : 304.8
                        (l.width, l.height) = (v * mm, u * mm)
                    }
                }
            }
            if l.question == nil, !Self.isDoor(l.width, l.height) { odd() }
            return true
        }

        /// What a number with a point can mean in feet: 3.6 is 3 feet 6 inches or 3.6 feet, and 2.75 only the second.
        private static func points(_ s: String, _ v: Double) -> [Double]? {
            guard let dot = s.firstIndex(of: "."), let whole = Double(s[..<dot]), let inches = Int(s[s.index(after: dot)...].prefix(while: \.isNumber)), inches > 0 else { return [v * 304.8] }
            return (1...11).contains(inches) ? [whole * 304.8 + Double(inches) * 25.4, v * 304.8] : [v * 304.8]
        }

        private mutating func odd() {
            guard !l.isChecked else { return }
            let (w, h) = (l.width, l.height), text = "\(Int(w.rounded())) wide and \(Int(h.rounded())) high"
            if Self.isDoor(h, w) { ask("Is it \(Int(h.rounded())) wide and \(Int(w.rounded())) high?", [("\(Int(h.rounded())) wide, \(Int(w.rounded())) high", h, w, false), (text, w, h, true)]) }
            else { ask("\(Int(w.rounded())) by \(Int(h.rounded())) mm is an unusual size for a door.", [("It is right", w, h, true)]) }
        }

        // MARK: Everything else

        private mutating func hands() {
            let words = [("left", #"(?:left(?:\s*-?\s*hand(?:ed)?)?|lhs?|l)"#), ("right", #"(?:right(?:\s*-?\s*hand(?:ed)?)?|rhs?|r)"#), ("anti", #"(?:anti\s*-?\s*clockwise|acw)"#), ("clock", #"(?:clockwise|cw)"#)]
            func add(_ who: String, _ n: Int, _ l: inout Line) { switch who { case "left": l.left += n; case "right": l.right += n; case "anti": l.anticlockwise += n; default: l.clockwise += n } }
            for (who, w) in words { while let g = take("(?<![\\d.])(\\d{1,3})\\s*(?:nos?\\.?\\s*|pcs?\\.?\\s*|-\\s*)?\(w)(?![a-z0-9])") { add(who, Int(g[1]) ?? 0, &l) } }
            // "Left 3, right 2" says the same the other way round.
            for (who, w) in words { while let g = take("(?<![a-z])\(w)\\s*[-:=]?\\s*(\\d{1,3})(?![\\d.])\\s*(?:nos?\\b\\.?|pcs?\\b\\.?)?") { add(who, Int(g[1]) ?? 0, &l) } }
            guard l.left + l.right + l.clockwise + l.anticlockwise == 0 else { return }
            // One word without a number speaks for every door of the line.
            for (who, w) in words where take("(?<![a-z])\(w)(?![a-z])") != nil { all = who; return }
        }
        private var all: String?
        /// A number right after the height that may be inches or a number of doors.
        private var hanging: Int?

        private mutating func number() {
            var g = take(#"(?<![\d.])(\d{1,5})\s*(?:nos?\b\.?|numbers?\b|pcs?\b\.?|pieces?\b|doors?\b|sets?\b|units?\b|qty\b\.?)"#)
            if g == nil { g = take(#"(?:\bqty\b\.?|\bquantity\b|\bnos?\b\.?|=)\s*[:=\-]?\s*(\d{1,5})(?![\d.])"#) }
            if let g { l.quantity = Int(g[1]) ?? 1; l.quantityIsGiven = true }
            if let g = take(#"(?<![\d.])(\d{1,4})\s*pairs?\b"#) { l.quantity = Int(g[1]) ?? 1; l.quantityIsGiven = true; l.kind = .double }
            if let g = take(#"(?<![\d.])([1-6]\d)\s*mm\b(?:\s*thick\w*)?"#) { l.make = [l.make, "\(g[1]) mm thick"].compactMap { $0 }.joined(separator: ", ") }
            if !l.quantityIsGiven {
                let loose = each(#"(?<![\d./A-Za-z])\d{1,5}(?![\d./A-Za-z])"#)
                if loose.count == 1, let n = Int(loose[0]) { _ = take("(?<![\\d./A-Za-z])\(n)(?![\\d./A-Za-z])"); l.quantity = n; l.quantityIsGiven = true }
            }
            switch all {
            case "left": l.left = l.quantity
            case "right": l.right = l.quantity
            case "anti": l.anticlockwise = l.quantity
            case "clock": l.clockwise = l.quantity
            default: break
            }
        }

        private mutating func kind() {
            if take(#"\b(?:sliding|slider|slide)\b"#) != nil { l.kind = .sliding }
            else if take(#"\b(?:unequal(?:\s+double)?|mother\s*(?:and|&)\s*son|1\.5\s*leaf|one\s+and\s+a\s+half)\b"#) != nil { l.kind = .unequal }
            else if take(#"\b(?:double(?:\s*-?\s*(?:leaf|door|shutter))?|(?:two|2)\s*-?\s*(?:leaf|leaves|shutter)|french|pair)\b"#) != nil { l.kind = .double }
            else { _ = take(#"\b(?:single(?:\s*-?\s*(?:leaf|door|shutter))?|(?:one|1)\s*-?\s*leaf)\b"#) }
        }

        /// What is left describes the door.
        private mutating func rest() {
            _ = take(#"\b(?:size|door size|height|width|each|only)\b\s*[:=]?"#)
            let words = s.split(whereSeparator: { ";,|()[]=:".contains($0) }).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " .-–&+/").union(.whitespaces)) }.filter { !$0.isEmpty }
            let make = words.map { $0 == $0.uppercased() ? $0.lowercased() : $0 }.joined(separator: ", ")
            l.make = [l.make, make.isEmpty ? nil : make].compactMap { $0 }.joined(separator: ", ")
            if l.make?.isEmpty == true { l.make = nil } else if let m = l.make { l.make = m.prefix(1).uppercased() + m.dropFirst() }
            l.into = words.compactMap(RoomReader.room).first
            if l.into == nil, make.lowercased().contains("main door") { l.into = "Entrance" }
        }

        /// Questions about the numbers, once everything else is known, and the lines that would answer them.
        private mutating func doubt() {
            if let q = l.question {
                // Until now an answer was only a size.
                l.question = Question(text: q.text, answers: q.answers.map { a in
                    let f = a.line.split(separator: "|"); var n = l
                    n.question = nil; n.width = Double(f[0]) ?? 0; n.height = Double(f[1]) ?? 0; n.isChecked = f[2] == "true"
                    return Answer(title: a.title, line: DoorList.write(n))
                })
                return
            }
            guard !l.isChecked else { return }
            if let n = hanging, !l.quantityIsGiven {
                var many = l; many.height -= Double(n) * 25.4; many.quantity = n
                l.question = Question(text: "Is that \(Dimension.feetText(l.height)) high, or \(n) \(n == 1 ? "door" : "doors")?", answers: [Answer(title: "\(n) \(n == 1 ? "door" : "doors"), \(Dimension.feetText(many.height)) high", line: DoorList.write(many)), Answer(title: "One door, \(Dimension.feetText(l.height)) high", line: DoorList.write(l))])
                return
            }
            func with(_ change: (inout Line) -> Void) -> String { var n = l; n.isChecked = true; change(&n); return DoorList.write(n) }
            let handed = l.left + l.right + l.clockwise + l.anticlockwise
            if handed > 0, !l.quantityIsGiven { l.quantity = handed; l.quantityIsGiven = true }
            else if handed > l.quantity { l.question = Question(text: "\(handed) doors have a hand, and the line says \(l.quantity).", answers: [Answer(title: "\(handed) doors", line: with { $0.quantity = handed })]) }
            else if handed > 0, handed < l.quantity, l.kind == .single || l.kind == .unequal {
                l.question = Question(text: "Only \(handed) of \(l.quantity) doors have a hand.", answers: [Answer(title: "\(handed) doors in all", line: with { $0.quantity = handed }), Answer(title: "\(l.quantity), the others later", line: with { _ in })])
            } else if l.quantity == 0 { l.question = Question(text: "None of these?", answers: [Answer(title: "One", line: with { $0.quantity = 1 })]) }
            else if l.quantity > 300 { l.question = Question(text: "Are there really \(l.quantity) of these?", answers: [Answer(title: "Yes, \(l.quantity)", line: with { _ in }), Answer(title: "No, one", line: with { $0.quantity = 1 })]) }
            else if let m = l.make, let r = m.range(of: #"(?<![\w.])\d+(?:\.\d+)?(?![\w.])(?!\s*mm)"#, options: .regularExpression) { l.question = Question(text: "What is the \(m[r]) in this line?", answers: [Answer(title: "Part of the description", line: with { _ in })]) }
        }
    }
}

// MARK: - The list as a drawing

extension DoorList {
    /// Every door of the list drawn as it was understood, in rows, so that hands and sizes can be checked by eye and sent back to whoever wrote it.
    public func drawing() throws -> Drawing {
        guard !lines.isEmpty else { throw ImportError.empty("There is no size on this list.") }
        guard quantity <= Self.most else { throw ImportError.tooLarge("This list comes to \(quantity) doors. That is probably a mistake in one of its numbers.") }
        var strokes: [Stroke] = [], texts: [TextRun] = [], y = 0.0, right = 0.0
        func line(_ a: Point, _ b: Point) { strokes.append(Stroke(.line(Segment(a, b)), sources: [Int32(strokes.count)])) }
        func arc(_ a: Arc) { strokes.append(Stroke(.arc(a), sources: [Int32(strokes.count)])) }
        for (row, l) in rows().enumerated() {
            if let first = l.first, first.nth == 0 {
                if row > 0 { y -= 500 }
                let one = first.line, words = [one.tag, "\(Int(one.width.rounded())) x \(Int(one.height.rounded()))", "\(one.quantity) \(one.quantity == 1 ? "door" : "doors")", one.make].compactMap { $0 }.joined(separator: "   ")
                texts.append(TextRun(words, box: Box(minX: 0, minY: y - 190, maxX: Double(words.count) * 110, maxY: y), height: 190))
                y -= 330
            }
            let deep = l.map { $0.line.kind == .sliding ? 0 : $0.leaf }.max() ?? 0
            y -= deep
            // The wall, open where the doors are, and the doors in it.
            var x = 0.0
            for d in l {
                for (a, b) in [(x, d.at.x)] { line(Point(a, y), Point(b, y)); line(Point(a, y - 150), Point(b, y - 150)); line(Point(b, y), Point(b, y - 150)) }
                x = d.at.x + d.line.width
                line(Point(x, y), Point(x, y - 150))
                draw(door(d, at: y, id: 0), line, arc)
            }
            line(Point(x, y), Point(x + 300, y)); line(Point(x, y - 150), Point(x + 300, y - 150)); right = max(right, x + 300)
            y -= 150 + 350
        }
        var d = Drawing(strokes: strokes, texts: texts, bounds: Box(minX: -300, minY: y - 100, maxX: max(right, texts.map(\.box.maxX).max() ?? 0) + 300, maxY: 300), millimetresPerUnit: 1)
        d.list = self
        return d
    }

    fileprivate struct Placed { var line: Line, nth: Int, at: Point; var leaf: Double { line.kind == .double ? line.width / 2 : line.kind == .unequal ? line.width * 2 / 3 : line.width } }
    /// Eight doors to a row at most, and every line of the list begins a new one.
    fileprivate func rows() -> [[Placed]] {
        lines.flatMap { l in
            stride(from: 0, to: l.quantity, by: 8).map { from in
                (from..<min(l.quantity, from + 8)).map { n in Placed(line: l, nth: n, at: Point(400 + Double(n - from) * (l.width + 700), 0)) }
            }
        }
    }

    /// Which way the nth door of a line hangs: the ones called clockwise first, then the others, then those nobody has spoken of.
    fileprivate func hand(_ l: Line, _ n: Int) -> Closing? {
        guard l.kind == .single || l.kind == .unequal else { return nil }
        let cw = l.clockwise + (left == .clockwise ? l.left : left == .anticlockwise ? l.right : 0), acw = l.anticlockwise + (left == .clockwise ? l.right : left == .anticlockwise ? l.left : 0)
        return n < cw ? .clockwise : n < cw + acw ? .anticlockwise : nil
    }

    fileprivate func door(_ p: Placed, at y: Double, id: Int) -> Door {
        let l = p.line, a = Point(p.at.x, y), b = Point(p.at.x + l.width, y), up = Point(0, 1), along = Point(1, 0)
        func leaf(_ hinge: Point, _ way: Point, _ r: Double) -> Leaf { Leaf(hinge: hinge, latch: hinge + way * r, tip: hinge + up * r) }
        let leaves: [Leaf] = switch (l.kind, hand(l, p.nth)) {
        case (.single, .clockwise?): [leaf(a, along, l.width)]
        case (.single, .anticlockwise?): [leaf(b, along * -1, l.width)]
        case (.double, _): [leaf(a, along, l.width / 2), leaf(b, along * -1, l.width / 2)]
        case (.unequal, .clockwise?): [leaf(a, along, l.width * 2 / 3), leaf(b, along * -1, l.width / 3)]
        case (.unequal, .anticlockwise?): [leaf(a, along, l.width / 3), leaf(b, along * -1, l.width * 2 / 3)]
        default: []
        }
        return Door(id: id, kind: l.kind, leaves: leaves, opening: Segment(a, b), confidence: l.question == nil ? 1 : 0.5, evidence: [.init("On your list", true)] + (l.question.map { [.init($0.text, false)] } ?? []), sources: [])
    }

    private func draw(_ d: Door, _ line: (Point, Point) -> Void, _ arc: (Arc) -> Void) {
        let a = d.opening.a, b = d.opening.b
        for l in d.leaves {
            let side = (l.latch - l.hinge) * (40 / max(l.width, 1))
            line(l.hinge, l.tip); line(l.hinge + side, l.tip + side); line(l.tip, l.tip + side)
            let from = (l.latch - l.hinge).angle, turn = Angle.wrap((l.tip - l.hinge).angle - from)
            arc(Arc(center: l.hinge, radius: l.width, start: turn > 0 ? from : from + turn, sweep: abs(turn)))
        }
        if d.leaves.isEmpty {
            // Shut, because nobody has said which way it opens. A sliding one is two panels, one before the other.
            let parts = d.kind == .sliding ? [(0.0, 0.54, -40.0), (0.46, 1, -90)] : [(0, 1, -55)]
            for (from, to, y) in parts { let p = a + (b - a) * from + Point(0, y), q = a + (b - a) * to + Point(0, y), t = Point(0, -40); line(p, q); line(p + t, q + t); line(p, p + t); line(q, q + t) }
        }
    }
}

extension Plan {
    /// The doors of a list. Nothing has to be found, because the list says what there is, and a person has gone through it.
    static func listed(_ list: DoorList, in drawing: Drawing) -> Plan {
        var out: [Opening] = [], y = 0.0
        for (row, r) in list.rows().enumerated() {
            if r.first?.nth == 0 { if row > 0 { y -= 500 }; y -= 330 }
            y -= r.map { $0.line.kind == .sliding ? 0 : $0.leaf }.max() ?? 0
            for p in r {
                let l = p.line
                var o = Opening(door: list.door(p, at: y, id: out.count + 1), tag: l.tag, drawnWidth: l.width.rounded(), into: l.into)
                o.scheduled = ScheduleRow(tag: l.tag ?? "", width: l.width.rounded(), height: l.height.rounded(), quantity: l.quantity, make: l.make)
                o.isListed = true
                o.isHungOnSite = list.handsLater && o.hand == nil && (l.kind == .single || l.kind == .unequal)
                if l.question == nil { o.review = .accepted }
                out.append(o)
            }
            y -= 150 + 350
        }
        return Plan(drawing: drawing, scale: Scale(millimetresPerUnit: 1, source: .file), openings: out)
    }
}
