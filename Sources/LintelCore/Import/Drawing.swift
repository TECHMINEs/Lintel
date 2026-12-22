import Foundation

/// One drawn mark.
public struct Stroke: Sendable {
    public enum Shape: Sendable {
        case line(Segment)
        case arc(Arc)
        /// Anything that is neither straight nor circular, flattened to points.
        case curve([Point])
    }

    public var shape: Shape
    /// Index into `Drawing.layers`.
    public var layer: Int32
    /// Which elements of the file this came from. Several when short lines were joined into one arc.
    public var sources: [Int32]

    public init(_ shape: Shape, layer: Int32 = 0, sources: [Int32] = []) {
        self.shape = shape
        self.layer = layer
        self.sources = sources
    }

    public var bounds: Box {
        switch shape {
        case .line(let s): return Box([s.a, s.b])
        case .arc(let a):
            // Ends, plus every compass point the sweep passes over.
            var box = Box([a.startPoint, a.endPoint])
            for k in 0..<4 {
                let compass = Double(k) * .pi / 2
                var turn = Angle.wrap(compass - a.start)
                if a.sweep > 0, turn < 0 { turn += 2 * .pi }
                if a.sweep < 0, turn > 0 { turn -= 2 * .pi }
                if abs(turn) <= abs(a.sweep) { box.add(a.center + .polar(a.radius, compass)) }
            }
            return box
        case .curve(let pts): return Box(pts)
        }
    }

    public var length: Double {
        switch shape {
        case .line(let s): return s.length
        case .arc(let a): return a.length
        case .curve(let p): return zip(p, p.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) }
        }
    }
}

/// Words on the drawing.
public struct TextRun: Hashable, Sendable {
    public var text: String
    public var box: Box
    public var height: Double
    /// Reading direction in radians.
    public var angle: Double

    public init(_ text: String, box: Box, height: Double, angle: Double = 0) {
        self.text = text
        self.box = box
        self.height = height
        self.angle = angle
    }

    public var center: Point { box.center }
}

/// A floor plan reduced to lines, arcs and words, whatever file it came from.
public struct Drawing: Sendable {
    public var strokes: [Stroke]
    public var texts: [TextRun]
    public var layers: [String]
    public var bounds: Box
    /// Set only when the file itself states its units, as DXF does.
    public var millimetresPerUnit: Double?
    /// The units are points on paper, 72 to the inch, as in a PDF.
    public var isPaper = false
    /// Rebuilt from a picture, so positions are only good to about a pixel.
    public var isTraced = false

    public init(strokes: [Stroke] = [], texts: [TextRun] = [], layers: [String] = ["0"], bounds: Box? = nil, millimetresPerUnit: Double? = nil) {
        self.strokes = strokes
        self.texts = texts
        self.layers = layers
        self.millimetresPerUnit = millimetresPerUnit
        if let bounds {
            self.bounds = bounds
        } else {
            var b = Box.empty
            for s in strokes { b.add(s.bounds) }
            for t in texts { b.add(t.box) }
            self.bounds = b
        }
    }

    public var lineCount: Int { strokes.reduce(0) { if case .line = $1.shape { $0 + 1 } else { $0 } } }
    public var arcCount: Int { strokes.reduce(0) { if case .arc = $1.shape { $0 + 1 } else { $0 } } }
}

public enum ImportError: LocalizedError, Equatable {
    case unreadable(String)
    case unsupported(String)
    case empty(String)
    case locked

    public var errorDescription: String? {
        switch self {
        case .unreadable(let why): return why
        case .unsupported(let ext):
            return ext.lowercased() == "dwg"
                ? "DWG is a closed format that Lintel can't read. In AutoCAD, use Save As to make a DXF, or plot the sheet to PDF, and open that."
                : "Lintel opens PDF, DXF and SVG drawings and pictures of plans, not .\(ext) files."
        case .empty(let what): return what
        case .locked: return "This PDF is locked with a password. Save an unlocked copy and open that."
        }
    }
}
