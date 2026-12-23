import LintelCore
import SwiftUI
import UIKit

/// TECHMINES colours for light and dark. Black, white and greys, with one red.
///
/// Lettering keeps a contrast of at least 4.5 to 1 against what it stands on. The brand's red is too light for small letters on
/// white, so `redText` is a deeper one there.
enum Ink {
    private static func pair(_ light: UInt32, _ dark: UInt32) -> Color {
        func c(_ h: UInt32) -> UIColor { UIColor(red: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: 1) }
        return Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? c(dark) : c(light) })
    }
    static let floor = pair(0xF1F1F1, 0x000000)
    static let panel = pair(0xFFFFFF, 0x141414)
    static let raised = pair(0xE7E7E7, 0x232323)
    static let line = pair(0xD6D6D6, 0x303030)
    static let stroke = pair(0x767676, 0x757575)
    /// The strongest lettering: black on white, white on black.
    static let white = pair(0x0A0A0A, 0xFFFFFF)
    static let body = pair(0x262626, 0xE2E2E2)
    static let dim = pair(0x575757, 0xABABAB)
    static let red = Color(red: 1, green: 0.149, blue: 0.149)
    static let redText = pair(0xC40D16, 0xFF5A5A)
    /// The same under the name that views shared with the Mac use.
    static let alarm = redText
    static let good = pair(0x12780A, 0x39FF14)
}

extension Font {
    /// These grow with the text size chosen in Settings.
    static func display(_ size: CGFloat, _ style: TextStyle = .title2) -> Font { .custom("ChakraPetch-Bold", size: size, relativeTo: style) }
    static func text(_ size: CGFloat = 16, _ weight: Weight = .regular, _ style: TextStyle = .body) -> Font {
        .custom(weight == .semibold || weight == .bold ? "IBMPlexSans-SemiBold" : weight == .medium ? "IBMPlexSans-Medium" : "IBMPlexSans-Regular", size: size, relativeTo: style)
    }
    static func figure(_ size: CGFloat = 16, _ weight: Weight = .medium, _ style: TextStyle = .body) -> Font {
        .custom(weight == .bold ? "JetBrainsMono-Bold" : weight == .regular ? "JetBrainsMono-Regular" : "JetBrainsMono-Medium", size: size, relativeTo: style)
    }
}

/// A rectangle with two corners cut at 45 degrees.
struct Chamfer: InsettableShape {
    var cut: CGFloat = 10
    var inset: CGFloat = 0
    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: inset, dy: inset), c = min(cut, r.width / 2, r.height / 2)
        return Path { p in
            p.addLines([CGPoint(x: r.minX + c, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY - c), CGPoint(x: r.maxX - c, y: r.maxY), CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.minX, y: r.minY + c)])
            p.closeSubpath()
        }
    }
    func inset(by amount: CGFloat) -> Chamfer { Chamfer(cut: cut, inset: inset + amount) }
}

/// The one thing to do next on a screen.
struct SolidButton: ButtonStyle {
    var wide = true
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.text(17, .semibold)).foregroundStyle(.black)
            .padding(.horizontal, 18).frame(maxWidth: wide ? .infinity : nil, minHeight: 50)
            .background(Chamfer().fill(Ink.red)).opacity(!enabled ? 0.4 : configuration.isPressed ? 0.75 : 1).contentShape(Rectangle())
    }
}

struct LineButton: ButtonStyle {
    var active = false
    var wide = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.text(16, .medium)).foregroundStyle(active ? Color.black : Ink.white)
            .padding(.horizontal, 14).padding(.vertical, 8).frame(maxWidth: wide ? .infinity : nil, minHeight: 44)
            .background(Chamfer(cut: 8).fill(active ? Ink.red : configuration.isPressed ? Ink.line : Ink.raised))
            .overlay(Chamfer(cut: 8).strokeBorder(active ? Ink.red : Ink.stroke.opacity(0.6)))
            .opacity(enabled ? 1 : 0.4).contentShape(Rectangle())
    }
}

/// A door mark as drawn on plans.
struct TagChip: View {
    var text: String
    var filled = false
    var body: some View {
        Text(text).font(.figure(15, .bold)).foregroundStyle(filled ? Color.black : Ink.white).lineLimit(1)
            .padding(.horizontal, 12).padding(.vertical, 4)
            .background(Chamfer(cut: 6).fill(filled ? Ink.red : Ink.raised)).overlay(Chamfer(cut: 6).strokeBorder(filled ? Ink.red : Ink.stroke)).fixedSize()
    }
}

/// "Ready", or how much a draft still needs. The words say it, and the colour only repeats them.
struct StatusMark: View {
    var isFinal: Bool
    var text: String
    var body: some View {
        Label { Text(text).font(.text(14, .medium, .footnote)) } icon: { Image(systemName: isFinal ? "checkmark.square.fill" : "exclamationmark.square.fill").foregroundStyle(isFinal ? Ink.good : Ink.redText) }
            .foregroundStyle(Ink.white).accessibilityElement(children: .combine)
    }
}

