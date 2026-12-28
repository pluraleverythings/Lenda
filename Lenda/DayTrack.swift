import Foundation

/// Turns scroll distance into a position in days and back. 3.5 is halfway through handing
/// the top from day 3 to day 4. Every day is the same distance, and those taller than the
/// screen add what doesn't fit, so that part can be read at the speed of a finger.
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
        let extra = tall.reduce(0) { $0 + ($1.key < day ? $1.value - viewport : 0) }
        let start = CGFloat(day - range.lowerBound) * Self.step + extra
        let part = CGFloat(position - Double(day))
        guard let height = tall[day] else { return start + part * Self.step }
        // Read to its end first, then handed over like any other day.
        let read = min(part * height, height - viewport)
        return start + read + (part * height - read) / viewport * Self.step
    }

    func position(at offset: CGFloat) -> Double {
        var extra: CGFloat = 0
        for (day, height) in tall.sorted(by: { $0.key < $1.key }) {
            let start = CGFloat(day - range.lowerBound) * Self.step + extra
            if offset < start { break }
            let overflow = height - viewport
            if offset < start + overflow + Self.step {
                let read = min(offset - start, overflow)
                return Double(day) + Double((read + (offset - start - read) / Self.step * viewport) / height)
            }
            extra += overflow
        }
        return clamp(Double(range.lowerBound) + Double((offset - extra) / Self.step))
    }

    /// Where to stop: with a whole day on top, or anywhere inside a tall one until its end
    /// is on screen. A swipe from inside a tall day stops there first, unless hardly any of
    /// the day was left to read.
    func rest(near position: Double, from start: Double? = nil) -> Double {
        if let start, let end = end(of: Int(start.rounded(.down))), position > end,
           offset(for: end) - offset(for: start) > Self.step { return end }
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

    var days: ClosedRange<Double> { Double(range.lowerBound)...Double(range.upperBound) }

    func clamp(_ position: Double) -> Double {
        min(days.upperBound, max(days.lowerBound, position))
    }

    /// The position at which the bottom of a tall day reaches the bottom of the screen.
    private func end(of day: Int) -> Double? {
        tall[day].map { Double(day) + Double(1 - viewport / $0) }
    }
}
