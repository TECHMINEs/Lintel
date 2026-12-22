import Foundation

/// A uniform grid over boxes, for "what is near here?" lookups on drawings with 100,000+ lines.
public struct SpatialIndex: Sendable {
    private let cell: Double
    private let origin: Point
    private let columns: Int
    private let rows: Int
    private let starts: [Int32]
    private let items: [Int32]
    private let boxes: [Box]

    public init(boxes: [Box], cellSize: Double? = nil) {
        self.boxes = boxes
        var all = Box.empty
        for b in boxes { all.add(b) }
        if all.isEmpty { all = Box(minX: 0, minY: 0, maxX: 1, maxY: 1) }
        let side = max(all.width, all.height, 1e-9)
        let wanted = cellSize ?? side / max(8, Double(boxes.count).squareRoot())
        let cell = max(wanted, side / 1024)
        let origin = Point(all.minX, all.minY)
        let columns = Int(all.width / cell) + 1
        let rows = Int(all.height / cell) + 1

        // Two passes: count, then fill. One flat array instead of an array per cell.
        var counts = [Int32](repeating: 0, count: columns * rows + 1)
        func eachCell(_ b: Box, _ body: (Int) -> Void) {
            guard !b.isEmpty else { return }
            let x0 = max(0, Int((b.minX - origin.x) / cell)), x1 = min(columns - 1, Int((b.maxX - origin.x) / cell))
            let y0 = max(0, Int((b.minY - origin.y) / cell)), y1 = min(rows - 1, Int((b.maxY - origin.y) / cell))
            guard x0 <= x1, y0 <= y1 else { return }
            for y in y0...y1 { for x in x0...x1 { body(y * columns + x) } }
        }
        for b in boxes { eachCell(b) { counts[$0 + 1] += 1 } }
        for i in 1..<counts.count { counts[i] += counts[i - 1] }
        var items = [Int32](repeating: 0, count: Int(counts.last ?? 0))
        var cursor = counts
        for (i, b) in boxes.enumerated() {
            eachCell(b) {
                items[Int(cursor[$0])] = Int32(i)
                cursor[$0] += 1
            }
        }
        self.cell = cell
        self.origin = origin
        self.columns = columns
        self.rows = rows
        self.items = items
        starts = counts
    }

    /// Indices of every box that touches `area`, in ascending order and without repeats.
    public func query(_ area: Box) -> [Int] {
        let x0 = max(0, Int(((area.minX - origin.x) / cell).rounded(.down)))
        let x1 = min(columns - 1, Int(((area.maxX - origin.x) / cell).rounded(.down)))
        let y0 = max(0, Int(((area.minY - origin.y) / cell).rounded(.down)))
        let y1 = min(rows - 1, Int(((area.maxY - origin.y) / cell).rounded(.down)))
        guard x0 <= x1, y0 <= y1 else { return [] }
        var found: [Int] = []
        for y in y0...y1 {
            for x in x0...x1 {
                let c = y * columns + x
                for k in Int(starts[c])..<Int(starts[c + 1]) {
                    let i = Int(items[k])
                    if boxes[i].intersects(area) { found.append(i) }
                }
            }
        }
        if x0 == x1, y0 == y1 { return found }
        found.sort()
        var out: [Int] = []
        out.reserveCapacity(found.count)
        for i in found where out.last != i { out.append(i) }
        return out
    }

    public func query(around p: Point, radius r: Double) -> [Int] {
        query(Box(minX: p.x - r, minY: p.y - r, maxX: p.x + r, maxY: p.y + r))
    }
}
