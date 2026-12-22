import Foundation
import Testing
@testable import LintelCore

@Suite struct DimensionTests {
    @Test(arguments: [
        ("9'-9\"", 2971.8), ("3'-4½\"", 1028.7), ("18'-10 1/2\"", 5753.1), ("6'", 1828.8), ("4\"", 101.6), ("3’-0”", 914.4), ("0'-9\"", 228.6), ("2100 mm", 2100), ("90cm", 900), ("2.1m", 2100),
    ]) func exact(text: String, mm: Double) {
        guard case .exact(let v)? = Dimension.parse(text) else { Issue.record("\(text) not read"); return }
        #expect(abs(v - mm) < 0.1)
    }

    @Test(arguments: [("900", 900.0), ("1,200", 1200), ("3.60", 3.6), ("3,6", 3.6)]) func bare(text: String, v: Double) {
        #expect(Dimension.parse(text) == .bare(v))
    }

    @Test(arguments: ["D1", "BEDROOM", "", "'", "\"", "1:50", "A-101", "12.5.3", "x", "3'-x\"", "٣٤"]) func notSizes(text: String) {
        #expect(Dimension.parse(text) == nil)
    }

    @Test func doorSizes() throws {
        let a = try #require(Dimension.size("1000 x 2100"))
        #expect(a.width == .bare(1000) && a.height == .bare(2100))
        let b = try #require(Dimension.size("3'-0\" X 7'-0\""))
        #expect(abs(b.width.millimetres(assuming: .metres) - 914.4) < 0.1)
        #expect(Dimension.size("10'-9\"") == nil)
    }

    @Test func feetForPeople() {
        #expect(Dimension.feetText(914.4) == "3'-0\"")
        #expect(Dimension.feetText(1028.7) == "3'-4½\"")
        #expect(Dimension.feetText(609) == "2'-0\"")
    }
}

@Suite struct TagTests {
    @Test(arguments: [("D1", "D1"), ("d-01", "D1"), ("SD 2", "SD2"), ("(FD.3)", "FD3"), ("D12A", "D12A")]) func reads(text: String, name: String) {
        #expect(TagReader.name(text) == name)
    }
    @Test(arguments: ["W1", "V2", "D", "DINING", "KW1", "A1", "D1234", "DATE", "1D"]) func ignores(text: String) {
        #expect(TagReader.name(text) == nil)
    }

    @Test func roomNames() {
        func read(_ s: String) -> [String] { RoomReader.rooms(Drawing(texts: [TextRun(s, box: Box([.zero, Point(10, 10)]), height: 10)])).map(\.name) }
        #expect(read("MASTER BEDROOM") == ["Master Bedroom"])
        #expect(read("DRAWING ROOM") == ["Drawing Room"])
        #expect(read("GROUND FLOOR PLAN, 3 BED").isEmpty)
        #expect(read("9'-9\"").isEmpty)
    }
}

@Suite struct FileTests {
    @Test func dxfMirroredBlocksKeepTheirHand() throws {
        // One door block placed four ways: as drawn, mirrored by scale, mirrored by extrusion, and turned.
        func insert(_ x: Double, _ extra: String) -> String { "0\nINSERT\n8\nDOORS\n2\nDOOR\n10\n\(x)\n20\n0\n\(extra)" }
        let text = """
        0\nSECTION\n2\nHEADER\n9\n$INSUNITS\n70\n4\n0\nENDSEC
        0\nSECTION\n2\nBLOCKS\n0\nBLOCK\n2\nDOOR\n10\n0\n20\n0
        0\nLINE\n8\n0\n10\n0\n20\n0\n11\n0\n21\n900
        0\nARC\n8\n0\n10\n0\n20\n0\n40\n900\n50\n0\n51\n90
        0\nENDBLK\n0\nENDSEC
        0\nSECTION\n2\nENTITIES
        \(insert(0, "41\n1\n"))\(insert(5000, "41\n-1\n"))\(insert(-10000, "230\n-1\n"))\(insert(15000, "50\n90\n"))0\nENDSEC\n0\nEOF
        """
        let d = try DXFReader.read(Data(text.utf8))
        #expect(d.millimetresPerUnit == 1)
        #expect(d.arcCount == 4)
        #expect(d.layers.contains("DOORS"))
        var hands: [Double: Closing] = [:]
        for s in SwingFinder(d, millimetresPerUnit: 1).swings() { hands[(s.leaf.hinge.x / 1000).rounded() * 1000] = s.leaf.closing }
        #expect(hands[0] == .clockwise)
        #expect(hands[5000] == .anticlockwise)
        #expect(hands[10000] == .anticlockwise)
        #expect(hands[15000] == .clockwise)
    }

