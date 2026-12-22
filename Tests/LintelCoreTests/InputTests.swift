import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import LintelCore

/// A PDF written out by hand, object by object, for things no ordinary writer will produce.
func handmadePDF(_ content: String, resources: String = "", catalog: String = "", extra: [String] = []) -> Data {
    let objects = ["<< /Type /Catalog /Pages 2 0 R \(catalog) >>", "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
                   "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 800 600] /Contents 4 0 R /Resources << /Font << /F1 << /Type /Font /Subtype /Type1 /BaseFont /Helvetica >> >> \(resources) >> >>",
                   "<< /Length \(content.utf8.count) >>\nstream\n\(content)\nendstream"] + extra
    var out = Data("%PDF-1.7\n".utf8), at: [Int] = []
    for (i, o) in objects.enumerated() { at.append(out.count); out.append(Data("\(i + 1) 0 obj\n\(o)\nendobj\n".utf8)) }
    let table = out.count
    out.append(Data(("xref\n0 \(objects.count + 1)\n0000000000 65535 f \n" + at.map { String(format: "%010d 00000 n \n", $0) }.joined() + "trailer << /Size \(objects.count + 1) /Root 1 0 R >>\nstartxref\n\(table)\n%%EOF").utf8))
    return out
}

private func svg(_ s: String) throws -> Drawing { try DrawingFile.read(Data(#"<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" xmlns:inkscape="http://www.inkscape.org/namespaces/inkscape" viewBox="0 0 1000 1000">\#(s)</svg>"#.utf8), fileExtension: "svg") }
private func segments(_ d: Drawing) -> [Segment] { d.strokes.compactMap { if case .line(let l) = $0.shape { l } else { nil } } }
private func dxf(_ entities: String, tables: String = "", blocks: String = "") throws -> Drawing {
    func section(_ n: String, _ body: String) -> String { body.isEmpty ? "" : "0\nSECTION\n2\n\(n)\n\(body)\n0\nENDSEC\n" }
    return try DrawingFile.read(Data((section("TABLES", tables) + section("BLOCKS", blocks) + section("ENTITIES", entities) + "0\nEOF\n").utf8), fileExtension: "dxf")
}
private func line(_ x: Double, layer: String = "A", space: Int = 0) -> String { "0\nLINE\n8\n\(layer)\n67\n\(space)\n10\n\(x)\n20\n0\n11\n\(x)\n21\n100" }

@Suite struct InputTests {
    /// Every one of these has to end in a sentence a person can act on, and the next file has to open as if nothing had happened.
    @Test func badFilesAreRefusedInPlainWords() throws {
        let good = try Data(contentsOf: repo.appendingPathComponent("Sources/LintelApp/Resources/Sample flat.pdf"))
        let cases: [(String, Data, String)] = [
            ("empty.pdf", Data(), "empty"), ("empty.dxf", Data(), "empty"), ("cut.pdf", good.prefix(300), "damaged"), ("words.pdf", Data("hello".utf8), "damaged"),
            ("cut.svg", Data("<svg><g>".utf8), "damaged"), ("page.svg", Data("<html><body/></html>".utf8), "isn't an SVG"), ("words.dxf", Data("hello\nthere".utf8), "isn't a DXF"),
            ("binary.dxf", Data("AutoCAD Binary DXF\r\n".utf8), "ASCII"), ("cut.png", Data([0x89, 0x50, 0x4E, 0x47, 13, 10, 26, 10, 0, 0]), "picture"), ("words.jpg", Data("hello".utf8), "picture"),
            ("plan.dwg", Data("AC1032".utf8), "DWG is a closed format"), ("plan.docx", Data("PK".utf8), "not .docx"),
        ]
        for (name, data, word) in cases {
            #expect { try DrawingFile.read(data, fileExtension: (name as NSString).pathExtension) } throws: { e in
                let said = e.localizedDescription
                return e is ImportError && said.contains(word) && said.hasSuffix(".") && !said.contains("Error Domain")
            }
        }
        #expect(!Plan.read(try DrawingFile.read(good, fileExtension: "pdf")).openings.isEmpty)
    }

    @Test func lockedFilesSaySo() throws {
        let out = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 200, height: 200)
        let c = CGContext(consumer: CGDataConsumer(data: out)!, mediaBox: &box, [kCGPDFContextUserPassword: "a", kCGPDFContextOwnerPassword: "b"] as CFDictionary)!
        c.beginPDFPage(nil); c.move(to: .zero); c.addLine(to: CGPoint(x: 100, y: 100)); c.strokePath(); c.endPDFPage(); c.closePDF()
        #expect(throws: ImportError.locked) { try DrawingFile.read(out as Data, fileExtension: "pdf") }
        #expect(throws: ImportError.locked) { try PDFReader.pages(of: out as Data) }
    }

    /// A blank page is an answer, and the same one in every format.
    @Test func blankFilesAreBlank() throws {
        let blank = [try DrawingFile.read(handmadePDF(""), fileExtension: "pdf"), try svg(""), try dxf(line(0, space: 1))]
        for d in blank {
            let p = Plan.read(d)
            #expect(d.strokes.isEmpty && p.openings.isEmpty && p.scale.source == .unknown)
            #expect(Takeoff.Sheet(name: "Sheet 1", plan: p).emptiness == "Sheet 1 is blank.")
        }
        #expect(blank[2].remarks.first?.contains("layout sheet") == true)
    }

    // MARK: - SVG

    @Test func reusedSymbolsAreDrawnWhereTheyAreUsed() throws {
        // The symbol comes after its use, is used twice, moved, turned and made larger, and holds another symbol.
        let d = try svg(##"<use href="#door" x="100" y="200"/><g transform="translate(500 0) scale(2)"><use xlink:href="#door" x="10" y="20" transform="rotate(90)"/></g><defs><symbol id="door"><line x1="0" y1="0" x2="50" y2="0" stroke="black"/><use href="#knob"/></symbol><g id="knob"><circle cx="5" cy="5" r="2" stroke="black"/></g></defs>"##)
        #expect(segments(d).count == 2 && d.arcCount == 2)
        let l = segments(d).sorted { $0.length < $1.length }
        #expect(l[0].a.distance(to: Point(100, -200)) < 1e-9 && l[0].b.distance(to: Point(150, -200)) < 1e-9)
        #expect(abs(l[1].length - 100) < 1e-9 && l[1].a.distance(to: Point(460, -20)) < 1e-9)
    }

    @Test func whatIsHiddenIsNotRead() throws {
        let one = #"<line x1="0" y1="0" x2="50" y2="0" stroke="black"/>"#
        for (name, s) in [
            ("display", #"<g inkscape:label="Old doors" style="display:none">\#(one)</g>"#), ("attribute", #"<g id="Old doors" display="none">\#(one)</g>"#), ("class", #"<style>/* x */ .st0{display:none;} .a,.b{stroke:#000}</style><g id="Old doors" class="st0">\#(one)</g>"#),
            ("visibility", #"<g visibility="hidden">\#(one)</g>"#), ("clear", #"<g opacity="0">\#(one)</g>"#), ("no ink", #"<g stroke="none" fill="none"><path d="M0 0 L50 0"/></g>"#), ("definitions", "<defs>\(one)</defs><clipPath>\(one)</clipPath><symbol>\(one)</symbol>"),
        ] {
            let d = try svg(s + #"<line x1="0" y1="9" x2="70" y2="9" stroke="black"/>"#)
            #expect(segments(d).map(\.length) == [70], "\(name)")
        }
        // Something inside a hidden group can still show itself.
        #expect(segments(try svg(#"<g visibility="hidden"><line x1="0" y1="0" x2="50" y2="0" stroke="black" visibility="visible"/></g>"#)).count == 1)
        #expect(try svg(#"<g inkscape:label="Old doors" style="display:none">\#(one)</g>"#).remarks == ["One hidden layer of this file was left out: Old doors."])
    }

    @Test func wordsAreWhereTheyAreWritten() throws {
        let d = try svg(##"<g font-size="20"><text x="500" y="100" text-anchor="middle">D1</text><text x="100" y="300"><tspan>BED</tspan> <tspan>ROOM</tspan><tspan x="100" dy="25">12'-0"</tspan></text><text x="0" y="0" display="none">NO</text></g>"##)
        #expect(d.texts.map(\.text) == ["D1", "BED ROOM", "12'-0\""])
        #expect(abs(d.texts[0].center.x - 500) < 1e-9 && abs(d.texts[0].height - 16) < 1e-9 && d.texts[2].box.minY == -325)
    }

    /// Ten levels of ten is ten billion marks. A symbol that contains itself never ends at all.
    @Test func symbolsThatMultiplyAreStopped() throws {
        let clock = ContinuousClock()
        var s = "<defs><g id=\"l0\"><line x1=\"0\" y1=\"0\" x2=\"5\" y2=\"0\" stroke=\"black\"/></g>"
        for i in 1...10 { s += "<g id=\"l\(i)\">" + String(repeating: "<use href=\"#l\(i - 1)\"/>", count: 10) + "</g>" }
        let took = clock.measure { #expect { try svg(s + "</defs><use href=\"#l10\"/>") } throws: { if case .tooLarge = $0 as? ImportError { true } else { false } } }
        #expect(took < .seconds(20))
        #expect(segments(try svg(##"<g id="a"><line x1="0" y1="0" x2="5" y2="0" stroke="black"/><use href="#a"/></g>"##)).count <= 13)

        var blocks = "0\nBLOCK\n2\nB0\n10\n0\n20\n0\n\(line(1))\n0\nENDBLK"
        for i in 1...9 { blocks += "\n0\nBLOCK\n2\nB\(i)\n10\n0\n20\n0\n" + (0..<12).map { "0\nINSERT\n2\nB\(i - 1)\n10\n\($0)\n20\n0" }.joined(separator: "\n") + "\n0\nENDBLK" }
        let dxfTook = clock.measure { #expect { try dxf("0\nINSERT\n2\nB9\n10\n0\n20\n0", blocks: blocks) } throws: { if case .tooLarge = $0 as? ImportError { true } else { false } } }
        #expect(dxfTook < .seconds(20))
        let itself = "0\nBLOCK\n2\nB\n10\n0\n20\n0\n\(line(1))\n0\nINSERT\n2\nB\n10\n1\n20\n0\n0\nENDBLK"
        #expect(try dxf("0\nINSERT\n2\nB\n10\n0\n20\n0", blocks: itself).lineCount <= 12)
        // A PDF form that draws itself.
        let form = "<< /Type /XObject /Subtype /Form /BBox [0 0 800 600] /Resources << /XObject << /X 5 0 R >> >> /Length 26 >>\nstream\n0 0 m 50 50 l S /X Do /X Do\nendstream"
        #expect(try DrawingFile.read(handmadePDF("/X Do", resources: "/XObject << /X 5 0 R >>", extra: [form]), fileExtension: "pdf").lineCount >= 1)
    }

    /// Reading a plan must not reach outside it.
    @Test func nothingIsFetched() throws {
        try inFolder { folder in
            let secret = folder.appendingPathComponent("secret.txt")
            try "SECRET".write(to: secret, atomically: true, encoding: .utf8)
            let bomb = #"<?xml version="1.0"?><!DOCTYPE svg [<!ENTITY s SYSTEM "file://\#(secret.path)"><!ENTITY a "aaaaaaaaaa"><!ENTITY b "&a;&a;&a;&a;&a;&a;&a;&a;&a;&a;"><!ENTITY c "&b;&b;&b;&b;&b;&b;&b;&b;&b;&b;">]><svg xmlns="http://www.w3.org/2000/svg"><image href="https://127.0.0.1:9/x.png" width="5" height="5"/><line x1="0" y1="0" x2="5" y2="0" stroke="black"/><text x="0" y="0">&s;</text></svg>"#
            let d = try? DrawingFile.read(Data(bomb.utf8), fileExtension: "svg")
            #expect(d?.texts.contains { $0.text.contains("SECRET") } != true)
        }
    }

    // MARK: - DXF

    @Test func layersThatAreOffStayOff() throws {
        let tables = "0\nTABLE\n2\nLAYER\n0\nLAYER\n2\nOFF\n62\n-7\n70\n0\n0\nLAYER\n2\nFROZEN\n62\n7\n70\n1\n0\nLAYER\n2\nON\n62\n7\n70\n0\n0\nENDTAB"
        let d = try dxf([line(1, layer: "OFF"), line(2, layer: "FROZEN"), line(3, layer: "FROZEN"), line(4, layer: "ON")].joined(separator: "\n"), tables: tables)
        #expect(d.lineCount == 1 && d.remarks == ["2 layers are switched off in this file and were left out: FROZEN, OFF."])
        // A symbol placed on a layer that is off goes with it.
        let block = "0\nBLOCK\n2\nB\n10\n0\n20\n0\n\(line(1, layer: "0"))\n0\nENDBLK"
        #expect(try dxf("0\nINSERT\n8\nOFF\n2\nB\n10\n0\n20\n0\n\(line(9, layer: "ON"))", tables: tables, blocks: block).lineCount == 1)
    }

    @Test func nonsenseNumbersDoNoHarm() throws {
        for bad in ["inf", "-inf", "nan", "1e308", "1e400", "", "abc", "--5"] {
            let d = try dxf(line(1) + "\n0\nLINE\n10\n\(bad)\n20\n0\n11\n5\n21\n5\n0\nARC\n10\n\(bad)\n20\n0\n40\n\(bad)\n50\n0\n51\n\(bad)\n0\nTEXT\n1\nD1\n10\n0\n20\n0\n40\n\(bad)")
            #expect(d.strokes.allSatisfy { $0.bounds.minX.isFinite && $0.bounds.maxX.isFinite && $0.length.isFinite }, "\(bad)")
            for o in Plan.read(d).openings { #expect(o.drawnWidth.isFinite) }
            _ = try svg(#"<line x1="\#(bad)" y1="0" x2="5" y2="0" stroke="black"/><circle cx="1" cy="1" r="\#(bad)" stroke="black"/><g transform="scale(\#(bad))"><rect width="5" height="5" stroke="black"/></g>"#)
        }
    }

    // MARK: - PDF

    @Test func pdfLayersThatAreOffStayOff() throws {
        func mark(_ name: String, _ y: Int, _ word: String) -> String { "/OC /\(name) BDC 10 \(y) m 100 \(y) l S BT /F1 12 Tf 1 0 0 1 200 \(y) Tm (\(word)) Tj ET EMC" }
        let content = [mark("Old", 100, "D8"), mark("New", 200, "D9"), mark("Both", 300, "D7"), "10 400 m 100 400 l S BT /F1 12 Tf 200 400 Td (D1) Tj ET", "/Form Do"].joined(separator: "\n")
        let form = "<< /Type /XObject /Subtype /Form /OC 5 0 R /BBox [0 0 800 600] /Length 24 >>\nstream\n10 500 m 100 500 l S    \nendstream"
        let extra = ["<< /Type /OCG /Name (OLD DOORS) >>", "<< /Type /OCG /Name (NEW DOORS) >>", "<< /Type /OCMD /OCGs [5 0 R 6 0 R] /P /AllOn >>", form]
        let resources = "/Properties << /Old 5 0 R /New 6 0 R /Both 7 0 R >> /XObject << /Form 8 0 R >>"
        func read(_ usual: String) throws -> (heights: [Double], words: [String], remarks: [String]) {
            let d = try DrawingFile.read(handmadePDF(content, resources: resources, catalog: "/OCProperties << /OCGs [5 0 R 6 0 R] /D << \(usual) >> >>", extra: extra), fileExtension: "pdf")
            return (segments(d).map { $0.a.y }.sorted(), d.texts.map(\.text).sorted(), d.remarks)
        }
        let on = try read("/Order [5 0 R 6 0 R]")
        #expect(on.heights == [100, 200, 300, 400, 500] && on.words == ["D1", "D7", "D8", "D9"] && on.remarks.isEmpty)
        let off = try read("/OFF [5 0 R]")
        #expect(off.heights == [200, 400] && off.words == ["D1", "D9"], "\(off)")
        #expect(off.remarks.first?.contains("OLD DOORS") == true)
        let base = try read("/BaseState /OFF /ON [6 0 R]")
        #expect(base.heights == [200, 400] && base.words == ["D1", "D9"])
    }

    /// Straight, cropped and turned, a page gives the same drawing.
    @Test func cropsAndTurnsDoNotMatter() throws {
        let known = KnownPlan.first
        for (turn, crop) in [(0, false), (90, false), (180, true), (270, true)] {
            var p = known
            p.dimensions = true
            let inner = p.pdf()
            let pdf = turned(inner, turn, crop: crop ? CGRect(x: 60, y: 40, width: 1080, height: 760) : nil)
            let plan = Plan.read(try DrawingFile.read(pdf, fileExtension: "pdf"))
            #expect(plan.openings.count == 3 && plan.scale.isTrusted, "\(turn)")
            #expect(plan.openings.map { ($0.drawnWidth / 10).rounded() * 10 }.sorted() == [800, 900, 1000], "\(turn): \(plan.openings.map(\.drawnWidth))")
            #expect(Dictionary(uniqueKeysWithValues: plan.openings.map { ($0.tag ?? "?", $0.closing) }) == ["D1": .clockwise, "D2": .anticlockwise, "D3": .clockwise], "\(turn)")
        }
    }

    /// Sets a page's rotation and crop with PDFKit, which is how a person would do it in Preview.
    private func turned(_ d: Data, _ degrees: Int, crop: CGRect?) -> Data {
        let doc = PDFKitDocument(d), page = doc.page
        page.rotation = degrees
        if let crop { page.setBounds(crop, for: .cropBox) }
        return doc.data
    }

    // MARK: - Pictures

    /// A hundred bytes that claim to be a billion pixels, and ten billion.
    @Test func aPictureThatWouldFillTheMemoryIsRefusedFirst() throws {
        func chunk(_ name: String, _ body: [UInt8]) -> Data {
            let d = Data(name.utf8) + Data(body)
            return withUnsafeBytes(of: UInt32(body.count).bigEndian) { Data($0) } + d + withUnsafeBytes(of: Zip.crc(d).bigEndian) { Data($0) }
        }
        /// White all over, packed so tightly that nothing about the size of the file gives it away.
        func white(_ side: Int) throws -> [UInt8] {
            let raw = side * (1 + side / 8), sum = UInt32(raw % 65_521) << 16 | 1
            return [0x78, 0x9C] + (try (Data(count: raw) as NSData).compressed(using: .zlib) as Data) + withUnsafeBytes(of: sum.bigEndian) { Array($0) }
        }
        for (side, body) in [(20_000, try white(20_000)), (100_000, [0x78, 0x9C, 3, 0, 0, 0, 0, 1])] {
            let n = withUnsafeBytes(of: UInt32(side).bigEndian) { Array($0) }
            let png = Data([0x89, 0x50, 0x4E, 0x47, 13, 10, 26, 10]) + chunk("IHDR", n + n + [1, 0, 0, 0, 0]) + chunk("IDAT", body) + chunk("IEND", [])
            #expect(png.count < 200_000)
            let took = ContinuousClock().measure { #expect { try DrawingFile.read(png, fileExtension: "png") } throws: { $0 is ImportError && (side > 20_000 || $0.localizedDescription.contains("20,000 by 20,000")) } }
            #expect(took < .seconds(1), "\(side)")
        }
    }

    @Test func tinyPicturesAreRefused() throws {
        let c = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!, out = NSMutableData()
        let to = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(to, c.makeImage()!, nil); CGImageDestinationFinalize(to)
        #expect(throws: ImportError.self) { try DrawingFile.read(out as Data, fileExtension: "png") }
    }

    /// Closing a plan while it is being read ends the work soon after.
    @Test func readingCanBeStopped() throws {
        let stop = Stopper(), data = try Data(contentsOf: repo.appendingPathComponent("Sources/LintelApp/Resources/Sample flat.dxf"))
        stop.stop()
        #expect(throws: CancellationError.self) { try DrawingFile.read(data, fileExtension: "dxf", stop: stop) }
        #expect(throws: CancellationError.self) { try Stopper.$current.withValue(stop) { _ = try ImageReader.read(KnownPlan.first.image(pixelsPerMetre: 60)) } }
        #expect(try DrawingFile.read(data, fileExtension: "dxf").lineCount > 100, "and the next one is read to the end")
    }

    @Test func filesOpenFromAwkwardPlaces() throws {
        try inFolder { folder in
            let deep = folder.appendingPathComponent("नक्शा & plans, \"final\" (3)/ground floor #2", isDirectory: true)
            try FileManager.default.createDirectory(at: deep, withIntermediateDirectories: true)
            let u = deep.appendingPathComponent("प्लान no. 1.DXF"), link = folder.appendingPathComponent("link.dxf")
            try KnownPlan.first.dxf.write(to: u)
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: u)
            for place in [u, link] { #expect(Plan.read(try DrawingFile.read(place)).openings.count == 3) }
            #expect { try DrawingFile.read(folder.appendingPathComponent("gone.pdf")) } throws: { $0.localizedDescription.contains("gone.pdf can't be read") }
        }
    }
}
