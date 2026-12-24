import Foundation
import Testing
@testable import LintelCore

/// The sample flat has known doors and five planted mistakes. The PDF and the DXF must give the same answers.
@Suite(.serialized) struct SampleTests {
    static func plan(_ ext: String) throws -> Plan { try Plan.read(sample(ext)) }

    @Test(arguments: ["pdf", "dxf"]) func everyDoorIsFound(ext: String) throws {
        let p = try Self.plan(ext)
        let real = p.openings.filter(\.isOrdered)
        #expect(real.count == 10)
        // A curved shower screen is the only doubtful one, and it stays off the order.
        #expect(p.openings.count - real.count <= 1)
        let tags = Dictionary(grouping: real.compactMap(\.tag), by: { $0 }).mapValues(\.count)
        #expect(tags == ["D1": 1, "D2": 4, "D3": 2, "D4": 1, "SD1": 1])
        #expect(real.first { $0.tag == "D4" }?.door.kind == .double)
        #expect(real.first { $0.tag == "SD1" }?.door.kind == .sliding)
    }

    @Test(arguments: ["pdf", "dxf"]) func sizesHandsAndRooms(ext: String) throws {
        let p = try Self.plan(ext)
        let d1 = try #require(p.openings.first { $0.tag == "D1" })
        #expect(abs(d1.width - 1050) < 5)
        #expect(d1.closing == .anticlockwise)
        #expect(d1.into == "Foyer")
        #expect(d1.height == 2100)
        let toilet2 = try #require(p.openings.first { $0.into == "Toilet 2" && $0.tag == "D3" })
        #expect(toilet2.closing == .clockwise)
        #expect(toilet2.from == "Master Bedroom")
        let second = p.openings.filter { $0.tag == "D2" }
        let rooms: [String] = second.compactMap { $0.into }.sorted()
        #expect(rooms == ["Bedroom 2", "Foyer", "Master Bedroom", "Study"])
        let widths: [Double] = second.map { ($0.width / 100).rounded() }.sorted()
        #expect(widths == [8, 9, 9, 9])
    }

    @Test(arguments: ["pdf", "dxf"]) func scheduleIsRead(ext: String) throws {
        let rows = try Self.plan(ext).schedule.sorted { $0.tag < $1.tag }
        #expect(rows == [
            ScheduleRow(tag: "D1", width: 1050, height: 2100, quantity: 1, make: "Main door, teak"), ScheduleRow(tag: "D2", width: 900, height: 2100, quantity: 4, make: "Flush, veneer"),
            ScheduleRow(tag: "D3", width: 750, height: 2100, quantity: 3, make: "Flush, laminate"), ScheduleRow(tag: "D4", width: 1200, height: 2100, quantity: 1, make: "Glazed pair"),
            ScheduleRow(tag: "D5", width: 900, height: 2100, quantity: 1, make: "Flush, laminate"), ScheduleRow(tag: "SD1", width: 2400, height: 2400, quantity: 1, make: "Aluminium slider"),
        ])
    }

    @Test(arguments: ["pdf", "dxf"]) func allFiveMistakesAreCaught(ext: String) throws {
        let found = try Checker.findings(Self.plan(ext))
        func has(_ k: Finding.Kind, _ s: String) -> Bool { found.contains { $0.kind == k && $0.subject.contains(s) } }
        #expect(has(.sizeDiffersFromSchedule, "D2"))
        #expect(has(.countDiffersFromSchedule, "D3"))
        #expect(has(.tagWithoutDoor, "D5"))
        #expect(found.contains { $0.kind == .swingsCollide && $0.title.contains("D1") && $0.title.contains("D2") })
        #expect(found.contains { $0.kind == .doorWithoutTag && $0.detail.contains("Kitchen") })
        // And nothing else is called wrong.
        #expect(found.filter { $0.weight == .wrong }.count == 2)
    }
}

@Suite struct OrderTests {
    @Test func groupsAndCountsHands() throws {
        let o = Order([opening(1, tag: "D2", width: 897), opening(2, tag: "D2", width: 904, left: false), opening(3, tag: "D10", width: 750), opening(4, width: 750, height: nil)])
        #expect(o.lines.map(\.tag) == ["D2", "D10", nil])
        let d2 = try #require(o.lines.first)
        #expect(d2.width == 900 && d2.clockwise == 1 && d2.anticlockwise == 1 && d2.quantity == 2)
        #expect(o.lines[2].heightAssumed && o.lines[2].height == 2100)
        #expect(o.quantity == 4)
    }

