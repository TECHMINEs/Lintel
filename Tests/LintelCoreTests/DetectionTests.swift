import Foundation
import Testing
@testable import LintelCore

@Suite struct HandingTests {
    /// Seen from above with y up. Hinge on the left and opening away means it shuts clockwise.
    @Test func truthTable() {
        func closing(_ hinge: Point, _ latch: Point, _ tip: Point) -> Closing { Leaf(hinge: hinge, latch: latch, tip: tip).closing }
        #expect(closing(Point(0, 0), Point(1, 0), Point(0, 1)) == .clockwise)
        #expect(closing(Point(1, 0), Point(0, 0), Point(1, 1)) == .anticlockwise)
        #expect(closing(Point(0, 0), Point(1, 0), Point(0, -1)) == .anticlockwise)
        #expect(closing(Point(1, 0), Point(0, 0), Point(1, -1)) == .clockwise)
    }

    @Test func namesAgreeAcrossCountries() {
        // One door: pushed open away from you with the hinges on your left.
        #expect(Closing.clockwise.symbol == 5)
        #expect(HandNaming.american.label(.clockwise) == "LH")
        #expect(HandNaming.din.label(.clockwise) == "DIN right")
        #expect(HandNaming.plain(.clockwise).contains("left"))
        #expect(HandNaming.american.label(.anticlockwise) == "RH")
        #expect(HandNaming.din.label(.anticlockwise) == "DIN left")
    }

    @Test(arguments: [true, false], [true, false]) func handSurvivesRotation(hingeLeft: Bool, up: Bool) throws {
        let expected: Closing = hingeLeft == up ? .clockwise : .anticlockwise
        for degrees in stride(from: 0.0, to: 360, by: 37) {
            let d = doorway(hingeLeft: hingeLeft, up: up, turn: Angle.radians(degrees), move: Point(53_000, -8_000))
            let doors = DoorDetector().doors(in: d, millimetresPerUnit: 1)
            let door = try #require(doors.first, "nothing found at \(degrees)°")
            #expect(doors.count == 1)
            #expect(door.closing == expected, "wrong hand at \(degrees)°")
            #expect(abs(door.width - 900) < 2)
        }
    }

    @Test func mirrorImageHasTheOtherHand() {
        let a = DoorDetector().doors(in: doorway(hingeLeft: true), millimetresPerUnit: 1).first?.closing
        let b = DoorDetector().doors(in: doorway(hingeLeft: false), millimetresPerUnit: 1).first?.closing
        #expect(a != nil && b == a?.reversed)
    }
}

@Suite struct DetectionTests {
    @Test(arguments: [600.0, 750, 900, 1200]) func widths(width: Double) throws {
        for broken in [false, true] {
            let door = try #require(DoorDetector().doors(in: doorway(width: width, asPolyline: broken), millimetresPerUnit: 1).first)
            #expect(abs(door.width - width) < 5)
            #expect(door.kind == .single)
        }
    }

    @Test func scaleOfTheDrawingDoesNotMatter() throws {
        // The same doorway in metres, in millimetres and in PDF points at 1:50.
        for mm in [1000.0, 1, 17.6389] {
            var b = DrawingBuilder()
            for s in doorway().strokes {
                switch s.shape {
                case .line(let l): b.line(l.a * (1 / mm), l.b * (1 / mm), source: b.newSource())
                case .arc(let a): b.arc(Arc(center: a.center * (1 / mm), radius: a.radius / mm, start: a.start, sweep: a.sweep), source: b.newSource())
                case .curve: break
                }
            }
            let door = try #require(DoorDetector().doors(in: b.finish(), millimetresPerUnit: mm).first)
            #expect(abs(door.width * mm - 900) < 2)
        }
    }

    @Test func emptyAndDoorlessSheets() {
        #expect(DoorDetector().doors(in: Drawing(), millimetresPerUnit: 1).isEmpty)
        var b = DrawingBuilder()
        b.arc(Arc(center: .zero, radius: 250, start: 0, sweep: 2 * .pi), source: b.newSource())
        for i in 0..<12 { b.line(Point(Double(i) * 280, 0), Point(Double(i) * 280, 1200), source: b.newSource()) }
        #expect(DoorDetector().doors(in: b.finish(), millimetresPerUnit: 1).isEmpty)
    }

