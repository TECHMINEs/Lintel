import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import Testing
@testable import LintelCore

/// The same numbers every time, so that a failure can be looked at again.
private struct Seeded: RandomNumberGenerator {
    var state: UInt64
    init(_ s: UInt64) { state = s &* 0x9E37_79B9_7F4A_7C15 | 1 }
    mutating func next() -> UInt64 { state ^= state << 13; state ^= state >> 7; state ^= state << 17; return state }
}

/// A photographed sheet has to come out as long for its width as it really is. Otherwise a scale measured across it is wrong down it.
@Suite struct PhotoShapeTests {
    /// Where a made-up camera sees the corners of a sheet that is `ratio` wide and 1 high, from the upper left round.
    func corners(_ ratio: Double, tilt: Double, turn: Double, roll: Double, film: Double = 26, size: CGSize = CGSize(width: 4000, height: 3000)) -> [Point] {
        let f = film / 36 * size.width, away = 2.1 * film / 26
        return [(-1.0, -1.0), (1, -1), (1, 1), (-1, 1)].map { a, b in
            var x = a * ratio / 2, y = b / 2, z = 0.0
            (y, z) = (y * cos(tilt) - z * sin(tilt), y * sin(tilt) + z * cos(tilt))
            (x, z) = (x * cos(turn) + z * sin(turn), -x * sin(turn) + z * cos(turn))
            (x, y) = (x * cos(roll) - y * sin(roll), x * sin(roll) + y * cos(roll))
            return Point(size.width / 2 + f * x / (z + away), size.height / 2 + f * y / (z + away))
        }
    }

    @Test func theShapeOfATiltedSheetIsFound() throws {
        var g = Seeded(11), worst = 0.0, noted = 0.0
        for _ in 0..<2000 {
            let ratio = Double.random(in: 0.6...1.7, using: &g), tilt = Double.random(in: -0.55...0.55, using: &g), turn = Double.random(in: -0.55...0.55, using: &g), roll = Double.random(in: -0.2...0.2, using: &g)
            let c = corners(ratio, tilt: tilt, turn: turn, roll: roll)
            let near: Double = try #require(PhotoShape.ratio(c, width: 4000, height: 3000))
            worst = max(worst, abs(near / ratio - 1))
            // With another lens it takes the camera's note.
            let far = corners(ratio, tilt: tilt, turn: turn, roll: roll, film: 77)
            let lens: Double = 77.0 / 36 * 4000
            let away: Double = try #require(PhotoShape.ratio(far, width: 4000, height: 3000, focal: lens))
            noted = max(noted, abs(away / ratio - 1))
        }
        // Two in a hundred is what taking a shape for A-size paper may cost.
        #expect(worst < 0.0205 && noted < 0.0205, "\(worst), \(noted)")
    }

