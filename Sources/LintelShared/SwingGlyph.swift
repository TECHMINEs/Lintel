import LintelCore
import SwiftUI

/// A small plan of a door. `open` runs from 0, shut, to 1, open.
struct SwingGlyph: View, Animatable {
    var kind: Door.Kind
    var closing: Closing?
    var doubleAction = false
    /// The wide leaf's share of an unequal pair.
    var share = 0.68
    nonisolated var open: Double = 1
    var color: Color = Ink.red
    var wall: Color = Ink.dim

    nonisolated var animatableData: Double {
        get { open }
        set { open = newValue }
    }

    var body: some View {
        Canvas { ctx, size in
            // A swing is as high as its leaf is wide. In a wider frame the door stands in the middle, with its jambs still beside it.
            let h = size.height, most = kind == .single ? 1.054 * h : kind == .double || kind == .unequal ? 2.1 * h : .infinity, w = min(size.width, most)
            ctx.translateBy(x: (size.width - w) / 2, y: 0)
            let jamb = w * 0.13, base = h * 0.86, line = max(1.2, w * 0.045)
            let left = jamb, right = w - jamb, span = right - left

            func leaf(_ hinge: Double, _ dir: Double, _ r: Double) {
                let a = open * .pi / 2
                let tip = CGPoint(x: hinge + dir * r * cos(a), y: base - r * sin(a))
                var sweep = Path()
                sweep.move(to: CGPoint(x: hinge, y: base))
                sweep.addLine(to: CGPoint(x: hinge + dir * r, y: base))
                sweep.addArc(center: CGPoint(x: hinge, y: base), radius: r, startAngle: .radians(dir > 0 ? 0 : .pi), endAngle: .radians(dir > 0 ? -a : .pi + a), clockwise: dir > 0)
                sweep.closeSubpath()
                ctx.fill(sweep, with: .color(color.opacity(0.18)))
                var arc = Path()
                arc.addArc(center: CGPoint(x: hinge, y: base), radius: r, startAngle: .radians(dir > 0 ? 0 : .pi), endAngle: .radians(dir > 0 ? -a : .pi + a), clockwise: dir > 0)
                ctx.stroke(arc, with: .color(color.opacity(0.75)), lineWidth: line * 0.5)
                ctx.stroke(Path { $0.move(to: CGPoint(x: hinge, y: base)); $0.addLine(to: tip) }, with: .color(color), lineWidth: line)
            }

            switch kind {
            case .single:
                let hingeLeft = (closing ?? .clockwise) == .clockwise
                leaf(hingeLeft ? left : right, hingeLeft ? 1 : -1, min(span, h * 0.78))
            case .double: leaf(left, 1, span / 2); leaf(right, -1, span / 2)
            case .unequal:
                let wide = min(max(share, 0.55), 0.85), first = (closing ?? .clockwise) == .clockwise ? wide : 1 - wide
                leaf(left, 1, span * first); leaf(right, -1, span * (1 - first))
            case .sliding, .lift:
                let t = line * 1.5, slide = span * 0.18 * (1 - open), gap = kind == .lift ? span * 0.06 * open : 0
                let y2 = kind == .lift ? base - t / 2 : base
                ctx.fill(Path(CGRect(x: left + slide - gap, y: base - t / 2, width: span * (kind == .lift ? 0.48 : 0.54), height: t * 0.8)), with: .color(color))
                ctx.fill(Path(CGRect(x: right - span * (kind == .lift ? 0.48 : 0.54) + gap, y: kind == .lift ? y2 : base + t * 0.5, width: span * (kind == .lift ? 0.48 : 0.54), height: t * 0.8)), with: .color(color.opacity(0.7)))
            }
            for x in [0, w - jamb] { ctx.fill(Path(CGRect(x: x, y: base - line, width: jamb, height: line * 2)), with: .color(wall)) }
        }
        .accessibilityHidden(true)
    }
}

/// The Lintel mark: a door ajar under its beam. `ajar` opens it.
struct LintelMark: View, Animatable {
    nonisolated var ajar: Double = 1
    var framed = true
    /// The beam and posts. White on a dark ground, black on a light one.
    var beam: Color = .white

    nonisolated var animatableData: Double {
        get { ajar }
        set { ajar = newValue }
    }

    var body: some View {
        Canvas { ctx, size in
            let k = size.width / 64
            func r(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ c: Color) { ctx.fill(Path(CGRect(x: x * k, y: y * k, width: w * k, height: h * k)), with: .color(c)) }
            if framed { ctx.stroke(Path(CGRect(x: 1.5 * k, y: 1.5 * k, width: 61 * k, height: 61 * k)), with: .color(Ink.red), lineWidth: 3 * k) }
            r(9, 10, 46, 8, beam)
            r(14, 18, 4, 37, beam); r(46, 18, 4, 37, beam)
            // Shut, the leaf fills the frame. Opening, it narrows and its free edge drops.
            let x = 43.5 - 6.5 * ajar, drop = 6 * ajar
            ctx.fill(Path { p in
                p.addLines([CGPoint(x: 20.5 * k, y: 22 * k), CGPoint(x: x * k, y: (22 + drop) * k), CGPoint(x: x * k, y: (50 + drop + 5 * (1 - ajar)) * k), CGPoint(x: 20.5 * k, y: (50 + 5 * (1 - ajar)) * k)])
                p.closeSubpath()
            }, with: .color(Ink.red))
            r(x - 6, 34 + drop, 3, 5, .black)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}
