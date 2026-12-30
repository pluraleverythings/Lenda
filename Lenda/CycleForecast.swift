import Foundation

/// When the next periods are likely, worked out from the days that were logged. Days are numbers, as
/// `DayNumber` makes them. An estimate: it knows of nothing but those days.
///
/// It weighs every usual length of a cycle, and every measure of how much that varies, by how well it
/// explains the gaps so far, starting from the assumptions below. What is still unsure shows as
/// spread, which is wide after one period, narrows with more, and widens further ahead.
struct CycleForecast: Equatable {
    /// What is assumed before anything is known. Each period logged counts against it.
    enum Assumed {
        /// Days from one period to the next, and how far off that may be for someone.
        static let cycle = 28.0, cycleSpread = 3.5
        /// For some it is much longer, or they would be taken to miss every other period.
        static let unusual = 0.1, unusualCycle = 35.0, unusualSpread = 15.0
        /// How much cycles of one person vary, and by what factor that may be off.
        static let variation = 3.0, variationFactor = 1.6
        /// Days a period takes, how much they vary, and how many periods that assumption is worth.
        static let length = 5.0, lengthSpread = 1.2, lengthWeight = 2.0
        /// How often a period isn't logged, and how many days late it can still be: until then it is
        /// rather the period that is late.
        static let missed = 0.1, grace = 10
        /// How often a cycle is off by far more than usual, and by how much then.
        static let upset = 0.05, upsetSpread = 7.0
        /// A gap may be anything at all once in a while, so that no single one decides.
        static let oddity = 0.001
    }

    /// Logged days this far apart are still one period.
    static let joins = 2
    /// Bleeding sooner than this after a period began doesn't begin another.
    static let shortestCycle = 15
    /// So long after the last period nothing can be said any more.
    static let expiry = 90
    static let periodsAhead = 3
    /// Enough to be shown on its day, and to be kept at all.
    static let listed = 0.25, kept = 0.05

    struct Period: Equatable {
        /// By day, how likely it is that this period is on.
        fileprivate(set) var days: [Int: Double]
        /// The days it starts on, eight times out of ten.
        let start: ClosedRange<Int>
        /// Those to write on the calendar.
        let listed: Set<Int>
    }

    /// Soonest first. The one that is on isn't among them.
    let periods: [Period]
    /// What is still to come of the one that is on.
    let rest: [Int: Double]
    /// How long a period is expected to take.
    let length: Int
    /// The last one is so late that it rather came and wasn't logged. Whoever is told when the next is due has to know.
    let assumesMissed: Bool

    func likelihood(on day: Int) -> Double { min(1, periods.reduce(rest[day] ?? 0) { $0 + ($1.days[day] ?? 0) }) }

