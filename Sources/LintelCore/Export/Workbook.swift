import Foundation

/// Writes a small .xlsx file. The format is a zip of XML, so this needs no library.
public struct Workbook: Sendable {
    public indirect enum Cell: Sendable {
        case text(String)
        /// Breaks into lines within its column.
        case wrapped(String)
        case heading(String)
        case title(String)
        /// White on red.
        case draft(String)
        case number(Double, decimals: Int = 0)
        /// Millimetres and door numbers, which nobody writes with a comma.
        case size(Double)
        case decimal(Decimal)
        case money(Money)
        case total(Double, decimals: Int = 0)
        case moneyTotal(Money)
        /// A formula and its value, which is shown until the spreadsheet works it out again.
        case formula(String, Cell)
        case empty
    }

    public struct Sheet: Sendable {
        public var name: String
        public var widths: [Double]
        public var rows: [[Cell]]
        /// Rows above this stay in view while scrolling, and are repeated on every printed page. Zero for none.
        public var frozen: Int
        /// Row 1 gets sort and filter buttons.
        public var filter: Bool

        public init(name: String, widths: [Double], rows: [[Cell]], frozen: Int = 0, filter: Bool = false) {
            self.name = name; self.widths = widths; self.rows = rows; self.frozen = frozen; self.filter = filter
        }
    }

    public var sheets: [Sheet]
    public var title: String
    public var date: Date
    public init(_ sheets: [Sheet], title: String = "", date: Date = Date(timeIntervalSince1970: 0)) { self.sheets = sheets; self.title = title; self.date = date }

