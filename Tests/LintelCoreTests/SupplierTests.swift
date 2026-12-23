import Foundation
import PDFKit
import Testing
@testable import LintelCore

/// One maker's left hand is another's right, so the words on an order have to be the right maker's and the door behind them must not move.
@Suite struct SupplierTests {
    static let north = SupplierProfile(name: "North Doors", clockwise: "Lefty", anticlockwise: "Righty"), south = SupplierProfile(name: "South Doors", clockwise: "Righty", anticlockwise: "Lefty")

    static func takeoff(_ s: SupplierProfile?) throws -> Takeoff {
        var p = Plan.read(try DrawingFile.read(KnownPlan.first.pdf(), fileExtension: "pdf"))
        for i in p.openings.indices { p.openings[i].review = .accepted }
        var setup = Setup()
        setup.supplier = s
        return Takeoff(project: "Test", sheets: [.init(name: "Ground", plan: p)], setup: setup)
    }

    @Test func everyDocumentSpeaksOneSupplier() throws {
        let fonts = Fonts(display: "Helvetica-Bold", body: "Helvetica", strong: "Helvetica-Bold")
        for (s, five, six) in [(Self.north, "Lefty", "Righty"), (Self.south, "Righty", "Lefty")] {
            let t = try Self.takeoff(s)
            // The doors are the same whoever they are ordered from.
            #expect(t.openings.map(\.hand) == (try Self.takeoff(nil)).openings.map(\.hand))
            let rows = OrderExport.csv(t).components(separatedBy: .newlines).first { $0.contains("Opening W") } ?? ""
            #expect(rows.contains("\(five) (5)") && rows.contains("\(six) (6)"), "\(rows)")
            let order = PDFDocument(data: OrderSheet.pdf(t, fonts: fonts))?.string ?? ""
            #expect(order.contains("\(five) at \(s.name), IS 4043 symbol 5") && order.contains("\(six) at \(s.name), IS 4043 symbol 6"), "\(order)")
            let stickers = PDFDocument(data: DoorLabels.pdf(t, fonts: fonts))?.string ?? "", clockwise = t.order.lines.map(\.clockwise).reduce(0, +)
            #expect(stickers.components(separatedBy: five).count - 1 == clockwise, "each clockwise door's sticker says \(five)")
            #expect(t.setup.hands.count(3, .clockwise) == "3 \(five) (5)" && t.setup.hands.mark(.anticlockwise) == six)
        }
    }

    @Test func wordsThatCannotTellDoorsApartAreNotUsed() throws {
        #expect(SupplierProfile(name: "A", clockwise: "left", anticlockwise: " Left ").fault?.contains("same name") == true)
        #expect(SupplierProfile(name: "A", clockwise: "left").fault != nil && SupplierProfile(clockwise: "l", anticlockwise: "r").fault != nil && Self.north.fault == nil)
        // An order that carries one falls back to the standard's words and not to half of the supplier's.
        #expect(HandWords(.din, supplier: SupplierProfile(name: "A", clockwise: "left", anticlockwise: "left")).label(.clockwise) == "DIN right")
    }

    @Test func aProjectCarriesItsSupplier() throws {
        var s = Setup()
        s.supplier = Self.north
        #expect(try JSONDecoder().decode(Setup.self, from: JSONEncoder().encode(s)).supplier == Self.north)
        #expect(try JSONDecoder().decode(Setup.self, from: Data("{}".utf8)).supplier == nil, "projects from before still open")
    }

    /// A long word is printed smaller. Cut short, "Left hand reverse" and "Left hand" would be the same.
    @Test func longWordsAreNeverCut() throws {
        let long = SupplierProfile(name: "Long", clockwise: "Left hand reverse bevel outward", anticlockwise: "Left hand"), t = try Self.takeoff(long)
        let fonts = Fonts(display: "Helvetica-Bold", body: "Helvetica", strong: "Helvetica-Bold")
        for d in [OrderSheet.pdf(t, fonts: fonts), DoorLabels.pdf(t, fonts: fonts)] { #expect(PDFDocument(data: d)?.string?.contains("Left hand reverse bevel outward") == true) }
    }
}
