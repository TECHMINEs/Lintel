import AppKit
import CoreText
import SwiftUI

/// TECHMINES colours and type. The same tokens as the brand kit's theme/tokens.json.
enum Ink {
    static let black = Color(red: 0, green: 0, blue: 0)
    static let floor = Color(white: 0.031)
    static let panel = Color(white: 0.055)
    static let raised = Color(white: 0.09)
    static let line = Color(white: 0.18)
    static let stroke = Color(white: 0.30)
    static let white = Color.white
    static let body = Color(white: 0.886)
    static let dim = Color(white: 0.663)
    static let red = Color(red: 1, green: 0.149, blue: 0.149)
    /// Red lettering. On black the brand's own red can be read, which it can't on white.
    static let alarm = red
    static let deep = Color(red: 0.961, green: 0.078, blue: 0.122)
    static let good = Color(red: 0.224, green: 1, blue: 0.078)

    static let cgRed = CGColor(srgbRed: 1, green: 0.149, blue: 0.149, alpha: 1)
}

enum Face {
    static func register() {
        guard let folder = Bundle.lintel.url(forResource: "Fonts", withExtension: nil),
              let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return }
        for f in files where f.pathExtension == "ttf" { CTFontManagerRegisterFontsForURL(f as CFURL, .process, nil) }
    }
}

extension Bundle {
    /// The resource bundle, both when run from the build folder and from inside Lintel.app.
    static let lintel: Bundle = {
        let name = "Lintel_LintelApp.bundle"
        for base in [Bundle.main.resourceURL, Bundle.main.bundleURL, Bundle.main.executableURL?.deletingLastPathComponent()] {
            if let base, let b = Bundle(url: base.appendingPathComponent(name)) {
                // SwiftPM copies the folder whole, so the files sit in Resources inside it.
                if let inner = Bundle(url: b.bundleURL.appendingPathComponent("Resources")) { return inner }
                if let inner = b.resourceURL.flatMap({ Bundle(url: $0.appendingPathComponent("Resources")) }) { return inner }
                return b
            }
        }
        return .main
    }()
}

extension Font {
    static func display(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        .custom(weight == .bold ? "ChakraPetch-Bold" : weight == .semibold ? "ChakraPetch-SemiBold" : "ChakraPetch-Medium", fixedSize: size)
    }
    static func text(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .custom(weight == .semibold ? "IBMPlexSans-SemiBold" : weight == .medium ? "IBMPlexSans-Medium" : "IBMPlexSans-Regular", fixedSize: size)
    }
    static func figure(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .custom(weight == .bold ? "JetBrainsMono-Bold" : weight == .medium ? "JetBrainsMono-Medium" : "JetBrainsMono-Regular", fixedSize: size)
    }
}

/// Views that are shared with the iPhone name a text style, so that their letters can grow there. A Mac shows them at one size.
extension Font {
    static func display(_ size: CGFloat, _ style: TextStyle) -> Font { display(size * 0.86) }
    static func text(_ size: CGFloat, _ weight: Font.Weight, _ style: TextStyle) -> Font { text(size * 0.86, weight) }
    static func figure(_ size: CGFloat, _ weight: Font.Weight, _ style: TextStyle) -> Font { figure(size * 0.86, weight) }
}

/// A Mac has no taps to give.
enum Touch { static func pick() {}; static func done() {} }

/// A rectangle with two corners cut at 45°, the TECHMINES chamfer.
struct Chamfer: InsettableShape {
    var cut: CGFloat = 8
    var inset: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: inset, dy: inset), c = min(cut, r.width / 2, r.height / 2)
        var p = Path()
        p.move(to: CGPoint(x: r.minX + c, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - c))
        p.addLine(to: CGPoint(x: r.maxX - c, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + c))
        p.closeSubpath()
        return p
    }

    func inset(by amount: CGFloat) -> Chamfer { Chamfer(cut: cut, inset: inset + amount) }
}

struct SolidButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @State private var over = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.display(14, .semibold))
            .foregroundStyle(.black)
            .padding(.horizontal, 18).padding(.vertical, 9)
            .background(Chamfer(cut: 7).fill(over ? Color.white : Ink.red))
            .offset(x: over && !configuration.isPressed ? -1 : 0, y: over && !configuration.isPressed ? -1 : 0)
            .background(Chamfer(cut: 7).fill(Ink.red.opacity(over ? 0.8 : 0)).offset(x: 2, y: 2))
            .opacity(enabled ? 1 : 0.35)
            .onHover { over = $0 }
            .animation(.easeOut(duration: 0.12), value: over)
            .contentShape(Rectangle())
    }
}

struct LineButton: ButtonStyle {
    var active = false
    var tint: Color = Ink.white
    var size: CGFloat = 13
    @Environment(\.isEnabled) private var enabled
    @State private var over = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.text(size, .medium))
            .foregroundStyle(active ? .black : over ? tint : Ink.body)
            .padding(.horizontal, size * 0.92).padding(.vertical, size * 0.46)
            .background(Chamfer(cut: 6).fill(active ? tint : configuration.isPressed ? Ink.line : over ? Ink.raised : Ink.panel))
            .overlay(Chamfer(cut: 6).strokeBorder(active ? tint : over ? Ink.stroke : Ink.line))
            .opacity(enabled ? 1 : 0.35)
            .onHover { over = $0 }
            .contentShape(Rectangle())
    }
}

/// A square icon button with a tooltip and a spoken name.
struct ToolButton: View {
    var icon: String
    var help: String
    var active = false
    var action: () -> Void
    @State private var over = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(active ? .black : over ? Ink.white : Ink.body)
                .frame(width: 32, height: 30)
                .background(active ? Ink.red : over ? Ink.line : .clear)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { over = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

struct Rule: View {
    var vertical = false
    var body: some View { Rectangle().fill(Ink.line).frame(width: vertical ? 1 : nil, height: vertical ? nil : 1) }
}

struct SectionTitle: View {
    var text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.display(15, .semibold)).foregroundStyle(Ink.white).accessibilityAddTraits(.isHeader) }
}

/// A door mark as drawn on plans: a flat hexagon.
struct TagChip: View {
    var text: String
    var filled = false
    var size: CGFloat = 12

    var body: some View {
        Text(text).font(.figure(size, .bold)).foregroundStyle(filled ? .black : Ink.white)
            .padding(.horizontal, size * 0.85).padding(.vertical, size * 0.22)
            .background(Hexagon().fill(filled ? Ink.red : Ink.raised))
            .overlay(Hexagon().strokeBorder(filled ? Ink.red : Ink.stroke))
            .fixedSize()
    }

    struct Hexagon: InsettableShape {
        var inset: CGFloat = 0
        func path(in rect: CGRect) -> Path {
            let r = rect.insetBy(dx: inset, dy: inset), c = r.height / 2.6
            return Path { p in
                p.addLines([CGPoint(x: r.minX + c, y: r.minY), CGPoint(x: r.maxX - c, y: r.minY), CGPoint(x: r.maxX, y: r.midY),
                            CGPoint(x: r.maxX - c, y: r.maxY), CGPoint(x: r.minX + c, y: r.maxY), CGPoint(x: r.minX, y: r.midY)])
                p.closeSubpath()
            }
        }
        func inset(by amount: CGFloat) -> Hexagon { Hexagon(inset: inset + amount) }
    }
}
