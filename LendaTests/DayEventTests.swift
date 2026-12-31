import SwiftUI
import XCTest
@testable import Lenda

final class DayEventTests: XCTestCase {

    private func day(_ day: Int, month: Int = 3, calendar: Calendar = TestDate.calendar) -> DateInterval {
        calendar.dateInterval(of: .day, for: calendar.date(from: DateComponents(
            year: 2025, month: month, day: day, hour: 12))!)!
    }

    private func style(_ locale: String, zone: String = "UTC") -> Date.FormatStyle {
        var style = Date.FormatStyle.clockTime(in: Locale(identifier: locale))
        style.timeZone = TimeZone(identifier: zone)!
        return style
    }

    /// Foundation separates "9:30" and "AM" with a narrow no-break space.
    private func plain(_ text: String?) -> String? {
        text?.replacingOccurrences(of: "\u{202F}", with: " ")
    }

    func test_timeText_keepsMinutes_in24And12HourLocales() {
        let event = DayEvent.project(.make(start: TestDate.date(hour: 9, minute: 30),
                                           end: TestDate.date(hour: 9, minute: 45)), onto: day(10))!
        XCTAssertEqual(event.timeText(style("en_GB")), "09:30–09:45")
        XCTAssertEqual(plain(event.timeText(style("en_US"))), "9:30 AM–9:45 AM")
    }

    func test_eventAfterSpringForward_showsItsWallClockTime() {
        var london = Calendar(identifier: .gregorian)
        london.timeZone = TimeZone(identifier: "Europe/London")!
        // 30 March 2025: clocks go from 01:00 to 02:00.
        let start = london.date(from: DateComponents(year: 2025, month: 3, day: 30, hour: 9))!
        let event = DayEvent.project(.make(start: start, end: start.addingTimeInterval(3600)),
                                     onto: day(30, calendar: london))!
        XCTAssertEqual(event.timeText(style("en_GB", zone: "Europe/London")), "09:00–10:00")
    }

    func test_zeroLengthEventAtMidnight_isKeptOnItsOwnDayOnly() {
        let midnight = TestDate.date(day: 10)
        let source = SourceEvent.make(start: midnight, end: midnight)
        XCTAssertEqual(DayEvent.project(source, onto: day(10))?.timeText(style("en_GB")), "00:00")
        XCTAssertNil(DayEvent.project(source, onto: day(9)))
        XCTAssertNil(DayEvent.project(source, onto: day(11)))
    }

    func test_eventEndingAtMidnight_doesNotLeakIntoNextDay() {
        let source = SourceEvent.make(start: TestDate.date(day: 10, hour: 22), end: TestDate.date(day: 11))
        XCTAssertNotNil(DayEvent.project(source, onto: day(10)))
        XCTAssertNil(DayEvent.project(source, onto: day(11)))
    }

    func test_overnightEvent_saysWhenItEndsOnTheSecondDay() {
        let source = SourceEvent.make(start: TestDate.date(day: 10, hour: 21), end: TestDate.date(day: 11, hour: 2))
        let first = DayEvent.project(source, onto: day(10))!
        let second = DayEvent.project(source, onto: day(11))!
        XCTAssertEqual(first.timeText(style("en_GB")), "21:00–02:00")
        XCTAssertEqual(second.timeText(style("en_GB")), "until 02:00")
        XCTAssertNotEqual(first.id, second.id)
    }

    func test_longTimedEvent_coversItsMiddleDays() {
        let source = SourceEvent.make(start: TestDate.date(day: 10, hour: 9), end: TestDate.date(day: 12, hour: 9))
        XCTAssertEqual(DayEvent.project(source, onto: day(10))?.timeText(style("en_GB")), "from 09:00")
        XCTAssertTrue(DayEvent.project(source, onto: day(11))!.coversDay)
    }

    func test_twoOccurrencesOnOneDay_haveDistinctIDs() {
        let a = SourceEvent.make(id: "pill", start: TestDate.date(hour: 8), end: TestDate.date(hour: 9))
        let b = SourceEvent.make(id: "pill", start: TestDate.date(hour: 20), end: TestDate.date(hour: 21))
        XCTAssertNotEqual(DayEvent.project(a, onto: day(10))!.id, DayEvent.project(b, onto: day(10))!.id)
    }

