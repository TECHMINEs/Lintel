import CoreGraphics
import Foundation
import ImageIO
import LintelCore

let help = """
Lintel finds the doors on a floor plan and writes the order for them.

  lintel read <plan> [--page n] [--json]            list the doors and anything that looks wrong
  lintel order <plan> [--page n] [--out file]       write the order as .xlsx, .csv or .pdf
  lintel mark <plan> [--page n] [--out file]        write the plan with its doors marked in red, as .pdf
  lintel compare <earlier plan> <new plan>          list the doors that changed

Plans can be PDF, DXF, SVG, PNG, JPEG, HEIC or TIFF.

For work on Lintel itself, with a folder of FloorPlanCAD drawings (see docs/BENCHMARK.md):
  lintel bench | sizes | scans | train <folder> [--part tune|final|all] [--limit n] [--list]
"""

func fail(_ why: String) -> Never {
    FileHandle.standardError.write(Data((why + "\n").utf8))
    exit(1)
}

func value(_ name: String) -> String? {
    let a = CommandLine.arguments
    guard let i = a.firstIndex(of: name), i + 1 < a.count else { return nil }
    return a[i + 1]
}

func open(_ path: String) throws -> Plan {
    let drawing = try DrawingFile.read(URL(fileURLWithPath: path), page: max(0, (value("--page").flatMap(Int.init) ?? 1) - 1))
    guard let plan = Plan.read(drawing) else { fail("No doors and no written sizes were found, so the scale can't be worked out.") }
    return plan
}

let arguments = CommandLine.arguments
let folder = arguments.count > 2 ? arguments[2] : ""
let limit = value("--limit").flatMap(Int.init)

do {
guard arguments.count > 2 else { print(help); exit(arguments.count > 1 && !["help", "--help", "-h"].contains(arguments[1]) ? 1 : 0) }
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
    let plan = try open(folder)
    if arguments.contains("--json") {
        struct Out: Encodable { var scale: Scale; var doors: [Opening]; var schedule: [ScheduleRow]; var findings: [Finding] }
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        print(String(decoding: try e.encode(Out(scale: plan.scale, doors: plan.openings, schedule: plan.schedule, findings: Checker.findings(plan))), as: UTF8.self))
        break
    }
    print("Scale: \([plan.scale.ratio(onPaper: plan.drawing.isPaper), plan.scale.explanation].compactMap { $0 }.joined(separator: ". "))")
    for o in plan.openings {
        let hand = o.closing.map(HandNaming.indian.label) ?? "no hand", rooms = [o.from, o.into].map { $0 ?? "?" }.joined(separator: " → ")
        print("\(o.id)\t\(o.tag ?? "-")\t\(o.door.kind.title)\t\(Int(o.width.rounded())) mm\t\(hand)\t\(rooms)\t\(Int(o.door.confidence * 100))%\(o.isUnsure ? " unsure" : "")")
    }
    for f in Checker.findings(plan) { print("\(f.weight == .wrong ? "WRONG" : "check")  \(f.sentence)") }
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
case "order":
    let plan = try open(folder), source = URL(fileURLWithPath: folder)
    let order = Order(plan.openings, schedule: plan.schedule), name = source.deletingPathExtension().lastPathComponent
    let out = URL(fileURLWithPath: value("--out") ?? "\(name) door order.xlsx")
    let details = OrderDetails(project: name, sheet: "One sheet", warnings: Checker.findings(plan).filter { $0.weight == .wrong }.map(\.sentence))
    let data: Data = switch out.pathExtension.lowercased() {
    case "xlsx": OrderExport.workbook(order, openings: plan.openings, details: details).data()
    case "csv": Data(OrderExport.csv(order, naming: .indian).utf8)
    case "pdf": OrderSheet.pdf(order, details: details)
    default: fail("Orders can be saved as .xlsx, .csv or .pdf.")
    }
    try data.write(to: out)
    print("\(order.quantity) doors written to \(out.path)")
case "mark":
    let plan = try open(folder), source = URL(fileURLWithPath: folder), ext = source.pathExtension.lowercased()
    let data = try Data(contentsOf: source), page = max(0, (value("--page").flatMap(Int.init) ?? 1) - 1)
    let renderer = PlanRenderer(drawing: plan.drawing, pdfData: ext == "pdf" ? data : nil, page: page, picture: ImageReader.extensions.contains(ext) ? ImageReader.image(data) : nil)
    let out = URL(fileURLWithPath: value("--out") ?? "\(source.deletingPathExtension().lastPathComponent) marked.pdf")
    try renderer.markedPDF(openings: plan.openings, naming: .indian, title: source.lastPathComponent).write(to: out)
    print("Marked plan written to \(out.path)")
case "compare":
    guard arguments.count > 3 else { fail("Give the earlier issue, then the new one.") }
    let c = Comparison.between(try open(arguments[2]), try open(arguments[3]))
    for x in c.changes { print("\(x.kind.title)\t\(x.title)\t\(x.detail)") }
    print("\(c.changes.count) changes, \(c.unchanged) doors the same")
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
    print(help)
    exit(1)
}
} catch {
    fail(error.localizedDescription)
}
