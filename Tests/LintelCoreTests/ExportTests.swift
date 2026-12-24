import Foundation
import PDFKit
import Testing
@testable import LintelCore

/// A reader for .xlsx that shares no code with the writer: the system's unzip and an XML parser.
private final class Book: NSObject, XMLParserDelegate {
    struct Cell: Equatable { var text: String?, value: String?, formula: String?, style = 0 }
    var sheets: [String: [String: Cell]] = [:]
    var order: [String] = []
    private var cell: (ref: String, c: Cell)?, words = "", cells: [String: Cell] = [:], names: [String] = []

    init(_ d: Data) throws {
        super.init()
        try inFolder { folder in
            let u = folder.appendingPathComponent("b.xlsx")
            try d.write(to: u)
            #expect(try Self.run(["-t", u.path]).code == 0)
            parse(try Self.run(["-p", u.path, "xl/workbook.xml"]).out)
            order = names
            for (i, n) in order.enumerated() { cells = [:]; parse(try Self.run(["-p", u.path, "xl/worksheets/sheet\(i + 1).xml"]).out); sheets[n] = cells }
            for part in ["[Content_Types].xml", "_rels/.rels", "xl/styles.xml", "xl/_rels/workbook.xml.rels", "docProps/core.xml"] { parse(try Self.run(["-p", u.path, part.replacingOccurrences(of: "[", with: "\\[")]).out) }
        }
    }
    private static func run(_ a: [String]) throws -> (out: Data, code: Int32) {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/unzip"); p.arguments = a; p.standardOutput = pipe
        try p.run()
        let d = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (d, p.terminationStatus)
    }
    private func parse(_ d: Data) { let x = XMLParser(data: d); x.delegate = self; #expect(x.parse(), "\(x.parserError.debugDescription)") }
    func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) {
        words = ""
        if e == "sheet", let n = a["name"] { names.append(n) }
        if e == "c", let r = a["r"] { cell = (r, Cell(style: Int(a["s"] ?? "0")!)) }
    }
    func parser(_ p: XMLParser, foundCharacters s: String) { words += s }
    func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) {
        switch e {
        case "t": cell?.c.text = words
        case "v": cell?.c.value = words
        case "f": cell?.c.formula = words
        case "c": if let cell { cells[cell.ref] = cell.c }; cell = nil
        default: break
        }
    }
    func column(_ sheet: String, _ name: String, head: Int = 1) -> [Cell] {
        guard let s = sheets[sheet], let c = s.first(where: { $0.value.text == name && $0.key.filter(\.isNumber) == "\(head)" })?.key.filter(\.isLetter) else { return [] }
        let last = s.keys.compactMap { Int($0.filter(\.isNumber)) }.max() ?? 0
        return last <= head ? [] : ((head + 1)...last).map { s["\(c)\($0)"] ?? Cell() }
    }
    var allText: String { sheets.values.flatMap { $0.values.compactMap(\.text) }.joined(separator: "\n") }
}

/// Fields of a CSV by the rules of RFC 4180, written for this test.
private func readCSV(_ s: String) -> [[String]] {
    var rows: [[String]] = [[]], field = "", quoted = false, c = Array(s.unicodeScalars)[...]
    while let x = c.popFirst() {
        if quoted { if x == "\"" { if c.first == "\"" { field.append("\""); c.removeFirst() } else { quoted = false } } else { field.unicodeScalars.append(x) } }
        else if x == "\"" { quoted = true }
        else if x == "," { rows[rows.count - 1].append(field); field = "" }
        else if x == "\r", c.first == "\n" { c.removeFirst(); rows[rows.count - 1].append(field); field = ""; rows.append([]) }
        else { field.unicodeScalars.append(x) }
    }
    return rows.filter { !$0.isEmpty }
}

