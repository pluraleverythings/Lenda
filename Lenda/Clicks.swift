import UIKit

/// What the year knob passes, each with a click of its own, so that the hand knows where in
/// the year it is.
enum Notch: Int, Comparable {
    case day, week, month, year, today

    static func < (a: Notch, b: Notch) -> Bool { a.rawValue < b.rawValue }

    /// The most important one on the way from one day to another. Days further apart than two
    /// weeks were not turned past but jumped to, and only the last one counts.
    static func passed(from old: Int, to new: Int, of kind: (Int) -> Notch) -> Notch? {
        guard old != new else { return nil }
        let isJump = abs(new - old) > 14
        return stride(from: isJump ? new : old + (new - old).signum(), through: new, by: (new - old).signum()).map(kind).max()
    }
}

/// Plays them. Turned faster, days run together and only weeks are felt, then only months.
@MainActor
final class Clicks {
    /// Closer than this, two of a kind are one buzz.
    private static let gap = 0.045

    private let light = UIImpactFeedbackGenerator(style: .light)
    private let medium = UIImpactFeedbackGenerator(style: .medium)
    private let heavy = UIImpactFeedbackGenerator(style: .heavy)
    private let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private var last: [Notch: TimeInterval] = [:]

    func prepare() { [light, medium, heavy, rigid].forEach { $0.prepare() } }

    /// `isChoice` when the finger is picking one day, which makes each a firm one.
    func play(_ notch: Notch, isChoice: Bool) {
        guard isHeard(notch, at: CACurrentMediaTime()) else { return }
        switch notch {
        case .today: rigid.impactOccurred(intensity: 1)
        case .year: heavy.impactOccurred(intensity: 1)
        case .month: medium.impactOccurred(intensity: 0.8)
        case _ where isChoice: rigid.impactOccurred(intensity: 0.8)
        case .week: light.impactOccurred(intensity: 0.9)
        case .day: light.impactOccurred(intensity: 0.45)
        }
    }

    /// Passing one counts, heard or not, or a steady buzz would still let every other one through.
    func isHeard(_ notch: Notch, at time: TimeInterval) -> Bool {
        defer { last[notch] = time }
        return notch == .today || time - (last[notch] ?? -1) >= Self.gap
    }
}
