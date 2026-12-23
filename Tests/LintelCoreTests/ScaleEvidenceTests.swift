import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import LintelCore

/// A confidently wrong scale makes every door on the sheet wrong at once, so agreement is held to a high standard.
@Suite struct ScaleEvidenceTests {
    /// A sheet of dimension lines and nothing else. Each entry is written once, on a line drawn at the given scale.
    static func sheet(_ groups: [(count: Int, scale: Double, upright: Bool)], from start: Point = .zero, into b: inout DrawingBuilder) {
        var n = 0
        for g in groups {
            for i in 0..<g.count {
                // All different, so no two are the same size printed twice.
                let mm = 2000.0 + Double(n) * 370 + Double(i) * 13, long = mm / g.scale, row = Double(n) * 60
                let u = g.upright ? Point(0, 1) : Point(1, 0), side = g.upright ? Point(-1, 0) : Point(0, 1)
                let a = start + (g.upright ? Point(-200 - row, 0) : Point(0, row)), c = a + u * (long / 2) + side * 5
                b.line(a, a + u * long, source: b.newSource())
                let half = g.upright ? Point(3, 12) : Point(12, 3)
                b.texts.append(TextRun(String(Int(mm)), box: Box([c - half, c + half]), height: 5, angle: g.upright ? .pi / 2 : 0))
                n += 1
            }
        }
    }

    static func plan(_ groups: [(count: Int, scale: Double, upright: Bool)]) -> Drawing {
        var b = DrawingBuilder()
        sheet(groups, into: &b)
        return b.finish()
    }

    @Test func sevenOfSixteenIsNotAgreement() throws {
        let d = Self.plan([(7, 50, false), (6, 100, false), (3, 75, false)])
        let (scale, evidence) = ScaleReader.examine(d), e = try #require(evidence)
        #expect(e.read == 16)
        #expect(e.options.map(\.sightings.count) == [7, 6, 3])
        #expect(e.doubts == [.contested] && !e.isSure)
        let s = try #require(scale)
        // The leading answer is offered, and nobody is told to rely on it.
        #expect(abs(s.millimetresPerUnit - 50) < 0.01 && !s.isTrusted)
        #expect(s.explanation.contains("7 of 16") && s.explanation.contains("Check one"))
        #expect(Plan.read(d).scale == s && Plan.read(d).scaleEvidence == e)
    }

    @Test(arguments: [(6, 3, true), (5, 3, false), (4, 4, false), (9, 1, true)]) func theLeaderNeedsTwiceTheSupport(first: Int, second: Int, sure: Bool) throws {
        let s = try #require(ScaleReader.read(Self.plan([(first, 50, false), (second, 100, false)])))
        #expect(s.isTrusted == sure, "\(first) against \(second)")
    }

    @Test func oneOrTwoSizesAreNeverEnough() {
        #expect(ScaleReader.read(Self.plan([(1, 50, false)])) == nil)
        let two = ScaleReader.read(Self.plan([(2, 50, false)]))
        #expect(two?.isTrusted == false)
        #expect(ScaleReader.read(Self.plan([(3, 50, false)]))?.isTrusted == true)
    }

    @Test func aSheetStretchedOneWayIsNoticed() throws {
        // Two per cent is too little to split the sizes into two groups, and enough to spoil a door.
        for up in [51.0, 60] {
            let e = try #require(ScaleReader.examine(Self.plan([(5, 50, false), (5, up, true)])).evidence)
            #expect(e.doubts.contains(.stretched), "\(up)")
        }
        #expect(try #require(ScaleReader.examine(Self.plan([(5, 50, false), (5, 50, true)])).evidence).isSure)
    }

    @Test func aSizePrintedTwiceIsOneSize() throws {
        var d = Self.plan([(2, 50, false)])
        // An invisible copy of the words lies on top of them, as in scans made searchable.
        for t in d.texts { var c = t; c.box = Box([t.box.center - Point(11, 3), t.box.center + Point(13, 3)]); d.texts += [c, c] }
        let e = try #require(ScaleReader.examine(d).evidence)
        #expect(e.read == 2 && e.doubts == [.tooFew])
    }

