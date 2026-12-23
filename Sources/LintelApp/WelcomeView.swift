import LintelCore
import SwiftUI

struct WelcomeView: View {
    var project: ProjectModel
    var dropping: Bool
    @State private var ajar = 0.0
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        HStack(spacing: 0) {
            doorway.frame(maxWidth: .infinity, maxHeight: .infinity)
            Rule(vertical: true)
            words.frame(width: 490).padding(.horizontal, 56)
        }
        .onAppear {
            if calm { ajar = 1 } else { withAnimation(.timingCurve(0.2, 0.7, 0.2, 1, duration: 1.5).delay(0.25)) { ajar = 1 } }
        }
        .onChange(of: dropping) { _, over in withAnimation(.timingCurve(0.2, 0.7, 0.2, 1, duration: 0.5)) { ajar = over ? 1.55 : 1 } }
    }

    private var doorway: some View {
        ZStack {
            PlanGrid()
            Doorway(ajar: ajar)
            VStack {
                Spacer()
                Text(dropping ? "Let go to open it" : "Drop a floor plan here")
                    .font(.display(17, .semibold)).foregroundStyle(dropping ? Ink.red : Ink.dim)
                    .padding(.bottom, 44)
            }
        }
        .clipped()
        .contentShape(Rectangle())
        .onTapGesture { project.choose() }
        .accessibilityElement()
        .accessibilityLabel("Open a floor plan")
        .accessibilityAddTraits(.isButton)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer()
            HStack(spacing: 14) {
                LintelMark(ajar: min(ajar, 1)).frame(width: 46)
                Text("Lintel").font(.display(30)).foregroundStyle(Ink.white)
            }
            Text("Every door counted, every hinge on the right side.")
                .font(.display(36)).foregroundStyle(Ink.white).lineSpacing(0).fixedSize(horizontal: false, vertical: true)
                .padding(.top, 34)
            Text("Open an architect's drawing. Lintel finds the doors, works out each size and which side it hinges, checks them against the schedule, and writes the order.")
                .font(.text(15)).foregroundStyle(Ink.dim).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                .padding(.top, 18)
            HStack(spacing: 14) {
                Button("Open a plan") { project.choose() }.buttonStyle(SolidButton()).keyboardShortcut(.defaultAction)
                Button("Start from a list of sizes") { project.draft = .init() }.buttonStyle(LineButton())
                Button("Try the sample") { project.openSample() }.buttonStyle(LineButton())
            }
            .padding(.top, 30)
            Text("PDF, DXF, SVG, a scan, or a list of sizes. Everything stays on this Mac.").font(.text(12)).foregroundStyle(Ink.dim).padding(.top, 14)
            Spacer()
            if !project.recents.isEmpty {
                Rule()
                SectionTitle("Recent").padding(.top, 18).padding(.bottom, 8)
                ForEach(project.recents.prefix(4), id: \.self) { u in RecentRow(url: u) { project.open(u) } }
            }
            Spacer().frame(height: 40)
        }
    }

    private struct RecentRow: View {
        var url: URL
        var action: () -> Void
        @State private var over = false
        var body: some View {
            Button(action: action) {
                HStack {
                    Text(url.lastPathComponent).foregroundStyle(over ? Ink.white : Ink.body).lineLimit(1)
                    Spacer()
                    Text(url.deletingLastPathComponent().lastPathComponent).foregroundStyle(Ink.dim).lineLimit(1)
                }
                .font(.text(13)).padding(.vertical, 6).contentShape(Rectangle())
            }
            .buttonStyle(.plain).onHover { over = $0 }
        }
    }
}

/// The brand's fixed grid.
struct PlanGrid: View {
    var body: some View {
        Canvas { ctx, size in
            var p = Path()
            for x in stride(from: 0.0, to: size.width, by: 44) { p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: size.height)) }
            for y in stride(from: 0.0, to: size.height, by: 44) { p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: size.width, y: y)) }
            ctx.stroke(p, with: .color(.white.opacity(0.055)), lineWidth: 1)
        }
        .background(RadialGradient(colors: [Ink.red.opacity(0.16), .clear], center: .init(x: 0.5, y: 0.62), startRadius: 0, endRadius: 520))
        .accessibilityHidden(true)
    }
}

