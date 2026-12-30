import XCTest
@testable import Lenda

/// Now is Monday 28 December 2026, 10:20, and Wednesday the 30th is in focus.
final class EventReaderTests: XCTestCase {
    private func read(_ line: String, focus: Int = 30, dayFirst: Bool = true) -> Reading {
        EventReader(now: TestDate.date(year: 2026, month: 12, day: 28, hour: 10, minute: 20),
                    day: TestDate.date(year: 2026, month: 12, day: focus),
                    calendar: TestDate.mondayCalendar, dayFirst: dayFirst).read(line)
    }

    /// "30 13:00-14:00 Lunch", "29+1 Title" for one whole day, with a "?" when unsure.
    private func summary(_ r: Reading) -> String {
        func text(_ slot: Slot) -> String {
            let c = TestDate.calendar
            let d = c.dateComponents([.month, .day, .hour, .minute], from: slot.start)
            let e = c.dateComponents([.month, .day, .hour, .minute], from: slot.end)
            let day = "\(d.day!)/\(d.month!)"
            if slot.isAllDay { return "\(day)+\(c.dateComponents([.day], from: slot.start, to: slot.end).day!)" }
            let last = slot.end.timeIntervalSince(slot.start) > 86_400 ? "\(e.day!)/\(e.month!) " : ""
            return String(format: "%@ %02d:%02d-%@%02d:%02d", day, d.hour!, d.minute!, last, e.hour!, e.minute!)
        }
        return ([text(r.slot)] + r.alternatives.map { "?" + text($0) } + [r.title]).joined(separator: " ")
    }

    func test_hoursOfSeveralDays_areOnEachOfThem() {
        let work = read("Work Monday to Friday from 9am to 5pm")
        XCTAssertEqual(work.slot.end, TestDate.date(year: 2026, month: 12, day: 28, hour: 17, minute: 0))
        XCTAssertEqual(work.repeats, Repeats(.day, until: TestDate.date(year: 2027, month: 1, day: 1)))
    }

