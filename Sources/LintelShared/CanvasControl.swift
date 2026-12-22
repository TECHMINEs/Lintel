import LintelCore
import Observation

/// Commands the toolbar sends to the canvas.
@MainActor @Observable
final class CanvasControl {
    enum Command: Equatable { case fit, zoom(Double), show(Int), look(Point) }
    private(set) var command: Command?
    private(set) var serial = 0
    var zoomPercent = 100

    func send(_ c: Command) { command = c; serial += 1 }
}
