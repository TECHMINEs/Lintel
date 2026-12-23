import CoreGraphics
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
    /// What else it might say, when it was hard to read on a scan. Empty when it is plain.
    public var others: [String] = []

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
    /// Millimetres of paper in one unit, when the drawing is a sheet of known size: a PDF, or a scan that says how finely it was
    /// scanned. Only then can a note such as 1:100 be turned into a scale.
    public var paperUnit: Double?
    /// Rebuilt from a picture, so positions are only good to about a pixel.
    public var isTraced = false
    /// A picture traced once more with lines that nearly touch taken as one. A leaf drawn as two fine lines may only show here.
    public var bold: [Stroke] = []
    /// The list of sizes this was drawn from, when there was no drawing.
    public var list: DoorList?
    /// Taken with a camera, which can squeeze a sheet one way.
    public var isPhoto = false
    /// The picture that was read, when it had to be straightened first. Everything here lies on this one and not on the original.
    public var picture: CGImage?
    /// The words on a picture couldn't be read, so tags, sizes and the schedule are missing, and not because there are none.
    public var wordsAreMissing = false
    /// What was in the file and isn't here, such as layers that are switched off. For the person to know, not a fault.
    public var remarks: [String] = []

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
    /// More than can sensibly be opened. The words say what the limit is and what to do.
    case tooLarge(String)

    public var errorDescription: String? {
        switch self {
        case .unreadable(let why): return why
        case .unsupported(let ext):
            return ext.lowercased() == "dwg"
                ? "DWG is a closed format that Lintel can't read. In AutoCAD, use Save As to make a DXF, or plot the sheet to PDF, and open that."
                : "Lintel opens PDF, DXF and SVG drawings and pictures of plans, not .\(ext) files."
        case .empty(let what): return what
        case .tooLarge(let why): return why
        case .locked: return "This PDF is locked with a password. Save an unlocked copy and open that."
        }
    }
}

/// Counts the marks taken from one file, so that a symbol made of symbols made of symbols can't fill the memory.
struct Budget {
    /// Far more than the busiest sheet seen so far, which had 180,000.
    static let most = 3_000_000
    private(set) var spent = 0

    mutating func spend(_ n: Int = 1) throws {
        spent += n
        if spent > Self.most { throw ImportError.tooLarge("This drawing has more than \(Self.most / 1_000_000) million marks in it, often because symbols inside symbols repeat. Save just the floor plan to a file of its own and open that.") }
    }
}

/// Lets long reading stop early once nobody is waiting for it.
public final class Stopper: @unchecked Sendable {
    private let lock = NSLock()
    private var stopped = false
    public init() {}
    public func stop() { lock.withLock { stopped = true } }
    public var isStopped: Bool { lock.withLock { stopped } }
    /// The one in force for the work on this thread.
    @TaskLocal static var current: Stopper?
    static func check() throws { if current?.isStopped == true { throw CancellationError() } }
}