    func test_lines() {
        let expected = [
            // Day and time
            ("Lunch with Ana tomorrow at 1", "29/12 13:00-14:00 Lunch with Ana"),
            ("Lunch tomorrow at one pm", "29/12 13:00-14:00 Lunch"),
            ("Lunch at 1", "30/12 13:00-14:00 Lunch"),
            ("Call mum 9am", "30/12 09:00-10:00 Call mum"),
            ("tomorrow 13:30 haircut", "29/12 13:30-14:30 Haircut"),
            ("Coffee at noon on Friday", "1/1 12:00-13:00 Coffee"),
            ("Coffee Friday at one", "1/1 13:00-14:00 Coffee"),
            ("Call the bank at half past three tomorrow", "29/12 15:30-16:30 Call the bank"),
            ("Call at quarter to 4", "30/12 15:45-16:45 Call"),
            ("Call at three thirty", "30/12 15:30-16:30 Call"),
            ("Flight at 06:40 tomorrow", "29/12 06:40-07:40 Flight"),
            ("Train at 21:15", "30/12 21:15-22:15 Train"),
            // Length
            ("Gym Thursday 6-8pm", "31/12 18:00-20:00 Gym"),
            ("Workshop from 11 to 1pm", "30/12 11:00-13:00 Workshop"),
            ("Workshop Monday from 10am until noon", "28/12 10:00-12:00 ?4/1 10:00-12:00 ?29/12 10:00-12:00 Workshop"),
            ("Party at 11pm until 2am", "30/12 23:00-02:00 Party"),
            ("Swim tomorrow 1pm for 90 minutes", "29/12 13:00-14:30 Swim"),
            ("Swim at 1pm for an hour and a half", "30/12 13:00-14:30 Swim"),
            ("Call in two hours", "28/12 12:20-13:20 Call"),
            ("Call in 30 minutes for 15 minutes", "28/12 10:50-11:05 Call"),
            // Either half of the day
            ("Dinner tomorrow at 8", "29/12 20:00-21:00 ?29/12 08:00-09:00 Dinner"),
            ("Dinner with Ana and Bob tomorrow at 8", "29/12 20:00-21:00 ?29/12 08:00-09:00 Dinner with Ana and Bob"),
            ("Standup at 9", "30/12 09:00-10:00 ?30/12 21:00-22:00 Standup"),
            ("Call tomorrow evening at 8", "29/12 20:00-21:00 Call"),
            ("Call tomorrow at 8 in the morning", "29/12 08:00-09:00 Call"),
            // Whole days and parts of them
            ("Buy presents", "30/12+1 Buy presents"),
            ("Anna's birthday 5 January", "5/1+1 Anna's birthday"),
            ("Skiing from 5 to 8 February", "5/2+4 Skiing"),
            ("Conference 5 Jan for 3 days", "5/1+3 Conference"),
            ("Drinks tonight", "28/12 19:00-20:00 ?28/12+1 Drinks"),
            // Dates
            ("Dentist on 5 January at 3pm", "5/1 15:00-16:00 Dentist"),
            ("Dentist January 5th at 3pm", "5/1 15:00-16:00 Dentist"),
            ("Dentist Friday 8 January at 3pm", "8/1 15:00-16:00 Dentist"),
            ("Rent on the 1st", "1/1+1 Rent"),
            ("Visit 5/2 at 3pm", "5/2 15:00-16:00 Visit"),
            ("Trip in two weeks", "11/1+1 Trip"),
            ("Review day after tomorrow at 2pm", "30/12 14:00-15:00 Review"),
            ("Dentist a week from Tuesday at 2pm", "5/1 14:00-15:00 Dentist"),
            ("Dentist next Friday at 2pm", "8/1 14:00-15:00 ?1/1 14:00-15:00 Dentist"),
            // Ranges
            ("Lunch 12-1pm in Soho", "30/12 12:00-13:00 Lunch in Soho"),
            ("Meeting 14:00-16:00 in London", "30/12 14:00-16:00 Meeting in London"),
            ("Party 10-2am Saturday", "2/1 22:00-02:00 Party"),
            ("Gym tomorrow 6-8", "29/12 18:00-20:00 ?29/12 06:00-08:00 Gym"),
            ("Open house between 2 and 4pm", "30/12 14:00-16:00 Open house"),
            ("Holiday Jan 5-8", "5/1+4 Holiday"),
            ("Holiday 5-8 January", "5/1+4 Holiday"),
            ("Conference 27-30 December", "27/12+4 Conference"),
            ("Holiday 28 to 3 January", "28/12+7 Holiday"),
            ("Holiday from 28 December to 3 January", "28/12+7 Holiday"),
            ("Add 1/2 to 3/4 cup sugar", "30/12+1 Add 1/2 to 3/4 cup sugar"),
            ("Flight from 5 January to 7 January at 14:00", "5/1 14:00-7/1 15:00 Flight"),
            ("Shop open until 18:00", "30/12+1 Shop open until 18:00"),
            ("Flight tomorrow at 2 in the morning", "29/12 02:00-03:00 Flight"),
            ("Holiday 30 Jan - 2nd of February", "30/1+4 Holiday"),
            ("Dentist 5 January 2-3", "5/1 14:00-15:00 Dentist"),
            ("Party 7pm to 12 tomorrow", "29/12 19:00-00:00 Party"),
            ("Party tonight from 8 to 12", "28/12 20:00-00:00 Party"),
            ("Workshop from 8 to 12 tomorrow", "29/12 08:00-12:00 ?29/12 20:00-00:00 Workshop"),
            ("Party 12-2am Saturday", "3/1 00:00-02:00 Party"),
            ("Lunch from 1 to 1:30 tomorrow", "29/12 13:00-13:30 Lunch"),
            ("Holiday until Friday", "30/12+3 Holiday"),
            ("Trip from Friday until Sunday", "1/1+3 Trip"),
            ("Trip tomorrow to Friday", "29/12+4 Trip"),
            ("Party Friday until 2", "1/1+1 Party until 2"),
            ("1/2 marathon tomorrow", "29/12+1 1/2 marathon"),
            ("3/4 length coat", "30/12+1 3/4 length coat"),
            ("Ref 4821-33-10 call", "30/12+1 Ref 4821-33-10 call"),
            // As spoken
            ("Call at 20 to 4pm", "30/12 15:40-16:40 Call"),
            ("Meeting at 10 to 12 tomorrow", "29/12 11:50-12:50 ?29/12 23:50-00:50 ?29/12 10:00-12:00 Meeting"),
            ("Call at ten to four tomorrow", "29/12 15:50-16:50 ?29/12 10:00-16:00 Call"),
            ("Call at twenty past three", "30/12 15:20-16:20 Call"),
            ("Lunch at half twelve", "30/12 12:30-13:30 Lunch"),
            ("Drinks tonight at 12", "29/12 00:00-01:00 Drinks"),
            ("Drinks tomorrow night at 12", "30/12 00:00-01:00 Drinks"),
            ("Exam 2026-12-31 at 9", "31/12 09:00-10:00 ?31/12 21:00-22:00 Exam"),
            // Words that belong to the title
            ("1-1 with Bob tomorrow at 3pm", "29/12 15:00-16:00 1:1 with Bob"),
            ("One to one with Bob tomorrow at 3pm", "29/12 15:00-16:00 1:1 with Bob"),
            ("Move in Friday", "1/1+1 Move in"),
            ("Check in tomorrow", "29/12+1 Check in"),
            ("Collect Friday's order", "30/12+1 Collect Friday's order"),
            ("Good Friday", "30/12+1 Good Friday"),
            ("Read chapters 3-5", "30/12+1 Read chapters 3-5"),
            ("Buy 1/2 kilo cheese", "30/12+1 Buy 1/2 kilo cheese"),
            ("Report by Friday", "1/1+1 Report"),
            ("Submit report by 5 January", "5/1+1 Submit report"),
            ("Pay by 31/12", "31/12+1 Pay"),
            ("Dentist for 5pm", "30/12 17:00-18:00 Dentist"),
            ("Lunch 5/1 with Ana", "5/1+1 Lunch with Ana"),
            ("5/1 dentist at 3pm", "5/1 15:00-16:00 Dentist"),
            ("Dinner at TGI Fridays at 7", "30/12 19:00-20:00 ?30/12 07:00-08:00 Dinner at TGI Fridays"),
            // Not dates
            ("Meet at 12 High Street tomorrow", "29/12+1 Meet at 12 High Street"),
            ("Sat with Ana", "30/12+1 Sat with Ana"),
            ("May planning", "30/12+1 May planning"),
            ("Lunch with 2 people", "30/12+1 Lunch with 2 people"),
            ("Review chapter 7", "30/12+1 Review chapter 7"),
            ("Pay 3.50 back", "30/12+1 Pay 3.50 back"),
            ("Evening run at 6", "30/12 18:00-19:00 ?30/12 06:00-07:00 Evening run"),
            ("", "30/12+1 ")
        ]
        for (line, result) in expected { XCTAssertEqual(summary(read(line)), result, line) }
    }

