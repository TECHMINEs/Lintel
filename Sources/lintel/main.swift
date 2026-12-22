import CoreGraphics
import Foundation
import ImageIO
import LintelCore

func value(_ name: String) -> String? {
    let a = CommandLine.arguments
    guard let i = a.firstIndex(of: name), i + 1 < a.count else { return nil }
    return a[i + 1]
}

let arguments = CommandLine.arguments
let folder = arguments.count > 2 ? arguments[2] : "bench-data"
let limit = value("--limit").flatMap(Int.init)

switch arguments.dropFirst().first {
case "bench":
    try Bench.run(folder, part: value("--part").flatMap(LabelledDrawing.Part.init) ?? .tune, limit: limit,
                  detector: DoorDetector(cutoff: value("--cutoff").flatMap(Double.init) ?? 0.5), list: arguments.contains("--list"))
case "sizes":
    try Bench.sizes(folder, part: value("--part").flatMap(LabelledDrawing.Part.init) ?? .tune, limit: limit, list: arguments.contains("--list"))
case "scans":
    try Bench.scans(folder, part: value("--part").flatMap(LabelledDrawing.Part.init) ?? .tune, limit: limit,
                    pixelsPerMetre: value("--ppm").flatMap(Double.init) ?? 120, noisy: arguments.contains("--noisy"), list: arguments.contains("--list"))
case "train":
    try Bench.train(folder, limit: limit, detector: DoorDetector(), out: value("--out"))
case "read":
    let drawing = try DrawingFile.read(URL(fileURLWithPath: folder), page: (value("--page").flatMap(Int.init) ?? 1) - 1)
    print("\(drawing.lineCount) lines, \(drawing.arcCount) arcs, \(drawing.texts.count) texts, \(drawing.layers.count) layers")
    guard let plan = Plan.read(drawing) else { print("No scale found."); exit(1) }
    print(String(format: "scale %.4f mm per unit: ", plan.scale.millimetresPerUnit) + plan.scale.explanation)
    for o in plan.openings {
        print("\(o.id)\t\(o.tag ?? "-")\t\(o.door.kind.title)\t\(Int(o.width))\t\(o.closing.map(HandNaming.indian.label) ?? "-")\t\(o.from ?? "?") → \(o.into ?? "?")\t\(Int(o.door.confidence * 100))%")
    }
    for r in plan.schedule { print("schedule", r.tag, Int(r.width), "x", Int(r.height), r.quantity.map(String.init) ?? "-") }
    for f in Checker.findings(plan) { print("[\(f.weight)] \(f.title). \(f.detail)") }
    if arguments.contains("--features") {
        for s in SwingFinder(drawing, millimetresPerUnit: plan.scale.millimetresPerUnit).swings() where s.score > 0.2 {
            print(String(format: "r %.0f score %.3f", s.radius * plan.scale.millimetresPerUnit, s.score), "h \(Int(s.leaf.hinge.x)),\(Int(s.leaf.hinge.y)) latch \(Int(s.leaf.latch.x)),\(Int(s.leaf.latch.y)) tip \(Int(s.leaf.tip.x)),\(Int(s.leaf.tip.y))", zip(SwingFeatures.names, s.features.vector).map { "\($0)=\(String(format: "%.2f", $1))" }.joined(separator: " "))
        }
    }
    if arguments.contains("--texts") { for t in drawing.texts { print(t.text, t.angle, t.height) } }
case "print":
    // Saves a plan as a picture.
    let d = try DrawingFile.read(URL(fileURLWithPath: folder)), b = d.bounds.insetBy(-0.015 * d.bounds.width)
    let w = value("--width").flatMap(Int.init) ?? 3000, k = Double(w) / b.width, h = Int(b.height * k)
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
    c.setFillColor(gray: 1, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
    c.scaleBy(x: k, y: k); c.translateBy(x: -b.minX, y: -b.minY)
    PlanRenderer(drawing: d).draw(in: c, hairline: 1.5 / k)
    let file = CGImageDestinationCreateWithURL(URL(fileURLWithPath: value("--out") ?? "plan.png") as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(file, c.makeImage()!, nil); CGImageDestinationFinalize(file)
case "trace":
    // Draws the rebuilt lines and arcs around a spot, to see what a scan turned into.
    let d = try DrawingFile.read(URL(fileURLWithPath: folder)), spot = Point(Double(arguments[3])!, Double(arguments[4])!), span = value("--span").flatMap(Double.init) ?? 300
    try ContactSheet.trace(d, at: spot, span: span, to: URL(fileURLWithPath: value("--out") ?? "trace.png"))
case "sheet":
    // Reads "drawing x y" lines from standard input.
    var spots: [(file: URL, at: Point)] = []
    while let line = readLine() {
        let w = line.split(separator: " ").map(String.init)
        guard w.count >= 3, let x = Double(w[1]), let y = Double(w[2]) else { continue }
        spots.append((URL(fileURLWithPath: folder).appendingPathComponent(w[0] + ".svg"), Point(x, y)))
    }
    try ContactSheet.draw(spots, to: URL(fileURLWithPath: value("--out") ?? "sheet.png"), span: value("--span").flatMap(Double.init) ?? 26,
                          detector: DoorDetector(), showLabels: !arguments.contains("--plain"), traced: value("--ppm").flatMap(Double.init))
case "probe":
    // Prints every arc near a spot with its measurements.
    let l = try LabelledDrawing(URL(fileURLWithPath: folder).appendingPathComponent(arguments[3] + ".svg"))
    let spot = Point(Double(arguments[4])!, Double(arguments[5])!)
    print("mm per unit", l.millimetresPerUnit)
    for s in SwingFinder(l.drawing, millimetresPerUnit: l.millimetresPerUnit).swings() where s.leaf.hinge.distance(to: spot) < 15 {
        print(String(format: "hinge %.1f,%.1f r %.0f score %.3f", s.leaf.hinge.x, s.leaf.hinge.y, s.radius * l.millimetresPerUnit, s.score),
              zip(SwingFeatures.names, s.features.vector).map { "\($0)=\(String(format: "%.2f", $1))" }.joined(separator: " "))
    }
    if let ppm = value("--ppm").flatMap(Double.init), let picture = Bench.picture(l, pixelsPerMetre: ppm) {
        let t = try ImageReaderAccess.read(picture), u = 10 / ppm, b = l.drawing.bounds
        for s in SwingFinder(t, millimetresPerUnit: u * l.millimetresPerUnit).swings() {
            let h = Point(s.leaf.hinge.x * u + b.minX, s.leaf.hinge.y * u + b.minY)
            guard h.distance(to: spot) < 12 else { continue }
            print(String(format: "TRACED hinge %.1f,%.1f r %.0f score %.3f", h.x, h.y, s.radius * u * l.millimetresPerUnit, s.score),
                  zip(SwingFeatures.names, s.features.vector).map { "\($0)=\(String(format: "%.2f", $1))" }.joined(separator: " "))
        }
    }
    for d in DoorDetector(cutoff: 0.05).doors(in: l.drawing, millimetresPerUnit: l.millimetresPerUnit) where !d.swings {
        print(d.kind, d.opening, d.confidence, l.truths.filter { $0.kind == 5 }.map { l.overlap(Set(d.sources), $0.sources) }.max() ?? 0)
    }
    for s in l.drawing.strokes where s.bounds.insetBy(-5).contains(spot) && s.sources.contains(where: { (3...4).contains(l.kindOf[$0] ?? 0) }) { print(s.shape) }
default:
    print("lintel bench|train <folder>")
}