/// A door seen in plan, drawn large: the walls, the swing, the sizes an estimator needs.
struct Doorway: View, Animatable {
    nonisolated var ajar: Double
    nonisolated var animatableData: Double {
        get { ajar }
        set { ajar = newValue }
    }

    var body: some View {
        Canvas { ctx, size in
            let w = min(size.width * 0.52, 460), x0 = size.width / 2 - w / 2, x1 = x0 + w, y = size.height * 0.68, t = 30.0
            let a = min(ajar, 1.6) * .pi / 2, hinge = CGPoint(x: x0, y: y)
            // Walls with a cut-out for the door.
            for (from, to) in [(-10.0, x0), (x1, size.width + 10)] {
                let r = CGRect(x: from, y: y, width: to - from, height: t)
                ctx.fill(Path(r), with: .color(Ink.raised))
                var hatch = Path()
                for k in stride(from: r.minX - t, to: r.maxX, by: 11) { hatch.move(to: CGPoint(x: k, y: r.maxY)); hatch.addLine(to: CGPoint(x: k + t, y: r.minY)) }
                ctx.drawLayer { l in l.clip(to: Path(r)); l.stroke(hatch, with: .color(.white.opacity(0.16)), lineWidth: 1) }
                ctx.stroke(Path(r), with: .color(.white), lineWidth: 2)
            }
            // The swept floor.
            var sweep = Path()
            sweep.move(to: hinge); sweep.addLine(to: CGPoint(x: x1, y: y))
            sweep.addArc(center: hinge, radius: w, startAngle: .zero, endAngle: .radians(-a), clockwise: true); sweep.closeSubpath()
            ctx.fill(sweep, with: .linearGradient(Gradient(colors: [Ink.red.opacity(0.34), Ink.red.opacity(0.05)]), startPoint: hinge, endPoint: CGPoint(x: x1, y: y - w * 0.7)))
            var arc = Path()
            arc.addArc(center: hinge, radius: w, startAngle: .zero, endAngle: .radians(-a), clockwise: true)
            ctx.stroke(arc, with: .color(Ink.red), style: StrokeStyle(lineWidth: 1.6))
            // The leaf.
            ctx.drawLayer { l in
                l.addFilter(.shadow(color: Ink.red.opacity(0.9), radius: 14))
                l.translateBy(x: hinge.x, y: hinge.y); l.rotate(by: .radians(-a))
                l.fill(Path(CGRect(x: 0, y: -13, width: w, height: 13)), with: .color(Ink.red))
            }
            ctx.fill(Path(CGRect(x: x0 - 6, y: y - 6, width: 12, height: 12)), with: .color(.white))
            // Dimension line under the opening.
            let dy = y + t + 34
            var dim = Path()
            dim.move(to: CGPoint(x: x0, y: dy)); dim.addLine(to: CGPoint(x: x1, y: dy))
            for x in [x0, x1] { dim.move(to: CGPoint(x: x, y: y + t + 8)); dim.addLine(to: CGPoint(x: x, y: dy + 8)); dim.move(to: CGPoint(x: x - 6, y: dy + 6)); dim.addLine(to: CGPoint(x: x + 6, y: dy - 6)) }
            ctx.stroke(dim, with: .color(.white.opacity(0.5)), lineWidth: 1)
            let label = ctx.resolve(Text("900").font(.figure(16, .medium)).foregroundStyle(.white)), ls = label.measure(in: size)
            ctx.fill(Path(CGRect(x: size.width / 2 - ls.width / 2 - 8, y: dy - 12, width: ls.width + 16, height: 24)), with: .color(.black))
            ctx.draw(label, at: CGPoint(x: size.width / 2, y: dy))
            ctx.draw(Text(verbatim: "\(Int((min(ajar, 1.6) * 90).rounded()))°").font(.figure(14, .medium)).foregroundStyle(Ink.red), at: CGPoint(x: x0 + 74 * cos(a / 2) + 8, y: y - 74 * sin(a / 2) - 4))
        }
        .accessibilityHidden(true)
    }
}
