import Foundation
import Testing
@testable import LintelCore

@Suite struct QuoteTests {
    @Test(arguments: [
        (0.0, "Zero rupees only"), (1, "One rupee only"), (19, "Nineteen rupees only"), (45, "Forty five rupees only"), (100, "One hundred rupees only"), (105, "One hundred and five rupees only"),
        (1_000, "One thousand rupees only"), (1_23_405, "One lakh twenty three thousand four hundred and five rupees only"), (10_00_000, "Ten lakh rupees only"),
        (1_00_00_000, "One crore rupees only"), (123_45_67_890, "One hundred and twenty three crore forty five lakh sixty seven thousand eight hundred and ninety rupees only"),
    ]) func amountsInWords(v: Double, words: String) { #expect(Rupees.words(v) == words) }

    @Test func oddAmountsDoNotCrash() {
        for v in [-5.0, .nan, .infinity, 1e20] { #expect(Rupees.words(v) == "") }
        #expect(Rupees.text(1_23_405).contains("1,23,405"))
    }

    @Test func thePageAddsUp() throws {
        let p = try #require(Plan.read(sample("dxf")))
        var r = ShopRules()
        r.leafRate = 413.37; r.frameRate = 121.9; r.hingeRate = 89.5
        let order = Order(p.openings, schedule: p.schedule, rules: r), t = Quotation.total(order, QuoteTerms())
        #expect(t.goods == order.lines.reduce(0) { $0 + $1.rate(r) * Double($1.quantity) })
        #expect(order.lines.allSatisfy { $0.rate(r) == $0.rate(r).rounded() })
        // The slider is someone else's to make and price.
        #expect(order.lines.first { $0.kind == .sliding }?.price(r) == 0)
        #expect(t.goods + t.tax == t.whole)
        #expect(abs(t.tax - t.goods * 0.18) <= 0.5)
        #expect(try PDFReader.pages(of: Quotation.pdf(order, terms: QuoteTerms(), details: OrderDetails(project: "Flat", sheet: "One"))).count == 1)
    }

    @Test func fittingsFollowTheRooms() throws {
        let p = try #require(Plan.read(sample("dxf"))), order = Order(p.openings, schedule: p.schedule)
        let list = Dictionary(uniqueKeysWithValues: FittingList.list(p.openings, order: order).map { ($0.name, $0.quantity) })
        // Nine hinged doors, one of them a pair: ten leaves.
        #expect(list["Hinge"] == 30 && list["Hinge"] == order.hinges)
        #expect(list["Door stopper"] == 10)
        #expect(list["Bathroom latch"] == 2)
        #expect(list["Lever latch"] == 1)
        #expect(list["Mortice lock"] == 6)
        #expect(list["Tower bolt"] == 2)
    }

    @Test func aBathroomLockIsUsedWhicheverWayTheDoorSwings() {
        let l = Leaf(hinge: .zero, latch: Point(900, 0), tip: Point(0, 900))
        let d = Door(id: 1, kind: .single, leaves: [l], opening: Segment(.zero, Point(900, 0)), confidence: 1, evidence: [], sources: [])
        #expect(FittingList.lock(Opening(door: d, drawnWidth: 900, into: "Bedroom", from: "Bathroom 2"), LockRule.usual) == "Bathroom latch")
        #expect(FittingList.lock(Opening(door: d, drawnWidth: 900), LockRule.usual) == "Mortice lock")
        #expect(FittingList.lock(Opening(door: d, drawnWidth: 900), []) == "Lock")
    }
}
