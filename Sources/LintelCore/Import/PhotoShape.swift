import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// How long a photographed sheet really is for its width.
///
/// Four corners alone don't say, because a camera held at an angle squeezes a sheet one way. The system's own correction leaves two or
/// three in a hundred of that, and up to nine. A scale measured across such a picture would then be wrong down it, with nothing to show
/// for it. The shape follows from how the edges run together and from the lens (Zhang and He, 2007).
public enum PhotoShape {
    /// Width over height. Corners go round from the upper left, in pixels, with y pointing either way. `focal` is the focal length in pixels.
    public static func ratio(_ c: [Point], width: Double, height: Double, focal: Double? = nil) -> Double? {
        guard c.count == 4, isUsable(c, atLeast: 0.02 * min(width, height)) else { return nil }
        let long = max(width, height)
        if let focal { return shape(c, width, height, focal).flatMap(settle) }
        // Without a note, a phone's main camera sees as a 26 mm lens does on film. The corners know better when the edges run together
        // clearly, which shows when nudging one of them hardly changes the answer.
        let usual = long * 26 / 36, believable = (long * 10 / 36)...(long * 140 / 36), plain = shape(c, width, height, usual).flatMap(settle)
        guard let f = lens(c, width, height), believable.contains(f), let r = shape(c, width, height, f) else { return plain }
        let nudge = long / 800
        for i in c.indices {
            for d in [Point(nudge, 0), Point(0, nudge)] {
                var moved = c
                moved[i] = moved[i] + d
                guard let g = lens(moved, width, height), let s = shape(moved, width, height, g), abs(s / r - 1) < 0.01 else { return plain }
            }
        }
        return settle(r)
    }

    /// Paper of the A sizes is the square root of two one way, and a hand on a corner is only good to a few pixels.
    private static func settle(_ r: Double) -> Double? {
        guard r.isFinite, (0.2...5).contains(r) else { return nil }
        let long = 2.0.squareRoot()
        return [long, 1 / long].first { abs(r / $0 - 1) < 0.02 } ?? r
    }

    /// The corners go round once without crossing, and no side is next to nothing.
    static func isUsable(_ c: [Point], atLeast side: Double) -> Bool {
        let turns = (0..<4).map { (i: Int) -> Double in
            let here = c[i], next = c[(i + 1) % 4], after = c[(i + 2) % 4]
            return (next - here).cross(after - next)
        }
        let sides = (0..<4).map { (i: Int) -> Double in c[i].distance(to: c[(i + 1) % 4]) }
        let oneWay = turns.allSatisfy { $0 > 0 } || turns.allSatisfy { $0 < 0 }
        return oneWay && sides.allSatisfy { $0 > side }
    }