    static func escape(_ s: String) -> String {
        // A cell holds 32,767 characters, and XML has no way to write control characters.
        String(String.UnicodeScalarView(s.unicodeScalars.filter { ($0.value >= 32 && $0.value != 0xFFFE && $0.value != 0xFFFF) || $0.value == 10 || $0.value == 9 }.prefix(32_000)))
            .replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    static func column(_ i: Int) -> String {
        var n = i + 1, s = ""
        while n > 0 { s = String(UnicodeScalar(UInt8(65 + (n - 1) % 26))) + s; n = (n - 1) / 26 }
        return s
    }

    private enum Style: Int { case plain, heading, whole, places, totalWhole, totalPlaces, size, money, moneyTotal, draft, wrapped, title }

    /// The number as it is written in the file, and the look it gets.
    private static func number(_ c: Cell) -> (String, Style)? {
        func text(_ v: Double) -> String { v == v.rounded() && abs(v) < 1e15 ? String(Int64(v)) : String(v) }
        func paise(_ m: Money) -> String { (m.paise < 0 ? "-" : "") + "\(m.paise.magnitude / 100)." + (m.paise.magnitude % 100 < 10 ? "0" : "") + "\(m.paise.magnitude % 100)" }
        switch c {
        case .number(let v, let d) where v.isFinite: return (text(v), d == 0 ? .whole : .places)
        case .total(let v, let d) where v.isFinite: return (text(v), d == 0 ? .totalWhole : .totalPlaces)
        case .size(let v) where v.isFinite: return (text(v), .size)
        case .decimal(let d): return (d.fixed(2), .places)
        case .money(let m): return (paise(m), .money)
        case .moneyTotal(let m): return (paise(m), .moneyTotal)
        default: return nil
        }
    }

    private func xml(_ sheet: Sheet) -> String {
        var s = #"<?xml version="1.0" encoding="UTF-8" standalone="yes"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetPr><pageSetUpPr fitToPage="1"/></sheetPr>"#
        if sheet.frozen > 0 {
            s += #"<sheetViews><sheetView workbookViewId="0"><pane ySplit="\#(sheet.frozen)" topLeftCell="A\#(sheet.frozen + 1)" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews>"#
        }
        s += "<cols>" + sheet.widths.enumerated().map { #"<col min="\#($0 + 1)" max="\#($0 + 1)" width="\#($1)" customWidth="1"/>"# }.joined() + "</cols><sheetData>"
        for (r, row) in sheet.rows.enumerated() {
            s += #"<row r="\#(r + 1)">"#
            for (c, cell) in row.enumerated() {
                let ref = Self.column(c) + String(r + 1)
                func words(_ t: String, _ style: Style) -> String { #"<c r="\#(ref)" s="\#(style.rawValue)" t="inlineStr"><is><t xml:space="preserve">\#(Self.escape(t))</t></is></c>"# }
                switch cell {
                case .text(let t): if !t.isEmpty { s += words(t, .plain) }
                case .wrapped(let t): s += words(t, .wrapped)
                case .heading(let t): s += words(t, .heading)
                case .title(let t): s += words(t, .title)
                case .draft(let t): s += words(t, .draft)
                case .empty: break
                case .formula(let f, let value):
                    if let (v, style) = Self.number(value) { s += #"<c r="\#(ref)" s="\#(style.rawValue)"><f>\#(Self.escape(f))</f><v>\#(v)</v></c>"# }
                default: if let (v, style) = Self.number(cell) { s += #"<c r="\#(ref)" s="\#(style.rawValue)"><v>\#(v)</v></c>"# }
                }
            }
            s += "</row>"
        }
        s += "</sheetData>"
        if sheet.filter, let head = sheet.rows.first, sheet.rows.count > 1 { s += #"<autoFilter ref="A1:\#(Self.column(head.count - 1))\#(sheet.rows.count)"/>"# }
        return s + #"<pageMargins left="0.4" right="0.4" top="0.5" bottom="0.6" header="0.3" footer="0.3"/><pageSetup paperSize="9" orientation="landscape" fitToHeight="0"/><headerFooter><oddFooter>&amp;L\#(Self.escape(title.replacingOccurrences(of: "&", with: "&&")))&amp;RPage &amp;P of &amp;N</oddFooter></headerFooter></worksheet>"#
    }

    public func data() -> Data {
        let head = #"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>"#, office = "http://schemas.openxmlformats.org/officeDocument/2006/relationships", kinds = "application/vnd.openxmlformats-officedocument.spreadsheetml"
        func sheetName(_ s: Sheet) -> String { Self.escape(String(s.name.prefix(31))) }
        var files: [(String, String)] = []
        files.append(("[Content_Types].xml", head + #"<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="\#(kinds).sheet.main+xml"/><Override PartName="/xl/styles.xml" ContentType="\#(kinds).styles+xml"/><Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>"#
            + sheets.indices.map { #"<Override PartName="/xl/worksheets/sheet\#($0 + 1).xml" ContentType="\#(kinds).worksheet+xml"/>"# }.joined() + "</Types>"))
        files.append(("_rels/.rels", head + #"<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="\#(office)/officeDocument" Target="xl/workbook.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/></Relationships>"#))
        let when = ISO8601DateFormatter().string(from: date)
        files.append(("docProps/core.xml", head + #"<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"><dc:title>\#(Self.escape(title))</dc:title><dc:creator>Lintel</dc:creator><dcterms:created xsi:type="dcterms:W3CDTF">\#(when)</dcterms:created></cp:coreProperties>"#))
        let repeated = sheets.enumerated().filter { $1.frozen > 0 }.map { i, s in #"<definedName name="_xlnm.Print_Titles" localSheetId="\#(i)">'\#(sheetName(s).replacingOccurrences(of: "'", with: "''"))'!$\#(s.frozen):$\#(s.frozen)</definedName>"# }.joined()
        files.append(("xl/workbook.xml", head + #"<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="\#(office)"><sheets>"#
            + sheets.enumerated().map { #"<sheet name="\#(sheetName($1))" sheetId="\#($0 + 1)" r:id="rId\#($0 + 1)"/>"# }.joined() + "</sheets>" + (repeated.isEmpty ? "" : "<definedNames>\(repeated)</definedNames>") + #"<calcPr calcId="0" fullCalcOnLoad="1"/></workbook>"#))
        files.append(("xl/_rels/workbook.xml.rels", head + #"<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">"#
            + sheets.indices.map { #"<Relationship Id="rId\#($0 + 1)" Type="\#(office)/worksheet" Target="worksheets/sheet\#($0 + 1).xml"/>"# }.joined()
            + #"<Relationship Id="rId\#(sheets.count + 1)" Type="\#(office)/styles" Target="styles.xml"/></Relationships>"#))
        files.append(("xl/styles.xml", head + Self.styles))
        for (i, s) in sheets.enumerated() { files.append(("xl/worksheets/sheet\(i + 1).xml", xml(s))) }
        return Zip.store(files.map { ($0.0, Data($0.1.utf8)) })
    }

    /// Rupees grouped in lakhs and crores, which takes a separate pattern for each length of number.
    private static let rupees = #"[&gt;=10000000]&quot;₹&quot;##\,##\,##\,##0.00;[&gt;=100000]&quot;₹&quot;##\,##\,##0.00;&quot;₹&quot;##,##0.00"#

    private static var styles: String {
        func font(_ size: Int, _ bold: Bool, _ white: Bool = false) -> String { "<font>" + (bold ? "<b/>" : "") + #"<sz val="\#(size)"/>"# + (white ? #"<color rgb="FFFFFFFF"/>"# : "") + #"<name val="Calibri"/></font>"# }
        func fill(_ c: String) -> String { #"<fill><patternFill patternType="solid"><fgColor rgb="\#(c)"/></patternFill></fill>"# }
        // One entry for each `Style`, in its order.
        let looks = [
            "<xf/>", #"<xf fontId="1" fillId="2" applyFont="1" applyFill="1"/>"#, #"<xf numFmtId="3" applyNumberFormat="1"/>"#, #"<xf numFmtId="4" applyNumberFormat="1"/>"#,
            #"<xf numFmtId="3" fontId="2" borderId="1" applyNumberFormat="1" applyFont="1" applyBorder="1"/>"#, #"<xf numFmtId="4" fontId="2" borderId="1" applyNumberFormat="1" applyFont="1" applyBorder="1"/>"#,
            #"<xf numFmtId="1" applyNumberFormat="1"/>"#, #"<xf numFmtId="164" applyNumberFormat="1"/>"#, #"<xf numFmtId="164" fontId="2" borderId="1" applyNumberFormat="1" applyFont="1" applyBorder="1"/>"#,
            #"<xf fontId="1" fillId="3" applyFont="1" applyFill="1"/>"#, #"<xf applyAlignment="1"><alignment vertical="top" wrapText="1"/></xf>"#, #"<xf fontId="3" applyFont="1"/>"#,
        ]
        return #"<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><numFmts count="1"><numFmt numFmtId="164" formatCode="\#(rupees)"/></numFmts>"#
            + #"<fonts count="4">"# + font(11, false) + font(11, true, true) + font(11, true) + font(14, true) + "</fonts>"
            + #"<fills count="4"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill>"# + fill("FF171717") + fill("FFD9000D") + "</fills>"
            + #"<borders count="2"><border/><border><top style="thin"><color rgb="FF171717"/></top></border></borders><cellStyleXfs count="1"><xf/></cellStyleXfs><cellXfs count="\#(looks.count)">"# + looks.joined() + "</cellXfs></styleSheet>"
    }
}

/// The plainest possible zip: every file stored as it is.
enum Zip {
    private static let table: [UInt32] = (0..<256).map { i in
        (0..<8).reduce(UInt32(i)) { c, _ in c & 1 == 1 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
    }

    static func crc(_ d: Data) -> UInt32 {
        ~d.reduce(0xFFFF_FFFF) { table[Int(($0 ^ UInt32($1)) & 0xFF)] ^ ($0 >> 8) }
    }

    static func store(_ files: [(name: String, data: Data)]) -> Data {
        var out = Data(), directory = Data()
        func put16(_ v: Int, _ d: inout Data) { withUnsafeBytes(of: UInt16(v).littleEndian) { d.append(contentsOf: $0) } }
        func put32(_ v: UInt32, _ d: inout Data) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        for f in files {
            let offset = UInt32(out.count), sum = crc(f.data), size = UInt32(f.data.count), name = Data(f.name.utf8)
            // Shared by the local header and the directory: version, flags (UTF-8), method, time, date (1 Jan 2026), checksum, sizes.
            var common = Data()
            put16(20, &common); put16(0x0800, &common); put16(0, &common); put16(0, &common); put16((46 << 9) | (1 << 5) | 1, &common)
            put32(sum, &common); put32(size, &common); put32(size, &common); put16(name.count, &common); put16(0, &common)
            put32(0x0403_4B50, &out); out.append(common); out.append(name); out.append(f.data)
            put32(0x0201_4B50, &directory); put16(20, &directory); directory.append(common)
            put16(0, &directory); put16(0, &directory); put16(0, &directory); put32(0, &directory); put32(offset, &directory); directory.append(name)
        }
        let start = UInt32(out.count)
        out.append(directory)
        put32(0x0605_4B50, &out); put16(0, &out); put16(0, &out); put16(files.count, &out); put16(files.count, &out)
        put32(UInt32(directory.count), &out); put32(start, &out); put16(0, &out)
        return out
    }
}