    /// Nil when there is nothing to go by.
    init?(logged: Set<Int>, today: Int) {
        let runs = Self.runs(in: logged.filter { $0 <= today })
        guard let latest = runs.last, today - latest.upperBound <= Self.expiry else { return nil }
        // Spotting between two periods belongs to the first.
        let begun = runs.reduce(into: [ClosedRange<Int>]()) { begun, run in
            if begun.last.map({ run.lowerBound - $0.lowerBound >= Self.shortestCycle }) ?? true { begun.append(run) }
        }
        let starts = begun.map(\.lowerBound)

        // One that is on says nothing yet about how long they take. Neither does a single day: that is
        // someone who only notes the start.
        let isOn = begun.last == latest && today - latest.upperBound <= 1
        let lengths = (isOn ? begun.dropLast() : begun[...]).map { Double($0.count) }.filter { $0 > 1 }.suffix(12)
        let mean = (Assumed.length * Assumed.lengthWeight + lengths.reduce(0, +)) / (Assumed.lengthWeight + Double(lengths.count))
        length = max(1, Int(mean.rounded()))
        /// How likely a period gets to its nth day.
        func lasts(_ n: Int) -> Double { n <= 1 ? 1 : 1 - Self.normal(below: (Double(n) - 0.5 - mean) / Assumed.lengthSpread) }

        var rest: [Int: Double] = [:]
        if isOn {
            let done = lasts(latest.count)
            for day in latest.upperBound + 1...latest.upperBound + 14 where day >= today {
                let chance = lasts(day - latest.lowerBound + 1) / max(done, 1e-9)
                if chance >= Self.kept { rest[day] = min(1, chance) }
            }
        }
        self.rest = rest

        let gaps = zip(starts, starts.dropFirst()).map { $1 - $0 }.suffix(12)
        let last = starts[starts.count - 1]
        let (coming, missed) = Self.starts(after: Array(gaps), notBefore: today - last)
        assumesMissed = missed > 0.5
        periods = coming.map { chances in
            var days = [Double](repeating: 0, count: chances.count + 14)
            for (start, chance) in chances.enumerated() where chance > 1e-6 {
                for n in 1...14 { days[start + n - 1] += chance * lasts(n) }
            }
            var likely = Set(days.indices.filter { days[$0] >= Self.listed })
            if chances == coming.first, likely.isEmpty {
                // The next one is always written down, however unsure.
                let width = max(1, Int(mean.rounded()))
                let best = (0...days.count - width).max { days[$0..<$0 + width].reduce(0, +) < days[$1..<$1 + width].reduce(0, +) } ?? 0
                likely = Set(best..<best + width)
            }
            var sum = 0.0
            let sums = chances.map { sum += $0; return sum }
            let from = sums.firstIndex { $0 >= 0.1 } ?? 0, to = sums.firstIndex { $0 >= 0.9 } ?? from
            return Period(days: Dictionary(uniqueKeysWithValues: days.enumerated().filter { $1 >= Self.kept || likely.contains($0) }.map { ($0 + last, $1) }),
                          start: from + last...to + last, listed: Set(likely.map { $0 + last }))
        }
    }

    /// Days that belong together.
    static func runs(in days: Set<Int>, joining gap: Int = joins) -> [ClosedRange<Int>] {
        days.sorted().reduce(into: []) { runs, day in
            if let run = runs.last, day - run.upperBound <= gap { runs[runs.count - 1] = run.lowerBound...day } else { runs.append(day...day) }
        }
    }

    // MARK: - Weighing

    /// For each of the next periods, how likely it is to start so many days after the last one did.
    /// The days that went by without one count too. And how likely it is that one of them wasn't logged.
    private static func starts(after gaps: [Int], notBefore wait: Int) -> (coming: [[Double]], missed: Double) {
        struct Belief { let mean, spread, weight: Double }
        func normal(_ x: Double, _ mean: Double, _ spread: Double) -> Double { exp(-pow((x - mean) / spread, 2) / 2) / spread }
        let beliefs = (18...expiry).flatMap { mean in
            [1, 1.5, 2, 3, 4, 5.5, 7.5].map { spread in
                let factor = log(spread / Assumed.variation) / log(Assumed.variationFactor)
                let usual = (1 - Assumed.unusual) * normal(Double(mean), Assumed.cycle, Assumed.cycleSpread)
                    + Assumed.unusual * normal(Double(mean), Assumed.unusualCycle, Assumed.unusualSpread)
                let prior = log(usual) - factor * factor / 2
                return Belief(mean: Double(mean), spread: spread, weight: gaps.reduce(prior) { $0 + log(likelihood(of: $1, Double(mean), spread)) })
            }
        }
        let best = beliefs.map(\.weight).max() ?? 0
        let size = max(0, wait) + 130 * periodsAhead
        var total = [[Double]](repeating: [Double](repeating: 0, count: size), count: periodsAhead)
        var missed = 0.0
        for belief in beliefs {
            let weight = exp(belief.weight - best)
            guard weight > 1e-4 else { continue }
            let cycle = cycle(belief.mean, belief.spread)
            // It started on a day that has gone by only if it was never logged. Then the next one is due.
            var next = [Double](repeating: 0, count: size), pending = next
            pending[0] = 1
            for skipped in 0..<8 {
                pending = follow(pending, by: cycle)
                if skipped > 0 { missed += weight * pending[wait...].reduce(0, +) }
                for day in wait..<size { next[day] += pending[day]; pending[day] = 0 }
                for day in 0..<wait { pending[day] *= wait - day >= Assumed.grace ? Assumed.missed : 0 }
                if pending.reduce(0, +) < 1e-6 { break }
            }
            for period in 0..<periodsAhead {
                if period > 0 { next = follow(next, by: cycle) }
                for day in 0..<size { total[period][day] += weight * next[day] }
            }
        }
        // Not to one before: what a belief leaves for the days to come is how well it explains the wait.
        let coming = total.map { chances in
            let sum = chances.reduce(0, +)
            return chances.map { sum > 0 ? $0 / sum : 0 }
        }
        let sum = total[0].reduce(0, +)
        return (coming, sum > 0 ? missed / sum : 0)
    }