    /// The directions of the sheet's top and left edges as the camera saw them, up to the lens.
    private static func edges(_ c: [Point], _ w: Double, _ h: Double) -> (across: [Double], down: [Double])? {
        func v(_ p: Point) -> [Double] { [p.x - w / 2, p.y - h / 2, 1] }
        func cross(_ a: [Double], _ b: [Double]) -> [Double] { [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]] }
        func dot(_ a: [Double], _ b: [Double]) -> Double { a[0] * b[0] + a[1] * b[1] + a[2] * b[2] }
        let m1 = v(c[0]), m2 = v(c[1]), m4 = v(c[2]), m3 = v(c[3]), d2 = dot(cross(m2, m4), m3), d3 = dot(cross(m3, m4), m2)
        guard abs(d2) > 1e-9, abs(d3) > 1e-9 else { return nil }
        let k2 = dot(cross(m1, m4), m3) / d2, k3 = dot(cross(m1, m4), m2) / d3
        return ((0..<3).map { k2 * m2[$0] - m1[$0] }, (0..<3).map { k3 * m3[$0] - m1[$0] })
    }

    /// The lens that would make the two edges square to each other.
    private static func lens(_ c: [Point], _ w: Double, _ h: Double) -> Double? {
        guard let (a, b) = edges(c, w, h), abs(a[2] * b[2]) > 1e-9 else { return nil }
        let f = -(a[0] * b[0] + a[1] * b[1]) / (a[2] * b[2])
        return f > 0 ? f.squareRoot() : nil
    }

    private static func shape(_ c: [Point], _ w: Double, _ h: Double, _ f: Double) -> Double? {
        guard let (a, b) = edges(c, w, h) else { return nil }
        func size(_ n: [Double]) -> Double { (n[0] * n[0] + n[1] * n[1]) / (f * f) + n[2] * n[2] }
        return (size(a) / size(b)).squareRoot()
    }

    /// The sheet as it would look from straight above. Corners go round from the upper left, from 0 to 1, with y pointing down.
    /// `film` is the lens as the camera noted it, in millimetres on 35 mm film.
    public static func straighten(_ picture: CGImage, corners c: [Point], film: Double? = nil) -> CGImage? {
        let w = Double(picture.width), h = Double(picture.height), at = c.map { Point($0.x * w, (1 - $0.y) * h) }
        guard c.count == 4, isUsable(at, atLeast: 40), let f = CIFilter(name: "CIPerspectiveCorrection") else { return nil }
        f.setValue(CIImage(cgImage: picture), forKey: kCIInputImageKey)
        for (k, p) in zip(["inputTopLeft", "inputTopRight", "inputBottomRight", "inputBottomLeft"], at) { f.setValue(CIVector(x: p.x, y: p.y), forKey: k) }
        guard var out = f.outputImage, out.extent.width > 1, out.extent.height > 1 else { return nil }
        if let r = ratio(at, width: w, height: h, focal: film.map { $0 / 36 * max(w, h) }) {
            // Only ever stretched, so nothing that was in the photo is lost.
            let have = out.extent.width / out.extent.height
            out = out.transformed(by: have < r ? CGAffineTransform(scaleX: r / have, y: 1) : CGAffineTransform(scaleX: 1, y: have / r))
        }
        return CIContext(options: [.cacheIntermediates: false]).createCGImage(out, from: out.extent.integral)
    }

    // MARK: - Remembering that a picture is a photo

    private static let mark = "Photograph, Lintel"
    /// The author of a PDF made from camera pages.
    public static let maker = "Lintel camera"

    /// The lens as the camera noted it, in millimetres on 35 mm film.
    public static func film(_ data: Data) -> Double? { CGImageSourceCreateWithData(data as CFData, nil).flatMap(film) }
    static func film(_ s: CGImageSource) -> Double? { (exif(s)?[kCGImagePropertyExifFocalLenIn35mmFilm] as? Double).flatMap { $0 > 8 && $0 < 400 ? $0 : nil } }
    private static func exif(_ s: CGImageSource) -> [CFString: Any]? { (CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any])?[kCGImagePropertyExifDictionary] as? [CFString: Any] }

    /// A camera writes down its exposure. A scanner and a screen have none.
    static func isPhoto(_ s: CGImageSource) -> Bool {
        guard let e = exif(s) else { return false }
        return e[kCGImagePropertyExifUserComment] as? String == mark || e[kCGImagePropertyExifExposureTime] != nil || e[kCGImagePropertyExifFNumber] != nil || e[kCGImagePropertyExifFocalLength] != nil
    }

    /// A PNG that still says that it came from a camera, and through which lens when it hasn't been straightened yet.
    public static func png(_ picture: CGImage, film: Double? = nil) -> Data? {
        let out = NSMutableData()
        guard let d = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil) else { return nil }
        var e: [CFString: Any] = [kCGImagePropertyExifUserComment: mark]
        if let film { e[kCGImagePropertyExifFocalLenIn35mmFilm] = Int(film.rounded()) }
        CGImageDestinationAddImage(d, picture, [kCGImagePropertyExifDictionary: e] as CFDictionary)
        return CGImageDestinationFinalize(d) ? out as Data : nil
    }
}