    @Test func anEnlargedDetailIsFoundAndDoesNotDecide() throws {
        var b = DrawingBuilder()
        Self.sheet([(8, 50, false)], into: &b)
        Self.sheet([(4, 5, false)], from: Point(4000, 0), into: &b)
        let e = try #require(ScaleReader.examine(b.finish()).evidence)
        #expect(e.isSure && abs(e.options[0].millimetresPerUnit - 50) < 0.01)
        #expect(e.options.count > 1 || e.secondScale != nil)
    }

    @Test func thePrintedScaleCountsOnlyWhenSizesBearItOut() throws {
        let paper = 50 * 25.4 / 72
        var d = Self.plan([(2, paper, false)])
        d.paperUnit = ScaleReader.paperPoint
        d.texts.append(TextRun("SCALE 1:50", box: Box([Point(900, 900), Point(980, 910)]), height: 8))
        #expect(ScaleReader.read(d)?.source == .confirmedNote("1:50", agreeing: 2))
        // The same note on a sheet reduced to half size is wrong, and the sizes say so.
        var half = Self.plan([(4, paper * 2, false)])
        half.paperUnit = ScaleReader.paperPoint
        half.texts.append(d.texts.last!)
        let s = try #require(ScaleReader.read(half))
        #expect(s.ratio(paperUnit: ScaleReader.paperPoint) == "1:100" && s.isTrusted)
        #expect(ScaleReader.alternatives(half).contains { $0.source == .note("1:50") })
        // With no sizes at all the note is used and not vouched for.
        var bare = Drawing(strokes: d.strokes, texts: [d.texts.last!])
        bare.paperUnit = ScaleReader.paperPoint
        #expect(ScaleReader.read(bare).map { $0.source == .note("1:50") && !$0.isTrusted } == true)
    }

    @Test func luckIsMeasured() {
        // Three that agree out of three readings is no accident. Three out of thirty may well be.
        #expect(ScaleEvidence.odds(of: 3, votes: 3, range: 1.03) < 0.01)
        #expect(ScaleEvidence.odds(of: 3, votes: 30, range: 1.03) > 0.5)
        #expect(ScaleEvidence.odds(of: 13, votes: 40, range: 1.03) < 1e-6)
    }

    @Test func outliersAreKeptForInspection() throws {
        var b = DrawingBuilder()
        Self.sheet([(9, 50, false)], into: &b)
        // One dimension was typed over: 4000 on a line that is 3400 long.
        b.line(Point(0, 2000), Point(68, 2000), source: b.newSource())
        b.texts.append(TextRun("4000", box: Box([Point(22, 2002), Point(46, 2008)]), height: 5))
        let e = try #require(ScaleReader.examine(b.finish()).evidence)
        #expect(e.isSure && e.read == 10 && e.options[0].sightings.count == 9)
        #expect(e.options.dropFirst().contains { $0.sightings.contains { $0.text == "4000" } })
        #expect(e.options[0].sightings.allSatisfy { abs(e.options[0].error(of: $0)) < 0.001 })
    }

    // MARK: - What a size measures

    enum Ends: CaseIterable { case ticks, witnessLines, both, nothing }

    /// A row of sizes along the sheet, lettered above lines that run `past` units beyond where they measure to.
    static func row(_ mm: [Double], scale: Double, past: Double, _ ends: Ends, oneLine: Bool = false, letters: (Double) -> String = { String(Int($0)) }) -> Drawing {
        var b = DrawingBuilder(), x = 0.0
        let h = 5.0, whole = mm.reduce(0, +) / scale
        func line(_ a: Point, _ q: Point) { b.line(a, q, source: b.newSource()) }
        if oneLine { line(Point(-past, 0), Point(whole + past, 0)) }
        for m in mm {
            let long = m / scale, y = oneLine ? 0 : Double(b.texts.count) * 40
            if !oneLine { line(Point(x - past, y), Point(x + long + past, y)) }
            for e in [x, x + long] where !(oneLine && e == x && x > 0) {
                if ends == .ticks || ends == .both { line(Point(e - 2, y - 2), Point(e + 2, y + 2)) }
                if ends == .witnessLines || ends == .both { line(Point(e, y - 6), Point(e, y + 9)) }
            }
            let c = Point(x + long / 2, y + 5), half = Point(Double(letters(m).count) * 1.6, h / 2)
            b.texts.append(TextRun(letters(m), box: Box([c - half, c + half]), height: h))
            x += long
        }
        return b.finish()
    }

