import XCTest
@testable import Lenda

@MainActor
final class EventDraftTests: XCTestCase {
    private let home = EventCalendar(id: "home", title: "Home", cgColor: nil)

    /// Now is Monday 28 December 2026, 10:20, with that day in focus.
    private func draft(_ line: String) -> EventDraft {
        let reader = EventReader(now: TestDate.date(year: 2026, month: 12, day: 28, hour: 10, minute: 20),
                                 day: TestDate.date(year: 2026, month: 12, day: 28), calendar: TestDate.mondayCalendar)
        let draft = EventDraft(reader: reader, calendar: home)
        draft.line = line
        return draft
    }

    private func start(_ draft: EventDraft) -> DateComponents {
        TestDate.calendar.dateComponents([.day, .hour, .minute], from: draft.slot.start)
    }

    func test_nothingToSave_untilThereIsALineAndACalendar() {
        let draft = draft(" ")
        XCTAssertNil(draft.event)
        draft.line = "Lunch"
        XCTAssertEqual(draft.event?.title, "Lunch")
        draft.calendar = nil
        XCTAssertNil(draft.event)
    }

    func test_pickedTime_holdsUntilTheLineSaysAnother() {
        let draft = draft("Lunch tomorrow at 1pm")
        draft.picked = Slot(start: draft.slot.start + 3600, end: draft.slot.end + 3600)
        draft.line = "Lunch with Ana tomorrow at 1pm"
        XCTAssertEqual(start(draft).hour, 14)
        draft.line = "Lunch with Ana tomorrow at 3pm"
        XCTAssertEqual(start(draft).hour, 15)
    }

    /// At "Drinks with fri" the line says Friday, for a moment.
    func test_timePointedAt_outlivesAWordHalfWritten() {
        let draft = draft("")
        let tuesday = TestDate.date(year: 2026, month: 12, day: 29, hour: 15)
        let slot = Slot(start: tuesday, end: tuesday + 3600)
        draft.point(at: slot)
        for letter in "Drinks with fri" { draft.line.append(letter) }
        XCTAssertNotEqual(draft.slot, slot)
        for letter in "ends" { draft.line.append(letter) }
        XCTAssertEqual(draft.slot, slot)
        draft.line = "Call for 30 minutes"
        XCTAssertEqual(draft.slot, Slot(start: tuesday, end: tuesday + 1800))
        draft.line = "Call at 4pm"    // on the day pointed at
        XCTAssertEqual(start(draft), DateComponents(day: 29, hour: 16, minute: 0))
    }

    func test_choosingAnAlternative_canBeTakenBack() {
        let draft = draft("Dinner tomorrow at 8")
        let first = draft.slot
        draft.picked = draft.alternatives[0]
        XCTAssertEqual(start(draft).hour, 8)
        XCTAssertEqual(draft.alternatives, [first])
    }

    func test_hints_areOnlyOffered_andNeverMoveTheEvent() {
        let draft = draft("Lunch with Ana at Rosa's straight after New Year")
        let before = draft.slot
        draft.apply(.init(place: "Rosa's", when: "straight after New Year", whenPlainly: "2 January at 1 pm"), to: draft.line)
        XCTAssertEqual(draft.slot, before)
        XCTAssertEqual(draft.title, "Lunch with Ana at Rosa's straight after New Year")

        draft.picked = draft.alternatives.first
        XCTAssertEqual(start(draft).day, 2)
        XCTAssertEqual(draft.title, "Lunch with Ana")
        XCTAssertEqual(draft.event?.location, "Rosa's")
        draft.picked = draft.alternatives.first    // and back
        XCTAssertEqual(draft.slot, before)
    }

    func test_hints_aboutWordsTheRulesUnderstood_areIgnored() {
        for (line, when, plainly) in [("Lunch tomorrow", "tomorrow", "tomorrow at 12 pm"),
                                      ("Lunch at 1", "at 1", "today at 1 pm"),
                                      ("Anna's birthday 5 January", "5 January", "5 January at 9 am"),
                                      ("Lunch tomorrow at 1pm", "next month", "5 January")] {
            let draft = draft(line)
            let before = draft.event, others = draft.alternatives
            draft.apply(.init(place: "Paris", when: when, whenPlainly: plainly), to: line)
            XCTAssertEqual(draft.event, before, line)
            XCTAssertEqual(draft.alternatives, others, line)
        }
    }