    func test_todayInThePast_offersAnotherWay() {
        XCTAssertEqual(summary(read("Call at 9", focus: 28)), "28/12 21:00-22:00 ?28/12 09:00-10:00 Call")
        XCTAssertEqual(summary(read("Call at 9am", focus: 28)), "28/12 09:00-10:00 ?29/12 09:00-10:00 Call")
    }

    func test_monthFirstDates() {
        XCTAssertEqual(summary(read("Visit 2/5", dayFirst: false)), "5/2+1 Visit")
    }

    func test_repeats() {
        let weekdays: Set = [2, 3, 4, 5, 6]
        func day(_ day: Int, _ month: Int) -> Date { TestDate.date(year: 2027, month: month, day: day) }
        let expected: [(String, String, Repeats?)] = [
            ("Yoga every Tuesday at 6pm", "29/12 18:00-19:00 Yoga", Repeats(.week)),
            ("Yoga Tuesdays at 6pm", "29/12 18:00-19:00 Yoga", Repeats(.week)),
            ("Yoga every other Tuesday at 6pm", "29/12 18:00-19:00 Yoga", Repeats(.week, every: 2)),
            ("Yoga weekly on Tuesday at 6pm", "29/12 18:00-19:00 Yoga", Repeats(.week)),
            ("Gym every Tuesday and Thursday at 6pm", "29/12 18:00-19:00 Gym", Repeats(.week, days: [3, 5])),
            ("Gym on Wednesdays, Fridays and Sundays at 6pm", "30/12 18:00-19:00 Gym", Repeats(.week, days: [4, 6, 1])),
            ("Standup every weekday at 9:30", "30/12 09:30-10:30 ?30/12 21:30-22:30 Standup", Repeats(.week, days: weekdays)),
            ("Water plants every day", "30/12+1 Water plants", Repeats(.day)),
            ("Pills every morning", "30/12 09:00-10:00 ?30/12+1 Pills", Repeats(.day)),
            ("Bins every two weeks", "30/12+1 Bins", Repeats(.week, every: 2)),
            ("Bins fortnightly", "30/12+1 Bins", Repeats(.week, every: 2)),
            ("Rent monthly on 1 January", "1/1+1 Rent", Repeats(.month)),
            ("Rent every 3 months", "30/12+1 Rent", Repeats(.month, every: 3)),
            ("Anna's birthday 5 January every year", "5/1+1 Anna's birthday", Repeats(.year)),
            // From another day on, and up to one
            ("Yoga every Tuesday from 7 January at 6pm", "12/1 18:00-19:00 Yoga", Repeats(.week)),
            ("Yoga every Tuesday at 6pm until 9 March", "29/12 18:00-19:00 Yoga", Repeats(.week, until: day(9, 3))),
            ("Course every day from 5 to 8 February", "5/2+1 Course", Repeats(.day, until: day(8, 2))),
            ("Festival every year from 5 to 8 February", "5/2+4 Festival", Repeats(.year)),
            ("Swim every day at 1pm until 2pm", "30/12 13:00-14:00 Swim", Repeats(.day)),
            ("Yoga every Tuesday until 9 March at 7pm", "29/12 19:00-20:00 Yoga", Repeats(.week, until: day(9, 3))),
            ("Yoga daily until 8 January at 7am", "30/12 07:00-08:00 Yoga", Repeats(.day, until: day(8, 1))),
            ("Yoga every Monday until 7 March 6-7pm", "28/12 18:00-19:00 Yoga", Repeats(.week, until: day(7, 3))),
            ("Yoga every day until the end of March", "30/12+1 Yoga", Repeats(.day, until: day(31, 3))),
            ("Yoga every Tuesday until February", "29/12+1 Yoga", Repeats(.week, until: day(28, 2))),
            ("Yoga every Tuesday from 5 January for 6 weeks", "5/1+1 Yoga", Repeats(.week, until: day(15, 2))),
            ("Pills every day from 1 February to 3 March", "1/2+1 Pills", Repeats(.day, until: day(3, 3))),
            // Parts of the day
            ("Yoga every Tuesday morning", "29/12 09:00-10:00 ?29/12+1 Yoga", Repeats(.week)),
            ("Drinks every Friday night", "1/1 19:00-20:00 ?1/1+1 Drinks", Repeats(.week)),
            ("Run every weekday morning", "30/12 09:00-10:00 ?30/12+1 Run", Repeats(.week, days: weekdays)),
            // Several days
            ("Class every Monday-Friday at 9:00", "28/12 09:00-10:00 ?28/12 21:00-22:00 ?29/12 09:00-10:00 Class", Repeats(.week, days: weekdays)),
            ("Class Monday to Friday every week at 13:00", "28/12 13:00-14:00 Class", Repeats(.week, days: weekdays)),
            ("Gym every tue/thu at 6pm", "29/12 18:00-19:00 Gym", Repeats(.week, days: [3, 5])),
            ("Gym every two weeks on Tuesday and Thursday at 6pm", "29/12 18:00-19:00 Gym", Repeats(.week, every: 2, days: [3, 5])),
            ("Class every Monday 9 to 5", "28/12 09:00-17:00 ?28/12 21:00-05:00 ?4/1 09:00-17:00 Class", Repeats(.week)),
            ("Gym every Tuesday 6-7", "29/12 18:00-19:00 ?29/12 06:00-07:00 Gym", Repeats(.week)),
            ("Work Monday to Friday 9 to 5 weekly", "28/12 09:00-17:00 ?28/12 21:00-05:00 ?29/12 09:00-17:00 Work", Repeats(.week, days: weekdays)),
            ("Buy 2-3 eggs every Monday", "28/12+1 Buy 2-3 eggs", Repeats(.week)),
            ("Swim every day from 13:00 until 14:00 until 5 March", "30/12 13:00-14:00 Swim", Repeats(.day, until: day(5, 3))),
            ("Swim every Monday from 4 until 6 until 1 March", "28/12 16:00-18:00 Swim", Repeats(.week, until: day(1, 3))),
            ("Yoga Tuesdays until Friday 5 March at 6pm", "29/12 18:00-19:00 Yoga", Repeats(.week, until: day(5, 3))),
            ("Pills every day until the end of December", "30/12+1 Pills", Repeats(.day, until: TestDate.date(year: 2026, month: 12, day: 31))),
            ("Pills every day for a month", "30/12+1 Pills", Repeats(.day, until: day(29, 1))),
            ("Holiday every year for a week", "30/12+1 Holiday for a week", Repeats(.year)),
            ("Rent on the 1st of every month", "1/1+1 Rent", Repeats(.month)),
            // Once
            ("Dinner at Ruby Tuesdays tomorrow at 7", "29/12 19:00-20:00 ?29/12 07:00-08:00 Dinner at Ruby Tuesdays", nil),
            ("Yoga Tuesday at 6pm", "29/12 18:00-19:00 Yoga", nil),
        ]
        for (line, text, repeats) in expected {
            XCTAssertEqual(summary(read(line)), text, line)
            XCTAssertEqual(read(line).repeats, repeats, line)
        }
    }