    @Test func rejectedAndLiftDoorsAreLeftOut() {
        var a = opening(1, tag: "D1")
        a.review = .rejected
        #expect(Order([a, opening(2, .lift, width: 1100)]).quantity == 0)
    }

    @Test func aPersonBeatsTheScheduleAndTheScheduleBeatsTheDrawing() {
        let rows = [ScheduleRow(tag: "D1", width: 1000, height: 2100)]
        var a = opening(1, tag: "D1", width: 912)
        #expect(Order([a], schedule: rows).lines[0].width == 1000)
        a.decision.width = 950
        #expect(Order([a], schedule: rows).lines[0].width == 950)
        #expect(Order([a]).lines[0].width == 950)
    }

    @Test func leafAndFrameSizes() throws {
        var r = ShopRules()
        r.frameFace = 60; r.rebate = 10; r.gap = 3; r.floorGap = 5
        let l = try #require(Order([opening(1, tag: "D1", width: 1000)], rules: r).lines.first), leaf = l.leaves(r)[0]
        #expect(leaf.width == 894)                                  // 1000 - 2×60 + 2×10 - 2×3
        #expect(leaf.height == 2042)                                // 2100 - 60 + 10 - 3 - 5
        #expect(l.frameFt(r) == Decimal(string: "17.06"))           // (2100 + 2100 + 1000) / 304.8
        #expect(l.leafSqFt(r) == Decimal(string: "19.65"))          // 894 × 2042 / 92903.04
        #expect(l.hinges(r) == 3)
        r.tallFrom = 2000
        #expect(l.hinges(r) == 4)
    }

    /// The same tag and size, made differently, can't share a line.
    @Test func sameTagDifferentMakeIsTwoLines() {
        var a = opening(1, tag: "D1"), b = opening(2, tag: "D1"), c = opening(3, tag: "D1")
        a.make = "Teak panel"; b.make = "Flush, laminate"; c.make = "teak panel"
        let o = Order([a, b, c])
        #expect(o.lines.count == 2 && o.lines.map(\.quantity).sorted() == [1, 2])
        // Two doors that swing both ways are not the same as one that doesn't.
        var d = opening(4, tag: "D1")
        d.decision.bothWays = true
        #expect(Order([opening(5, tag: "D1"), d]).lines.count == 2)
    }

    /// Unequal pairs used to be ordered as two equal leaves, with no word on which side the wide one hangs.
    @Test func unequalPairsKeepTheirLeavesAndTheirHand() throws {
        let r = ShopRules(), left = opening(1, tag: "D4", .unequal, width: 1200), right = opening(2, tag: "D4", .unequal, width: 1200, left: false)
        #expect(left.hand == .clockwise && right.hand == .anticlockwise && left.closing == nil)
        let o = Order([left, right], rules: r), l = try #require(o.lines.first)
        #expect(o.lines.count == 1 && l.clockwise == 1 && l.anticlockwise == 1 && l.unhanded == 0)
        // 1200 - 130 + 24 - 9 = 1085 of leaf, shared 2 to 1 and rounded down.
        #expect(l.leaves(r).map(\.width) == [723, 361])
        #expect(OrderExport.leafText(l, r) == "723 x 2038 + 361 x 2038")
        #expect(o.counts == OrderCounts(openings: 2, leaves: 4, frames: 2, boughtIn: 0, hinges: 12))
        #expect(OrderExport.leafText(try #require(Order([opening(3, .double, width: 1200)]).lines.first), r) == "2 of 542 x 2038")
        // A pair drawn 900 and 300 isn't the same pair.
        var other = right
        other.read = door(2, .unequal, width: 1200, wide: 0.75)
        #expect(Order([left, other]).lines.count == 2)
    }