    func test_place_isOnlyOneThatEndsTheTitle() {
        for (line, place) in [("Dinner at noon", "noon"), ("Lunch at Rosa's tomorrow", "Rosa's tomorrow")] {
            let draft = draft(line)
            let before = draft.event
            draft.apply(.init(place: place), to: line)
            XCTAssertEqual(draft.event, before, line)
        }
    }

    func test_hintThatTakesTheWholeLine_leavesTheTitle() {
        let draft = draft("Lunch with Ana after New Year")
        draft.apply(.init(when: "Lunch with Ana after New Year", whenPlainly: "2 January at 1 pm"), to: draft.line)
        draft.picked = draft.alternatives.first
        XCTAssertEqual(draft.title, "Lunch with Ana after New Year")
    }

    func test_tomorrow_countsFromWhenItWasWritten() {
        var now = TestDate.date(year: 2026, month: 12, day: 28, hour: 23, minute: 50)
        let reader = EventReader(now: now, day: TestDate.date(year: 2026, month: 12, day: 28), calendar: TestDate.mondayCalendar)
        let draft = EventDraft(reader: reader, calendar: home, clock: { now })
        now += 1200
        draft.line = "Lunch tomorrow"
        XCTAssertEqual(start(draft).day, 30)
    }

    func test_hintsForAnEarlierLine_areIgnored() {
        let draft = draft("Lunch at Rosa's")
        draft.apply(.init(place: "Rosa's"), to: "Lunch at Rosa")
        XCTAssertEqual(draft.title, "Lunch at Rosa's")
        XCTAssertNil(draft.place)
    }

    func test_repeats_fromTheLine_orByHand_untilTheLineSaysAnother() {
        let draft = draft("Yoga every Tuesday at 6pm")
        XCTAssertEqual(draft.event?.repeats, Repeats(.week))
        draft.repeats = Repeats(.month)
        draft.line = "Yoga with Ana every Tuesday at 6pm"
        XCTAssertEqual(draft.event?.repeats, Repeats(.month))
        draft.repeats = nil
        XCTAssertNil(draft.event?.repeats)
        draft.line = "Yoga with Ana every day at 6pm"
        XCTAssertEqual(draft.event?.repeats, Repeats(.day))
    }

    func test_repeats_startOnADayTheyFallOn_andNeverEndBeforeIt() {
        let draft = draft("Standup Saturday at 9:00")
        draft.repeats = Repeats(.week, days: [2, 3, 4, 5, 6], until: TestDate.date(year: 2026, month: 12, day: 29))
        XCTAssertEqual(draft.slot.start, TestDate.date(year: 2027, month: 1, day: 4, hour: 9))
        XCTAssertEqual(draft.slot.end, TestDate.date(year: 2027, month: 1, day: 4, hour: 10))
        XCTAssertEqual(draft.repeats?.until, TestDate.date(year: 2027, month: 1, day: 4))
    }

    func test_alerts_areTheUsualOnes_untilTheLineOrAHandSaysOthers() {
        let draft = draft("Dentist tomorrow at 3pm")
        XCTAssertNil(draft.event?.alerts)
        draft.alerts = []
        XCTAssertEqual(draft.event?.alerts, [])    // none at all isn't the same as the usual
        draft.alerts = [10, 1440]
        draft.line = "Dentist in town tomorrow at 3pm"
        XCTAssertEqual(draft.event?.alerts, [10, 1440])
        draft.line = "Dentist in town tomorrow at 3pm, remind me 1 hour before"
        XCTAssertEqual(draft.event?.alerts, [60])
        XCTAssertEqual(draft.title, "Dentist in town")
    }

    func test_noAlert_holdsWhenItGetsATime() {
        let draft = draft("Dentist tomorrow")
        draft.alerts = []
        draft.line = "Dentist tomorrow at 3pm"
        XCTAssertEqual(draft.event?.alerts, [])
    }

