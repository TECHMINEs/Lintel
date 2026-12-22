import CoreGraphics
import Foundation
import ImageIO
import LintelCore

/// Commands for work on Lintel itself. They are left out of the help a user sees first, and docs/BENCHMARK.md explains them.
func runTool(_ name: String, _ a: Arguments) throws -> Bool {
    let arguments = a.raw, folder = a.files.first ?? "", limit = a.value("--limit").flatMap(Int.init)
    func value(_ n: String) -> String? { a.value(n) }
    switch name {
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
    case "made":
        // Made-up flats to measure and fit on, without anyone's drawings.
        let count = limit ?? 300, seed = value("--seed").flatMap(Int.init) ?? 1
        try Made.write(to: folder, count: count, seed: seed, pixelsPerMetre: value("--ppm").flatMap(Double.init), pen: value("--pen").flatMap(Double.init) ?? 0.25, plotted: arguments.contains("--plotted"), dotsPerInch: value("--dpi").flatMap(Double.init))
        print("\(count) drawings of \((count + 2) / 3) made-up buildings written to \(folder)")
    case "look":
        // Prints what the reader saw: words, lines near a spot, and the measurements behind each swing.
        let plan = Plan.read(try DrawingFile.read(URL(fileURLWithPath: folder), page: max(0, (value("--page").flatMap(Int.init) ?? 1) - 1)))
        if let at = value("--near")?.split(separator: ",").compactMap({ Double($0) }), at.count == 3 {
            for case .line(let l) in plan.drawing.strokes.map(\.shape) where l.distance(to: Point(at[0], at[1])) < at[2] { print("LINE", l.a, l.b, l.length) }
        }
        if arguments.contains("--texts") { for t in plan.drawing.texts { print("TEXT \(t.text) | h \(String(format: "%.1f", t.height)) angle \(Int(Angle.degrees(t.angle))) at \(Int(t.center.x)),\(Int(t.center.y))") } }
        if arguments.contains("--features") {
            let mm = plan.scale.millimetresPerUnit
            for s in SwingFinder(plan.drawing, millimetresPerUnit: mm).swings() where s.score > 0.2 {
                print(String(format: "r %.0f score %.3f", s.radius * mm, s.score), "h \(Int(s.leaf.hinge.x)),\(Int(s.leaf.hinge.y)) latch \(Int(s.leaf.latch.x)),\(Int(s.leaf.latch.y)) tip \(Int(s.leaf.tip.x)),\(Int(s.leaf.tip.y))",
                      zip(SwingFeatures.names, s.features.vector).map { "\($0)=\(String(format: "%.2f", $1))" }.joined(separator: " "))
            }
        }
    default:
        return false
    }
    return true
}
