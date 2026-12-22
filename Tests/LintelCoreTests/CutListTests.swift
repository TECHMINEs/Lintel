import Foundation
import Testing
@testable import LintelCore

@Suite struct CutListTests {
    typealias Piece = CutList.Piece
    typealias Bar = CutList.Bar
    func pieces(_ list: [(Double, Int)], profile: String = "") -> [Piece] { list.enumerated().flatMap { i, x in (0..<x.1).map { Piece(length: x.0, name: "p", profile: profile, door: i * 100 + $0) } } }
    func bars(_ l: Double...) -> [Bar] { l.map { Bar(length: $0) } }

    /// Every piece is cut once and only once, and every bar is accounted for to the millimetre.
    func check(_ c: CutList, _ input: [Piece], kerf: Double, trim: Double = 0) {
        for b in c.cuts {
            let cut = b.pieces.reduce(0) { $0 + $1.length }, whole = b.pieces.count == 1 && abs(cut - b.stock) < 0.5
            #expect(b.sawn == (whole ? 0 : kerf * Double(b.pieces.count)) && b.trim == (whole ? 0 : trim))
            #expect(abs(b.stock - cut - b.sawn - b.trim - b.offcut) < 1e-6 && b.offcut >= 0, "\(b)")
            #expect(b.pieces.allSatisfy { $0.profile == b.profile })
        }
        #expect((c.cuts.flatMap(\.pieces) + c.tooLong + c.short).sorted { ($0.length, $0.door!) < ($1.length, $1.door!) } == input.sorted { ($0.length, $0.door!) < ($1.length, $1.door!) })
    }

    @Test func fourPiecesFillABarExactly() {
        let p = pieces([(2100, 2), (894, 2)]), c = CutList.plan(p, bars: [Bar(length: 6000, available: 1)], kerf: 3)
        check(c, p, kerf: 3)
        #expect(c.bars == 1 && c.isComplete && c.cuts[0].offcut == 0 && c.cuts[0].sawn == 12 && c.used == 5988)
    }

    @Test func oneMillimetreMoreDoesNotFit() {
        let p = pieces([(2100, 2), (894, 1), (895, 1)])
        let one = CutList.plan(p, bars: [Bar(length: 6000, available: 1)], kerf: 3)
        check(one, p, kerf: 3)
        #expect(!one.isComplete && one.short.count == 1 && one.tooLong.isEmpty)
        let two = CutList.plan(p, bars: [Bar(length: 6000, available: 2)], kerf: 3)
        check(two, p, kerf: 3)
        #expect(two.isComplete && two.bars == 2)
    }

    @Test func differentSectionsNeverShareABar() {
        let p = pieces([(2200, 1)], profile: "100 x 65") + pieces([(2200, 1)], profile: "75 x 50")
        let c = CutList.plan(p, bars: [Bar(length: 6000, available: 1, profile: "100 x 65")], kerf: 3)
        check(c, p, kerf: 3)
        #expect(c.bars == 1 && c.tooLong.map(\.profile) == ["75 x 50"] && !c.isComplete)
        #expect(CutList.plan(p, bars: [Bar(length: 6000, available: 1, profile: "100 x 65"), Bar(length: 6000, available: 1, profile: "75 x 50")], kerf: 3).bars == 2)
    }

    @Test func sawCutsAndTrimsAreAllowedFor() {
        let p = pieces([(1500, 2)])
        #expect(CutList.plan(p, bars: bars(3000), kerf: 0).bars == 1)
        for (kerf, trim, count) in [(4.0, 0.0, 2), (0, 1, 2), (0, 0, 1)] {
            let c = CutList.plan(p, bars: bars(3000), kerf: kerf, trim: trim)
            check(c, p, kerf: kerf, trim: trim)
            #expect(c.bars == count)
        }
        // A piece as long as the bar needs no cut, so neither the saw nor the squaring takes anything.
        let whole = pieces([(3000, 1)]), c = CutList.plan(whole, bars: bars(3000), kerf: 4, trim: 10)
        check(c, whole, kerf: 4, trim: 10)
        #expect(c.isComplete && c.cuts[0].offcut == 0)
        // One a little shorter does need one, and there is no room for it.
        #expect(CutList.plan(pieces([(2998, 1)]), bars: bars(3000), kerf: 4).tooLong.count == 1)
    }

    @Test func picksTheBetterStockLength() {
        let c = CutList.plan(pieces([(2100, 6)]), bars: bars(2440, 3050, 4270), kerf: 4)
        #expect(c.patterns.count == 1 && c.patterns[0].stock == 4270 && c.patterns[0].pieces.count == 2 && c.bars == 3)
    }

    @Test func timberInTheWorkshopIsUsedFirst() {
        let p = pieces([(2100, 3)]), c = CutList.plan(p, bars: [Bar(length: 2200, available: 2)] + bars(2440), kerf: 4)
        check(c, p, kerf: 4)
        #expect(c.cuts.filter(\.owned).count == 2 && c.bought == 2440)
    }