    @Test func dxfBulgeIsAQuarterCircle() throws {
        let bulge = tan(Double.pi / 8)
        let text = "0\nSECTION\n2\nENTITIES\n0\nLWPOLYLINE\n8\n0\n90\n2\n70\n0\n10\n900\n20\n0\n42\n\(bulge)\n10\n0\n20\n900\n0\nENDSEC\n0\nEOF\n"
        guard case .arc(let a)? = try DXFReader.read(Data(text.utf8)).strokes.first?.shape else { Issue.record("not an arc"); return }
        #expect(a.center.length < 1e-6 && abs(a.radius - 900) < 1e-6)
    }

    @Test func dxfSkipsHiddenLayersAndReadsNotes() throws {
        let text = """
        0\nSECTION\n2\nTABLES\n0\nTABLE\n2\nLAYER\n0\nLAYER\n2\nOLD\n70\n1\n62\n7\n0\nLAYER\n2\nOFF\n70\n0\n62\n-7\n0\nENDTAB\n0\nENDSEC
        0\nSECTION\n2\nENTITIES\n0\nLINE\n8\nOLD\n10\n0\n20\n0\n11\n5\n21\n0\n0\nLINE\n8\nOFF\n10\n0\n20\n0\n11\n5\n21\n0
        0\nLINE\n8\n0\n10\n0\n20\n0\n11\n5\n21\n0\n0\nMTEXT\n8\n0\n10\n0\n20\n0\n40\n2\n71\n5\n1\n{\\fArial|b1;BED}\\PROOM\n0\nENDSEC\n0\nEOF
        """
        let d = try DXFReader.read(Data(text.utf8))
        #expect(d.lineCount == 1)
        #expect(d.texts.map(\.text) == ["BED", "ROOM"])
    }

    @Test func damagedFilesExplainThemselves() {
        #expect(throws: ImportError.self) { try DXFReader.read(Data("hello".utf8)) }
        #expect(throws: ImportError.self) { try PDFReader.read(Data("%PDF-1.4 nonsense".utf8)) }
        #expect(throws: ImportError.self) { try SVGReader.read(Data("<svg><path".utf8)) }
        #expect(throws: ImportError.unsupported("dwg")) { try DrawingFile.read(Data(), fileExtension: "dwg") }
        #expect(ImportError.unsupported("dwg").localizedDescription.contains("DXF"))
    }

    @Test func randomBytesNeverCrashAReader() {
        var seed: UInt64 = 3
        func byte() -> UInt8 { seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return UInt8(truncatingIfNeeded: seed >> 33) }
        let codes = [0, 10, 20, 40, 42, 50, 70, 41, 2, 230, 71, 44]
        let kinds = ["LINE", "ARC", "INSERT", "LWPOLYLINE", "POLYLINE", "VERTEX", "SEQEND", "SECTION", "ENDSEC", "BLOCK", "ENDBLK", "ELLIPSE", "SPLINE", "MTEXT", "ENTITIES", "nan", "inf", "-1e308", "0", "7"]
        for _ in 0..<150 {
            let body = (0..<120).map { _ in "\(codes[Int(byte()) % codes.count])\n\(kinds[Int(byte()) % kinds.count])" }.joined(separator: "\n")
            _ = try? DXFReader.read(Data("0\nSECTION\n2\nBLOCKS\n\(body)\n0\nENDSEC\n0\nSECTION\n2\nENTITIES\n\(body)\n0\nENDSEC\n".utf8))
            let path = String((0..<80).map { _ in Array("MmLlCcAaZz0123456789.-, eQqSsHhVv")[Int(byte()) % 33] })
            _ = try? SVGReader.read(Data("<svg viewBox='0 0 9 9'><path d='\(path)'/></svg>".utf8))
        }
    }