    /// Architects draw a dimension line a little past its ticks. Taking the whole line for the size put every door out by two to ten
    /// per cent, and as rooms are much of a size the answers even agreed with each other.
    @Test(arguments: [Ends.ticks, .witnessLines, .both]) func sizesAreMeasuredFromMarkToMark(_ ends: Ends) throws {
        for past in [0.0, 1.5, 4] {
            let (scale, evidence) = ScaleReader.examine(Self.row([3150, 1450, 2200, 3600, 2950], scale: 35.28, past: past, ends)), s = try #require(scale), e = try #require(evidence)
            #expect(abs(s.millimetresPerUnit / 35.28 - 1) < 0.0005 && s.isTrusted, "\(ends), \(past) past: \(s.millimetresPerUnit)")
            #expect(e.options[0].sightings.count == 5)
        }
    }

    /// Every other office draws one long line with ticks on it and letters each stretch.
    @Test func aRowOfSizesOnOneLineIsReadStretchByStretch() throws {
        for ends in [Ends.ticks, .witnessLines, .both] {
            let e = try #require(ScaleReader.examine(Self.row([3150, 1450, 2200, 3600], scale: 50, past: 3, ends, oneLine: true)).evidence)
            #expect(e.isSure && e.options[0].sightings.map(\.text).sorted() == ["1450", "2200", "3150", "3600"] && abs(e.options[0].millimetresPerUnit - 50) < 0.03, "\(ends)")
        }
    }

    /// With no marks to go by the lines are all there is. If they run past, the sizes disagree a little, and that has to be noticed.
    @Test func roughAgreementIsDoubted() throws {
        let e = try #require(ScaleReader.examine(Self.row([3150, 2700, 3300, 3600, 2950], scale: 35.28, past: 3, .nothing)).evidence)
        #expect(e.doubts.contains(.uneven) && !e.isSure)
        let exact = try #require(ScaleReader.examine(Self.row([3150, 2700, 3300, 3600, 2950], scale: 35.28, past: 0, .nothing)).evidence)
        #expect(exact.isSure)
    }

    /// 9.60 is metres, 960 centimetres and 9600 millimetres, and a sheet without doors to judge by must not get that wrong.
    @Test func theUnitHasToMakeSense() throws {
        let rooms = [3150.0, 1450, 2200, 3600, 9600]
        for (letters, name) in [({ String(format: "%.2f", $0 / 1000) }, "metres"), ({ String(Int($0 / 10)) }, "centimetres"), ({ String(Int($0)) }, "millimetres")] as [((Double) -> String, String)] {
            let s = try #require(ScaleReader.examine(Self.row(rooms, scale: 50, past: 2, .both, letters: letters)).scale)
            #expect(abs(s.millimetresPerUnit - 50) < 0.1 && s.isTrusted, "\(name): \(s.millimetresPerUnit)")
        }
        #expect(!ScaleReader.makesSense([.bare(9.6), .bare(3.15)], in: .millimetres) && !ScaleReader.makesSense([.bare(9600), .bare(3150)], in: .metres))
        #expect(!ScaleReader.makesSense([.bare(126), .bare(96), .bare(48)], in: .inches) && ScaleReader.makesSense([.exact(millimetres: 3048), .bare(36)], in: .inches))
    }

    /// Where an office draws its doors half open, those are the doors there are to go by.
    @Test func halfOpenDoorsCountTowardsAGuess() throws {
        var b = DrawingBuilder()
        for i in 0..<4 {
            let h = Point(Double(i) * 60, 0), r = 25.0, a = Angle.radians(45)
            b.line(h, h + .polar(r, a), source: b.newSource()); b.arc(Arc(center: h, radius: r, start: 0, sweep: a), source: b.newSource())
        }
        #expect(ScaleFromDoors.clearSwings(b.finish()).count == 4)
    }

