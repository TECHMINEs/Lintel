import Foundation
import Testing
@testable import LintelCore

/// A set of drawings against its next issue.
@Suite struct SetCompareTests {
    /// Doors in a row, a metre and a half apart, on a sheet of its own.
    private func sheet(_ n: Int, at start: Double = 0, widths: [Int: Double] = [:], steps: [Int: Double] = [:], without: Set<Int> = [], flipped: Set<Int> = [], plot: Point = .zero) -> Plan {
        let all = (1...n).filter { !without.contains($0) }
        return plan(all.map { (i: Int) -> Opening in
            let step: Double = steps[i] ?? 0, wide: Double = widths[i] ?? 900
            let x: Double = start + Double(i * i) * 170 + Double(i) * 1500 + step
            let y = Double(i % 3) * 2500
            return opening(i, tag: "D\(i)", width: wide, left: !flipped.contains(i), at: Point(x, y) + plot)
        })
    }

    @Test func aDoorThatWentAShortWayHasMoved() {
        let c = Comparison.between(sheet(12), sheet(12, steps: [4: 350, 7: -120], plot: Point(740, -310)))
        #expect(c.changes.map(\.kind) == [.moved, .moved] && c.changes.map(\.title) == ["D4", "D7"] && c.changes[0].detail == "By about 350 mm", "\(c.changes.map(\.detail))")
        #expect(c.unchanged == 10 && c.shift.distance(to: Point(740, -310)) < 1)
        // Made wider at one jamb, it stands where it stood.
        #expect(Comparison.between(sheet(12), sheet(12, widths: [5: 1100])).changes.map(\.kind) == [.resized])
        // A scan is never exact, and a few millimetres everywhere are nobody's change.
        var g = SystemRandomNumberGenerator()
        #expect(Comparison.between(sheet(12), sheet(12, steps: Dictionary(uniqueKeysWithValues: (1...12).map { ($0, Double.random(in: -22...22, using: &g)) }))).changes.isEmpty)
    }

    @Test func sheetsGoTogetherByTheirTitles() {
        let old = [("Ground Floor Plan", sheet(6)), ("First Floor Plan", sheet(9)), ("Terrace Plan", sheet(3))]
        // Another order, new revision letters, one sheet gone and one more.
        let new = [("FIRST FLOOR PLAN, REV B", sheet(9, without: [2])), ("Second Floor Plan Rev. B", sheet(14, at: 40_000)), ("Ground Floor Plan (issue 2)", sheet(6, flipped: [3]))]
        let c = SetComparison.between(old, new)
        #expect(c.sheets.map(\.before) == [1, nil, 0, 2] && c.sheets.map(\.after) == [0, 1, 2, nil], "\(c.sheets.map { ($0.before, $0.after) })")
        #expect(c.sheet(after: 0)?.comparison?.changes.map(\.kind) == [.removed] && c.sheet(after: 2)?.comparison?.changes.map(\.kind) == [.rehung])
        #expect(c.changes == 2 && c.unchanged == 13)
    }

    @Test func aSheetWithAnotherTitleIsKnownByItsDoors() {
        let c = SetComparison.between([("A-101", sheet(8)), ("A-102", sheet(11, at: 9000))], [("Level 2", sheet(11, at: 9000, without: [4])), ("Level 1", sheet(8))])
        #expect(c.sheet(after: 0)?.before == 1 && c.sheet(after: 1)?.before == 0 && c.changes == 1)
        // Two single sheets are two issues of one thing, however little is left of it.
        #expect(SetComparison.between([("x", sheet(3))], [("y", sheet(9, at: 70_000))]).sheets.count == 1)
        #expect(SetComparison.key("GROUND FLOOR PLAN - REV C 12/03/2026") == SetComparison.key("Ground Floor Plan"))
        #expect(SetComparison.key("First Floor Plan") != SetComparison.key("Second Floor Plan"))
    }

    /// Hundreds of doors on a sheet take no longer than a moment.
    @Test func largeSheetsAreComparedQuickly() {
        let a = sheet(400), b = sheet(400, without: [17], plot: Point(1200, 90)), t = Date.now
        let c = Comparison.between(a, b)
        #expect(c.changes.map(\.title) == ["D17"] && Date.now.timeIntervalSince(t) < 3, "\(c.changes.count) changes in \(Date.now.timeIntervalSince(t)) s")
    }

    /// One reason is one thing to read.
    @Test func whatHasOneCauseIsSaidOnce() {
        // Eight doors marked alike that are too narrow for the rule are one decision.
        let many = plan((1...8).map { opening($0, tag: "D3", width: 750, into: "Bedroom", from: "Lobby") })
        let narrow = Checker.findings(many).filter { $0.kind == .narrow }
        let counts: [Int] = narrow.map { $0.openings.count }
        #expect(counts == [8])
        // From a bedroom into something without a name: that may be its toilet.
        #expect(!Checker.findings(plan([opening(1, tag: "D3", width: 750, from: "Bedroom")])).contains { $0.kind == .narrow })
        // Two of three D1 are marked, and the third door without a mark is as wide.
        let short = plan([opening(1, tag: "D1"), opening(2, tag: "D1"), opening(3)], schedule: [ScheduleRow(tag: "D1", width: 900, height: 2100, quantity: 3)]), f = Checker.findings(short)
        #expect(f.map(\.kind) == [.countDiffersFromSchedule] && f[0].detail.contains("Door 3 has no tag") && f[0].openings == [3], "\(f.map(\.sentence))")
    }
}