    /// Adding support for a door, with everything else held still, can't make it less likely. That holds for both ways of scoring.
    @Test(arguments: [SwingModel.standard, .rules]) func moreEvidenceNeverLowersTheScore(m: SwingModel) {
        var seed: UInt64 = 99
        func next() -> Double { seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return Double(seed >> 40) / Double(1 << 24) }
        for _ in 0..<800 {
            let x = SwingFeatures.names.map { _ in next() }
            for (k, way) in SwingFeatures.directions.enumerated() where way != 0 {
                var more = x
                more[k] = min(1, x[k] + next() * (1 - x[k]))
                #expect(Double(way) * (m.probability(more) - m.probability(x)) >= -1e-12, "\(SwingFeatures.names[k]) pushes the wrong way")
            }
        }
    }

    /// The rules know a textbook door, and what isn't one, without having been shown any.
    @Test func rulesTellADoorFromABasin() throws {
        let doors = DoorDetector(model: .rules)
        for left in [true, false] { for up in [true, false] {
            let found = doors.doors(in: doorway(hingeLeft: left, up: up), millimetresPerUnit: 1)
            #expect(found.count == 1 && found[0].confidence > 0.9 && found[0].leaves[0].closing == (left == up ? .clockwise : .anticlockwise))
        } }
        for known in [KnownPlan.first, .second, .first.mirrored, .empty] { #expect(known.problems(with: Plan.read(try DrawingFile.read(known.dxf, fileExtension: "dxf"), detector: doors), toPlan: { $0 }).isEmpty) }
        let flat = Plan.read(try sample("dxf"), detector: doors)
        #expect(flat.openings.filter(\.isOrdered).count == 10)
    }

    /// A build without the research model must not have it hidden away somewhere either.
    @Test func thisBuildSaysHowItScores() {
        #if RULES_ONLY
        #expect(SwingModel.standard.origin == .rules && SwingModel.standard.trees.isEmpty && Lintel.scoring.contains("hand-written"))
        #else
        #expect(SwingModel.standard.origin == .research && SwingModel.standard.trees.count > 100 && Lintel.scoring.contains("CC BY-NC"))
        #endif
        #expect(DoorDetector().model.origin == SwingModel.standard.origin)
    }

    #if !RULES_ONLY
    @Test func modelSurvivesBeingSaved() throws {
        let m = SwingModel.standard
        let copy = try #require(SwingModel(encoded: m.encoded))
        let x = SwingFeatures.names.indices.map { Double($0) / 15 }
        #expect(abs(copy.probability(x) - m.probability(x)) < 1e-3)
        #expect(SwingModel(encoded: "0\n1 2 3") == nil)
    }

    /// Every cut of every tree, tried just below, on and just above it. Reading the model back changes no answer.
    @Test func savedCutsDecideTheSameWay() throws {
        let m = SwingModel.standard, copy = try #require(SwingModel(encoded: m.encoded))
        #expect(copy.trees.count == m.trees.count)
        for (a, b) in zip(m.trees, copy.trees) {
            #expect(a.feature == b.feature)
            for n in 0..<7 {
                for nudge in [-1e-3, -1e-4, 1e-4, 1e-3] {
                    // Measurements are rounded to steps of at least 0.0278, so this is far finer than anything real.
                    let x = a.threshold[n] + nudge
                    #expect((x < a.threshold[n]) == (x < b.threshold[n]), "cut \(a.threshold[n]) became \(b.threshold[n])")
                }
            }
        }
        // No measurement ever falls on a cut, or within what is lost when it is written with four decimals.
        let steps: [Double] = [5.0 / 90, 0.025, 0.05, 0.1, 0.1, 0.25, 0.25, 0.1, 0.1, 1.0 / 3, 1.0 / 6, 5.0 / 45, 1, 1, 1]
        for t in m.trees { for n in 0..<7 where t.threshold[n] > -1e8 {
            let k = t.threshold[n] / steps[t.feature[n]]
            #expect(abs(k - k.rounded()) * steps[t.feature[n]] > 1e-4, "\(SwingFeatures.names[t.feature[n]]) can land on \(t.threshold[n])")
        } }
    }
    #endif
}
