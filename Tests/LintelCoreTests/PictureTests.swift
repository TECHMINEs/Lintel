import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import LintelCore

/// The sample flat, printed to a picture and read back.
@Suite(.serialized) struct PictureTests {
    static func picture(width: Int, noise: Int = 0, inverted: Bool = false) throws -> CGImage {
        let d = try sample("dxf"), b = d.bounds.insetBy(-300), k = Double(width) / b.width, h = Int(b.height * k)
        let c = try #require(CGContext(data: nil, width: width, height: h, bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        c.setFillColor(gray: 1, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: width, height: h))
        c.scaleBy(x: k, y: k); c.translateBy(x: -b.minX, y: -b.minY)
        PlanRenderer(drawing: d).draw(in: c, hairline: 1.5 / k)
        if noise > 0 || inverted, let p = c.data?.assumingMemoryBound(to: UInt8.self) {
            var seed: UInt64 = 11
            for i in 0..<(width * h) {
                seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                let v = Int(p[i]) + (noise > 0 ? Int(seed >> 40) % (2 * noise) - noise : 0)
                p[i] = UInt8(clamping: inverted ? 255 - v : v)
            }
        }
        return try #require(c.makeImage())
    }

    static func check(_ image: CGImage) throws {
        let d = try ImageReader.read(image)
        #expect(d.isTraced)
        let p = Plan.read(d)
        guard case .dimensions = p.scale.source else { Issue.record("the scale should come from the written dimensions"); return }
        let swings = p.openings.filter { $0.door.swings && $0.isOrdered }
        #expect(swings.count == 9)
        #expect(swings.filter { $0.door.kind == .double }.count == 1)
        let singles = swings.filter { $0.door.kind == .single }
        #expect(singles.filter { $0.closing == .clockwise }.count == 2)
        #expect(singles.filter { $0.closing == .anticlockwise }.count == 6)
        let widths = singles.map(\.width).sorted(), real = [750.0, 750, 800, 900, 900, 900, 900, 1050]
        for (w, r) in zip(widths, real) { #expect(abs(w - r) < 35, "\(w) should be about \(r)") }
    }

    @Test func cleanPicture() throws { try Self.check(Self.picture(width: 3000)) }
    @Test func grainyPicture() throws { try Self.check(Self.picture(width: 3000, noise: 28)) }
    @Test func whiteLinesOnBlack() throws { try Self.check(Self.picture(width: 3000, inverted: true)) }

    @Test func aLargeScanDoesNotOverflow() throws {
        let image = try Self.picture(width: 5200)
        let t = try #require(RasterTracer(image))
        #expect(max(t.width, t.height) <= RasterTracer.longest && Double(t.width) * Double(t.height) <= RasterTracer.most * 1.01)
        #expect(t.trace().lines.count > 100)
    }

    @Test func picturesInsidePDFsAreTraced() throws {
        let image = try Self.picture(width: 3000), out = NSMutableData()
        var page = CGRect(x: 0, y: 0, width: 1190, height: 1190 * Double(image.height) / Double(image.width))
        let sink = try #require(CGDataConsumer(data: out))
        let c = try #require(CGContext(consumer: sink, mediaBox: &page, nil))
        c.beginPDFPage(nil); c.draw(image, in: page); c.endPDFPage(); c.closePDF()
        let d = try PDFReader.read(out as Data)
        #expect(d.isTraced && d.paperUnit == ScaleReader.paperPoint)
        #expect(Plan.read(d).openings.filter { $0.door.swings && $0.isOrdered }.count == 9)
    }

    @Test func blankAndTinyPicturesExplainThemselves() throws {
        let c = try #require(CGContext(data: nil, width: 800, height: 600, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        c.setFillColor(gray: 1, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: 800, height: 600))
        let blank = try #require(c.makeImage()), tiny = try #require(blank.cropping(to: CGRect(x: 0, y: 0, width: 20, height: 20)))
        // A blank picture was read, and there is nothing on it. That is an answer, as it is for a blank PDF.
        #expect(try ImageReader.read(blank).strokes.isEmpty)
        #expect(throws: ImportError.self) { try ImageReader.read(tiny) }
        #expect(throws: ImportError.self) { try ImageReader.read(Data("not a picture".utf8)) }
    }
}
