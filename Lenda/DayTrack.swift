import Foundation

/// Turns scroll distance into a position in days and back. 3.5 is halfway through handing
/// the top from day 3 to day 4. Every day is the same distance, except those taller than
/// the screen: they take their full height, so they can be read at the speed of a finger.
struct DayTrack: Equatable {
    /// Points of finger travel for a day that fits the screen.
    static let step: CGFloat = 130

    let range: ClosedRange<Int>
    var viewport: CGFloat = 0 {
        didSet { tall = tall.filter { $0.value > viewport } }
    }
    /// Heights of the days known to be taller than the screen.
    private(set) var tall: [Int: CGFloat] = [:]

    init(range: ClosedRange<Int>) { self.range = range }

    mutating func measured(_ day: Int, height: CGFloat) {
        tall[day] = height > viewport && viewport > 0 ? height : nil
    }

    var length: CGFloat { offset(for: Double(range.upperBound)) }

    func offset(for position: Double) -> CGFloat {
        let day = Int(position.rounded(.down))
        let extra = tall.reduce(0) { $0 + ($1.key < day ? $1.value - Self.step : 0) }
        return CGFloat(day - range.lowerBound) * Self.step + extra
            + CGFloat(position - Double(day)) * (tall[day] ?? Self.step)
    }

    func position(at offset: CGFloat) -> Double {
        var extra: CGFloat = 0
        for (day, height) in tall.sorted(by: { $0.key < $1.key }) {
            let start = CGFloat(day - range.lowerBound) * Self.step + extra
            if offset < start { break }
            if offset < start + height { return Double(day) + Double((offset - start) / height) }
            extra += height - Self.step
        }
        return clamp(Double(range.lowerBound) + Double((offset - extra) / Self.step))
    }

    /// Where to stop: with a whole day on top, or anywhere inside a tall one until its end
    /// is on screen.
    func rest(near position: Double) -> Double {
        let day = Int(position.rounded(.down))
        guard let end = end(of: day) else { return clamp(position.rounded()) }
        if position <= end { return position }
        return position - end < Double(day + 1) - position ? end : Double(day + 1)
    }

    /// The day being looked at.
    func topDay(at position: Double) -> Int {
        let day = Int(position.rounded(.down))
        guard let end = end(of: day) else { return Int(position.rounded()) }
        return position <= end + 0.001 ? day : Int(rest(near: position).rounded(.down))
    }

    /// One step on or back: a day, or most of a screen inside a tall one.
    func step(_ direction: Int, from position: Double) -> Double {
        let day = topDay(at: position)
        if let height = tall[day], let end = end(of: day) {
            let target = position + Double(direction) * Double(viewport * 0.8 / height)
            if direction > 0, position < end - 0.001 { return min(end, target) }
            if direction < 0, position > Double(day) + 0.001 { return max(Double(day), target) }
        }
        return clamp(Double(day + direction))
    }

    func clamp(_ position: Double) -> Double {
        min(Double(range.upperBound), max(Double(range.lowerBound), position))
    }

    /// The position at which the bottom of a tall day reaches the bottom of the screen.
    private func end(of day: Int) -> Double? {
        tall[day].map { Double(day) + Double(1 - viewport / $0) }
    }
}
