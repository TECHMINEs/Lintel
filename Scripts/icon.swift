// Draws Lintel's app icon at every size macOS asks for.
// Usage: swift Scripts/icon.swift <folder.iconset>
//        swift Scripts/icon.swift --ios <icon.png>      one square picture without corners or a margin, which iOS cuts itself
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let forPhone = CommandLine.arguments[1] == "--ios"
let folder = URL(fileURLWithPath: CommandLine.arguments[forPhone ? 2 : 1])
if !forPhone { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }

func draw(_ px: Int) -> CGImage {
    let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: (forPhone ? CGImageAlphaInfo.noneSkipLast : .premultipliedLast).rawValue)!
    let k = Double(px) / 1024
    c.scaleBy(x: k, y: k)
    // The tile fills the whole picture.
    if forPhone { c.scaleBy(x: 1024.0 / 824, y: 1024.0 / 824); c.translateBy(x: -100, y: -100) }
    func rgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }
    let red = rgb(1, 0.149, 0.149)
    // Apple's icon grid: an 824-point tile on a 1024-point canvas.
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824), shape = CGPath(roundedRect: tile, cornerWidth: forPhone ? 0 : 186, cornerHeight: forPhone ? 0 : 186, transform: nil)
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -10 * k), blur: 24 * k, color: rgb(0, 0, 0, 0.45))
    c.addPath(shape); c.setFillColor(rgb(0.02, 0.02, 0.02)); c.fillPath()
    c.restoreGState()
    c.saveGState()
    c.addPath(shape); c.clip()
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    c.drawLinearGradient(CGGradient(colorsSpace: space, colors: [rgb(0.11, 0.11, 0.11), rgb(0, 0, 0)] as CFArray, locations: [0, 1])!, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    // The brand's grid, and light falling through the open door.
    c.setStrokeColor(rgb(1, 1, 1, 0.05)); c.setLineWidth(3)
    for v in stride(from: 100.0, through: 924, by: 103) { c.move(to: CGPoint(x: v, y: 100)); c.addLine(to: CGPoint(x: v, y: 924)); c.move(to: CGPoint(x: 100, y: v)); c.addLine(to: CGPoint(x: 924, y: v)) }
    c.strokePath()
    c.drawRadialGradient(CGGradient(colorsSpace: space, colors: [rgb(1, 0.15, 0.15, 0.55), rgb(1, 0.15, 0.15, 0)] as CFArray, locations: [0, 1])!, startCenter: CGPoint(x: 512, y: 330), startRadius: 0, endCenter: CGPoint(x: 512, y: 330), endRadius: 460, options: [])
    c.restoreGState()

    // The mark, from the brand kit's 64-point grid.
    let s = 10.6, ox = 512 - 32 * s, oy = 512 + 33 * s
    func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: ox + x * s, y: oy - y * s) }
    func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ color: CGColor) { c.setFillColor(color); c.fill(CGRect(x: ox + x * s, y: oy - (y + h) * s, width: w * s, height: h * s)) }
    let white = rgb(1, 1, 1)
    rect(9, 10, 46, 8, white); rect(14, 18, 4, 37, white); rect(46, 18, 4, 37, white)
    c.setShadow(offset: .zero, blur: 40 * k, color: rgb(1, 0.1, 0.1, 0.7))
    c.setFillColor(red); c.addLines(between: [p(20.5, 22), p(37, 28), p(37, 56), p(20.5, 50)]); c.closePath(); c.fillPath()
    c.setShadow(offset: .zero, blur: 0, color: nil)
    rect(31, 40, 3, 5, rgb(0, 0, 0))
    return c.makeImage()!
}

if forPhone {
    let d = CGImageDestinationCreateWithURL(folder as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(d, draw(1024), nil)
    exit(CGImageDestinationFinalize(d) ? 0 : 1)
}

for (name, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128), ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    let d = CGImageDestinationCreateWithURL(folder.appendingPathComponent("icon_\(name).png") as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(d, draw(px), nil)
    CGImageDestinationFinalize(d)
}