    func test_spanText_showsBothEndsOfAMultiDayEvent_fromAnyDay() {
        // `spanText` formats in the device's time zone, so the dates are built in it too.
        func local(_ day: Int) -> Date {
            Calendar.current.date(from: DateComponents(year: 2025, month: 3, day: day))!
        }
        let eleventh = day(11, calendar: .current)
        let offsite = SourceEvent.make(start: local(10), end: local(13), isAllDay: true)
        let single = SourceEvent.make(start: local(11), end: local(12), isAllDay: true)
        let middle = DayEvent.project(offsite, onto: eleventh)!.spanText
        XCTAssertTrue(middle.contains("10") && middle.contains("12"), middle)
        XCTAssertFalse(middle.contains("13"), "the end is exclusive: \(middle)")
        XCTAssertEqual(DayEvent.project(single, onto: eleventh)!.spanText, "All day")
    }

    // MARK: - Mirrored calendars

    func test_mirroredEvents_areLeftOut_unlessTheyAreTheOnlySignOfBeingTaken() {
        func event(_ title: String, _ hour: Int, mirrored: Bool = true, at place: String? = nil) -> SourceEvent {
            .make(title: title, start: TestDate.date(hour: hour), end: TestDate.date(hour: hour + 1),
                  location: place, isReadOnly: mirrored)
        }
        let events = [event("Review", 9, mirrored: false), event("Busy", 9), event("Tentative", 9),
                      event("Free", 10), event("Busy", 11), event("Tentative", 11),
                      event("Free", 12, mirrored: false), event("Free", 13, at: "Museum"), event("Free lunch", 14)]
        XCTAssertEqual(events.withoutMirrored, [events[0], events[4]] + events[6...])
    }

    func test_anEventThatIsOff_orDeclined_takesItsCopiesWithIt() {
        func event(_ title: String, _ hour: Int, isCopy: Bool = false, isOff: Bool = false, _ answer: Answer? = nil) -> SourceEvent {
            let start = TestDate.referenceToday.addingTimeInterval(Double(hour) * 3600)
            return SourceEvent(id: "\(title)\(hour)", title: title, start: start, end: start + 3600, isAllDay: false, location: nil,
                               calendarID: nil, calendarName: nil, cgColor: nil, isReadOnly: isCopy, isOff: isOff, answer: answer)
        }
        let events = [event("Off", 8, isOff: true), event("Busy", 8, isCopy: true), event("Declined", 9, .declined), event("Busy", 9, isCopy: true), event("Tentative", 9, isCopy: true),
                      event("Kept", 10), event("Busy", 11, isCopy: true)]
        XCTAssertEqual(events.withoutMirrored.map(\.title), ["Declined", "Kept", "Busy"], "whether it shows is up to the settings")
    }

    // MARK: - Badges

    func test_clockTime_hidesMinutesOnTheHour_andFollowsTheClockSetting() {
        func parts(_ hour: Int, _ minute: Int, _ locale: String) -> [String?] {
            let time = ClockTime(TestDate.date(hour: hour, minute: minute),
                                 calendar: TestDate.calendar, locale: Locale(identifier: locale))
            return [time.hour, time.minute, time.period]
        }
        XCTAssertEqual(parts(11, 0, "en_GB"), ["11", nil, nil])
        XCTAssertEqual(parts(9, 5, "en_GB"), ["9", "05", nil])
        XCTAssertEqual(parts(0, 30, "en_GB"), ["0", "30", nil])
        XCTAssertEqual(parts(0, 30, "en_US"), ["12", "30", "AM"])
        XCTAssertEqual(parts(12, 0, "en_US"), ["12", nil, "PM"])
        XCTAssertEqual(parts(15, 45, "en_US"), ["3", "45", "PM"])
    }

    func test_leadsInto_onlyWhenOneEndsAsTheOtherStarts() {
        func event(_ from: Int, _ to: Int, allDay: Bool = false) -> DayEvent {
            DayEvent.project(.make(start: TestDate.date(hour: from), end: TestDate.date(hour: to),
                                   isAllDay: allDay), onto: day(10))!
        }
        XCTAssertTrue(event(9, 10).leads(into: event(10, 11)))
        XCTAssertFalse(event(9, 10).leads(into: event(11, 12)), "gap")
        XCTAssertFalse(event(9, 11).leads(into: event(10, 12)), "overlap")
        XCTAssertFalse(event(10, 10).leads(into: event(10, 11)), "zero length")
        XCTAssertFalse(event(9, 10, allDay: true).leads(into: event(10, 11)))
    }

    // MARK: - Strip

    private func strip(_ events: [SourceEvent]) -> DayStrip {
        DayStrip(day: DayBucket(interval: day(10), sources: events), calendar: TestDate.calendar)
    }

