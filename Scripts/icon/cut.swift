// Cuts Storey's icon in every size out of the two pictures that house.sh traced: the whole house, and a plainer one for the smallest sizes.
// Usage: swift Scripts/icon/cut.swift mac <folder.iconset>      for iconutil
//        swift Scripts/icon/cut.swift windows <icon.ico>
//        swift Scripts/icon/cut.swift png <size> <picture.png>    with round corners, for the papers
//        swift Scripts/icon/cut.swift mark <size> <picture.png>   the plainer one, for the head of the page
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent(), args = CommandLine.arguments
func picture(_ name: String) -> CGImage { CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(here.appendingPathComponent(name) as CFURL, nil)!, 0, nil)! }
let whole = picture("icon.png"), plain = picture("small.png"), space = CGColorSpace(name: CGColorSpace.sRGB)!

/// On a Mac the tile stands on Apple's grid, with air and a shadow round it. Elsewhere it fills the picture.
func draw(_ px: Int, mac: Bool, small: Bool = false) -> CGImage {
    let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.interpolationQuality = .high
    let w = Double(px), side = mac ? w * 824 / 1024 : w, tile = CGMutablePath()
    // Corners that run into the sides without a kink.
    for i in 0..<720 {
        let a = Double(i) / 360 * .pi, round = { (v: Double) in (v < 0 ? -1.0 : 1.0) * pow(abs(v), 0.4) }
        let p = CGPoint(x: w / 2 + round(cos(a)) * side / 2, y: w / 2 + round(sin(a)) * side / 2)
        if i == 0 { tile.move(to: p) } else { tile.addLine(to: p) }
    }
    tile.closeSubpath()
    if mac {
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: -w * 12 / 1024), blur: w * 28 / 1024, color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.3))
        c.addPath(tile); c.setFillColor(CGColor(srgbRed: 0.06, green: 0.24, blue: 0.19, alpha: 1)); c.fillPath()
        c.restoreGState()
    }
    c.addPath(tile); c.clip()
    c.draw(px <= 32 || small ? plain : whole, in: CGRect(x: (w - side) / 2, y: (w - side) / 2, width: side, height: side))
    return c.makeImage()!
}
func png(_ i: CGImage) -> Data { let d = NSMutableData(), to = CGImageDestinationCreateWithData(d, UTType.png.identifier as CFString, 1, nil)!; CGImageDestinationAddImage(to, i, nil); CGImageDestinationFinalize(to); return d as Data }

switch args.count > 2 ? args[1] : "" {
case "mac":
    let folder = URL(fileURLWithPath: args[2])
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for s in [16, 32, 128, 256, 512] { for k in [1, 2] { try png(draw(s * k, mac: true)).write(to: folder.appendingPathComponent("icon_\(s)x\(s)\(k == 2 ? "@2x" : "").png")) } }
case "windows":
    // A Windows icon is a small list of pictures in one file.
    let sizes = [16, 24, 32, 48, 64, 128, 256], pics = sizes.map { png(draw($0, mac: false)) }
    var head = Data(), at = 6 + 16 * sizes.count
    func put(_ v: Int, _ bytes: Int) { for i in 0..<bytes { head.append(UInt8((v >> (8 * i)) & 255)) } }
    put(0, 2); put(1, 2); put(sizes.count, 2)
    for (s, p) in zip(sizes, pics) { put(s % 256, 1); put(s % 256, 1); put(0, 2); put(1, 2); put(32, 2); put(p.count, 4); put(at, 4); at += p.count }
    try (head + pics.reduce(Data(), +)).write(to: URL(fileURLWithPath: args[2]))
case "png" where args.count == 4, "mark" where args.count == 4: try png(draw(Int(args[2])!, mac: false, small: args[1] == "mark")).write(to: URL(fileURLWithPath: args[3]))
default: print("mac <folder.iconset>, windows <icon.ico>, or png or mark with <size> <picture.png>"); exit(1)
}