    /// Said, but not in a way that can be read, or maybe only part of a name.
    func test_alerts() {
        let expected: [(String, String, [Int]?)] = [
            ("Dentist tomorrow at 3pm remind me 1 hour before", "29/12 15:00-16:00 Dentist", [60]),
            ("Dentist tomorrow at 3pm, alert me 30 min before", "29/12 15:00-16:00 Dentist", [30]),
            ("Dentist tomorrow at 3pm for 2 hours and remind me two days before", "29/12 15:00-17:00 Dentist", [2880]),
            ("Dentist tomorrow at 3pm with a 10 minute reminder", "29/12 15:00-16:00 Dentist", [10]),
            ("Remind me half an hour before dentist tomorrow at 3pm", "29/12 15:00-16:00 Dentist", [30]),
            ("Yoga every Tuesday at 6pm alert 15 minutes before", "29/12 18:00-19:00 Yoga", [15]),
            ("Dentist tomorrow at 3pm, remind me one hour before, with Ana", "29/12 15:00-16:00 Dentist, with Ana", [60]),
            ("Dentist tomorrow at 3pm (remind me 1h before)", "29/12 15:00-16:00 Dentist", [60]),
            ("Dentist tomorrow at 3pm remind me an hour and a half before", "29/12 15:00-16:00 Dentist", [90]),
            ("Dentist tomorrow at 3pm remind me twenty five minutes before", "29/12 15:00-16:00 Dentist", [25]),
            ("Dentist tomorrow at 3pm remind me 1 day and 1 hour before", "29/12 15:00-16:00 Dentist", [1440, 60]),
            ("Dentist tomorrow at 3pm remind me 1 hour before and 1 day before", "29/12 15:00-16:00 Dentist", [60, 1440]),
            ("Dentist remind me 1 hour before at 3pm tomorrow", "29/12 15:00-16:00 Dentist", [60]),
            ("Dentist tomorrow at 3pm remind me 1 hour before and 60 minutes before", "29/12 15:00-16:00 Dentist", [60]),
            // Not about an alert.
            ("Rent tomorrow remind me the day before at noon", "29/12 12:00-13:00 Rent remind me the day before", nil),
            ("Foo() review tomorrow at 3pm", "29/12 15:00-16:00 Foo() review", nil),
            ("Meeting in 2 hours alert", "28/12 12:20-13:20 Meeting alert", nil),
            ("Dentist tomorrow at 3pm without a 10 minute reminder", "29/12 15:00-16:00 Dentist without a 10 minute reminder", nil),
            ("Send the 2 week reminder email tomorrow", "29/12+1 Send the 2 week reminder email", nil),
            ("Rent tomorrow remind me the day before at 6pm", "29/12 18:00-19:00 Rent remind me the day before", nil),
            ("Buy wine 1 day before the party", "30/12+1 Buy wine 1 day before the party", nil),
            ("Remind me to call mum tomorrow at 3pm", "29/12 15:00-16:00 Remind me to call mum", nil),
            ("Fire alert test tomorrow at 3pm", "29/12 15:00-16:00 Fire alert test", nil),
        ]
        for (line, text, alert) in expected {
            let reading = read(line)
            XCTAssertEqual(summary(reading), text, line)
            XCTAssertEqual(reading.alerts, alert, line)
        }
        XCTAssertEqual(read("Water plants every two weeks reminder").repeats, Repeats(.week, every: 2))
    }

