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
        var misses: [String] = [], extras: [String] = []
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
            try "/// Written by `lintel train`. Do not edit by hand.\nenum SwingModelData {\n    static let trees = \"\"\"\n\(body)\n    \"\"\"\n}\n"
                .write(toFile: out, atomically: true, encoding: .utf8)
            print("Wrote \(out)")
        }
    }
}
