import Foundation
import LintelCore

/// One labelled drawing from FloorPlanCAD.
struct LabelledDrawing {
    struct Truth {
        var kind: Int            // 3 single door, 4 double door, 5 sliding door
        var sources: Set<Int32>
        var box: Box
        var onEdge: Bool
    }

    /// The dataset says one unit is 100 mm, but some buildings were exported at another scale.
    /// Where the doors would come out impossibly small or large, their own size sets the scale instead.
    static let statedScale = 100.0
    var millimetresPerUnit: Double

    var name: String
    var drawing: Drawing
    var truths: [Truth]
    /// log(1 + length) of every element: the weight the FloorPlanCAD paper gives it.
    var weight: [Int32: Double]
    var kindOf: [Int32: Int]

    init(_ url: URL) throws {
        name = url.deletingPathExtension().lastPathComponent
        var labels: [Int32: (Int, Int)] = [:]
        drawing = try SVGReader.read(Data(contentsOf: url)) { id, at in
            if let s = at["semantic-id"].flatMap(Int.init), let i = at["instance-id"].flatMap(Int.init) { labels[id] = (s, i) }
        }
        millimetresPerUnit = Self.statedScale
        if let guess = ScaleFromDoors.estimate(drawing), guess / Self.statedScale > 1.6 || guess / Self.statedScale < 0.6 { millimetresPerUnit = guess }
        var length: [Int32: Double] = [:], boxes: [Int32: Box] = [:]
        for s in drawing.strokes {
            let share = s.length / Double(max(1, s.sources.count)), b = s.bounds
            for id in s.sources {
                length[id, default: 0] += share
                boxes[id, default: .empty].add(b)
            }
        }
        weight = length.mapValues { log(1 + $0) }
        kindOf = labels.mapValues { $0.0 }
        struct Key: Hashable { var k: Int; var i: Int }
        var groups: [Key: Set<Int32>] = [:]
        for (id, l) in labels where (3...5).contains(l.0) && l.1 >= 0 && length[id] != nil { groups[Key(k: l.0, i: l.1), default: []].insert(id) }
        let frame = drawing.bounds.insetBy(0.3)
        truths = groups.sorted { ($0.key.k, $0.key.i) < ($1.key.k, $1.key.i) }.map { key, ids in
            var box = Box.empty
            for id in ids { box.add(boxes[id]!) }
            let inside = frame.contains(Point(box.minX, box.minY)) && frame.contains(Point(box.maxX, box.maxY))
            return Truth(kind: key.k, sources: ids, box: box, onEdge: !inside)
        }
    }

    func overlap(_ a: Set<Int32>, _ b: Set<Int32>) -> Double {
        var both = 0.0, any = 0.0
        for id in a.union(b) {
            let w = weight[id] ?? 0
            any += w
            if a.contains(id), b.contains(id) { both += w }
        }
        return any > 0 ? both / any : 0
    }

    /// Drawings of one building stay together, so no building is in both halves.
    static func isTuning(_ file: String) -> Bool {
        var h: UInt32 = 2_166_136_261
        for b in file.prefix(4).utf8 { h = (h ^ UInt32(b)) &* 16_777_619 }
        return h % 10 < 4
    }

    enum Part: String { case tune, final, all }

    static func files(_ folder: String, part: Part, limit: Int?) throws -> [URL] {
        let all = try FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: folder), includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "svg" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .filter { part == .all || isTuning($0.lastPathComponent) == (part == .tune) }
        guard let limit, limit < all.count else { return all }
        let step = Double(all.count) / Double(limit)
        return (0..<limit).map { all[Int(Double($0) * step)] }
    }
}

/// Runs `body` over all items on every core and returns the results in order.
func parallelMap<T, R>(_ items: [T], _ body: @escaping (T) -> R) -> [R] {
    var out = [R?](repeating: nil, count: items.count)
    let lock = NSLock()
    nonisolated(unsafe) let work = body
    nonisolated(unsafe) let source = items
    withUnsafeMutablePointer(to: &out) { p in
        nonisolated(unsafe) let p = p
        DispatchQueue.concurrentPerform(iterations: source.count) { i in
            let r = autoreleasepool { work(source[i]) }
            lock.withLock { p.pointee[i] = r }
        }
    }
    return out.map { $0! }
}
