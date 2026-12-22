import Foundation

/// Writes a small .xlsx file. The format is a zip of XML, so this needs no library.
public struct Workbook {
    public enum Cell {
        case text(String)
        case number(Double, decimals: Int = 0)
        case heading(String)
        case total(Double, decimals: Int = 0)
        case empty
    }

    public struct Sheet {
        public var name: String
        public var widths: [Double]
        public var rows: [[Cell]]
        /// Rows above this stay in view while scrolling. Zero for none.
        public var frozen: Int

        public init(name: String, widths: [Double], rows: [[Cell]], frozen: Int = 0) {
            self.name = name; self.widths = widths; self.rows = rows; self.frozen = frozen
        }
    }

    public var sheets: [Sheet]
    public init(_ sheets: [Sheet]) { self.sheets = sheets }

    static func escape(_ s: String) -> String {
        String(s.unicodeScalars.filter { $0.value >= 32 || $0.value == 10 || $0.value == 9 })
            .replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    static func column(_ i: Int) -> String {
        var n = i + 1, s = ""
        while n > 0 { s = String(UnicodeScalar(UInt8(65 + (n - 1) % 26))) + s; n = (n - 1) / 26 }
        return s
    }

    private func xml(_ sheet: Sheet) -> String {
        var s = #"<?xml version="1.0" encoding="UTF-8" standalone="yes"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">"#
        if sheet.frozen > 0 {
            s += #"<sheetViews><sheetView workbookViewId="0"><pane ySplit="\#(sheet.frozen)" topLeftCell="A\#(sheet.frozen + 1)" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews>"#
        }
        s += "<cols>" + sheet.widths.enumerated().map { #"<col min="\#($0 + 1)" max="\#($0 + 1)" width="\#($1)" customWidth="1"/>"# }.joined() + "</cols><sheetData>"
        for (r, row) in sheet.rows.enumerated() {
            s += #"<row r="\#(r + 1)">"#
            for (c, cell) in row.enumerated() {
                let ref = Self.column(c) + String(r + 1)
                func words(_ t: String, _ style: Int) -> String {
                    #"<c r="\#(ref)" s="\#(style)" t="inlineStr"><is><t xml:space="preserve">\#(Self.escape(t))</t></is></c>"#
                }
                switch cell {
                case .text(let t): s += words(t, 0)
                case .heading(let t): s += words(t, 1)
                case .number(let v, let d): s += #"<c r="\#(ref)" s="\#(d == 0 ? 2 : 3)"><v>\#(v)</v></c>"#
                case .total(let v, let d): s += #"<c r="\#(ref)" s="\#(d == 0 ? 4 : 5)"><v>\#(v)</v></c>"#
                case .empty: break
                }
            }
            s += "</row>"
        }
        return s + "</sheetData></worksheet>"
    }

    public func data() -> Data {
        let head = #"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>"#
        var files: [(String, String)] = []
        files.append(("[Content_Types].xml", head + #"<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>"#
            + sheets.indices.map { #"<Override PartName="/xl/worksheets/sheet\#($0 + 1).xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>"# }.joined() + "</Types>"))
        files.append(("_rels/.rels", head + #"<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>"#))
        files.append(("xl/workbook.xml", head + #"<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets>"#
            + sheets.enumerated().map { #"<sheet name="\#(Self.escape(String($1.name.prefix(31))))" sheetId="\#($0 + 1)" r:id="rId\#($0 + 1)"/>"# }.joined() + "</sheets></workbook>"))
        files.append(("xl/_rels/workbook.xml.rels", head + #"<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">"#
            + sheets.indices.map { #"<Relationship Id="rId\#($0 + 1)" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet\#($0 + 1).xml"/>"# }.joined()
            + #"<Relationship Id="rId\#(sheets.count + 1)" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>"#))
        files.append(("xl/styles.xml", head + #"<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><fonts count="3"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts><fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill><fill><patternFill patternType="solid"><fgColor rgb="FF171717"/></patternFill></fill></fills><borders count="2"><border/><border><top style="thin"><color rgb="FF171717"/></top></border></borders><cellStyleXfs count="1"><xf/></cellStyleXfs><cellXfs count="6"><xf/><xf fontId="1" fillId="2" applyFont="1" applyFill="1"/><xf numFmtId="3" applyNumberFormat="1"/><xf numFmtId="4" applyNumberFormat="1"/><xf numFmtId="3" fontId="2" borderId="1" applyNumberFormat="1" applyFont="1" applyBorder="1"/><xf numFmtId="4" fontId="2" borderId="1" applyNumberFormat="1" applyFont="1" applyBorder="1"/></cellXfs></styleSheet>"#))
        for (i, s) in sheets.enumerated() { files.append(("xl/worksheets/sheet\(i + 1).xml", xml(s))) }
        return Zip.store(files.map { ($0.0, Data($0.1.utf8)) })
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
