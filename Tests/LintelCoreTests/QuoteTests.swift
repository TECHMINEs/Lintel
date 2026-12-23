import Foundation
import Testing
@testable import LintelCore

@Suite struct QuoteTests {
    /// Two timber doors at 8,340 and an aluminium slider from another supplier at 12,650.
    static func q1(slider: LinePrice? = LinePrice(line: "", supplier: "Slider supplier", price: rs("12650")), _ change: @escaping (inout Setup) -> Void = { _ in }) -> Takeoff {
        let doors = [opening(1, tag: "D3", width: 750), opening(2, tag: "D3", width: 750, left: false), opening(3, tag: "SD1", .sliding, width: 2400, height: 2400)]
        let lines = Order(doors).lines
        return takeoff(doors, setup: .ready { s in
            s.prices = [LinePrice(line: lines[0].id, price: rs("8340"))]
            if var p = slider { p.line = lines[1].id; s.prices.append(p) }
            s.terms.gst = 0
            change(&s)
        })
    }

    @Test func everyDoorHasItsOwnPrice() throws {
        let t = Self.q1(), q = try #require(t.quote)
        #expect(t.order.lines.map(\.amount) == [rs("16680"), rs("12650")])
        #expect(q.goods == rs("29330") && q.payable == rs("29330") && q.isComplete && t.isFinal(.quotation))
        #expect(t.order.lines.map(\.supplier) == [nil, "Slider supplier"])
    }

    @Test func discountThenTax() throws {
        let t = Self.q1 { $0.terms.discount = 5; $0.terms.gst = 18 }, q = try #require(t.quote)
        #expect([q.discount, q.net, q.tax, q.payable] == [rs("1466.50"), rs("27863.50"), rs("5015.43"), rs("32878.93")])
        let sent = try #require(t.quotation)
        #expect(sent.payable == q.payable && sent.lines.map(\.amount).reduce(.zero, +) == sent.goods)
    }

    @Test func aMissingSupplierPriceLeavesADraftWithWhatIsKnown() throws {
        let t = Self.q1(slider: nil), q = try #require(t.quote)
        #expect(!q.isComplete && q.missing.count == 1 && q.goods == rs("16680"))
        #expect(!t.isFinal(.quotation) && t.isFinal(.order) && t.quotation == nil)
        #expect(t.blocking(.quotation).map(\.need) == [.price])
        // Asked, and not answered yet.
        #expect(Self.q1(slider: LinePrice(line: "", supplier: "Glass & Co")).order.lines[1].rate == .missing("Glass & Co hasn't given a price"))
        // Agreed to be free is an answer.
        let free = Self.q1(slider: LinePrice(line: "", isFree: true))
        #expect(free.quote?.goods == rs("16680") && free.isFinal(.quotation))
        // Zero by itself isn't.
        #expect(Self.q1(slider: LinePrice(line: "", price: .zero)).quote?.isComplete == false)
    }

    @Test func aPriceRunsOut() {
        let end = Date(timeIntervalSince1970: 1_800_000_000 - 3 * 86_400)
        #expect(Self.q1(slider: LinePrice(line: "", price: rs("12650"), validUntil: end)).blocking(.quotation).contains { $0.title.contains("run out") })
        #expect(Self.q1(slider: LinePrice(line: "", price: rs("12650"), validUntil: end.addingTimeInterval(9 * 86_400))).isFinal(.quotation))
    }

    /// A supplier's price is for one size. A slider that changes size needs a new one.
    @Test func aPriceDoesNotFollowADoorThatChanged() throws {
        var s = opening(1, tag: "SD1", .sliding, width: 2400, height: 2400)
        let price = LinePrice(line: Order([s]).lines[0].id, price: rs("12650"))
        s.decision.width = 2700
        let t = takeoff([s], setup: .ready { $0.prices = [price] })
        #expect(t.order.lines[0].rate.known == nil)
        #expect(t.issues.contains { $0.title.contains("no longer matches") && $0.need == nil && $0.detail.contains("2400 x 2400") })
    }

    /// The price of one door can be worked out by hand from the figures shown beside it.
    @Test func ratesMultiplyOut() throws {
        let r: ShopRules = { var r = ShopRules(); r.leafRate = rs("413.37"); r.frameRate = rs("121.90"); r.hingeRate = rs("89.50"); return r }()
        let p = Plan.read(try sample("dxf"))
        for l in Order(p.openings, rules: r).lines where !l.isBoughtIn {
            let parts = try #require(l.parts), by = parts.leafSqFt * Decimal(string: "413.37")! + parts.frameFt * Decimal(string: "121.9")! + Decimal(parts.hinges) * Decimal(string: "89.5")!
            let rate = try #require(l.rate.known)
            #expect(abs(rate.rupees - by) <= Decimal(string: "0.5")! && rate.paise % 100 == 0)
            #expect(l.amount == rate * l.quantity)
        }
    }

