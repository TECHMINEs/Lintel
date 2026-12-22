import Foundation
import LintelCore

struct Tally {
    var hit = 0, wrong = 0, missed = 0, quality = 0.0
    var precision: Double { hit + wrong > 0 ? Double(hit) / Double(hit + wrong) : 0 }
    var recall: Double { hit + missed > 0 ? Double(hit) / Double(hit + missed) : 0 }
    var f1: Double { let d = Double(2 * hit + wrong + missed); return d > 0 ? Double(2 * hit) / d : 0 }
    /// Panoptic quality: F1 times the mean overlap of the hits.
    var pq: Double { hit > 0 ? quality / Double(hit) * f1 : 0 }

    static func + (a: Tally, b: Tally) -> Tally {
        Tally(hit: a.hit + b.hit, wrong: a.wrong + b.wrong, missed: a.missed + b.missed, quality: a.quality + b.quality)
    }

    func row(_ name: String) -> String {
        func pct(_ v: Double) -> String { String(format: "%5.1f%%", v * 100) }
        return "\(name.padding(toLength: 22, withPad: " ", startingAt: 0)) \(pct(precision))  \(pct(recall))  \(pct(f1))  \(pct(pq))   \(hit)/\(hit + missed), \(wrong) wrong"
    }
}

enum Bench {
    struct Report {
        var any = Tally(), whole = Tally()
        var byKind: [Int: Tally] = [:]
        var misses: [String] = [], extras: [String] = [], hands: [String] = []
    }

    static func kind(_ d: Door) -> Int { d.kind == .single ? 3 : d.swings ? 4 : 5 }

    /// Greedy one-to-one matching at more than half overlap. Above half, a match is always unique.
    static func compare(_ doors: [Door], _ truths: [LabelledDrawing.Truth], _ l: LabelledDrawing, note: ((String, Bool) -> Void)? = nil) -> Tally {
        var t = Tally()
        var taken = Set<Int>()
        for d in doors {
            let mine = Set(d.sources)
            var best = (0.5, -1)
            for (k, g) in truths.enumerated() where !taken.contains(k) {
                guard g.box.insetBy(-1).intersects(d.bounds) else { continue }
                let o = l.overlap(mine, g.sources)
                if o > best.0 { best = (o, k) }
            }
            if best.1 >= 0 { taken.insert(best.1); t.hit += 1; t.quality += best.0 }
            else {
                t.wrong += 1
                let c = d.opening.midpoint
                note?(String(format: "%@ %.1f %.1f %@ p=%.2f w=%.0f", l.name, c.x, c.y, d.kind.rawValue, d.confidence, d.width * l.millimetresPerUnit), true)
            }
        }
        for (k, g) in truths.enumerated() where !taken.contains(k) {
            t.missed += 1
            note?(String(format: "%@ %.1f %.1f kind=%d n=%d %.0fx%.0f edge=%d", l.name, g.box.center.x, g.box.center.y, g.kind, g.sources.count, g.box.width * 100, g.box.height * 100, g.onEdge ? 1 : 0), false)
        }
        return t
    }

    static func run(_ folder: String, part: LabelledDrawing.Part, limit: Int?, detector: DoorDetector, list: Bool) throws {
        let files = try LabelledDrawing.files(folder, part: part, limit: limit)
        let began = Date()
        let reports = parallelMap(files) { url -> Report in
            var r = Report()
            guard let l = try? LabelledDrawing(url) else { return r }
            let doors = detector.doors(in: l.drawing, millimetresPerUnit: l.millimetresPerUnit)
            var misses: [String] = [], extras: [String] = []
            r.hands = doors.filter { $0.closing != nil && $0.confidence >= Opening.sureness }.map { String(format: "%@ %.1f %.1f %d", l.name, $0.opening.midpoint.x, $0.opening.midpoint.y, $0.closing!.symbol) }
            r.any = compare(doors, l.truths, l) { s, extra in if extra { extras.append(s) } else { misses.append(s) } }
            r.misses = misses; r.extras = extras
            // Doors cut in half by the edge of the tile are not fair game for a whole-door count.
            let frame = l.drawing.bounds.insetBy(0.3)
            let inside = doors.filter { d in
                let b = d.bounds
                return frame.contains(Point(b.minX, b.minY)) && frame.contains(Point(b.maxX, b.maxY))
            }
            r.whole = compare(inside, l.truths.filter { !$0.onEdge }, l)
            for k in 3...5 {
                r.byKind[k] = compare(doors.filter { kind($0) == k }, l.truths.filter { $0.kind == k }, l)
            }
            return r
        }
        var any = Tally(), whole = Tally(), byKind: [Int: Tally] = [:]
        for r in reports {
            any = any + r.any; whole = whole + r.whole
            for (k, t) in r.byKind { byKind[k] = (byKind[k] ?? Tally()) + t }
        }
        print("\(files.count) drawings (\(part.rawValue)) in \(String(format: "%.1f", Date().timeIntervalSince(began))) s")
        print("                       precision  recall     F1      PQ")
        print(any.row("Any door"))
        print(whole.row("  not cut by the edge"))
        for (k, n) in [(3, "Single"), (4, "Double"), (5, "Sliding")] { print((byKind[k] ?? Tally()).row(n)) }
        if list {
            for r in reports { r.hands.forEach { print("HAND", $0) } }
            for r in reports { r.misses.forEach { print("MISS", $0) }; r.extras.forEach { print("EXTRA", $0) } }
        }
    }