    /// Two floors, each with one single, one unequal pair and one lift: four openings, six leaves, four labels, two lifts on record.
    @Test func openingsLeavesAndLabelsAreCountedApart() throws {
        let floor = [opening(1, tag: "D1"), opening(2, tag: "D2", .unequal, width: 1200), opening(3, .lift, width: 1000)]
        for t in [takeoff(floor, floor), takeoff(floor, copies: [2])] {
            #expect(t.order.counts.openings == 4 && t.order.counts.leaves == 6 && t.order.counts.frames == 4)
            #expect(t.quantity == 4 && t.fittings.first { $0.name == "Door stopper" }?.quantity == 6)
            #expect(t.excluded.allSatisfy { $0.why == .lift } && !t.excluded.isEmpty)
            #expect(CutList.pieces(t.order).count == 12)
        }
        let t = takeoff(floor, floor)
        #expect(t.excluded.count == 2)
        // Numbers stay unique across sheets, and lead back to the door.
        #expect(Set(t.openings.map(\.id)).count == 6)
        #expect(t.openings.map { t.locate($0.id).door } == [1, 2, 3, 1, 2, 3] && t.openings.map { t.locate($0.id).sheet } == [0, 0, 0, 1, 1, 1])
    }

    /// Six floors to a sheet, except that one door is only on five of them.
    @Test func aDoorCanBeMissingFromSomeFloors() {
        var b = opening(2, tag: "D2")
        b.decision.copies = 5
        let t = takeoff([opening(1, tag: "D1"), b], copies: [6])
        #expect(t.order.lines.map(\.quantity) == [6, 5] && t.quantity == 11)
        #expect(CutList.pieces(t.order).filter { $0.door == 2 }.count == 15 && t.cutting.cuts.flatMap(\.pieces).count == 33)
        #expect(t.fittings.first { $0.name == "Hinge" }?.quantity == 33)
        b.decision.copies = 0
        #expect(takeoff([b]).excluded.first?.why == .noFloors)
    }

    /// Shuffling the doors must not change a single line.
    @Test func orderDoesNotDependOnTheOrderDoorsWereFound() {
        let doors = (1...20).map { opening($0, tag: "D\($0 % 4)", $0 % 5 == 0 ? .double : .single, width: 700 + Double($0 % 3) * 100, left: $0 % 2 == 0) }
        let first = Order(doors)
        for seed in 1...5 { #expect(Order(doors.sorted { ($0.id * seed * 7) % 23 < ($1.id * seed * 7) % 23 }).lines == first.lines) }
    }

    @Test func aSliderTakesNothingFromTheTimberShop() throws {
        var s = opening(1, tag: "SD1", .sliding, width: 2400, into: "Bathroom")
        s.make = "Aluminium"
        let t = takeoff([s], setup: .ready { $0.rules.leafRate = rs("400"); $0.rules.frameRate = rs("100"); $0.rules.hingeRate = rs("50") }), l = try #require(t.order.lines.first)
        #expect(l.leafSqFt(t.order.rules) == 0 && l.frameFt(t.order.rules) == 0 && l.hinges(t.order.rules) == 0)
        #expect(t.fittings.isEmpty && t.cutting.cuts.isEmpty && l.rate.known == nil)
    }
}

@Suite struct CompareTests {
    @Test func sameSheetHasNoChanges() throws {
        let c = try Comparison.between(SampleTests.plan("dxf"), SampleTests.plan("pdf"))
        #expect(c.changes.isEmpty, "\(c.changes.map(\.title))")
        #expect(c.unchanged >= 10)
    }

    @Test func everyKindOfChangeIsSeen() throws {
        let old = try SampleTests.plan("dxf")
        var new = old
        // The new issue is plotted 3 m to the side.
        let by = Point(3000, -700)
        for i in new.openings.indices {
            new.openings[i].door.opening = Segment(new.openings[i].door.opening.a + by, new.openings[i].door.opening.b + by)
            new.openings[i].door.leaves = new.openings[i].door.leaves.map { Leaf(hinge: $0.hinge + by, latch: $0.latch + by, tip: $0.tip + by) }
        }
        let gone = try #require(new.openings.firstIndex { $0.tag == "D4" })
        new.openings.remove(at: gone)
        let hung = try #require(new.openings.firstIndex { $0.tag == "D1" }), l = new.openings[hung].door.leaves[0]
        new.openings[hung].door.leaves = [Leaf(hinge: l.latch, latch: l.hinge, tip: l.latch + (l.tip - l.hinge))]
        let wide = try #require(new.openings.firstIndex { $0.tag == "D3" })
        new.openings[wide].decision.width = 900
        let c = Comparison.between(old, new)
        #expect(c.shift.distance(to: by) < 1)
        #expect(Set(c.changes.map(\.kind)) == [.removed, .rehung, .resized])
        #expect(c.changes.count == 3)
        // Read the other way, the missing door is an added one.
        #expect(Comparison.between(new, old).changes.contains { $0.kind == .added && $0.title == "D4" })
    }
}
