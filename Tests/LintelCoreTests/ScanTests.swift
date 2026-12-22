import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import LintelCore

/// The same small building, spoiled one way at a time. Every case is made afresh from fixed numbers, so a failure can be repeated.
@Suite struct ScanTests {
    typealias Case = (name: String, picture: ScanLab.Picture, lab: ScanLab)

    static func cases() -> [Case] {
        var out: [Case] = [], lab = ScanLab()
        func add(_ name: String, _ p: ScanLab.Picture) { out.append((name, p, lab)) }
        for ppm in [60.0, 80, 100, 120, 160, 200, 240] { lab.pixelsPerMetre = ppm; add("\(Int(ppm)) pixels a metre", lab.clean()) }
        lab.pixelsPerMetre = 160
        let c = lab.clean()
        for a in [-7.0, -5, -3, -2, -1, -0.5, 0.5, 1, 2, 3, 5, 7, 20, 45, 90] { add("turned \(a)", ScanLab.turned(c, a)) }
        for (t, b, r, f) in [(3.0, 0.0, 0.0, 0.72), (8, 0, 0, 0.72), (15, 0, 0, 0.72), (25, 0, 0, 0.72), (0, 10, 0, 0.72), (10, -8, 3, 0.72), (15, 12, -6, 0.72), (15, 0, 0, 1.1), (15, 10, 4, 1.1), (12, 0, 0, 0.55)] {
            add("photo tilted \(t), \(b), turned \(r), lens \(f)", ScanLab.photographed(c, tilt: t, side: b, turn: r, lens: f))
        }
        for (t, b, r) in [(8.0, 0.0, 0.0), (10, -8, 3), (15, 12, -6)] { add("cropped photo \(t), \(b), \(r)", ScanLab.photographed(c, tilt: t, side: b, turn: r, cropped: true)) }
        for v in [0.6, 0.4, 0.25, 0.15] { add("contrast \(v)", ScanLab.pixels(c) { x, _, _ in 0.5 + (x - 0.5) * v + 0.2 }) }
        for v in [0.3, 0.6, 0.8] { add("shadow \(v)", ScanLab.pixels(c) { x, a, b in x * (1 - v * (a * 0.7 + b * 0.3)) }) }
        add("folds", ScanLab.pixels(c) { x, a, _ in x * (abs(a - 0.33) < 0.006 || abs(a - 0.66) < 0.006 ? 0.72 : 1) })
        for r in [1.0, 2, 3, 4] { add("blur \(r)", ScanLab.blurred(c, r)) }
        for n in [0.1, 0.2, 0.3, 0.35] { add("grain \(n)", ScanLab.noise(c, n)) }
        for q in [0.5, 0.2, 0.05] { add("jpeg \(q)", ScanLab.jpeg(c, q)) }
        add("light on dark", ScanLab.upsideDark(c))
        lab.plan = .second; add("the second building", lab.clean())
        lab.plan = KnownPlan.first.mirrored; add("mirrored", lab.clean())
        lab.plan.clutter = true; add("with furniture and a loose curve", lab.clean())
        lab.plan = .empty; add("furniture and no doors", lab.clean())
        return out
    }

    /// Doors may be missed in a bad picture. A hinge on the wrong side or a door that isn't there may not come out of any.
    @Test func damageCostsDoorsButNeverInventsThem() throws {
        var found = 0, there = 0, sizes = 0
        for (name, picture, lab) in Self.cases() {
            let s = try lab.judge(picture).score
            #expect(s.extra == 0 && s.wrongHand == 0, "\(name): \(s.text)")
            found += s.found; there += lab.plan.doors.count; sizes += s.wrongSize
            if s.found < lab.plan.doors.count || s.wrongSize > 0 { print("scan: \(name), \(lab.plan.doors.count) doors: \(s.text)") }
        }
        print("scan: \(found) of \(there) doors, \(sizes) more than 35 mm out")
        #expect(Double(found) > 0.97 * Double(there) && sizes <= 2)
    }

