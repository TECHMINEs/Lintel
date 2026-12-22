import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers
@testable import LintelCore

/// A known building printed to a picture, spoiled in one particular way, and read back.
struct ScanLab {
    var plan = KnownPlan.first
    var pixelsPerMetre = 160.0

    /// Where a point of the building, in millimetres, lands in the picture, in pixels with y pointing up.
    typealias Place = (Point) -> Point
    typealias Picture = (image: CGImage, place: Place)

    static let context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])

    func clean(line: Double = 20) -> Picture {
        let k = pixelsPerMetre / 1000
        return (plan.image(pixelsPerMetre: pixelsPerMetre), { Point(($0.x + 1000) * k, ($0.y + 2000) * k) })
    }

    /// Turned about its middle on a larger sheet, as paper laid crooked on a scanner.
    static func turned(_ p: Picture, _ degrees: Double) -> Picture {
        let w = Double(p.image.width), h = Double(p.image.height), a = Angle.radians(degrees)
        let W = Int(abs(w * cos(a)) + abs(h * sin(a))) + 4, H = Int(abs(w * sin(a)) + abs(h * cos(a))) + 4
        let c = grey(W, H)
        c.translateBy(x: Double(W) / 2, y: Double(H) / 2); c.rotate(by: a); c.translateBy(x: -w / 2, y: -h / 2)
        c.interpolationQuality = .high; c.draw(p.image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return (c.makeImage()!, { q in
            let v = p.place(q) - Point(w / 2, h / 2)
            return Point(v.x * cos(a) - v.y * sin(a) + Double(W) / 2, v.x * sin(a) + v.y * cos(a) + Double(H) / 2)
        })
    }

    static func grey(_ w: Int, _ h: Int) -> CGContext {
        let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        c.setFillColor(gray: 1, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        return c
    }

    /// Changes every pixel by itself, given its place across and up, each from 0 to 1.
    static func pixels(_ p: Picture, _ change: (Double, Double, Double) -> Double) -> Picture {
        let w = p.image.width, h = p.image.height, c = grey(w, h)
        c.draw(p.image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let d = c.data!.assumingMemoryBound(to: UInt8.self)
        for y in 0..<h { for x in 0..<w { d[y * w + x] = UInt8(clamping: Int(change(Double(d[y * w + x]) / 255, Double(x) / Double(w), 1 - Double(y) / Double(h)) * 255)) } }
        return (c.makeImage()!, p.place)
    }

    /// Repeatable grain. The seed is part of the case.
    static func noise(_ p: Picture, _ amount: Double, seed: UInt64 = 7) -> Picture {
        var s = seed
        return pixels(p) { v, _, _ in s = s &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return v + (Double(s >> 40) / Double(1 << 24) - 0.5) * 2 * amount }
    }

    static func blurred(_ p: Picture, _ radius: Double) -> Picture {
        let i = CIImage(cgImage: p.image), out = i.clampedToExtent().applyingGaussianBlur(sigma: radius).cropped(to: i.extent)
        return (context.createCGImage(out, from: i.extent)!, p.place)
    }

    static func jpeg(_ p: Picture, _ quality: Double) -> Picture {
        let d = NSMutableData(), to = CGImageDestinationCreateWithData(d, UTType.jpeg.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(to, p.image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary); CGImageDestinationFinalize(to)
        return (CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithData(d, nil)!, 0, nil)!, p.place)
    }

    /// Photographed by a real camera: the sheet is tilted by some degrees away from it, forwards and sideways, and turned.
    /// `lens` is the focal length as a share of the longer side. Most phones have about 0.72.
    static func photographed(_ p: Picture, tilt: Double, side: Double = 0, turn: Double = 0, lens: Double = 0.72, cropped: Bool = false) -> Picture {
        let w = Double(p.image.width), h = Double(p.image.height), f = lens * max(w, h), a = Angle.radians(tilt), b = Angle.radians(side), t = Angle.radians(turn)
        func see(_ q: Point) -> Point {
            let u = q - Point(w / 2, h / 2), v = Point(u.x * cos(t) - u.y * sin(t), u.x * sin(t) + u.y * cos(t))
            // Tip the sheet about a level line, then about an upright one, and look at it from a distance of one focal length.
            let y = v.y * cos(a), z0 = v.y * sin(a), x = v.x * cos(b) + z0 * sin(b), z = f - v.x * sin(b) + z0 * cos(b)
            return Point(f * x / z, f * y / z)
        }
        let corners = [Point(0, h), Point(w, h), Point(0, 0), Point(w, 0)].map(see), tight = Box(corners).insetBy(-10), o = CIFilter(name: "CIPerspectiveTransform")!
        // A camera's own picture has the lens in its middle. One cropped to the sheet afterwards doesn't.
        let half = Point(max(-tight.minX, tight.maxX), max(-tight.minY, tight.maxY)), box = cropped ? tight : Box(minX: -half.x, minY: -half.y, maxX: half.x, maxY: half.y)
        o.setValue(CIImage(cgImage: p.image), forKey: kCIInputImageKey)
        for (k, c) in zip(["inputTopLeft", "inputTopRight", "inputBottomLeft", "inputBottomRight"], corners) { o.setValue(CIVector(x: c.x - box.minX, y: c.y - box.minY), forKey: k) }
        let page = CGRect(x: 0, y: 0, width: box.width.rounded(), height: box.height.rounded()), out = o.outputImage!.composited(over: CIImage(color: .white).cropped(to: page))
        return (context.createCGImage(out, from: page)!, { see(p.place($0)) - Point(box.minX, box.minY) })
    }

    static func upsideDark(_ p: Picture) -> Picture { pixels(p) { v, _, _ in 0.12 + (1 - v) * 0.8 } }

    // MARK: - Judging

    struct Score { var found = 0, wrongPlace = 0, wrongHand = 0, wrongSize = 0, extra = 0, wrongTag = 0, sure = 0, error = 0.0
        var text: String { "found \(found), extra \(extra), hand wrong \(wrongHand), size wrong \(wrongSize), tag wrong \(wrongTag), worst size \(Int(error)) mm" }
    }

    /// Compares what was read with what was drawn.
    ///
    /// The reader may have straightened the picture, and its word for how isn't taken. The doors it found are laid on the real
    /// ones by moving, turning and resizing them all together, never by mirroring or bending. What is left over is its error.
    func judge(_ p: Picture, words: Bool = false, detector: DoorDetector = DoorDetector()) throws -> (score: Score, plan: Plan) {
        let d = try ImageReader.read(p.image, words: words), first = 1000 / pixelsPerMetre
        // The size of a pixel in the middle of the picture, as a person measuring there would find it.
        let c = p.place(Point(5500, 3500)), e = p.place(Point(6500, 3500)), n = p.place(Point(5500, 4500)), mm = 2000 / (c.distance(to: e) + c.distance(to: n))
        let read = Plan.read(d, scale: Scale(millimetresPerUnit: mm.isFinite && mm > 0 ? mm : first, source: .manual), detector: detector)
        var s = Score()
        let seen = read.openings.filter { !$0.isUnsure }, at = seen.map { $0.read.opening.midpoint }
        guard !seen.isEmpty else { return (s, read) }

        struct Fit { var turn: Double, size: Double, from: Point, to: Point
            func callAsFunction(_ q: Point) -> Point { let u = (q - from) * size; return Point(u.x * cos(turn) - u.y * sin(turn), u.x * sin(turn) + u.y * cos(turn)) + to } }
        func fit(_ a: [Point], _ b: [Point]) -> Fit {
            let m = Double(a.count), from = a.reduce(Point.zero) { $0 + $1 } * (1 / m), to = b.reduce(Point.zero) { $0 + $1 } * (1 / m)
            var x = 0.0, y = 0.0, z = 0.0
            for (q, r) in zip(a, b) { let u = q - from, v = r - to; x += u.dot(v); y += u.cross(v); z += u.dot(u) }
            return Fit(turn: atan2(y, x), size: (x * x + y * y).squareRoot() / max(z, 1e-9), from: from, to: to)
        }
        func matches(_ f: Fit) -> [(door: Int, seen: Int)] {
            var left = Set(plan.doors.indices), out: [(Int, Int)] = []
            for (j, q) in at.enumerated() { if let i = left.min(by: { plan.doors[$0].middle.distance(to: f(q)) < plan.doors[$1].middle.distance(to: f(q)) }), plan.doors[i].middle.distance(to: f(q)) < 160 { left.remove(i); out.append((i, j)) } }
            return out
        }
        var best: (fit: Fit, pairs: [(door: Int, seen: Int)], worth: Double)?
        // Any found door laid on any real one, either way round, says how the rest should lie.
        for (i, want) in plan.doors.enumerated() { for (j, o) in seen.enumerated() { for back in [false, true] {
            let ends = [o.read.opening.a, o.read.opening.b], real = [Point(want.left, want.wall), Point(want.right, want.wall)]
            let f = fit(ends, back ? real.reversed() : real), m = matches(f)
            guard m.contains(where: { $0.door == i && $0.seen == j }), abs(f.size / mm - 1) < 0.2 else { continue }
            // Doors in a row look much the same turned half round, so among equal fits the one that puts the jambs right wins.
            let off = m.reduce(0.0) { sum, x in
                let e = seen[x.seen].read.opening, d = plan.doors[x.door], a = Point(d.left, d.wall), b = Point(d.right, d.wall)
                return sum + min(f(e.a).distance(to: a) + f(e.b).distance(to: b), f(e.a).distance(to: b) + f(e.b).distance(to: a))
            }
            let worth = Double(m.count) * 1e6 - off - 5000 * abs(log(f.size / mm)) - 100 * abs(f.turn)
            if worth > best?.worth ?? 0 { best = (f, m, worth) }
        } } }
        guard var (f, pairs, _) = best else { s.extra = seen.count; return (s, read) }
        if pairs.count > 1 { f = fit(pairs.map { at[$0.seen] }, pairs.map { plan.doors[$0.door].middle }); pairs = matches(f) }
        s.found = pairs.count; s.extra = seen.count - pairs.count
        for (i, j) in pairs {
            let want = plan.doors[i], o = seen[j], hinge = Point(want.hingeOnLeft ? want.left : want.right, want.wall), latch = Point(want.hingeOnLeft ? want.right : want.left, want.wall)
            if let l = o.read.leaves.first {
                let h = f(l.hinge), t = f(l.tip)
                if h.distance(to: hinge) > h.distance(to: latch) || t.y < h.y || Leaf(hinge: hinge, latch: latch, tip: hinge + Point(0, want.width)).closing != l.closing { s.wrongHand += 1 }
            }
            let off = abs(o.read.opening.length * f.size - want.width)
            s.error = max(s.error, off)
            if off > 35 { s.wrongSize += 1 }
            if words, o.tag != want.tag { s.wrongTag += 1 }
        }
        return (s, read)
    }
}
