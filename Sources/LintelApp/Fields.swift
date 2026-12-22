import LintelCore
import SwiftUI

/// A value that can be typed over. It is applied on Return or when the field loses focus.
///
/// Something that can't be right stays in the field, in red, with the reason under it, so that it can be corrected and not typed again.
struct Field: View {
    var name: String
    var value: String
    var prompt = ""
    var unit: String?
    var width: CGFloat = 150
    var numbers = true
    /// What is wrong with it, or nil.
    var fault: (String) -> String? = { _ in nil }
    var apply: (String) -> Void
    @State private var text = ""
    @State private var wrong: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .trailing, spacing: 3) {
            HStack(spacing: 8) {
                Text(name).foregroundStyle(Ink.dim).lineLimit(1)
                Spacer(minLength: 4)
                TextField("", text: $text, prompt: Text(prompt).foregroundStyle(Ink.stroke))
                    .textFieldStyle(.plain).multilineTextAlignment(numbers ? .trailing : .leading).font(numbers ? .figure(13, .medium) : .text(13)).foregroundStyle(Ink.white)
                    .padding(.horizontal, 8).frame(width: width, height: 26).background(Ink.black)
                    .overlay(Rectangle().strokeBorder(wrong != nil ? Ink.red : focused ? Ink.white : Ink.line))
                    .focused($focused).onSubmit { commit() }.onExitCommand { text = value; wrong = nil; focused = false }
                    .accessibilityLabel(unit.map { "\(name), \($0)" } ?? name).accessibilityHint(wrong ?? "")
                if let unit { Text(unit).font(.text(11)).foregroundStyle(Ink.dim).frame(width: 50, alignment: .leading) }
            }
            if let wrong { Text(wrong).font(.text(11)).foregroundStyle(Ink.red).fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.trailing) }
        }
        .padding(.vertical, 2)
        .onAppear { text = value }
        .onChange(of: value) { _, v in text = v; wrong = nil }
        .onChange(of: text) { _, _ in if wrong != nil { wrong = fault(text.trimmingCharacters(in: .whitespaces)) } }
        .onChange(of: focused) { _, f in if !f { commit() } }
    }

    private func commit() {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard t != value else { wrong = nil; return }
        wrong = fault(t)
        if wrong == nil { apply(t) }
    }
}

/// A number with a unit. Only something in range is taken.
struct NumberRow: View {
    var name: String
    var unit: String
    var range: ClosedRange<Double>
    @Binding var value: Double

    private static func show(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : String(v) }
    private func read(_ s: String) -> Double? { Double(s.replacingOccurrences(of: ",", with: "")).flatMap { $0.isFinite && range.contains($0) ? $0 : nil } }
    var body: some View {
        Field(name: name, value: Self.show(value), unit: unit, width: 72, fault: { read($0) == nil ? "Between \(Self.show(range.lowerBound)) and \(Self.show(range.upperBound))" : nil }) { if let v = read($0) { value = v } }
    }
}

/// An amount in rupees and paise. Empty means it hasn't been set, which is not the same as zero.
struct MoneyRow: View {
    var name: String
    var unit: String
    var prompt = "not set"
    @Binding var value: Money?

    var body: some View {
        Field(name: name, value: value.map { ($0.paise % 100 == 0 ? "\($0.paise / 100)" : String(format: "%d.%02d", $0.paise / 100, $0.paise % 100)) } ?? "", prompt: prompt, unit: unit, width: 88,
              fault: { $0.isEmpty || Money.parse($0) != nil ? nil : "An amount such as 420 or 420.50" }) { value = $0.isEmpty ? nil : Money.parse($0) }
    }
}

struct PercentRow: View {
    var name: String
    @Binding var value: Decimal
    private func read(_ s: String) -> Decimal? { s.range(of: #"^\d{1,3}(\.\d{1,2})?$"#, options: .regularExpression) == nil ? nil : Decimal(string: s, locale: Locale(identifier: "en_US_POSIX")).flatMap { $0 <= 100 ? $0 : nil } }
    var body: some View { Field(name: name, value: "\(value)", unit: "%", width: 72, fault: { read($0) == nil ? "Between 0 and 100" : nil }) { if let v = read($0) { value = v } } }
}

struct WordRow: View {
    var name: String
    var prompt: String
    @Binding var text: String
    var body: some View { Field(name: name, value: text, prompt: prompt, width: 172, numbers: false) { text = $0 } }
}

struct Line: View {
    var name: String
    var value: String
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name).foregroundStyle(Ink.dim)
            Spacer()
            Text(value).foregroundStyle(Ink.white).multilineTextAlignment(.trailing)
        }
        .frame(minHeight: 26).accessibilityElement(children: .combine)
    }
}

/// A box to tick, drawn square.
struct Tick: View {
    var text: String
    var on: Bool
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Rectangle().strokeBorder(on ? Ink.red : Ink.stroke, lineWidth: 1.5).frame(width: 14, height: 14).overlay { if on { Rectangle().fill(Ink.red).frame(width: 8, height: 8) } }
                Text(text).foregroundStyle(on ? Ink.white : Ink.dim)
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? [.isToggle, .isSelected] : .isToggle).accessibilityLabel(text)
    }
}