    func test_strip_defaultsToTheWakingDay_andMapsLinearly() {
        let strip = strip([])
        XCTAssertEqual(strip.window, DateInterval(start: TestDate.date(hour: 8), end: TestDate.date(hour: 20)))
        XCTAssertEqual(strip.fraction(TestDate.date(hour: 14)), 0.5, accuracy: 0.001)
        XCTAssertEqual(strip.fraction(TestDate.date(hour: 5)), 0)
        XCTAssertEqual(strip.fraction(TestDate.date(hour: 23)), 1)
    }

    func test_strip_stretchesToNow_soTheNeedleIsAlwaysOnTheDial() {
        func window(now: Date) -> DateInterval {
            DayStrip(day: DayBucket(interval: day(10), sources: []), calendar: TestDate.calendar, now: now).window
        }
        XCTAssertEqual(window(now: TestDate.date(hour: 6, minute: 30)).start, TestDate.date(hour: 6))
        XCTAssertEqual(window(now: TestDate.date(hour: 21, minute: 30)).end, TestDate.date(hour: 22))
        XCTAssertEqual(window(now: TestDate.date(hour: 23, minute: 30)).end, day(10).end)
        XCTAssertEqual(window(now: TestDate.date(hour: 12)), strip([]).window)
        // Just past midnight, before the app has moved on to the new day.
        XCTAssertEqual(window(now: day(10).end.addingTimeInterval(60)), strip([]).window)
    }

    func test_strip_stretchesToWholeHoursAroundEvents() {
        let strip = strip([.make(start: TestDate.date(hour: 6, minute: 30), end: TestDate.date(hour: 7)),
                           .make(start: TestDate.date(hour: 20), end: TestDate.date(hour: 21, minute: 15))])
        XCTAssertEqual(strip.window, DateInterval(start: TestDate.date(hour: 6), end: TestDate.date(hour: 22)))
    }

    func test_strip_reachesMidnight_forOvernightEvents() {
        let strip = strip([.make(start: TestDate.date(day: 9, hour: 22), end: TestDate.date(hour: 1)),
                           .make(start: TestDate.date(hour: 22), end: TestDate.date(day: 11, hour: 1))])
        XCTAssertEqual(strip.window, day(10))
    }

    func test_shares_splitTheDayByCalendar_inTheSameOrderEveryDay() {
        let red = CGColor(red: 1, green: 0, blue: 0, alpha: 1), blue = CGColor(red: 0, green: 0, blue: 1, alpha: 1)
        func event(_ from: Int, _ to: Int, _ name: String, _ color: CGColor) -> SourceEvent {
            .make(start: TestDate.date(hour: from), end: TestDate.date(hour: to), calendar: name, color: color)
        }
        func shares(_ events: SourceEvent...) -> [DayBucket.Share] { DayBucket(interval: day(10), sources: events).shares }
        let expected = [DayBucket.Share(color: Color(cgColor: blue), amount: 0.25),
                        DayBucket.Share(color: Color(cgColor: red), amount: 0.375)]
        XCTAssertEqual(shares(event(9, 10, "Work", red), event(10, 12, "Home", blue), event(13, 15, "Work", red)), expected)
        // More than fits is scaled down, and keeps its proportions.
        XCTAssertEqual(shares(event(0, 12, "Home", blue), event(12, 16, "Work", red)).map(\.amount), [0.75, 0.25])
    }

    func test_linkInALocation_isShortenedToItsSite() {
        func event(_ place: String) -> DayEvent {
            DayEvent.project(.make(start: TestDate.date(hour: 9), end: TestDate.date(hour: 10), location: place), onto: day(10))!
        }
        let call = event("https://www.example.com/j/123?pwd=a.b, Room 4")
        XCTAssertEqual(call.location, "example.com, Room 4")
        XCTAssertEqual(call.link, URL(string: "https://www.example.com/j/123?pwd=a.b"))
        XCTAssertEqual(event("12 High Street").location, "12 High Street")
        XCTAssertNil(event("12 High Street").link)
    }

    func test_fullness_countsOnlyThisDaysHours() {
        func fullness(_ events: SourceEvent...) -> Double {
            DayBucket(interval: day(10), sources: events).shares.reduce(0) { $0 + $1.amount }
        }
        XCTAssertEqual(fullness(), 0)
        XCTAssertEqual(fullness(.make(start: TestDate.date(day: 9, hour: 20), end: TestDate.date(hour: 2))), 0.25)
        XCTAssertEqual(fullness(.make(start: TestDate.date(hour: 8), end: TestDate.date(hour: 20))), 1)
    }
}