    func test_alerts_forWholeDays_areInTheMorning() {
        let draft = draft("Rent tomorrow remind me the day before")
        XCTAssertEqual(draft.alerts, [900])
        draft.alerts = [-540]
        XCTAssertEqual(draft.alerts, [-540])
        // Nine in the morning says nothing about an event with a time.
        draft.picked = Slot(start: draft.slot.start + 36_000, end: draft.slot.start + 39_600)
        XCTAssertEqual(draft.alerts, [1440])
    }

    func test_alerts_inWords() {
        func text(_ minutes: Int, _ isAllDay: Bool = false) -> String { Alert.text(minutes, isAllDay: isAllDay, calendar: .current) }
        let nine = Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: 9))!.formatted(.clockTime)
        XCTAssertEqual(Alert.usual(isAllDay: false).map { text($0) },
                       ["when it starts", "5 minutes before", "10 minutes before", "15 minutes before", "30 minutes before", "1 hour before",
                        "2 hours before", "1 day before", "2 days before", "1 week before"])
        XCTAssertEqual(Alert.usual(isAllDay: true).map { text($0, true) },
                       ["on the day at \(nine)", "1 day before at \(nine)", "2 days before at \(nine)", "1 week before at \(nine)"])
    }

    func test_aCopy_keepsItsName_untilItIsWrittenOn() {
        let draft = draft("")
        let slot = Slot(start: TestDate.date(year: 2026, month: 12, day: 29, hour: 14), end: TestDate.date(year: 2026, month: 12, day: 29, hour: 14, minute: 30))
        let work = EventCalendar(id: "work", title: "Work", cgColor: nil)
        // Its name has all that a line can say.
        let event = NewEvent(title: "Daily review every Friday at 9, remind me 1 hour before", slot: slot, location: "Room 4", calendarID: "work",
                             alerts: [], notes: "Slides", url: URL(string: "https://example.com"))
        draft.copy(event, to: work)
        XCTAssertEqual(draft.event, event)
        XCTAssertEqual(draft.alternatives, [])
        let later = Slot(start: slot.start + 86_400, end: slot.end + 86_400)
        draft.picked = later
        XCTAssertEqual(draft.event?.slot, later)
        draft.line = "Planning tomorrow at 3pm"
        XCTAssertEqual(draft.event?.title, "Planning")
        XCTAssertEqual(draft.event?.slot.start, TestDate.date(year: 2026, month: 12, day: 29, hour: 15))
        XCTAssertEqual(draft.event?.location, "Room 4")
        draft.copy(NewEvent(title: "1:1", slot: slot.wholeDays(in: TestDate.calendar), calendarID: "gone"), to: nil)
        XCTAssertEqual(draft.event?.slot.isAllDay, true)
        XCTAssertEqual(draft.calendar, work)
    }

    func test_aCopy_movesOnByADayAWeekOrAMonth() {
        let draft = draft(""), start = TestDate.date(year: 2026, month: 12, day: 30, hour: 23)
        draft.copy(NewEvent(title: "Tea", slot: Slot(start: start, end: start + 7200), calendarID: "work"), to: nil)
        for (unit, month, day) in [(Calendar.Component.day, 12, 31), (.month, 1, 31), (.month, 2, 28), (.weekOfYear, 3, 7), (.day, 3, 8)] {
            draft.move(by: unit)
            let next = TestDate.date(year: month == 12 ? 2026 : 2027, month: month, day: day, hour: 23)
            XCTAssertEqual(draft.slot, Slot(start: next, end: next + 7200))
        }
    }

    func test_repeats_inWords() {
        func text(_ repeats: Repeats) -> String { repeats.text(in: TestDate.mondayCalendar) }
        XCTAssertEqual(text(Repeats(.week, days: Repeats.weekdays)), "every weekday")
        XCTAssertEqual(text(Repeats(.week, days: [1, 3])), "Tue and Sun")
        XCTAssertEqual(text(Repeats(.week, every: 2, days: [3, 5])), "every 2 weeks, Tue and Thu")
        XCTAssertEqual(text(Repeats(.month, every: 3)), "every 3 months")
    }
}
