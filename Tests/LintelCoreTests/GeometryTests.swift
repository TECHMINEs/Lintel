import Foundation
import Testing
@testable import LintelCore

@Suite struct GeometryTests {
    @Test func circleThroughThreePoints() throws {
        let c = try #require(Arc.circle(Point(5, 0), Point(0, 5), Point(-5, 0)))
        #expect(c.center.length < 1e-9)
        #expect(abs(c.radius - 5) < 1e-9)
        #expect(Arc.circle(Point(0, 0), Point(1, 1), Point(2, 2)) == nil)
    }

    @Test func circleFitFarFromOrigin() throws {
        // Real site coordinates run to millions, which breaks naive fitting.
        let c = Point(4_512_300, 9_873_120)
        let pts = (0...12).map { c + Point.polar(900, Double($0) / 12 * .pi / 2) }
        let fit = try #require(Arc.fitCircle(pts))
        #expect(fit.center.distance(to: c) < 0.01)
        #expect(abs(fit.radius - 900) < 0.01)
    }

    @Test func arcThroughPicksTheRightWayRound() {
        let short = Arc.through(Point(1, 0), .polar(1, 0.5), Point(0, 1), center: .zero, radius: 1)
        #expect(abs(short.sweep - .pi / 2) < 1e-9)
        let long = Arc.through(Point(1, 0), .polar(1, -0.5), Point(0, 1), center: .zero, radius: 1)
        #expect(abs(long.sweep + 1.5 * .pi) < 1e-9)
    }

    @Test func transformsRunInOrder() {
        let t = Transform.scale(2, 2).then(.rotation(.pi / 2)).then(.translation(Point(10, 0)))
        let p = t.apply(Point(1, 0))
        #expect(p.distance(to: Point(10, 2)) < 1e-9)
        #expect(t.keepsCircles)
        #expect(!Transform.scale(2, 1).keepsCircles)
    }

    @Test func spatialIndexMatchesAFullSearch() {
        var seed: UInt64 = 7
        func next() -> Double { seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return Double(seed >> 40) / Double(1 << 24) }
        let boxes = (0..<600).map { _ -> Box in
            let p = Point(next() * 1000, next() * 1000)
            return Box([p, p + Point(next() * 60, next() * 60)])
        }
        let index = SpatialIndex(boxes: boxes)
        for _ in 0..<60 {
            let p = Point(next() * 1000, next() * 1000), area = Box([p, p + Point(next() * 200, next() * 200)])
            #expect(index.query(area) == boxes.indices.filter { boxes[$0].intersects(area) })
        }
        #expect(SpatialIndex(boxes: []).query(Box([.zero])).isEmpty)
    }

    @Test func arcBoundsReachTheTopOfTheSwing() {
        let b = Stroke(.arc(Arc(center: .zero, radius: 10, start: .pi / 4, sweep: .pi / 2))).bounds
        #expect(abs(b.maxY - 10) < 1e-9)
    }
}

@Suite struct ArcRecoveryTests {
    @Test(arguments: [6, 12, 40, 90]) func polylinesBecomeArcsAgain(pieces: Int) throws {
        var b = DrawingBuilder()
        let id = b.newSource()
        let p = (0...pieces).map { Point.polar(900, Double($0) / Double(pieces) * .pi / 2) }
        for (a, c) in zip(p, p.dropFirst()) { b.line(a, c, source: id) }
        let d = b.finish()
        #expect(d.arcCount == 1 && d.lineCount == 0)
        guard case .arc(let a) = try #require(d.strokes.first).shape else { return }
        #expect(abs(a.radius - 900) < 1)
        #expect(abs(abs(a.sweep) - .pi / 2) < 0.01)
    }

    @Test func separateStrokesInAnyOrderAreJoined() {
        var b = DrawingBuilder()
        let p = (0...20).map { Point.polar(800, Double($0) / 20 * .pi / 2) }
        for i in (0..<20).sorted(by: { ($0 * 7) % 20 < ($1 * 7) % 20 }) { b.line(p[i], p[i + 1], source: b.newSource()) }
        let d = b.finish()
        #expect(d.arcCount == 1)
        #expect(d.strokes.first?.sources.count == 20)
    }

    @Test func straightAndCornerLinesStayLines() {
        var b = DrawingBuilder()
        let id = b.newSource()
        let p = [Point(0, 0), Point(100, 0), Point(100, 100), Point(0, 100), Point(0, 0), Point(-50, 0)]
        for (a, c) in zip(p, p.dropFirst()) { b.line(a, c, source: id) }
        let d = b.finish()
        #expect(d.arcCount == 0 && d.lineCount == 5)
    }

    @Test func bezierQuarterCircle() throws {
        var b = DrawingBuilder()
        let k = 0.5522847498 * 100
        b.bezier(Point(100, 0), Point(100, k), Point(k, 100), Point(0, 100), source: b.newSource())
        guard case .arc(let a) = try #require(b.finish().strokes.first).shape else { Issue.record("not an arc"); return }
        #expect(a.center.length < 0.1)
        #expect(abs(a.radius - 100) < 0.1)
    }

    @Test func dashedSwingIsOneArc() {
        var b = DrawingBuilder()
        for i in 0..<9 { b.arc(Arc(center: .zero, radius: 900, start: Double(i) * 0.175, sweep: 0.1), source: b.newSource()) }
        let d = b.finish()
        #expect(d.arcCount == 1)
        #expect(d.strokes.first?.sources.count == 9)
    }

    @Test func pieceAcrossTheSeamJoins() {
        var b = DrawingBuilder()
        b.arc(Arc(center: .zero, radius: 10, start: .pi - 0.8, sweep: 0.8), source: b.newSource())
        b.arc(Arc(center: .zero, radius: 10, start: -.pi, sweep: 0.7), source: b.newSource())
        let d = b.finish()
        #expect(d.arcCount == 1)
        guard case .arc(let a)? = d.strokes.first?.shape else { return }
        #expect(abs(a.sweep - 1.5) < 1e-6)
    }
}
