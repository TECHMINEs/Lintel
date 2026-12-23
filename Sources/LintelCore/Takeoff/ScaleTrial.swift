import Foundation

/// What a scale would do to the doors on a sheet, worked out before it is set.
///
/// One mistyped length makes every door on the sheet wrong by the same amount, and nothing about the sheet looks odd afterwards.
public struct ScaleTrial: Hashable, Sendable {
    /// The narrowest and widest hinged door there would be, or nil when none have been found yet.
    public var doors: ClosedRange<Double>?
    /// Why the length that was typed is probably not right, in plain words.
    public var doubts: [String] = []

    /// `length` is what was measured, in units of the drawing, and `millimetres` what it is said to be.
    public init?(_ plan: Plan, length: Double, millimetres: Double) {
        guard length > 0, millimetres > 0 else { return nil }
        let k = millimetres / length
        let leaves = plan.openings.filter { $0.review != .rejected && $0.door.swings && !$0.addedByHand }.flatMap { o in o.door.leaves.map { ($0.width * k, o.door.kind == .single) } }
        let singles = leaves.filter(\.1).map(\.0).sorted(), usual = singles.isEmpty ? nil : singles[singles.count / 2]
        if let a = singles.first, let b = singles.last { doors = a...b }
        if let usual, !(560.0...1250.0).contains(usual) { doubts.append("Most doors would be about \(Int((usual / 10).rounded()) * 10) mm wide, which doors hardly ever are.") }
        if let o = plan.scaleEvidence?.options.first, o.sightings.count >= 2, abs(log(o.millimetresPerUnit / k)) > 0.015 {
            let by = length * o.millimetresPerUnit
            doubts.append("\(o.sightings.count) sizes written on this sheet say otherwise. By them, what you measured is \(Int(by.rounded())) mm.")
        }
    }
}
