import CoreGraphics
import Foundation
import Testing
@testable import LintelCore

/// The same building in every format must give the same doors.
@Suite struct KnownPlanTests {
    static let plans: [(String, KnownPlan)] = [("first", .first), ("second", .second), ("mirrored", KnownPlan.first.mirrored), ("no doors", .empty)]

    @Test(arguments: plans.map(\.0)) func dxf(name: String) throws {
        let known = Self.plans.first { $0.0 == name }!.1
        #expect(known.problems(with: Plan.read(try DXFReader.read(known.dxf)), toPlan: { $0 }) == [])
    }

    @Test(arguments: plans.map(\.0)) func svg(name: String) throws {
        let known = Self.plans.first { $0.0 == name }!.1
        // SVG gives no units, so the scale is measured, as a person would.
        let plan = Plan.read(try SVGReader.read(known.svg), scale: Scale.measured(from: .zero, to: Point(3000, 4000), millimetres: 5000))
        #expect(known.problems(with: plan, toPlan: { Point($0.x - 1425, $0.y + 8750) }) == [])
    }

    @Test(arguments: plans.map(\.0)) func pdf(name: String) throws {
        var known = Self.plans.first { $0.0 == name }!.1
        known.dimensions = true
        let k = 72 / 25.4 / 50, plan = Plan.read(try PDFReader.read(known.pdf()))
        #expect(known.problems(with: plan, toPlan: { Point(($0.x - 1190.55 / 2) / k + 6000, ($0.y - 841.89 / 2) / k + 3500) }) == [])
        #expect(plan.scale.ratio(paperUnit: ScaleReader.paperPoint) == "1:50" && plan.scale.isTrusted)
    }

    @Test func pagesKeepTheirOwnScale() throws {
        var known = KnownPlan.first
        known.dimensions = true
        for order in [[50.0, 100], [100, 50]] {
            for (i, s) in order.enumerated() {
                let plan = Plan.read(try PDFReader.read(known.pdf(scales: order), page: i)), k = 72 / 25.4 / s
                #expect(plan.scale.ratio(paperUnit: ScaleReader.paperPoint) == "1:\(Int(s))")
                #expect(known.problems(with: plan, toPlan: { Point(($0.x - 1190.55 / 2) / k + 6000, ($0.y - 841.89 / 2) / k + 3500) }) == [])
            }
        }
    }

    /// The leaf and the end of the wall behind it are one stroke here, as tracing makes them.
    @Test(arguments: [120.0, 160, 240]) func picture(pixelsPerMetre: Double) throws {
        let known = KnownPlan.first, k = pixelsPerMetre / 1000
        let d = try ImageReader.read(known.image(pixelsPerMetre: pixelsPerMetre))
        func place(_ p: Point) -> Point { Point(p.x / k - 1000, p.y / k - 2000) }
        // Left alone, it finds the doors but only guesses their size, and says so.
        let guess = Plan.read(d)
        #expect(guess.openings.count == 3 && !guess.scale.isTrusted)
        let measured = Plan.read(d, scale: Scale.measured(from: .zero, to: Point(10_000 * k, 0), millimetres: 10_000))
        #expect(known.problems(with: measured, toPlan: place, width: 25, tags: false) == [])
    }

    @Test func aPlanWithoutDoorsIsAnAnswerNotAnError() throws {
        let plan = Plan.read(try PDFReader.read(KnownPlan.empty.pdf()))
        #expect(plan.openings.isEmpty && plan.scale.source == .unknown && !plan.scale.isTrusted)
        #expect(plan.drawing.lineCount > 20)
    }

    @Test func measuringRejectsNonsense() {
        let a = Point(0, 0), b = Point(3, 4)
        #expect(Scale.measured(from: a, to: b, millimetres: 5000)?.millimetresPerUnit == 1000)
        for bad in [0.0, -5, .nan, .infinity, 0.2, 1e12] { #expect(Scale.measured(from: a, to: b, millimetres: bad) == nil) }
        #expect(Scale.measured(from: a, to: a, millimetres: 900) == nil)
        #expect(Scale.measured(from: a, to: Point(1e-9, 0), millimetres: 900) == nil)
        #expect(Scale.measured(from: a, to: Point(.nan, 0), millimetres: 900) == nil)
    }
}