    func test_repeatsItCantRead_areMentioned() {
        for line in ["Book club every first Monday of the month", "Lunch first Monday of every month at 1", "Lunch last Friday of each month", "Rent last day of every month", "Report end of every month", "Weekly review tomorrow at 9:00"] {
            XCTAssertNil(read(line).repeats, line)
            XCTAssertTrue(read(line).mentionsRepeat, line)
        }
        XCTAssertFalse(read("Yoga Tuesday").mentionsRepeat)
        XCTAssertFalse(read("Yoga every Tuesday").mentionsRepeat)
        XCTAssertEqual(read("Weekly review tomorrow at 9:00").title, "Weekly review")
    }

    /// It is read again with every letter, so it can't take longer than a frame.
    func test_aLongLine_isReadInNoTime() {
        let line = "Gym every Monday at 7 until the end of term with Ana and Bob until 5 March"
        _ = read(line)
        let start = Date()
        for _ in 0..<20 { _ = read(line) }
        XCTAssertLessThan(Date().timeIntervalSince(start) / 20, 0.016)
    }

    func test_clockChanges_keepTheTimeSaid() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        for (month, day) in [(3, 28), (10, 24)] {
            let now = calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 10))!
            let reader = EventReader(now: now, day: calendar.startOfDay(for: now), calendar: calendar)
            let start = reader.read("Brunch tomorrow at 11:30").slot.start
            XCTAssertEqual(calendar.dateComponents([.day, .hour, .minute], from: start),
                           DateComponents(day: day + 1, hour: 11, minute: 30))
            let whole = reader.read("Trip tomorrow").slot
            XCTAssertEqual(calendar.component(.hour, from: whole.end), 0)
        }
    }
}
