import SwiftUI
import XCTest
@testable import Lenda

final class WeekTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Rome")!
        calendar.firstWeekday = 2
        return calendar
    }()

    /// Hours from Monday 28 December 2026, 00:00.
    private func at(_ day: Int, _ hour: Int) -> Date {
        let monday = calendar.date(from: DateComponents(year: 2026, month: 12, day: 28))!
        return calendar.date(byAdding: DateComponents(day: day, hour: hour), to: monday)!
    }

    private func event(_ title: String, _ start: Date, _ end: Date, allDay: Bool = false) -> SourceEvent {
        SourceEvent(id: title, title: title, start: start, end: end, isAllDay: allDay, location: nil,
                    calendarID: nil, calendarName: nil, cgColor: nil, isReadOnly: false)
    }

    private func week(_ events: [SourceEvent], weekend: Bool = true, now: Date? = nil) -> Week {
        let days = (0..<7).map { DayBucket(interval: DateInterval(start: at($0, 0), end: at($0 + 1, 0)), sources: events) }
        return Week(days: days, calendar: calendar, showsWeekend: weekend, now: now ?? at(-7, 12))
    }

    func testEveryDaySharesOneScale() {
        let week = week([event("Early", at(0, 6), at(0, 7)), event("Late", at(3, 21), at(3, 22))])
        XCTAssertEqual(week.hours, 6...22)
        XCTAssertEqual(week.days.map { week.strip(for: $0).fraction($0.date.addingTimeInterval(14 * 3600)) },
                       Array(repeating: 0.5, count: 7))
    }

    /// Two days of 40 with 10 between them, 10 from the edge; 08:00 to 20:00 is 120 high.
    func testAFingerFindsTheEventOnTop_andNearMisses() {
        let week = week([event("Long", at(0, 9), at(0, 13)), event("Over it", at(0, 11), at(0, 12)),
                         event("Trip", at(2, 0), at(4, 0), allDay: true)])
        let shape = WeekShape(week: week, left: 10, track: 40, gap: 10)
        let top = shape.barsHeight
        func title(_ x: CGFloat, _ y: CGFloat) -> String? { shape.find(CGPoint(x: x, y: y), height: top + 120, now: .distantFuture, knowledge: .all)?.event?.title }
        XCTAssertEqual(title(30, top + 15), "Long")
        XCTAssertEqual(title(40, top + 35), "Over it")
        XCTAssertEqual(title(12, top + 35), "Long")
        XCTAssertEqual(title(30, top + 55), "Long")
        XCTAssertNil(title(30, top + 90))
        XCTAssertEqual(title(170, 1), "Trip")
        XCTAssertNil(title(30, 1))
        XCTAssertEqual(shape.day(at: CGPoint(x: 0, y: 0))?.date, at(0, 0))
        XCTAssertEqual(shape.day(at: CGPoint(x: 80, y: 0))?.date, at(1, 0))
        XCTAssertEqual(shape.day(at: CGPoint(x: 999, y: 0))?.date, at(6, 0))
    }

    func testTitlesKeepToWhatCanBeSeenOfABand() {
        let bands = [CGRect(x: 0, y: 0, width: 40, height: 100), CGRect(x: 10, y: 30, width: 30, height: 20),
                     CGRect(x: 0, y: 100, width: 40, height: 10), CGRect(x: 0, y: 100, width: 40, height: 10)]
        XCTAssertEqual(DayDial.clear(bands).map(\.height), [30, 20, 0, 10])
    }

    func testTitlesBreakBetweenWords_andAreCutOffOnTheLastLine() throws {
        func lines(_ title: String, _ most: Int, _ letters: CGFloat) -> [String] { title.lines(most, width: letters) { CGFloat($0.count) } }
        func isLegible(_ lines: String..., letters: CGFloat) -> Bool { lines.isLegible(width: letters) { CGFloat($0.count) } }
        XCTAssertFalse(isLegible("Lunch", letters: 4), "Lun…")
        XCTAssertTrue(isLegible("Lunches", letters: 5), "Lunc…")
        XCTAssertFalse(isLegible("1:1 with Ana", letters: 5), "1:1 …")
        XCTAssertTrue(isLegible("Gym", letters: 3), "short, but whole")
        XCTAssertTrue(isLegible("Lunch", "at Rosa's", letters: 5), "enough on the first line")
        XCTAssertEqual(lines("Lunch at Rosa's", 3, 8), ["Lunch at", "Rosa's"])
        XCTAssertEqual(lines("Lunch at Rosa's place", 2, 8), ["Lunch at", "Rosa's place"])
        XCTAssertEqual(lines("Lunch at Rosa's", 1, 5), ["Lunch at Rosa's"])
        XCTAssertEqual(lines("👩‍👧👩‍👧👩‍👧 x", 3, 2), ["👩‍👧👩‍👧👩‍👧", "x"], "nowhere to divide it")
        XCTAssertEqual(lines("  ", 3, 8), [])
        try XCTSkipUnless(CFStringIsHyphenationAvailableForLocale(Locale.current as CFLocale))
        let divided = lines("Planning", 5, 6)
        XCTAssertTrue(divided[0].hasSuffix("-"))
        XCTAssertEqual(divided.joined().replacingOccurrences(of: "-", with: ""), "Planning")
    }

    func testManyWholeDayEventsKeepSomeNames_andLittleRoom() {
        let week = week((0..<12).map { event("Away \($0)", at(1, 0), at(2, 0), allDay: true) } + [event("Holiday", at(4, 0), at(5, 0), allDay: true)])
        let shape = WeekShape(week: week, left: 10, track: 40, gap: 10, hasTitles: true)
        XCTAssertEqual(shape.bars.filter { $0.bar.height > WeekShape.thin }.map(\.event.title), ["Away 0", "Away 1", "Away 10", "Holiday"])
        XCTAssertLessThan(shape.barsHeight, 95)
        XCTAssertEqual(WeekShape(week: week, left: 10, track: 40, gap: 10).barsHeight, 42, accuracy: 0.01)
    }

    func testLetteringIsReadableOnAnyColour() {
        func luminance(_ c: Color.Resolved) -> Float { 0.2126 * c.linearRed + 0.7152 * c.linearGreen + 0.0722 * c.linearBlue }
        for red in stride(from: Float(0), through: 1, by: 0.1) { for green in stride(from: Float(0), through: 1, by: 0.1) { for blue in stride(from: Float(0), through: 1, by: 0.1) {
            let color = Color.Resolved(red: red, green: green, blue: blue)
            let onIt = DR.lettering(on: color) == .black ? (luminance(color) + 0.05) / 0.05 : 1.05 / (luminance(color) + 0.05)
            XCTAssertGreaterThanOrEqual(onIt, 4.5)
        } } }
    }

    func testEveryEventOfAWeekHasItsPlace_dayByDay() {
        let week = week([event("Trip", at(1, 0), at(3, 0), allDay: true), event("Lunch", at(1, 13), at(1, 14)), event("Early", at(0, 9), at(0, 10))])
        let shape = WeekShape(week: week, left: 10, track: 40, gap: 10, hasTitles: true)
        XCTAssertEqual(shape.events(height: 200).map(\.event.title), ["Early", "Trip", "Lunch"])
    }

    func testFreeTimeRunsBetweenNeighbours_andOnlyAhead() {
        let events = [event("A", at(0, 9), at(0, 13)), event("Inside A", at(0, 10), at(0, 11)), event("B", at(0, 15), at(0, 16)),
                      event("Close", at(0, 16) + 600, at(0, 17)), event("Trip", at(0, 0), at(1, 0), allDay: true)]
        let day = DayBucket(interval: DateInterval(start: at(0, 0), end: at(1, 0)), sources: events)
        func free(_ hour: Int, _ minutes: Double = 0, now: Date) -> [Date]? {
            FreeTime(around: at(0, hour) + minutes * 60, in: day, now: now).map { [$0.start, $0.end] }
        }
        XCTAssertEqual(free(14, now: at(-1, 0)), [at(0, 13), at(0, 15)])
        XCTAssertEqual(free(3, now: at(-1, 0)), [at(0, 0), at(0, 9)])
        XCTAssertEqual(free(20, now: at(-1, 0)), [at(0, 17), at(1, 0)])
        XCTAssertNil(free(12, now: at(-1, 0)), "the one inside is over, the long one isn't")
        XCTAssertNil(free(16, 5, now: at(-1, 0)), "ten minutes are nothing")
        XCTAssertEqual(free(14, 30, now: at(0, 14)), [at(0, 14), at(0, 15)])
        XCTAssertNil(free(14, now: at(0, 14) + 60), "spent")
    }

    func testSomethingWithHoursThatRunsThroughADay_isNotFreeTime() {
        let conference = event("Conference", at(0, 9), at(2, 17)), holiday = event("Holiday", at(0, 0), at(7, 0), allDay: true)
        func days(_ events: [SourceEvent]) -> [DayBucket] { week(events).days }
        XCTAssertNil(FreeTime(around: at(1, 12), in: days([conference])[1], now: at(0, 0)))
        XCTAssertNil(FreeTime.until(today: days([conference])[1], later: days([conference])[2...], calendar: calendar))
        XCTAssertNotNil(FreeTime(around: at(1, 12), in: days([holiday])[1], now: at(0, 0)))
        let night = event("From midnight", at(1, 0), at(2, 17))
        let next = event("Lunch", at(4, 13), at(4, 14))
        let time = { (date: Date) in date.formatted(.clockTime) }
        XCTAssertEqual(FreeTime.until(today: days([holiday, night, next])[0], later: days([holiday, night, next])[1...], calendar: calendar),
                       "until tomorrow, \(time(at(1, 0)))")
        XCTAssertEqual(FreeTime.until(today: days([next])[0], later: days([next])[1...], calendar: calendar)?.hasSuffix(time(at(4, 13))), true)
        XCTAssertEqual(FreeTime.until(today: days([holiday])[0], later: days([holiday])[1...], calendar: calendar), "for two weeks")
    }

    @MainActor func testAnEventPickedUp_staysPut_untilTheFingerClearlyMoves() {
        let day = DateInterval(start: TestDate.date(), end: TestDate.date(day: 11))
        let event = DayEvent.project(.make(start: TestDate.date(hour: 9), end: TestDate.date(hour: 10)), onto: day)!
        var held = EventFinder.Held(event: event, grip: Grip(), from: CGPoint(x: 20, y: 50), offset: 3)
        held.follow(CGPoint(x: 26, y: 57))
        XCTAssertFalse(held.isLoose)
        held.follow(CGPoint(x: 20, y: 61))
        held.follow(CGPoint(x: 20, y: 52))
        XCTAssertTrue(held.isLoose, "and then goes with it, by as little as it likes")
    }

    func testAnEventPickedUp_goesByQuarters_andKeepsItsTimeInItsPlace() {
        let interval = DateInterval(start: TestDate.date(), end: TestDate.date(day: 11))
        let day = DayBucket(interval: interval, sources: [.make(start: TestDate.date(hour: 10, minute: 10), end: TestDate.date(hour: 11, minute: 40))])
        // Ten points to the hour, held one point below its top.
        let shape = DialShape(day: day, strip: DayStrip(day: day, calendar: TestDate.calendar), frame: CGRect(x: 0, y: 0, width: 30, height: 120))
        func time(_ y: CGFloat, x: CGFloat = 10) -> Slot? {
            if case .moved(_, let slot, _) = shape.move(day.events[0], to: CGPoint(x: x, y: y), grip: 1) { slot } else { nil }
        }
        XCTAssertEqual(time(22.7), Slot(start: day.events[0].start, end: day.events[0].end))
        XCTAssertEqual(time(53.4), Slot(start: TestDate.date(hour: 13, minute: 15), end: TestDate.date(hour: 14, minute: 45)))
        XCTAssertEqual(time(-10)?.start, TestDate.date(hour: 8))
        XCTAssertEqual(time(130)?.start, TestDate.date(hour: 19, minute: 45))
        XCTAssertNil(time(50, x: 90), "off the dial it is let go")
    }

    func testAFingerThatRests_sketchesAnHour_upToWhatComesNext() {
        let day = week([event("Lunch", at(1, 13), at(1, 14)), event("Holiday", at(1, 0), at(2, 0), allDay: true)]).days[1]
        // Eight to eight, ten points an hour.
        let shape = DialShape(day: day, strip: DayStrip(day: day, calendar: calendar), frame: CGRect(x: 0, y: 5, width: 30, height: 120))
        func slot(_ hour: Double) -> Slot? { shape.sketch(at: CGPoint(x: 10, y: 5 + (hour - 8) * 10))?.slot }
        XCTAssertEqual(slot(9), Slot(start: at(1, 9), end: at(1, 10)))
        XCTAssertEqual(slot(9.1), Slot(start: at(1, 9), end: at(1, 10)), "to the quarter")
        XCTAssertEqual(slot(12.5), Slot(start: at(1, 12) + 1800, end: at(1, 13)), "not into lunch")
        XCTAssertEqual(slot(7), Slot(start: at(1, 8), end: at(1, 9)), "a little off the dial")
        XCTAssertEqual(slot(20)?.start, at(1, 20) - 900)
        XCTAssertNil(slot(24), "slid away from it")
        XCTAssertNil(shape.sketch(at: CGPoint(x: 80, y: 15)), "slid off sideways")
        XCTAssertEqual(shape.sketch(at: CGPoint(x: 10, y: 15))?.frame, CGRect(x: 0, y: 15, width: 30, height: 10))
    }

    func testAFingerFindsFreeTime_unlessACalendarIsHidden() {
        let week = week([event("A", at(0, 9), at(0, 13))])
        let shape = WeekShape(week: week, left: 10, track: 40, gap: 10)
        func found(_ knowledge: Knowledge) -> Found? { shape.find(CGPoint(x: 30, y: 90), height: 120, now: at(0, 14), knowledge: knowledge) }
        XCTAssertNil(found(.some))
        XCTAssertEqual(found(.all)?.frame, CGRect(x: 10, y: 60, width: 40, height: 60))
    }

    func testANightThatRunsOnDoesntStretchTheScale() {
        XCTAssertEqual(week([event("Party", at(3, 21), at(4, 2))]).hours, 8...24)
        XCTAssertEqual(week([event("Night shift", at(3, 22), at(4, 9))]).hours, 0...24)
    }

    func testNowOnlyStretchesTheScaleInItsOwnWeek() {
        XCTAssertEqual(week([], now: at(2, 5)).hours, 5...20)
        XCTAssertEqual(week([], now: at(9, 5)).hours, 8...20)
    }

    func testHidingTheWeekendDropsItsDaysAndTheirPullOnTheScale() {
        let events = [event("Brunch", at(5, 11), at(5, 12)), event("Cinema", at(6, 22), at(6, 23))]
        XCTAssertEqual(week(events).days.count, 7)
        let short = week(events, weekend: false)
        XCTAssertEqual(short.days.map(\.date), (0..<5).map { at($0, 0) })
        XCTAssertEqual(short.hours, 8...20)
        XCTAssertEqual(short.hiddenCount, 2)
        XCTAssertEqual(week(events).hiddenCount, 0)
    }

    func testAnEventIsHiddenOnlyIfNoVisibleDayHasIt() {
        let short = week([event("Trip", at(4, 0), at(7, 0), allDay: true), event("Fair", at(5, 0), at(7, 0), allDay: true)], weekend: false)
        XCTAssertEqual(short.hiddenCount, 1)
    }

    func testAnEventOverSeveralDaysIsWrittenOnce() {
        let week = week([event("Offsite", at(0, 0), at(3, 0), allDay: true), event("Party", at(3, 21), at(4, 2)),
                         event("Conference", at(-3, 0), at(1, 0), allDay: true)])
        XCTAssertEqual(week.entries.map { $0.map(\.title) }, [["Conference", "Offsite"], [], [], ["Party"], [], [], []])
    }

    func testRepeatsOfOneEventAreEachWritten() {
        let week = week([event("Standup", at(0, 9), at(0, 10)), event("Standup", at(1, 9), at(1, 10))])
        XCTAssertEqual(week.entries.prefix(2).map(\.count), [1, 1])
    }

    func testWholeDayEventsSpanTheirDaysOnTheFirstFreeLine() {
        let week = week([event("A", at(0, 0), at(3, 0), allDay: true), event("B", at(2, 0), at(4, 0), allDay: true),
                         event("C", at(3, 0), at(9, 0), allDay: true)])
        XCTAssertEqual(week.spans.map(\.event.title), ["A", "B", "C"])
        XCTAssertEqual(week.spans.map(\.columns), [0...2, 2...3, 3...6])
        XCTAssertEqual(week.spans.map(\.line), [0, 1, 0])
    }

    func testNextIsTheFirstStillToStartThisWeek() {
        let events = [event("All day", at(3, 0), at(4, 0), allDay: true), event("On", at(2, 9), at(2, 12)), event("Then", at(5, 9), at(5, 10))]
        XCTAssertEqual(week(events, now: at(2, 10)).next?.title, "Then")
        XCTAssertNil(week(events, weekend: false, now: at(2, 10)).next, "on the hidden weekend")
        XCTAssertNil(week(events, now: at(-3, 10)).next, "another week")
    }
}
