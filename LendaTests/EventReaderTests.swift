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
            let e = c.dateComponents([.hour, .minute], from: slot.end)
            let day = "\(d.day!)/\(d.month!)"
            if slot.isAllDay { return "\(day)+\(c.dateComponents([.day], from: slot.start, to: slot.end).day!)" }
            return String(format: "%@ %02d:%02d-%02d:%02d", day, d.hour!, d.minute!, e.hour!, e.minute!)
        }
        return ([text(r.slot)] + r.alternatives.map { "?" + text($0) } + [r.title]).joined(separator: " ")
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

    func test_repeats_areNoticed() {
        XCTAssertEqual(summary(read("Yoga every Tuesday at 6pm")), "29/12 18:00-19:00 Yoga")
        XCTAssertTrue(read("Yoga every Tuesday at 6pm").repeats)
        XCTAssertFalse(read("Yoga Tuesday").repeats)
        XCTAssertEqual(summary(read("Yoga Tuesdays at 6pm")), "29/12 18:00-19:00 Yoga")
        XCTAssertTrue(read("Yoga Tuesdays at 6pm").repeats)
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