    /// Fits the swing model on the tuning half. A fifth of the buildings are held back to check it isn't memorising.
    static func train(_ folder: String, limit: Int?, detector: DoorDetector, out: String?) throws {
        let files = try LabelledDrawing.files(folder, part: .tune, limit: limit)
        let groups = parallelMap(files) { url -> [SwingModel.Row] in
            guard let l = try? LabelledDrawing(url) else { return [] }
            return SwingFinder(l.drawing, millimetresPerUnit: l.millimetresPerUnit).swings(model: detector.model).map { s in
                let kinds = l.drawing.strokes[s.strokes[0]].sources.compactMap { l.kindOf[$0] }
                return SwingModel.Row(features: s.features.vector, isDoor: kinds.contains { (3...8).contains($0) })
            }
        }
        func isCheck(_ url: URL) -> Bool { url.lastPathComponent.prefix(4).utf8.reduce(0) { ($0 * 31 + Int($1)) % 1009 } % 5 == 0 }
        let fitRows = zip(files, groups).filter { !isCheck($0.0) }.flatMap(\.1)
        let checkRows = zip(files, groups).filter { isCheck($0.0) }.flatMap(\.1)
        func agreement(_ m: SwingModel, _ rows: [SwingModel.Row]) -> String {
            String(format: "%.2f%%", 100 * Double(rows.filter { (m.probability($0.features) > 0.5) == $0.isDoor }.count) / Double(max(1, rows.count)))
        }
        let trial = SwingModel.fit(fitRows)
        print("\(fitRows.count + checkRows.count) arcs. Agreement with the labels: \(agreement(trial, fitRows)) on fitted buildings, \(agreement(trial, checkRows)) on held-back ones")
        let all = groups.flatMap { $0 }, model = SwingModel.fit(all)
        // What gets saved must behave exactly like what was fitted.
        guard let saved = SwingModel(encoded: model.encoded), all.allSatisfy({ (saved.probability($0.features) > 0.5) == (model.probability($0.features) > 0.5) }) else {
            print("The saved model disagrees with the fitted one."); exit(1)
        }
        if let out {
            let body = model.encoded.split(separator: "\n").map { "    " + $0 }.joined(separator: "\n")
            try "#if !RULES_ONLY\n/// Written by `lintel train`. Do not edit by hand.\nenum SwingModelData {\n    static let trees = \"\"\"\n\(body)\n    \"\"\"\n}\n#endif\n"
                .write(toFile: out, atomically: true, encoding: .utf8)
            print("Wrote \(out)")
        }
    }
}