private func pages(_ d: Data) throws -> [String] { let p = try #require(PDFDocument(data: d)); return (0..<p.pageCount).map { p.page(at: $0)?.string ?? "" } }

@Suite struct ExportTests {
    /// Doors with every awkward thing in them.
    static func awkward(accepted: Bool = true) -> Takeoff {
        var a = opening(1, tag: "=1+1", into: "रसोई", from: "Living, \"main\"\nhall", accepted: accepted), b = opening(2, tag: "0012", left: false, accepted: accepted), c = opening(3, tag: "D4", .unequal, width: 1200, accepted: accepted)
        a.make = "Teak & <glass>, ₹ \"special\""; a.decision.note = "+91 call\tfirst"; b.make = "-flush"; c.decision.lock = "@home"
        return takeoff([a, b, c], setup: .ready { $0.rules.leafRate = rs("420"); $0.rules.frameRate = rs("135"); $0.rules.hingeRate = rs("90.50"); $0.terms.discount = 5; $0.terms.number = "7" })
    }

    @Test func everyWriterTellsTheSameStory() throws {
        let t = Self.awkward(), book = try Book(OrderExport.workbook(t).data()), csv = readCSV(OrderExport.csv(t))
        #expect(t.isFinal(.order) && t.isFinal(.quotation) && book.order == ["Order", "Every door", "Fittings", "Prices", "Frame cutting"])
        // Quantities.
        let n = t.order.lines.map { String($0.quantity) }
        #expect(csv.dropFirst().map { $0[8] } == n)
        let written: [String] = book.column("Order", "Quantity", head: 5).prefix(3).compactMap { $0.value }
        #expect(written == n)
        // Every door once, under its own number.
        #expect(book.column("Every door", "Door").map(\.value) == t.openings.map { "\($0.id)" })
        // Money: numbers with two decimals and a formula beside them, never words.
        let amounts = book.column("Order", "Amount", head: 5).prefix(3)
        #expect(amounts.map(\.value) == t.order.lines.map { $0.amount!.rupees.fixed(2) } && amounts.allSatisfy { $0.formula != nil && $0.style == 7 })
        let prices = book.column("Prices", "Amount"), q = try #require(t.quote)
        #expect(prices.suffix(5).map(\.value) == [q.goods, q.discount, q.net, q.tax, q.payable].map { $0.rupees.fixed(2) })
        // The printed quotation shows the same lines and the same total, in figures and words.
        let quote = try pages(Quotation.pdf(t)).joined()
        for l in t.order.lines { #expect(quote.contains(l.amount!.text())) }
        #expect(quote.contains(q.payable.text()) && quote.replacingOccurrences(of: "\n", with: " ").contains(q.payable.words.prefix(24)))
        #expect(try pages(OrderSheet.pdf(t)).joined().contains(q.goods.text()))
    }

    /// Worked out again from the formulas, the workbook says what it shows.
    @Test func formulasAgreeWithTheirValues() throws {
        let t = Self.awkward(), s = try #require(try Book(OrderExport.workbook(t).data()).sheets["Prices"])
        func value(_ ref: String) -> Decimal { Decimal(string: s[ref]?.value ?? "") ?? 0 }
        /// Enough of a spreadsheet for these formulas: sums of products of cells, rounding and column totals.
        func work(_ f: String) -> Decimal {
            if f.hasPrefix("SUM(") { let r = f.dropFirst(4).dropLast().split(separator: ":"), c = r[0].filter(\.isLetter); return (Int(r[0].filter(\.isNumber))!...Int(r[1].filter(\.isNumber))!).reduce(0) { $0 + value("\(c)\($1)") } }
            if f.hasPrefix("ROUND(("), let e = f.range(of: ")/"), let z = f.range(of: ",0)*") {
                let step = Decimal(string: String(f[e.upperBound..<z.lowerBound]))!
                return Trade.round(work(String(f[f.index(f.startIndex, offsetBy: 7)..<e.lowerBound])) / step, 0) * step
            }
            if f.hasPrefix("ROUND(") { let b = f.dropFirst(6).dropLast(3).split(separator: "/"); return Trade.round(work(String(b[0])) / Decimal(string: String(b[1]))!) }
            return f.replacingOccurrences(of: ")", with: "").replacingOccurrences(of: "-", with: "+-").split(separator: "+").reduce(0) { sum, term in
                let minus = term.hasPrefix("-")
                let v = term.drop { $0 == "-" }.split(separator: "*").reduce(Decimal(1)) { $0 * ($1.first!.isLetter ? value(String($1)) : Decimal(string: String($1))!) }
                return sum + (minus ? -v : v)
            }
        }
        let formulas = s.filter { $0.value.formula != nil }
        #expect(formulas.count >= 10)
        for (ref, c) in formulas { #expect(work(c.formula!) == value(ref), "\(ref) = \(c.formula!)") }
    }

    @Test func awkwardWordsStayWords() throws {
        let t = Self.awkward(), book = try Book(OrderExport.workbook(t).data()), csv = readCSV(OrderExport.csv(t))
        #expect(OrderExport.csv(t).hasPrefix("\u{FEFF}Tag,"))
        #expect(csv.allSatisfy { $0.count == csv[0].count })
        #expect(csv.dropFirst().map { $0[0] }.sorted() == ["'=1+1", "0012", "D4"])
        #expect(csv.contains { $0[13] == "Teak & <glass>, ₹ \"special\"" } && csv.contains { $0[13] == "'-flush" })
        #expect(book.column("Every door", "Tag").map(\.text) == ["=1+1", "0012", "D4"] && book.column("Every door", "Tag").allSatisfy { $0.formula == nil && $0.value == nil })
        #expect(book.column("Every door", "Opens into")[0].text == "रसोई" && book.column("Every door", "Note")[0].text == "+91 call\tfirst")
        #expect(try pages(DoorLabels.pdf(t)).joined().contains("रसोई"))
    }

    /// While anything is open every page, sheet and label says so. When it is settled none of them does.
    @Test func draftsSaySoEverywhere() throws {
        let many = (1...60).map { opening($0, tag: "D\($0)", accepted: false) }
        let draft = takeoff(many, setup: .ready { $0.rules.leafRate = rs("400"); $0.rules.frameRate = .zero; $0.rules.hingeRate = .zero }), ready = takeoff(many.map { var o = $0; o.review = .accepted; return o }, setup: draft.setup)
        #expect(!draft.isFinal(.order) && ready.isFinal(.order) && ready.isFinal(.quotation))
        for (name, write) in [("order", { OrderSheet.pdf($0) }), ("quotation", { Quotation.pdf($0) }), ("cutting", { CuttingSheet.pdf($0) }), ("labels", { DoorLabels.pdf($0) })] as [(String, (Takeoff) -> Data)] {
            let a = try pages(write(draft)), b = try pages(write(ready))
            // Sixty doors alike are cut from a few bars, so that list may fit one page.
            #expect((a.count > 1 || name == "cutting") && a.allSatisfy { $0.contains("DRAFT") }, "\(name)")
            #expect(!b.isEmpty && b.allSatisfy { !$0.contains("DRAFT") }, "\(name)")
        }
        let words = { (s: String) in s.components(separatedBy: "DRAFT").count - 1 }
        #expect(try words(pages(DoorLabels.pdf(draft)).joined()) >= 60, "each label is cut out by itself")
        let book = try Book(OrderExport.workbook(draft).data()), good = try Book(OrderExport.workbook(ready).data())
        for s in ["Order", "Fittings", "Prices", "Frame cutting"] { #expect(book.sheets[s]?["A1"]?.text?.hasPrefix("DRAFT") == true, "\(s)") }
        #expect(book.column("Every door", "Status").allSatisfy { $0.text == "DRAFT" } && book.order.last == "Settle first")
        #expect(!good.allText.contains("DRAFT") && !good.order.contains("Settle first"))
        #expect(readCSV(OrderExport.csv(draft)).dropFirst().allSatisfy { $0[15] == "draft" && $0[16].contains("checked by a person") })
    }

    @Test func longListsKeepTheirHeadingsAndTotals() throws {
        for n in [1, 17, 18, 19, 36, 37, 240] {
            let t = takeoff((1...n).map { opening($0, tag: "D\($0)", width: 700 + Double($0 % 9) * 50) }, setup: .ready { $0.rules.leafRate = rs("400"); $0.rules.frameRate = rs("1"); $0.rules.hingeRate = rs("1"); $0.terms.address = "Shop 4, Main Road\nFaridabad\nHaryana 121001"; $0.terms.number = "2026/12/0045"; $0.terms.revision = "C" })
            let q = try pages(Quotation.pdf(t)), o = try pages(OrderSheet.pdf(t)), total = try #require(t.quote).payable.text()
            #expect(q.allSatisfy { $0.contains("Haryana 121001") && $0.contains("2026/12/0045") }, "\(n)")
            #expect(q.filter { $0.contains(total) }.count == 1)
            // The page with the total has a door on it too.
            #expect(q.first { $0.contains(total) }?.contains("single door") == true, "\(n) doors: the total stands alone")
            #expect(q.enumerated().allSatisfy { $1.contains("Page \($0 + 1) of \(q.count)") } && o.enumerated().allSatisfy { $1.contains("Page \($0 + 1) of \(o.count)") })
            for i in 1...n { #expect(o.joined(separator: "\n").contains("D\(i)")) }
            #expect(try pages(DoorLabels.pdf(t)).count == (n + 11) / 12)
        }
    }

    @Test func everyBarAddsUpInTheWorkbook() throws {
        var s = Setup.ready()
        s.rules.stock = [4270]; s.rules.rack = [CutList.Bar(length: 3050, available: 2)]; s.rules.endTrim = 10
        let t = takeoff((1...7).map { opening($0, tag: "D\($0 % 3)") }, setup: s), book = try Book(OrderExport.workbook(t).data())
        let check = book.column("Frame cutting", "Check").prefix(t.cutting.bars), listed = book.column("Frame cutting", "Cut into").prefix(t.cutting.bars)
        #expect(check.count == t.cutting.bars && check.allSatisfy { Double($0.value ?? "1") == 0 && $0.formula != nil })
        #expect(listed.reduce(0) { $0 + ($1.text ?? "").components(separatedBy: " + ").count } == 21)
        // The drawing lists the same bars.
        let drawn = try pages(CuttingSheet.pdf(t)).joined()
        #expect(drawn.contains("\(t.cutting.bars) bars") && t.cutting.patterns.allSatisfy { drawn.contains("\($0.count) x") })
        // Timber that runs out is said in both.
        s.rules.stock = []
        let short = takeoff((1...7).map { opening($0, tag: "D1") }, setup: s)
        #expect(!short.cutting.short.isEmpty)
        #expect(try Book(OrderExport.workbook(short).data()).allText.contains("Not enough timber"))
        #expect(try pages(CuttingSheet.pdf(short)).joined().contains("isn't enough timber"))
    }

    /// Reasons for leaving doors out and names of suppliers are the firm's own business.
    @Test func clientsSeeNothingPrivate() throws {
        var out = opening(9, tag: "D9")
        out.review = .rejected; out.decision.reason = "By others"; out.decision.note = "Client pays late"
        let doors = [opening(1, tag: "SD1", .sliding, width: 2400), out], line = Order(doors).lines[0].id
        let t = takeoff(doors, setup: .ready { $0.prices = [LinePrice(line: line, supplier: "Secret Aluminium", price: rs("12650"))] })
        let text = try pages(Quotation.pdf(t)).joined()
        #expect(t.isFinal(.quotation) && !text.contains("Secret") && !text.contains("By others") && !text.contains("late") && !text.contains("D9"))
        // The firm's own workbook has all of it.
        let book = try Book(OrderExport.workbook(t).data()).allText
        #expect(book.contains("Secret Aluminium") && book.contains("By others") && book.contains("Client pays late"))
    }

    @Test func labelsCanBeToldApart() throws {
        let t = takeoff([opening(1, tag: "D1"), opening(2, tag: "D1")], [opening(1, tag: "D1")], copies: [2, 1]), text = try pages(DoorLabels.pdf(t)).joined(separator: "\n")
        for s in ["Door 1001, 1 of 2", "Door 1001, 2 of 2", "Door 1002, 1 of 2", "Door 1002, 2 of 2", "Door 2001", "Floor 1", "Floor 2"] { #expect(text.contains(s), "\(s)") }
        #expect(DoorLabels.pdf(takeoff([])).isEmpty)
    }

    @Test func writingTwiceGivesTheSame() {
        let t = Self.awkward()
        #expect(OrderExport.workbook(t).data() == OrderExport.workbook(t).data() && OrderExport.csv(t) == OrderExport.csv(t))
        #expect(Zip.crc(Data("123456789".utf8)) == 0xCBF4_3926)
    }

    @Test func emptyOrdersStillMakeSense() throws {
        let t = takeoff([])
        #expect(readCSV(OrderExport.csv(t)).count == 1)
        #expect(try Book(OrderExport.workbook(t).data()).order.first == "Order")
        #expect(try pages(OrderSheet.pdf(t)).count == 1)
    }
}
