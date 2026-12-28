import Foundation

/// A wheel left to run: it slows down like one with a little friction, and drops into a day.
struct Coast: Equatable {
    // To be set by hand, on a phone.
    /// Seconds it takes to lose most of its speed.
    static let friction = 0.32
    /// Days a second. Below this a finger has let go rather than thrown.
    static let slowest = 12.0
    /// Days one throw can cover.
    static let farthest = 90.0

    /// The day it ends on.
    let target: Double
    private let start: Double
    private let speed: Double
    /// Seconds after which it drops into the day, and how fast it does.
    private let run: Double
    private let drop: Double

    /// Thrown at a speed in days a second. With large days it takes far fewer of them to be a
    /// throw, and it runs for longer.
    init(from start: Double, speed: Double, in range: ClosedRange<Double>, isLarge: Bool = false) {
        let reach = min(Self.farthest, max(-Self.farthest, speed * Self.friction * (isLarge ? 2 : 1)))
        let aim = min(range.upperBound, max(range.lowerBound, (start + reach).rounded()))
        guard abs(speed) >= Self.slowest / (isLarge ? 4 : 1), (aim - start) * speed > 0, abs(aim - start) > 0.5 else {
            self.init(from: start, to: min(range.upperBound, max(range.lowerBound, start.rounded())), taking: 0.2)
            return
        }
        // Until half a day short of it. The way still to go shrinks by the same share every moment.
        self.init(from: start, to: aim, speed: speed, run: (aim - start) / speed * log(abs(aim - start) / 0.5), drop: 0.2)
    }

    /// Brought to a day.
    init(from start: Double, to target: Double, taking seconds: Double) {
        self.init(from: start, to: target, speed: 0, run: 0, drop: seconds)
    }

    private init(from start: Double, to target: Double, speed: Double, run: Double, drop: Double) {
        (self.start, self.target, self.speed, self.run, self.drop) = (start, target, speed, run, drop)
    }

    /// Nil once it is at rest.
    func position(after time: Double) -> Double? {
        let way = start - target
        if time < run { return target + way * exp(-time * speed / -way) }
        // From here on a spring that doesn't swing, taking over at the speed there is.
        let pace = 2 * .pi / drop, t = time - run
        let left = run > 0 ? (way < 0 ? -0.5 : 0.5) : way
        let falling = run > 0 ? left * speed / way : 0
        let rest = (left + (pace * left + falling) * t) * exp(-pace * t)
        return abs(rest) < 0.03 ? nil : target + rest
    }
}