    /// Changing the hinge side costs nothing, a finish may need another price, and a width changes the timber.
    @Test func onlyWhatMattersChangesThePrice() throws {
        let rules: (inout Setup) -> Void = { $0.rules.leafRate = rs("400"); $0.rules.frameRate = rs("100"); $0.rules.hingeRate = rs("50") }
        func rate(_ change: (inout Opening) -> Void) throws -> Money? { var o = opening(1, tag: "D1"); change(&o); return try #require(takeoff([o], setup: .ready(rules)).order.lines.first).rate.known }
        let base = try #require(try rate { _ in })
        #expect(try rate { $0.decision.leaves = [Leaf(hinge: $0.read.leaves[0].latch, latch: $0.read.leaves[0].hinge, tip: $0.read.leaves[0].latch + Point(0, 900))] } == base)
        #expect(try rate { $0.make = "Teak" } == base)
        #expect(try #require(try rate { $0.decision.width = 1000 }) > base)
    }

    @Test func halfSetRatesAreNotAPrice() throws {
        func why(_ change: @escaping (inout Setup) -> Void) throws -> Price { try #require(takeoff([opening(1, tag: "D1")], setup: .ready(change)).order.lines.first).rate }
        #expect(try why { _ in } == .missing("No rates are set"))
        #expect(try why { $0.rules.leafRate = rs("400") } == .missing("The frame and hinge rate isn't set"))
        // Zero says that another rate covers it.
        #expect(try why { $0.rules.leafRate = rs("400"); $0.rules.frameRate = .zero; $0.rules.hingeRate = .zero }.known != nil)
        #expect(try why { $0.rules.leafRate = .zero; $0.rules.frameRate = .zero; $0.rules.hingeRate = .zero }.known == nil)
    }

    /// A number that has gone out can't be used again for another amount.
    @Test func aQuotationNumberBelongsToOneOffer() throws {
        let t = Self.q1 { $0.terms.number = "12" }, sent = try #require(t.quotation)
        func again(_ s: Setup) -> Takeoff { Takeoff(project: "Test", date: t.date, sheets: t.sheets.map { .init(id: $0.id, name: $0.name, plan: plan($0.plan!.openings)) }, setup: s, issued: [sent]) }
        #expect(again(t.setup).isFinal(.quotation))
        var dearer = t.setup
        dearer.terms.discount = 2
        #expect(again(dearer).blocking(.quotation).contains { $0.title.contains("already gone out") })
        dearer.terms.revision = "B"
        #expect(again(dearer).isFinal(.quotation))
    }

    @Test func fittingsFollowTheRooms() throws {
        let p = Plan.read(try sample("dxf")), order = Order(p.openings)
        let list = Dictionary(uniqueKeysWithValues: FittingList.list(p.openings, order: order).map { ($0.name, $0.quantity) })
        // Nine hinged doors, one of them a pair: ten leaves.
        #expect(list["Hinge"] == 30 && list["Hinge"] == order.hinges)
        #expect(list["Door stopper"] == 10)
        #expect(list["Bathroom latch"] == 2)
        #expect(list["Lever latch"] == 1)
        #expect(list["Mortice lock"] == 6)
        #expect(list["Tower bolt"] == 2)
    }

    @Test func locksFollowRoomsUnlessAPersonChose() {
        func lock(_ into: String?, _ from: String?, _ said: String? = nil) -> String { var o = opening(1, into: into, from: from); o.decision.lock = said; return FittingList.lock(o, LockRule.usual) }
        #expect(lock("Bedroom", "Bathroom 2") == "Bathroom latch")
        #expect(lock("Bedroom", nil) == "Mortice lock")
        // Nothing is known about the rooms, so nothing is made up about the lock.
        #expect(lock(nil, nil) == FittingList.unknownLock)
        #expect(lock("Bath", nil, "Digital lock") == "Digital lock")
        // A chosen lock stays when the room is renamed, and the clash is pointed out.
        var o = opening(1, into: "Study")
        o.decision.lock = "Mortice lock"
        #expect(FittingList.clash(o, LockRule.usual) == nil)
        o.into = "Toilet"
        #expect(FittingList.lock(o, LockRule.usual) == "Mortice lock" && FittingList.clash(o, LockRule.usual) == "Bathroom latch")
    }

    @Test func whatChangedSinceAQuotationWentOut() {
        func q(_ l: [(String, String, Int, Int64)]) -> IssuedQuote {
            let lines = l.map { IssuedQuote.Line(name: $0.0, size: $0.1, quantity: $0.2, rate: Money(paise: $0.3), amount: Money(paise: $0.3 * Int64($0.2))) }, sum = Money(paise: lines.reduce(0) { $0 + $1.amount.paise })
            return IssuedQuote(label: "", client: "", date: .distantPast, lines: lines, goods: sum, discount: .zero, net: sum, tax: .zero, payable: sum)
        }
        let then = q([("D1", "900 x 2100", 2, 500_000), ("D2", "800 x 2100", 1, 400_000), ("D3", "750 x 2100", 1, 300_000)])
        #expect(then.changes(to: then).isEmpty)
        let c = then.changes(to: q([("D1", "900 x 2100", 3, 500_000), ("D2", "800 x 2100", 1, 450_000), ("D4", "1200 x 2100", 1, 900_000)]))
        #expect(c.count == 5 && c[0].contains("2 then, 3 now") && c[1].contains("each then") && c[2].contains("D4, 1200 x 2100: new") && c[3].contains("D3, 750 x 2100: no longer") && c[4].hasPrefix("The total was"), "\(c)")
    }
}