    @Test func piecesTooLongForAnyBarAreReported() {
        let p = pieces([(5000, 1), (900, 1)]), c = CutList.plan(p, bars: bars(3660), kerf: 4)
        #expect(c.tooLong.map(\.length) == [5000])
        check(c, p, kerf: 4)
        #expect(CutList.plan(p, bars: [], kerf: 4).tooLong.count == 2)
        #expect(CutList.plan([], bars: bars(3660), kerf: 4).isComplete)
    }

    @Test func manyRandomOrdersAreCutCorrectlyAndClose() {
        var seed: UInt64 = 5
        func next(_ n: Int) -> Int { seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return Int(seed >> 33) % n }
        var bought = 0.0, least = 0.0
        for k in 0..<60 {
            let trim = Double(k % 3) * 5, p = pieces((0..<(2 + next(6))).map { _ in (Double(600 + 25 * next(70)), 1 + next(14)) })
            let c = CutList.plan(p, bars: bars(2440, 3050, 3660, 4270) + (k % 4 == 0 ? [Bar(length: 2700, available: 3)] : []), kerf: 4, trim: trim)
            check(c, p, kerf: 4, trim: trim)
            bought += c.total; least += c.leastPossible
        }
        // Across all of them, within a tenth of a bound that ignores bar lengths altogether.
        #expect(bought / least < 1.10, "\(bought / least)")
    }

    /// Against every possible way of cutting small orders, worked out by brute force.
    @Test func smallOrdersComeCloseToTheBestThereIs() {
        var seed: UInt64 = 11
        func next(_ n: Int) -> Int { seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return Int(seed >> 33) % n }
        let stock = [2440.0, 3050, 4270], kerf = 4.0
        /// The least timber that can be bought for these lengths, by trying every set of pieces for the bar that holds the longest.
        func best(_ list: [Int], _ memo: inout [[Int]: Double]) -> Double {
            guard let first = list.first else { return 0 }
            if let m = memo[list] { return m }
            var least = Double.infinity
            for mask in 0..<(1 << (list.count - 1)) {
                var take = Double(first) + kerf, rest: [Int] = []
                for (i, l) in list.dropFirst().enumerated() { if mask >> i & 1 == 1 { take += Double(l) + kerf } else { rest.append(l) } }
                if let bar = stock.first(where: { $0 >= take }) { least = min(least, bar + best(rest, &memo)) }
            }
            memo[list] = least
            return least
        }
        var worst = 1.0, exact = 0, ours = 0.0, theirs = 0.0
        for _ in 0..<80 {
            let list = (0..<(3 + next(6))).map { _ in 600 + 25 * next(70) }.sorted(by: >)
            var memo: [[Int]: Double] = [:]
            let b = best(list, &memo), c = CutList.plan(pieces(list.map { (Double($0), 1) }), bars: bars(2440, 3050, 4270), kerf: kerf)
            #expect(c.isComplete && c.bought >= b - 1e-6, "better than the best possible: \(list)")
            worst = max(worst, c.bought / b); exact += c.bought <= b + 1e-6 ? 1 : 0; ours += c.bought; theirs += b
        }
        print("cutting: \(exact) of 80 small orders cut as well as possible, \(((ours / theirs - 1) * 100).formatted(.number.precision(.fractionLength(2))))% more timber overall, worst \(((worst - 1) * 100).formatted(.number.precision(.fractionLength(1))))%")
        #expect(ours / theirs < 1.005 && worst < 1.12, "overall \(ours / theirs), worst \(worst)")
    }

    /// Planning runs again after every change, so it has to be quick even for a tower.
    @Test func largeOrdersAreQuick() {
        let p = pieces([(2150, 400), (900, 120), (1050, 20), (750, 60)]), clock = ContinuousClock()
        var c: CutList?
        let took = clock.measure { c = CutList.plan(p, bars: bars(2440, 3050, 3660, 4270), kerf: 4) }
        check(c!, p, kerf: 4)
        print("cutting: 600 pieces planned in \(took.formatted(.units(allowed: [.milliseconds])))")
        #expect(took < .seconds(1))
    }

    @Test func framesFromAnOrder() throws {
        let p = Plan.read(try sample("dxf")), order = Order(p.openings), list = CutList.pieces(order)
        #expect(list.count == 27)                                        // nine hinged doors, three pieces each
        #expect(list.filter { $0.name == "post" }.allSatisfy { $0.length == 2150 })
        // Each piece names its door, and every hinged door gets its two posts and a head.
        #expect(Dictionary(grouping: list, by: { $0.door! }).values.allSatisfy { $0.map(\.name).sorted() == ["head", "post", "post"] })
        #expect(Set(order.cutList.cuts.flatMap(\.pieces).map { $0.door! }) == Set(order.lines.filter { !$0.isBoughtIn }.flatMap(\.openings)))
    }
}