    @Test func pdfPagesAreListed() throws {
        let data = try Data(contentsOf: repo.appendingPathComponent("Sources/LintelApp/Resources/Sample flat.pdf"))
        let pages = try PDFReader.pages(of: data)
        #expect(pages.count == 1)
        #expect(pages[0].size.width > pages[0].size.height)
    }
}

@Suite struct ScaleTests {
    @Test func dimensionsGiveThePlotScale() throws {
        let s = try #require(ScaleReader.read(sample("pdf")))
        #expect(abs(s.millimetresPerUnit / (50 * 25.4 / 72) - 1) < 1e-9)
        #expect(s.ratio(paperUnit: ScaleReader.paperPoint) == "1:50")
        guard case .dimensions(let agree, _, nil) = s.source else { Issue.record("wrong source"); return }
        #expect(agree >= 10)
        #expect(s.isTrusted)
    }

    @Test func roomSizesGiveTheScaleWhenNothingIsDimensioned() throws {
        // Four rooms side by side, 25 units to the metre, with their sizes written in them and a stray line in one.
        var b = DrawingBuilder(), x = 0.0
        for (w, h) in [(3700.0, 2770.0), (3855, 2770), (1910, 2770), (1520, 1610)] {
            let p = [Point(x, 0), Point(x + w, 0), Point(x + w, h), Point(x, h), Point(x, 0)].map { $0 * 0.025 }
            for (a, c) in zip(p, p.dropFirst()) { b.line(a, c, source: b.newSource()) }
            let c = Point(x + w * 0.45, h * 0.55) * 0.025
            b.texts.append(TextRun("\(Int(w))x\(Int(h))", box: Box([c + Point(-8, -1), c + Point(8, 1)]), height: 2))
            x += w + 115
        }
        b.line(Point(20, 60), Point(70, 60), source: b.newSource())
        let s = try #require(ScaleReader.read(b.finish()))
        #expect(s.source == .rooms(agreeing: 4, read: 4))
        #expect(abs(s.millimetresPerUnit - 40) < 0.2)
        #expect(s.isTrusted)
    }

    @Test func scaleIsBorrowedOnlyFromSheetsPlottedAlike() throws {
        var d = try sample("pdf")
        let real = 50 * 25.4 / 72
        let good = try #require(ScaleReader.borrow(Scale(millimetresPerUnit: real, source: .dimensions(agreeing: 9, read: 9, doubt: nil)), from: "Sheet 2", for: d))
        #expect(good.isTrusted)
        // With no sizes to confirm it, the borrowed scale is used but not vouched for.
        d.texts = []
        let bare = try #require(ScaleReader.borrow(good, from: "Sheet 2", for: d))
        #expect(!bare.isTrusted && bare.millimetresPerUnit == real)
        // Doors a third of their proper size mean the sheet is at another scale.
        #expect(ScaleReader.borrow(Scale(millimetresPerUnit: real / 3, source: .file), from: "Sheet 2", for: d) == nil)
    }

    @Test func sheetTitles() throws {
        #expect(try SheetTitle.read(sample("pdf")) == "Ground Floor Plan")
        #expect(SheetTitle.read(Drawing()) == nil)
    }

    @Test func dxfUnitsAreUsed() throws {
        #expect(try ScaleReader.read(sample("dxf")) == Scale(millimetresPerUnit: 1, source: .file))
    }

    @Test func doorsAreTheLastResortAndNotTrusted() throws {
        var d = try sample("pdf")
        d.texts = []
        let s = try #require(ScaleReader.read(d))
        guard case .doors = s.source else { Issue.record("wrong source"); return }
        #expect(!s.isTrusted)
        #expect(abs(s.millimetresPerUnit / 17.6389 - 1) < 0.2)
    }

    @Test func noteIsUsedWhenThereAreNoDimensions() throws {
        var d = try sample("pdf")
        d.texts = d.texts.filter { $0.text.contains("1:50") }
        let s = try #require(ScaleReader.read(d))
        #expect(s.source == .note("1:50"))
        #expect(abs(s.millimetresPerUnit - 17.6389) < 0.001)
    }
}
