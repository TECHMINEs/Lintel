import Foundation
import Testing
@testable import LintelCore

@Suite struct CutListTests {
    func pieces(_ list: [(Double, Int)]) -> [CutList.Piece] { list.flatMap { l, n in Array(repeating: CutList.Piece(length: l, name: "\(Int(l))"), count: n) } }

    /// Every piece is cut exactly once and no bar is overfilled.
    func check(_ c: CutList, _ input: [CutList.Piece], _ stock: [Double], _ kerf: Double) {
        var cut: [CutList.Piece: Int] = [:]
        for p in c.patterns {
            #expect(stock.contains(p.stock))
            #expect(p.pieces.reduce(0) { $0 + $1.length } + kerf * Double(p.pieces.count - 1) <= p.stock + 1e-6)
            for x in p.pieces { cut[x, default: 0] += p.count }
        }
        for x in c.tooLong { cut[x, default: 0] += 1 }
        #expect(cut == Dictionary(input.map { ($0, 1) }, uniquingKeysWith: +))
    }

    @Test func perfectFitWastesNothing() {
        let p = pieces([(2100, 4), (900, 4)])
        let c = CutList.plan(p, stock: [3000], kerf: 0)
        check(c, p, [3000], 0)
        #expect(c.bars == 4 && c.waste < 1e-9)
    }

    @Test func sawCutsAreAllowedFor() {
        // Without the saw these fit exactly. With it they can't share a bar.
        let p = pieces([(1500, 2)])
        #expect(CutList.plan(p, stock: [3000], kerf: 0).bars == 1)
        let c = CutList.plan(p, stock: [3000], kerf: 4)
        check(c, p, [3000], 4)
        #expect(c.bars == 2)
    }

    @Test func picksTheBetterStockLength() {
        let c = CutList.plan(pieces([(2100, 6)]), stock: [2440, 3050, 4270], kerf: 4)
        #expect(c.patterns.allSatisfy { $0.stock == 4270 && $0.pieces.count == 2 })
        #expect(c.bars == 3)
    }

    @Test func piecesTooLongForAnyBarAreReported() {
        let p = pieces([(5000, 1), (900, 1)])
        let c = CutList.plan(p, stock: [3660], kerf: 4)
        #expect(c.tooLong.map(\.length) == [5000])
        check(c, p, [3660], 4)
        #expect(CutList.plan(p, stock: [], kerf: 4).tooLong.count == 2)
    }

    @Test func manyRandomOrdersAreCutCorrectlyAndClose() {
        var seed: UInt64 = 5
        func next(_ n: Int) -> Int { seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return Int(seed >> 33) % n }
        let stock = [2440.0, 3050, 3660, 4270]
        var bought = 0.0, least = 0.0
        for _ in 0..<60 {
            let p = pieces((0..<(2 + next(6))).map { _ in (Double(600 + 25 * next(70)), 1 + next(14)) })
            let c = CutList.plan(p, stock: stock, kerf: 4)
            check(c, p, stock, 4)
            bought += c.bought; least += c.leastPossible
        }
        // Across all of them, within a tenth of a bound that ignores saw cuts and bar lengths altogether.
        #expect(bought / least < 1.10, "\(bought / least)")
    }

    @Test func framesFromAnOrder() throws {
        let p = try #require(Plan.read(sample("dxf")))
        let list = CutList.pieces(Order(p.openings, schedule: p.schedule), extra: 50)
        #expect(list.count == 27)                                        // nine hinged doors, three pieces each
        #expect(list.filter { $0.name == "post" }.allSatisfy { $0.length == 2150 })
    }
}