extension Bench {
    /// Prints each labelled drawing as a picture, reads the picture back, and checks the doors by where they are.
    /// The same check is run on the original lines, to show what the picture costs.
    static func scans(_ folder: String, part: LabelledDrawing.Part, limit: Int?, pixelsPerMetre: Double, noisy: Bool, list: Bool) throws {
        let files = try LabelledDrawing.files(folder, part: part, limit: limit)
        let began = Date()
        let results = parallelMap(files) { url -> (Tally, Tally, [String]) in
            guard let l = try? LabelledDrawing(url), let picture = render(l, pixelsPerMetre: pixelsPerMetre, noisy: noisy) else { return (Tally(), Tally(), []) }
            let k = l.drawing.bounds, frame = k.insetBy(0.3), truths = l.truths.filter { !$0.onEdge }
            func score(_ doors: [Door], _ unit: Double, _ shift: Point, note: Bool) -> (Tally, [String]) {
                var t = Tally(), taken = Set<Int>(), notes: [String] = []
                for d in doors {
                    let b = d.bounds, box = Box(minX: b.minX * unit + shift.x, minY: b.minY * unit + shift.y, maxX: b.maxX * unit + shift.x, maxY: b.maxY * unit + shift.y)
                    guard frame.contains(Point(box.minX, box.minY)), frame.contains(Point(box.maxX, box.maxY)) else { continue }
                    let hit = truths.indices.filter { !taken.contains($0) }.map { ($0, grown(truths[$0].box).overlap(grown(box))) }.max { $0.1 < $1.1 }
                    if let hit, hit.1 > 0.5 { taken.insert(hit.0); t.hit += 1; t.quality += hit.1 } else { t.wrong += 1; notes.append("EXTRA \(l.name) \(box.center.x) \(box.center.y)") }
                }
                t.missed = truths.count - taken.count
                for (i, g) in truths.enumerated() where !taken.contains(i) { notes.append("MISS \(l.name) \(g.box.center.x) \(g.box.center.y) kind=\(g.kind)") }
                return (t, note ? notes : [])
            }
            let lines = score(DoorDetector().doors(in: l.drawing, millimetresPerUnit: l.millimetresPerUnit), 1, .zero, note: false)
            guard let traced = try? ImageReaderAccess.read(picture) else { return (lines.0, Tally(hit: 0, wrong: 0, missed: truths.count), []) }
            // 100 mm to a unit, so pixels per metre / 10 to a unit.
            let unit = 10 / pixelsPerMetre
            let seen = score(DoorDetector().doors(in: traced, millimetresPerUnit: unit * l.millimetresPerUnit), unit, Point(k.minX, k.minY), note: true)
            return (lines.0, seen.0, seen.1)
        }
        print("\(files.count) drawings (\(part.rawValue)) at \(Int(pixelsPerMetre)) pixels per metre\(noisy ? ", blurred and speckled" : "") in \(String(format: "%.1f", Date().timeIntervalSince(began))) s")
        print("                       precision  recall     F1      box")
        print(results.reduce(Tally()) { $0 + $1.0 }.row("From the lines"))
        print(results.reduce(Tally()) { $0 + $1.1 }.row("From the picture"))
        if list { results.flatMap(\.2).forEach { print($0) } }
    }

    static func picture(_ l: LabelledDrawing, pixelsPerMetre: Double) -> CGImage? { render(l, pixelsPerMetre: pixelsPerMetre, noisy: false) }

    /// Slivers such as sliding doors need some width before boxes can overlap.
    private static func grown(_ b: Box) -> Box { b.insetBy(-1) }
}

import CoreGraphics

private func render(_ l: LabelledDrawing, pixelsPerMetre: Double, noisy: Bool) -> CGImage? {
    let k = pixelsPerMetre / 10, b = l.drawing.bounds, w = Int(b.width * k), h = Int(b.height * k)
    guard w > 50, h > 50, let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
    c.setFillColor(gray: noisy ? 0.93 : 1, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
    c.scaleBy(x: k, y: k); c.translateBy(x: -b.minX, y: -b.minY)
    PlanRenderer(drawing: l.drawing).draw(in: c, hairline: 1.3 / k)
    guard noisy, let clean = c.makeImage() else { return c.makeImage() }
    // Halve the size and double it again for blur, then add grain, as a cheap scanner would.
    guard let small = CGContext(data: nil, width: w * 2 / 3, height: h * 2 / 3, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
    small.interpolationQuality = .high
    small.draw(clean, in: CGRect(x: 0, y: 0, width: w * 2 / 3, height: h * 2 / 3))
    var px = [UInt8](repeating: 0, count: w * h)
    return px.withUnsafeMutableBytes { p -> CGImage? in
        guard let out = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue), let s = small.makeImage() else { return nil }
        out.interpolationQuality = .high
        out.draw(s, in: CGRect(x: 0, y: 0, width: w, height: h))
        var seed: UInt64 = 42
        for i in 0..<(w * h) {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            p[i] = UInt8(clamping: Int(p[i]) + Int(seed >> 59) - 16)
        }
        return out.makeImage()
    }
}