/// Lays things out in a row and carries on below when the row is full.
struct Flow: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let r = place(subviews, proposal.width ?? .infinity)
        return CGSize(width: proposal.width.map { min($0, r.width) } ?? r.width, height: r.height)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (s, p) in zip(subviews, place(subviews, b.width).at) { s.place(at: CGPoint(x: b.minX + p.x, y: b.minY + p.y), proposal: ProposedViewSize(width: b.width, height: nil)) }
    }
    private func place(_ all: Subviews, _ width: CGFloat) -> (at: [CGPoint], width: CGFloat, height: CGFloat) {
        var out: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, wide: CGFloat = 0
        for s in all {
            let z = s.sizeThatFits(ProposedViewSize(width: width.isFinite ? width : nil, height: nil))
            if x > 0, x + z.width > width { x = 0; y += row + spacing; row = 0 }
            out.append(CGPoint(x: x, y: y)); x += z.width + spacing; row = max(row, z.height); wide = max(wide, x - spacing)
        }
        return (out, wide, y + row)
    }
}

/// Small taps in the hand, for things that are easy to miss by eye.
@MainActor enum Touch {
    static func pick() { if Switches.shared.isOn(.haptics) { UISelectionFeedbackGenerator().selectionChanged() } }
    static func done() { if Switches.shared.isOn(.haptics) { UINotificationFeedbackGenerator().notificationOccurred(.success) } }
    static func wrong() { if Switches.shared.isOn(.haptics) { UINotificationFeedbackGenerator().notificationOccurred(.warning) } }
    static func snap() { if Switches.shared.isOn(.haptics) { UIImpactFeedbackGenerator(style: .light).impactOccurred() } }
}

/// Parts of the app that can be turned off by themselves, in Settings.
enum Feature: String, CaseIterable, Identifiable {
    case camera, straighten, magnifier, haptics, compare, suppliers, printing, reopen
    var id: String { rawValue }
    var title: String {
        switch self {
        case .camera: "Camera scanning"
        case .straighten: "Straightening photos by hand"
        case .magnifier: "Magnifier while measuring"
        case .haptics: "Taps in the hand"
        case .compare: "Comparing two issues"
        case .suppliers: "Supplier profiles"
        case .printing: "Printing"
        case .reopen: "Open the last plan again"
        }
    }
}

@MainActor @Observable final class Switches {
    static let shared = Switches()
    private var off: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "features off") ?? [])
    func isOn(_ f: Feature) -> Bool { !off.contains(f.rawValue) }
    func set(_ f: Feature, _ on: Bool) { if on { off.remove(f.rawValue) } else { off.insert(f.rawValue) }; UserDefaults.standard.set(off.sorted(), forKey: "features off") }
}

enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var title: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
    var scheme: ColorScheme? { self == .system ? nil : self == .light ? .light : .dark }
}

extension Bundle {
    /// The Mac app keeps fonts and samples in a bundle of their own. Here they are in the app itself.
    static let lintel = Bundle.main
}

/// A name and a value on one line, or on two when the lettering is large.
struct Fact: View {
    var name: String, value: String
    var strong = false
    var warn = false
    init(_ name: String, _ value: String, strong: Bool = false, warn: Bool = false) { self.name = name; self.value = value; self.strong = strong; self.warn = warn }
    var body: some View {
        let _ = Stack.note()
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) { label; Spacer(minLength: 12); figure }
            VStack(alignment: .leading, spacing: 2) { label; figure }
        }
        .accessibilityElement(children: .combine)
    }
    private var label: some View { Text(name).font(strong ? .text(18, .semibold) : .text()).foregroundStyle(strong ? Ink.white : Ink.dim) }
    private var figure: some View { Text(value).font(.figure(strong ? 20 : 16, strong ? .bold : .medium)).foregroundStyle(warn ? Ink.redText : Ink.white) }
}

/// How deep the main thread's stack has been. A phone gives it one megabyte, and a page described in one piece can use that up.
@MainActor enum Stack {
    private(set) static var deepest = 0
    static func reset() { deepest = 0 }
    static func note() {
        #if DEBUG
        var here = 0
        withUnsafePointer(to: &here) { p in deepest = max(deepest, Int(bitPattern: pthread_get_stackaddr_np(pthread_self())) - Int(bitPattern: p)) }
        #endif
    }
}

/// A whole number with a button on either side. Spoken as one control that can be swiped up and down.
struct Count: View {
    var words: String
    @Binding var value: Int
    var range: ClosedRange<Int>
    var body: some View {
        HStack(spacing: 10) {
            Text(words).foregroundStyle(Ink.white).frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 0) { step("minus", -1); Rectangle().fill(Ink.stroke.opacity(0.6)).frame(width: 1, height: 24); step("plus", 1) }.background(Ink.raised).overlay(Rectangle().strokeBorder(Ink.stroke.opacity(0.6)))
        }
        .accessibilityElement().accessibilityLabel(words).accessibilityAdjustableAction { move($0 == .increment ? 1 : -1) }
    }
    private func move(_ by: Int) { let v = value + by; if range.contains(v) { value = v; Touch.pick() } }
    private func step(_ icon: String, _ by: Int) -> some View {
        Button { move(by) } label: { Image(systemName: icon).frame(width: 48, height: 44).contentShape(Rectangle()) }.buttonStyle(.borderless).foregroundStyle(Ink.white).disabled(!range.contains(value + by))
    }
}