    @Test(arguments: [("SCALE 1:100", 100), ("SCALE - 1:50 @ A1", 50), ("Scale 1/200", 200), ("1：100", 100), ("1/4\" = 1'-0\"", 48), ("SCALE: 1/8\"=1'0\"", 96), ("3/16” = 1’-0”", 64), ("1\" = 20'", 240)])
    func scaleNotesAreRead(_ words: String, _ ratio: Double) { #expect(ScaleReader.plotRatio(words) == ratio) }

    @Test(arguments: ["11:30", "DATE 21:10:2026", "1/2 BRICK WALL", "1:5", "RAMP 1:12000", "3/4\" PLY", "2026/100", "D1/900"]) func otherWordsAreNot(_ words: String) { #expect(ScaleReader.plotRatio(words) == nil, "\(words)") }

    /// A note means something only on paper of known size. In a drawing whose unit is anything at all it says nothing.
    @Test func aNoteNeedsPaper() {
        var d = Self.plan([(1, 50, false)])
        d.texts.append(TextRun("SCALE 1:100", box: Box([Point(0, -50), Point(40, -44)]), height: 5))
        #expect(ScaleReader.fromNote(d) == nil)
        d.paperUnit = 25.4 / 200
        #expect(ScaleReader.fromNote(d)?.millimetresPerUnit == 12.7 && ScaleReader.fromNote(d)?.ratio(paperUnit: d.paperUnit) == "1:100")
    }

    /// A scanner writes down how finely it scanned, and with that a picture is a sheet of known size. A telephone writes 72 for anything.
    @Test func aScanKnowsItsPaper() throws {
        for (dpi, side, unit) in [(200.0, 600, 0.127), (300, 5000, 25.4 / 300 * 5000 / 4200), (72, 600, nil), (144, 600, nil)] as [(Double, Int, Double?)] {
            let c = ScanLab.grey(side, side / 2), out = NSMutableData(), to = try #require(CGImageDestinationCreateWithData(out, "public.png" as CFString, 1, nil))
            c.setLineWidth(3); c.setStrokeColor(gray: 0, alpha: 1); c.stroke(CGRect(x: 60, y: 60, width: side - 120, height: side / 2 - 120))
            CGImageDestinationAddImage(to, try #require(c.makeImage()), [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi] as CFDictionary); CGImageDestinationFinalize(to)
            let got = try ImageReader.read(out as Data).paperUnit
            #expect(unit == nil ? got == nil : abs((got ?? 0) - unit!) < 1e-6, "\(dpi): \(got ?? 0)")
        }
    }

    /// 3600 typed as 36000 has to be caught before it is set. Afterwards every door is wrong alike and nothing looks odd.
    @Test func aMistypedLengthIsSeenBeforeItIsSet() throws {
        var known = KnownPlan.first
        known.dimensions = true
        let p = Plan.read(try SVGReader.read(known.svg)), wall = 4000 / p.scale.millimetresPerUnit
        let right = try #require(ScaleTrial(p, length: wall, millimetres: 4000)), tenfold = try #require(ScaleTrial(p, length: wall, millimetres: 40_000)), slip = try #require(ScaleTrial(p, length: wall, millimetres: 4400))
        #expect(right.doubts.isEmpty && right.doors.map { $0.contains(900) } == true)
        #expect(tenfold.doubts.count == 2 && tenfold.doubts[0].contains("9000 mm"))
        // A tenth out still gives believable doors. Only the sizes written on the sheet notice.
        #expect(slip.doubts.count == 1 && slip.doubts[0].contains("4000 mm"), "\(slip.doubts)")
        #expect(ScaleTrial(p, length: 0, millimetres: 900) == nil)
    }

    @Test func aScaleMeasuredOnceSaysSoUntilItIsChecked() throws {
        var p = Plan.read(try SVGReader.read(KnownPlan.first.svg), scale: Scale(millimetresPerUnit: 1, source: .manual))
        func asks(_ p: Plan) -> Bool { Takeoff(project: "T", sheets: [.init(name: "G", plan: p)]).issues.contains { $0.title.contains("rests on one measurement") } }
        #expect(asks(p))
        p.scaleIsChecked = true
        #expect(!asks(p))
        var r = SheetRecord(id: 0)
        r.millimetresPerUnit = 1; r.scaleIsChecked = true
        #expect(try JSONDecoder().decode(SheetRecord.self, from: JSONEncoder().encode(r)).scaleIsChecked && !JSONDecoder().decode(SheetRecord.self, from: Data(#"{"id":0}"#.utf8)).scaleIsChecked)
    }
}
