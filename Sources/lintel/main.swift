import Foundation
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
case "train":
    try Bench.train(folder, limit: limit, detector: DoorDetector(), out: value("--out"))
case "sheet":
    // Reads "drawing x y" lines from standard input.
    var spots: [(file: URL, at: Point)] = []
    while let line = readLine() {
        let w = line.split(separator: " ").map(String.init)
        guard w.count >= 3, let x = Double(w[1]), let y = Double(w[2]) else { continue }
        spots.append((URL(fileURLWithPath: folder).appendingPathComponent(w[0] + ".svg"), Point(x, y)))
    }
    try ContactSheet.draw(spots, to: URL(fileURLWithPath: value("--out") ?? "sheet.png"), span: value("--span").flatMap(Double.init) ?? 26,
                          detector: DoorDetector(), showLabels: !arguments.contains("--plain"))
case "probe":
    // Prints every arc near a spot with its measurements.
    let l = try LabelledDrawing(URL(fileURLWithPath: folder).appendingPathComponent(arguments[3] + ".svg"))
    let spot = Point(Double(arguments[4])!, Double(arguments[5])!)
    print("mm per unit", l.millimetresPerUnit)
    for s in SwingFinder(l.drawing, millimetresPerUnit: l.millimetresPerUnit).swings() where s.leaf.hinge.distance(to: spot) < 15 {
        print(String(format: "hinge %.1f,%.1f r %.0f score %.3f", s.leaf.hinge.x, s.leaf.hinge.y, s.radius * l.millimetresPerUnit, s.score),
              zip(SwingFeatures.names, s.features.vector).map { "\($0)=\(String(format: "%.2f", $1))" }.joined(separator: " "))
    }
    for d in DoorDetector(cutoff: 0.05).doors(in: l.drawing, millimetresPerUnit: l.millimetresPerUnit) where !d.swings {
        print(d.kind, d.opening, d.confidence, l.truths.filter { $0.kind == 5 }.map { l.overlap(Set(d.sources), $0.sources) }.max() ?? 0)
    }
    for s in l.drawing.strokes where s.bounds.insetBy(-5).contains(spot) && s.sources.contains(where: { (3...4).contains(l.kindOf[$0] ?? 0) }) { print(s.shape) }
default:
    print("lintel bench|train <folder>")
}