    /// Fingers miss a corner by a few pixels. 19 photos in 20 still have to come out within two in a hundred.
    @Test func cornersPlacedByHandAreGoodEnough() throws {
        var g = Seeded(12), off: [Double] = []
        for _ in 0..<2000 {
            let ratio = Double.random(in: 0.6...1.7, using: &g)
            let c = corners(ratio, tilt: .random(in: -0.55...0.55, using: &g), turn: .random(in: -0.55...0.55, using: &g), roll: .random(in: -0.2...0.2, using: &g)).map { $0 + Point(.random(in: -6...6, using: &g), .random(in: -6...6, using: &g)) }
            off.append(abs(try #require(PhotoShape.ratio(c, width: 4000, height: 3000)) / ratio - 1))
        }
        off.sort()
        #expect(off[1900] < 0.021 && off[1999] < 0.06, "19 in 20 within \(off[1900]), worst \(off[1999])")
    }

    @Test func cornersThatCrossAreRefused() {
        let c = corners(1.2, tilt: 0.2, turn: 0.1, roll: 0)
        #expect(PhotoShape.ratio([c[0], c[2], c[1], c[3]], width: 4000, height: 3000) == nil)
        #expect(PhotoShape.ratio([c[0], c[0], c[2], c[3]], width: 4000, height: 3000) == nil)
    }

    /// Squares drawn on the sheet are squares again on the straightened picture.
    @Test func aStraightenedPictureHasTheRightShape() throws {
        let size = CGSize(width: 1600, height: 1200), c = corners(1.3, tilt: 0.45, turn: -0.35, roll: 0.05, size: size)
        let ctx = try #require(CGContext(data: nil, width: 1600, height: 1200, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        ctx.setFillColor(gray: 1, alpha: 1); ctx.fill(CGRect(origin: .zero, size: size))
        let photo = try #require(ctx.makeImage())
        let out = try #require(PhotoShape.straighten(photo, corners: c.map { Point($0.x / 1600, $0.y / 1200) }, film: 26))
        #expect(abs(Double(out.width) / Double(out.height) / 1.3 - 1) < 0.006, "\(out.width) by \(out.height)")
    }

    @Test func aPictureRemembersThatItIsAPhoto() throws {
        let picture = try #require(ScanLab.grey(1200, 900).makeImage())
        let plain = try #require(PhotoShape.png(picture)), lens = try #require(PhotoShape.png(picture, film: 26))
        func source(_ d: Data) throws -> CGImageSource { try #require(CGImageSourceCreateWithData(d as CFData, nil)) }
        #expect(PhotoShape.isPhoto(try source(plain)) && PhotoShape.film(plain) == nil)
        #expect(PhotoShape.isPhoto(try source(lens)) && PhotoShape.film(lens) == 26)
        let out = NSMutableData(), d = try #require(CGImageDestinationCreateWithData(out, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(d, picture, nil); #expect(CGImageDestinationFinalize(d))
        #expect(!PhotoShape.isPhoto(try source(out as Data)))
    }

    @Test func aPhotoHasToBeMeasuredBothWays() {
        // One door in a wall that runs across, one in a wall that runs up.
        var up = opening(2, tag: "D2")
        up.read.opening = Segment(Point(0, 5000), Point(0, 5900))
        func order(_ lines: [Segment], photo: Bool = true, typed: Bool = false) -> Takeoff {
            var a = opening(1, tag: "D1"), b = up
            b.review = .accepted
            if typed { a.decision.width = 900; b.decision.width = 900 }
            var p = Plan(drawing: Drawing(strokes: [Stroke(.line(Segment(.zero, Point(100, 0))))]), scale: Scale(millimetresPerUnit: 1, source: .manual), openings: [a, b])
            for i in p.openings.indices { p.openings[i].review = .accepted }
            p.drawing.isPhoto = photo; p.measuredLines = lines; p.scaleIsChecked = lines.count > 1
            return Takeoff(project: "Test", sheets: [.init(id: 0, name: "Floor", plan: p, copies: 1)], setup: .ready())
        }
        let across = Segment(Point(0, 0), Point(3000, 20)), down = Segment(Point(0, 0), Point(-10, 4000)), corner = Segment(Point(0, 0), Point(3000, 3100))
        let one = order([across])
        #expect(!one.isFinal(.order) && one.blocking(.order).map(\.openings) == [[one.openings[1].id]], "\(one.blocking(.order).map(\.title))")
        #expect(order([across, down]).isFinal(.order) && order([corner]).isFinal(.order))
        // A second line the same way doesn't help, sizes typed by a person don't need it, and a scan isn't squeezed.
        #expect(!order([across, across]).isFinal(.order) && order([across], typed: true).isFinal(.order) && order([across], photo: false).isFinal(.order))
    }

    @Test func aSqueezedPhotoIsExplained() {
        var p = Plan(drawing: Drawing(strokes: [Stroke(.line(Segment(.zero, Point(100, 0))))]), scale: Scale(millimetresPerUnit: 10, source: .manual))
        let across = Segment(.zero, Point(300, 0)), down = Segment(.zero, Point(0, 300))
        p.drawing.isPhoto = true; p.measuredLines = [across]
        #expect(p.squeeze(along: down, millimetres: 3150)?.contains("5.0% shorter") == true && p.squeeze(along: down, millimetres: 2850)?.contains("5.0% longer") == true)
        // The same way it is a mistyped length, a small gap is only the hand, and a huge one is something else that was measured.
        #expect(p.squeeze(along: across, millimetres: 3150) == nil && p.squeeze(along: down, millimetres: 3020) == nil && p.squeeze(along: down, millimetres: 9000) == nil)
        p.drawing.isPhoto = false
        #expect(p.squeeze(along: down, millimetres: 3150) == nil)
    }

    @Test func whatWasMeasuredIsSaved() throws {
        var r = SheetRecord(id: 0)
        r.millimetresPerUnit = 12; r.measured = Segment(.zero, Point(100, 0)); r.checked = Segment(.zero, Point(0, 90)); r.scaleIsChecked = true
        #expect(try JSONDecoder().decode(SheetRecord.self, from: JSONEncoder().encode(r)) == r)
        let old = try JSONDecoder().decode(SheetRecord.self, from: Data(#"{"id":0,"millimetresPerUnit":12,"scaleIsChecked":true}"#.utf8))
        #expect(old.checked == nil && old.scaleIsChecked)
    }
}

/// From a tilted photo to door widths. The doors all lie across the sheet, and the scale is measured once across it and once down.
@Suite struct TiltedPhotoTests {
    @Test(arguments: [(22.0, 0.0), (0, 24), (18, -14), (-25, 10)]) func widthsAreRightWhicheverWayWasMeasured(_ tilt: Double, _ side: Double) throws {
        let lab = ScanLab(), clean = lab.clean(), photo = ScanLab.photographed(clean, tilt: tilt, side: side), k = lab.pixelsPerMetre / 1000
        let w = Double(clean.image.width), h = Double(clean.image.height), pw = Double(photo.image.width), ph = Double(photo.image.height)
        let corners = [Point(0, h), Point(w, h), Point(w, 0), Point(0, 0)].map { photo.place(Point($0.x / k - 1000, $0.y / k - 2000)) }.map { Point($0.x / pw, 1 - $0.y / ph) }
        // The made-up lens is given as a share of the sheet's longer side, and a camera notes it as a share of the photo's.
        let film = 0.72 * max(w, h) / max(pw, ph) * 36
        let straight = try #require(PhotoShape.straighten(photo.image, corners: corners, film: film)), d = try ImageReader.read(#require(PhotoShape.png(straight)))
        #expect(d.isPhoto)
        for (way, mm) in [("across", w / k / d.bounds.width), ("down", h / k / d.bounds.height)] {
            let plan = Plan.read(d, scale: Scale(millimetresPerUnit: mm, source: .manual))
            var off: [Double] = []
            for known in lab.plan.doors {
                let at = Point((known.middle.x + 1000) * k / w * d.bounds.width, (known.middle.y + 2000) * k / h * d.bounds.height)
                guard let o = plan.openings.min(by: { $0.door.opening.midpoint.distance(to: at) < $1.door.opening.midpoint.distance(to: at) }), o.door.opening.midpoint.distance(to: at) * mm < 500 else { continue }
                off.append(o.drawnWidth / known.width - 1)
            }
            #expect(off.count >= lab.plan.doors.count - 1 && off.allSatisfy { abs($0) < 0.025 }, "measured \(way): \(off.map { String(format: "%.1f%%", $0 * 100) })")
        }
    }
}
