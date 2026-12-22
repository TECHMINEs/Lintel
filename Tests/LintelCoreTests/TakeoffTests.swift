import Foundation
import Testing
@testable import LintelCore

/// The sample flat has known doors and five planted mistakes. The PDF and the DXF must give the same answers.
@Suite(.serialized) struct SampleTests {
    static func plan(_ ext: String) throws -> Plan { try #require(Plan.read(sample(ext))) }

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
        #expect(p.openings.filter { $0.tag == "D2" }.compactMap(\.into).sorted() == ["Bedroom 2", "Foyer", "Master Bedroom", "Study"])
        #expect(p.openings.filter { $0.tag == "D2" }.map { ($0.width / 100).rounded() }.sorted() == [8, 9, 9, 9])
    }

    @Test(arguments: ["pdf", "dxf"]) func scheduleIsRead(ext: String) throws {
        let rows = try Self.plan(ext).schedule.sorted { $0.tag < $1.tag }
        #expect(rows == [
            ScheduleRow(tag: "D1", width: 1050, height: 2100, quantity: 1), ScheduleRow(tag: "D2", width: 900, height: 2100, quantity: 4),
            ScheduleRow(tag: "D3", width: 750, height: 2100, quantity: 3), ScheduleRow(tag: "D4", width: 1200, height: 2100, quantity: 1),
            ScheduleRow(tag: "D5", width: 900, height: 2100, quantity: 1), ScheduleRow(tag: "SD1", width: 2400, height: 2400, quantity: 1),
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
    func opening(_ id: Int, tag: String?, width: Double, height: Double? = 2100, left: Bool = true, kind: Door.Kind = .single) -> Opening {
        let leaf = Leaf(hinge: Point(left ? 0 : width, 0), latch: Point(left ? width : 0, 0), tip: Point(left ? 0 : width, width))
        let door = Door(id: id, kind: kind, leaves: [leaf], opening: Segment(Point(0, 0), Point(width, 0)), confidence: 0.9, evidence: [], sources: [])
        return Opening(door: door, tag: tag, drawnWidth: width, height: height)
    }

    @Test func groupsAndCountsHands() throws {
        let o = Order([opening(1, tag: "D2", width: 897), opening(2, tag: "D2", width: 904, left: false), opening(3, tag: "D10", width: 750), opening(4, tag: nil, width: 750, height: nil)])
        #expect(o.lines.map(\.tag) == ["D2", "D10", nil])
        let d2 = try #require(o.lines.first)
        #expect(d2.width == 900 && d2.clockwise == 1 && d2.anticlockwise == 1 && d2.quantity == 2)
        #expect(o.lines[2].heightAssumed && o.lines[2].height == 2100)
        #expect(o.quantity == 4)
    }

    @Test func rejectedAndLiftDoorsAreLeftOut() {
        var a = opening(1, tag: "D1", width: 900)
        a.review = .rejected
        #expect(Order([a, opening(2, tag: nil, width: 1100, kind: .lift)]).quantity == 0)
    }

    @Test func aPersonBeatsTheScheduleAndTheScheduleBeatsTheDrawing() {
        let rows = [ScheduleRow(tag: "D1", width: 1000, height: 2100)]
        var a = opening(1, tag: "D1", width: 912)
        #expect(Order([a], schedule: rows).lines[0].width == 1000)
        a.widthOverride = 950
        #expect(Order([a], schedule: rows).lines[0].width == 950)
    }

    @Test func leafAndFrameSizes() throws {
        var r = ShopRules()
        r.frameFace = 60; r.rebate = 10; r.gap = 3; r.floorGap = 5
        let l = try #require(Order([opening(1, tag: "D1", width: 1000)], rules: r).lines.first)
        let leaf = l.leaves(r)[0]
        #expect(leaf.width == 894)                       // 1000 - 2×60 + 2×10 - 2×3
        #expect(leaf.height == 2042)                     // 2100 - 60 + 10 - 3 - 5
        #expect(abs(l.frameLength(r) - 5.2) < 1e-9)      // 2.1 + 2.1 + 1.0
        #expect(l.hinges() == 3)
        #expect(l.price(r) == 0)
        r.hingeRate = 50
        #expect(l.price(r) == 150)
    }

    @Test func csvIsSafeAndComplete() {
        let csv = OrderExport.csv(Order([opening(1, tag: "=D1,\"x\"", width: 900)]), naming: .american)
        let lines = csv.components(separatedBy: "\r\n")
        #expect(lines[0].contains("LH,RH"))
        #expect(lines[1].hasPrefix("\"'=D1,\"\"x\"\"\","))
    }

    @Test func workbookOpensInUnzip() throws {
        let order = Order([opening(1, tag: "D1 & <co>", width: 900)])
        let data = OrderExport.workbook(order, openings: [opening(1, tag: "D1", width: 900)], details: OrderDetails(project: "A & B", sheet: "Ground", warnings: ["Check"])).data()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("lintel-\(UUID().uuidString).xlsx")
        try data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        p.arguments = ["-t", url.path]
        p.standardOutput = pipe
        try p.run()
        let said = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        #expect(p.terminationStatus == 0, "\(said)")
        #expect(said.contains("xl/worksheets/sheet4.xml"))
        #expect(Zip.crc(Data("123456789".utf8)) == 0xCBF4_3926)
    }

    @Test func printedOrderHasPages() throws {
        let many = (1...70).map { opening($0, tag: "D\($0)", width: 900) }
        let pdf = OrderSheet.pdf(Order(many), details: OrderDetails(project: "Test", sheet: "All", warnings: ["One thing"]))
        #expect(try PDFReader.pages(of: pdf).count >= 3)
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
        new.openings[wide].widthOverride = 900
        let c = Comparison.between(old, new)
        #expect(c.shift.distance(to: by) < 1)
        #expect(Set(c.changes.map(\.kind)) == [.removed, .rehung, .resized])
        #expect(c.changes.count == 3)
        // Read the other way, the missing door is an added one.
        #expect(Comparison.between(new, old).changes.contains { $0.kind == .added && $0.title == "D4" })
    }
}
