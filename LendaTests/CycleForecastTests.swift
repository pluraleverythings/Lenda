import XCTest
@testable import Lenda

/// Day 0 is the first day of the first period, unless said otherwise.
final class CycleForecastTests: XCTestCase {

    /// Five days from each start.
    private func logged(_ starts: [Int], length: Int = 5) -> Set<Int> { Set(starts.flatMap { $0..<$0 + length }) }
    private func forecast(_ starts: [Int], today: Int) throws -> CycleForecast { try XCTUnwrap(CycleForecast(logged: logged(starts), today: today)) }
    private func middle(_ period: CycleForecast.Period) -> Double { Double(period.start.lowerBound + period.start.upperBound) / 2 }

    func test_nothingLogged_saysNothing() {
        XCTAssertNil(CycleForecast(logged: [], today: 0))
    }

    func test_onePeriod_expectsTheNextAfter28Days_butIsUnsure() throws {
        let forecast = try forecast([0], today: 10)
        XCTAssertEqual(middle(forecast.periods[0]), 28, accuracy: 1)
        XCTAssertGreaterThanOrEqual(forecast.periods[0].start.count, 9)
        XCTAssertLessThan(forecast.likelihood(on: 30), 0.6)
        XCTAssertFalse(forecast.periods[0].listed.isEmpty)
    }

    func test_regularCycles_makeItSure_andGiveTheirOwnLength() throws {
        let forecast = try forecast([0, 31, 62, 93, 124, 155, 186], today: 200)
        XCTAssertEqual(middle(forecast.periods[0]), 217, accuracy: 1)
        XCTAssertLessThanOrEqual(forecast.periods[0].start.count, 6)
        XCTAssertGreaterThan(forecast.likelihood(on: 219), 0.75)
    }

    func test_aMissedMonth_isNotALongCycle() throws {
        let forecast = try forecast([0, 28, 56, 112, 140], today: 150)
        XCTAssertEqual(middle(forecast.periods[0]), 168, accuracy: 1.5)
    }

    func test_oneOddCycle_hardlyMovesIt() throws {
        let forecast = try forecast([0, 28, 56, 84, 125, 153, 181], today: 190)
        XCTAssertEqual(middle(forecast.periods[0]), 209, accuracy: 2)
    }

    func test_late_itIsNeverInThePast_andStillSoon() throws {
        for today in [28, 33, 40, 55, 80, 94] {
            let forecast = try forecast([0], today: today)
            XCTAssertTrue(forecast.periods.allSatisfy { $0.start.lowerBound >= today && $0.days.keys.allSatisfy { $0 >= today } }, "\(today)")
            XCTAssertLessThan(forecast.periods[0].start.lowerBound, today + 28)
        }
        XCTAssertNil(CycleForecast(logged: logged([0]), today: 95))
    }

    func test_longCycles_areNotTwoShortOnes() throws {
        for length in [40, 45, 50, 60, 80] {
            let forecast = try forecast((0..<5).map { $0 * length }, today: 4 * length + 10)
            XCTAssertEqual(middle(forecast.periods[0]), Double(5 * length), accuracy: 2, "\(length)")
        }
    }

    func test_aFewDaysLate_aRegularOneIsExpectedSoon_notNextMonth() throws {
        for late in [3, 5, 8] {
            let today = 12 * 28 + 28 + late, next = try forecast((0...12).map { $0 * 28 }, today: today).periods[0]
            XCTAssertLessThan(next.start.lowerBound, today + 3, "\(late)")
            XCTAssertLessThan(next.start.upperBound, today + 21, "\(late)")
        }
    }

    func test_veryLate_saysThatItAssumesOneWasMissed() throws {
        for (late, assumes) in [(3, false), (12, true)] {
            XCTAssertEqual(try forecast((0...12).map { $0 * 28 }, today: 13 * 28 + late).assumesMissed, assumes, "\(late)")
        }
    }

    func test_spotting_isNotExpectedToGoOn() throws {
        let forecast = try XCTUnwrap(CycleForecast(logged: logged([0, 28]).union([41]), today: 41))
        XCTAssertTrue(forecast.rest.isEmpty)
    }

    func test_furtherAhead_itIsLessSure() throws {
        for starts in [[0], [0, 28, 56, 84]] {
            let periods = try forecast(starts, today: starts.last! + 10).periods
            XCTAssertEqual(periods.count, 3)
            XCTAssertLessThan(periods[0].start.count, periods[1].start.count)
            XCTAssertLessThan(periods[1].start.count, periods[2].start.count)
            XCTAssertGreaterThan(periods[0].days.values.max()!, periods[2].days.values.max()!)
        }
    }

    func test_likelihoods_areLikelihoods() throws {
        for starts in [[0], [0, 20], [0, 45, 90], [0, 28, 200]] {
            let forecast = try forecast(starts, today: starts.last! + 3)
            for day in 0..<400 { XCTAssertTrue((0...1).contains(forecast.likelihood(on: day))) }
        }
    }

    func test_onePeriodThatIsOn_isExpectedToGoOn() throws {
        let forecast = try XCTUnwrap(CycleForecast(logged: [0], today: 0))
        XCTAssertEqual(forecast.length, 5)
        XCTAssertGreaterThan(forecast.likelihood(on: 2), 0.9)
        XCTAssertLessThan(forecast.likelihood(on: 7), 0.1)
        XCTAssertNil(forecast.rest[0])
    }

    func test_howLongTheyTake_isLearnt_butNotFromAStartAlone() throws {
        XCTAssertEqual(CycleForecast(logged: logged([0, 28, 56, 84], length: 3), today: 100)?.length, 4)
        XCTAssertEqual(CycleForecast(logged: logged([0, 28, 56, 84], length: 1), today: 100)?.length, 5)
    }

    func test_aBlankDay_staysInThePeriod_andSpottingStartsNoCycle() throws {
        XCTAssertEqual(CycleForecast.runs(in: [1, 2, 4, 5, 9]), [1...5, 9...9])
        let plain = try forecast([0, 28], today: 45)
        let spotted = try XCTUnwrap(CycleForecast(logged: logged([0, 28]).union([40]), today: 45))
        XCTAssertEqual(plain.periods[0].start, spotted.periods[0].start)
    }

    func test_daysAreTheSame_acrossClockChangesAndTimeZones() {
        for zone in ["Europe/Rome", "America/Sao_Paulo", "Pacific/Kiritimati", "Africa/Cairo"] {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: zone)!
            for number in 17_000..<21_000 {
                let date = DayNumber.date(number, in: calendar)
                XCTAssertEqual(DayNumber.of(date, in: calendar), number)
                XCTAssertEqual(calendar.startOfDay(for: date), date)
            }
        }
        var buddhist = Calendar(identifier: .buddhist)
        buddhist.timeZone = .gmt
        XCTAssertEqual(DayNumber.of(Date(timeIntervalSince1970: 0), in: buddhist), 0)
        XCTAssertEqual(DayNumber.text(DayNumber.read("2026-12-31")!), "2026-12-31")
        XCTAssertNil(DayNumber.read("2026-02-30"))
        XCTAssertNil(DayNumber.read("2026-2-3"))
    }
}