    /// A width shouldn't depend on how finely the sheet was scanned.
    @Test func sizesHoldAtEveryResolution() throws {
        var lab = ScanLab(), off: [Double] = [], there = 0
        for plan in [KnownPlan.first, .second, .first.mirrored] {
            for ppm in stride(from: 60.0, through: 260, by: 20) {
                (lab.plan, lab.pixelsPerMetre) = (plan, ppm)
                let k = ppm / 1000, p = Plan.read(try ImageReader.read(plan.image(pixelsPerMetre: ppm), words: false), scale: Scale(millimetresPerUnit: 1 / k, source: .manual))
                there += plan.doors.count
                for o in p.openings where !o.isUnsure {
                    let m = o.read.opening.midpoint * (1 / k) - Point(1000, 2000)
                    if let want = plan.doors.first(where: { $0.middle.distance(to: m) < 100 }) { off.append(o.drawnWidth - want.width) }
                }
            }
        }
        off.sort()
        print("scan: widths of \(off.count) of \(there) doors from \(Int(off[0])) to +\(Int(off[off.count - 1])) mm out, middle \(Int(off[off.count / 2])) mm")
        #expect(off.count > there * 97 / 100 && off.allSatisfy { abs($0) <= 25 } && abs(off[off.count / 2]) < 5)
    }

    /// Tags stand alone on a sheet with little else to read, which is when recognition muddles them most.
    @Test(arguments: [(110.0, 0.0), (160, 2.0), (230, 0)]) func lonelyTagsAreRead(pixelsPerMetre: Double, turn: Double) throws {
        var lab = ScanLab()
        lab.pixelsPerMetre = pixelsPerMetre
        for plan in [KnownPlan.first, .second] {
            lab.plan = plan
            let (s, read) = try lab.judge(ScanLab.turned(lab.clean(), turn), words: true)
            #expect(s.found == plan.doors.count && s.wrongTag == 0, "\(pixelsPerMetre): \(s.text), \(read.drawing.texts.map(\.text))")
        }
    }

    /// What looks like a tag is taken for one, and says that it was hard to read.
    @Test func lookAlikesSaySo() {
        #expect(ShortMarks.likeness("03") == "D3" && ShortMarks.likeness("DZ") == "D2" && ShortMarks.likeness("DI") == "D1" && ShortMarks.likeness("D l") == "D1" && ShortMarks.likeness("O10") == "D10")
        for no in ["TO", "3", "00", "D", "W1", "BED", "1200", "D1021", "MM"] { #expect(ShortMarks.likeness(no) == nil, "\(no)") }
        #expect(TagReader.name("M1021") == nil && TagReader.name("DI") == nil, "a size code or a stray word is no door tag")
        var d = Drawing()
        d.texts = [TextRun("D3", box: Box([Point(0, 0), Point(20, 10)]), height: 10)]
        d.texts[0].others = ["03"]
        #expect(TagReader.tags(d).first?.others == ["03"])
    }

    /// A phone writes the picture down sideways and adds a note to turn it. A thumbnail inside the file must not be what is measured.
    @Test func thePictureIsReadUprightAndWhole() throws {
        let lab = ScanLab(), c = lab.clean(), w = c.image.width, h = c.image.height, side = ScanLab.grey(h, w)
        side.translateBy(x: 0, y: Double(w)); side.rotate(by: -.pi / 2); side.draw(c.image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let d = NSMutableData(), to = CGImageDestinationCreateWithData(d, "public.jpeg" as CFString, 1, nil)!
        // Turned a quarter clockwise on the disk, with the note (8) that puts it right and a small preview beside it.
        CGImageDestinationAddImage(to, side.makeImage()!, [kCGImagePropertyOrientation: 8, kCGImageDestinationEmbedThumbnail: true, kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        #expect(CGImageDestinationFinalize(to))
        let read = try ImageReader.read(d as Data)
        #expect(read.bounds.width == Double(w) && read.bounds.height == Double(h))
        let p = Plan.read(read, scale: Scale(millimetresPerUnit: 1000 / lab.pixelsPerMetre, source: .manual))
        #expect(KnownPlan.first.problems(with: p, toPlan: { Point($0.x * 6.25 - 1000, $0.y * 6.25 - 2000) }, width: 25).isEmpty)
    }

    /// A page is only straightened when its walls say so, and small errors aren't chased.
    @Test func straightPicturesAreLeftAlone() throws {
        let c = ScanLab().clean()
        #expect(try ImageReader.read(c.image, words: false).picture == nil)
        let turned = try ImageReader.read(ScanLab.turned(c, 3).image, words: false), side = try ImageReader.read(ScanLab.photographed(c, tilt: 15).image, words: false)
        #expect(turned.picture != nil && turned.remarks.first?.contains("crooked by 3.0 degrees") == true)
        #expect(side.remarks.first?.contains("taken from the side") == true)
        // A few stray lines give no direction to go by.
        #expect(Straightener([Segment(.zero, Point(500, 20)), Segment(.zero, Point(30, 700))], width: 1000, height: 1000) == nil)
    }
}