    /// Of a gap between two logged periods, with up to three missed in between.
    private static func likelihood(of gap: Int, _ mean: Double, _ spread: Double) -> Double {
        (1...4).reduce(Assumed.oddity) { sum, cycles in
            let n = Double(cycles), deviation = spread * n.squareRoot(), off = (Double(gap) - n * mean) / deviation
            return sum + (1 - Assumed.missed) * pow(Assumed.missed, n - 1) * exp(-off * off / 2) / (deviation * (2 * .pi).squareRoot())
        }
    }

    /// How likely each length is, as far as it matters.
    private static func cycle(_ mean: Double, _ spread: Double) -> [(days: Int, chance: Double)] {
        let wide = spread + Assumed.upsetSpread
        func share(_ days: Int, _ spread: Double) -> Double { exp(-pow((Double(days) - mean) / spread, 2) / 2) / spread }
        let range = max(shortestCycle, Int(mean - 3 * wide))...Int((mean + 3 * wide).rounded(.up))
        let all = range.map { (days: $0, chance: (1 - Assumed.upset) * share($0, spread) + Assumed.upset * share($0, wide)) }
        let sum = all.reduce(0) { $0 + $1.chance }
        return all.map { ($0.days, $0.chance / sum) }
    }

    private static func follow(_ starts: [Double], by cycle: [(days: Int, chance: Double)]) -> [Double] {
        var next = [Double](repeating: 0, count: starts.count)
        for (start, chance) in starts.enumerated() where chance > 1e-9 {
            for step in cycle where start + step.days < next.count { next[start + step.days] += chance * step.chance }
        }
        return next
    }

    private static func normal(below x: Double) -> Double { erfc(-x / 2.0.squareRoot()) / 2 }
}

/// A day of the calendar as a number, the same wherever the phone is. The next day is one more.
enum DayNumber {
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private static func gregorian(like calendar: Calendar) -> Calendar {
        var gregorian = utc
        gregorian.timeZone = calendar.timeZone
        return gregorian
    }

    static func of(_ date: Date, in calendar: Calendar) -> Int {
        let day = gregorian(like: calendar).dateComponents([.year, .month, .day], from: date)
        return utc.date(from: day).map { Int(($0.timeIntervalSince1970 / 86_400).rounded(.down)) } ?? 0
    }

    /// When that day begins.
    static func date(_ number: Int, in calendar: Calendar) -> Date {
        let day = utc.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: Double(number) * 86_400))
        let gregorian = gregorian(like: calendar)
        return gregorian.date(from: day).map(gregorian.startOfDay) ?? .distantPast
    }

    /// As it is written to a file: 2026-12-31.
    static func text(_ number: Int) -> String {
        let day = utc.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: Double(number) * 86_400))
        return String(format: "%04d-%02d-%02d", locale: Locale(identifier: "en_US_POSIX"), day.year ?? 0, day.month ?? 0, day.day ?? 0)
    }

    /// Nil for anything but a day written like that.
    static func read(_ text: String) -> Int? {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false).compactMap { Int($0) }
        guard parts.count == 3, let date = utc.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else { return nil }
        let number = Int((date.timeIntervalSince1970 / 86_400).rounded(.down))
        return self.text(number) == text ? number : nil    // not the 31st of February
    }
}
