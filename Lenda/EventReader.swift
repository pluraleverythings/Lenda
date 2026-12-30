import Foundation

/// What a line like "Lunch with Ana tomorrow at 1" says.
struct Reading: Equatable {
    var title: String
    var slot: Slot
    /// Other ways to take it, when it can be read more than one way.
    var alternatives: [Slot] = []
    var saysDay = false
    var saysTime = false
    /// Said without a time to start from.
    var length: TimeInterval?
    var repeats: Repeats?
    /// Has a word for repeating in it that wasn't understood.
    var mentionsRepeat = false
    /// Minutes before it to be told. Nil if it says nothing about that.
    var alerts: [Int]?
}

/// Reads dates and times out of a line with fixed rules, so that the same words always
/// mean the same thing. What it can't read stays in the title, where it can be seen.
/// Knows English; `Wording` puts other languages into it.
struct EventReader {
    var now: Date
    /// The day meant when the line names none.
    var day: Date
    let calendar: Calendar
    /// Whether 5/1 is the fifth of January.
    var dayFirst = DateFormatter.dateFormat(fromTemplate: "dM", options: 0, locale: .current)?.hasPrefix("d") ?? true

    /// The language it is written in, if not English.
    var wording = Wording.current

    func read(_ line: String) -> Reading {
        guard let wording else { return readPlain(line) }
        let plain = wording.plain(line)
        var reading = readPlain(plain.text)
        reading.title = plain.title(reading.title)
        return reading
    }

    private func readPlain(_ line: String) -> Reading {
        var line = Line(line)
        var reading = Reading(title: "", slot: Slot(start: day, end: day))
        let evening = line.has("dinner|supper|drinks|party|cinema|concert|theatre|theater|evening|tonight|night" + (wording.map { "|" + $0.evening } ?? ""))
        let morning = line.has("breakfast|morning|standup|stand-up|school" + (wording.map { "|" + $0.morning } ?? ""))

        // MARK: Alert
        // First, or its length would be taken for the event's.
        let howLong = #"(half\s+an|an?|the|\d{1,3}(?:\.\d)?|one|two|three|five|ten|fifteen|twenty(?:[\s-]five)?|thirty|forty[\s-]five)[\s-]*(min(?:ute)?s?|m|hours?|hrs?|h|days?|weeks?)(\s+and\s+a\s+half)?"#
        let tell = #"(?:and\s+)?(?:(?:remind|alert|notify)\s+me|(?:with\s+)?(?:an?\s+)?(?:alert|reminder))\s+"#
        let early = #"(?:before(?:hand)?|earlier|ahead|in\s+advance)"#
        // Days before "at 6" is when to be told: more than can be said here.
        let before = #"(?:(?<=day|days|week|weeks)\s+\#(early)(?!\s+at\s+(?:\d|noon|midday|midnight))|(?<!day|days|week|weeks)\s+\#(early))"#
        if let m = line.take(#"\#(tell)\#(howLong)(?:\s+before)?(?:\s+and|,)\s+\#(howLong)\#(before)"#)
            ?? line.take(#"\#(tell)\#(howLong)\#(before)"#)
            // "Every two weeks reminder" is about something else.
            ?? line.take(#"with\s+an?\s+\#(howLong)[\s-]+(?:alert|reminder)"#) {
            let words = ["one": 1, "two": 2, "three": 3, "five": 5, "ten": 10, "fifteen": 15, "twenty": 20, "twenty five": 25, "thirty": 30, "forty five": 45]
            reading.alerts = stride(from: 1, to: m.count, by: 3).map { index in
                let word = m[index]?.lowercased().replacingOccurrences(of: "-", with: " ") ?? ""
                let amount = (words[word].map(Double.init) ?? Self.amount(word)) + (m[index + 2] == nil ? 0 : 0.5)
                return Int(amount * (["h": 60, "d": 1440, "w": 10_080][m[index + 1]?.lowercased().first ?? "m"] ?? 1))
            }
            if let alerts = reading.alerts, alerts.count == 2, alerts[0] == alerts[1] { reading.alerts = [alerts[0]] }
        }

        // MARK: Repeats
        var part: String?
        /// The days of the week that were named with "every".
        var weekdays: Set<Int> = [], areNamed = false
        func number(_ text: String?) -> Int {
            guard let text = text?.lowercased() else { return 1 }
            return Int(text) ?? ["three": 3, "four": 4, "six": 6][text] ?? 2    // "other", "second", "two"
        }
        let anyDay = "(?:\(Self.dayNames)|\(Self.dayShorts))"
        let and = #"(?:\s*(?:,\s*and\b|,|/|&|-|–|\band\b|\bto\b|\bthrough\b)\s*)"#, dayPart = #"(?:\s+(morning|afternoon|evening|night))?"#
        /// "Monday, Wednesday and Friday", or "Monday to Friday".
        func named(_ text: String?) -> Set<Int> {
            let words = (text ?? "").lowercased().components(separatedBy: .letters.inverted)
            let days = words.compactMap { word in word == "and" ? nil : Self.week.firstIndex(of: String(word.prefix(3))) }
            guard days.count == 2, text?.range(of: #"-|–|\bto\b|\bthrough\b"#, options: [.regularExpression, .caseInsensitive]) != nil else {
                return Set(days.map { $0 + 1 })
            }
            return Set((0...(days[1] - days[0] + 7) % 7).map { (days[0] + $0) % 7 + 1 })
        }
        // "The first Monday of every month" is more than can be said here.
        let isNth = line.has(#"(?:first|second|third|fourth|last|\d(?:st|nd|rd|th))\s+\#(anyDay)\s+(?:(?:of|in)\s+)?(?:the|every|each)|(?:day|week|weekday|start|beginning|middle|end)\s+of\s+(?:every|each)"#)
        // Without "every" or "on", next to another day, it is part of a name: "Ruby Tuesdays tomorrow".
        let hasDay = line.has(#"^(?:(?!\b(?:from|until|till|starting)\b).)*\b(?:\#(Self.dayNames)|today|tomorrow|tonight|\d{1,2}(?:st|nd|rd|th)?\s+(?:\#(Self.monthNames)))"#)
        if isNth {
            // Left in the title.
        } else if let m = line.take(#"(?:on\s+)?(?:every|each)\s+(?:(other|second)\s+)?(\#(anyDay)s?(?:\#(and)\#(anyDay)s?)*)\#(dayPart)(?!\s+of\b)"#)
            ?? line.take(#"on\s+()((?:\#(Self.dayNames))s(?:\#(and)(?:\#(Self.dayNames))s)*)\#(dayPart)"#)
            ?? line.take(#"(?<!good |black |easter |at |tgi )()((?:\#(Self.dayNames))s(?:\#(and)(?:\#(Self.dayNames))s)*)\#(dayPart)"#, if: { _ in !hasDay }) {
            weekdays = named(m[2])
            areNamed = true
            part = m[3]?.lowercased()
            // A single one follows the day it starts on, if that is changed.
            reading.repeats = Repeats(.week, every: m[1]?.isEmpty == false ? 2 : 1, days: weekdays.count > 1 ? weekdays : [])
        } else if let m = line.take(#"(?:every|each)\s+weekday\#(dayPart)|on\s+weekdays"#) ?? line.take("()weekdays", if: { _ in !hasDay }) {
            weekdays = Repeats.weekdays
            part = m[1].flatMap { $0.isEmpty ? nil : $0.lowercased() }
            reading.repeats = Repeats(.week, days: weekdays)
        } else if line.take(#"(?:every|each)\s+weekend|(?:at|on)\s+weekends"#) ?? line.take("weekends", if: { _ in !hasDay }) != nil {
            weekdays = Repeats.weekend
            reading.repeats = Repeats(.week, days: weekdays)
        } else if let m = line.take(#"(?:of\s+)?(?:every|each)\s+(?:(other|second|[1-9]\d?|two|three|four|six)\s+)?(day|week|fortnight|month|year)s?"#) {
            let unit: Repeats.Unit = ["d": .day, "m": .month, "y": .year][m[2]?.lowercased().first ?? "w"] ?? .week
            reading.repeats = Repeats(unit, every: number(m[1]) * (m[2]?.lowercased() == "fortnight" ? 2 : 1))
        } else if let m = line.take(#"(?:every|each)\s+(morning|afternoon|evening|night)"#) {
            part = m[1]?.lowercased()
            reading.repeats = Repeats(.day)
        } else if let m = line.take(#"(daily|weekly|fortnightly|monthly|yearly|annually)(?=\s*(?:$|,|\d|(?:at|on|from|for|until|till|starting|today|tomorrow|\#(Self.dayNames))\b))"#) {
            // Not before another word, where it can be part of a name: "Weekly review".
            let word = m[1]?.lowercased() ?? ""
            reading.repeats = Repeats(["d": .day, "m": .month, "y": .year, "a": .year][word.first ?? "w"] ?? .week, every: word == "fortnightly" ? 2 : 1)
        }
        if reading.repeats?.unit == .week, weekdays.isEmpty, let m = line.take(#"(?:on\s+)?(\#(anyDay)s?(?:\#(and)\#(anyDay)s?)+)"#) {
            weekdays = named(m[1])
            areNamed = true
            reading.repeats?.days = weekdays
        }
        reading.mentionsRepeat = reading.repeats == nil
            && line.has(#"every|daily|weekly|fortnightly|monthly|yearly|each|(?:\#(Self.dayNames))s"#)
        var lasting: (count: Int, unit: Calendar.Component)?
        if reading.repeats != nil {
            reading.repeats?.until = lastDay(in: &line)
            if let m = line.take(#"for\s+(a|[1-9]\d?|two|three|four|six)\s+(week|month|year)s?"#, if: { m in
                // Not "every year for a week".
                let units = ["day", "week", "month", "year"], count = m[1] == "a" ? 1 : number(m[1])
                let step = [Repeats.Unit.day, .week, .month, .year].firstIndex(of: reading.repeats?.unit ?? .year) ?? 3
                let whole = units.firstIndex(of: m[2]?.lowercased() ?? "") ?? 0
                return whole > step || (whole == step && count > 1)
            }) {
                lasting = (m[1] == "a" ? 1 : number(m[1]), ["m": .month, "y": .year][m[2]?.lowercased().first ?? "w"] ?? .weekOfYear)
            }
        }

        // MARK: Length and "in two hours"
        var length: TimeInterval?, days = 1
        if let m = line.take(#"for\s+(half\s+an|an?|\d+(?:\.\d+)?)\s*(hours?|hrs?|h|minutes?|mins?|m|days?)(\s+and\s+a\s+half)?"#) {
            let amount = Self.amount(m[1]) + (m[3] == nil ? 0 : 0.5)
            switch m[2]?.first {
            case "d": days = max(1, Int(amount))
            case "h": length = amount * 3600
            default: length = amount * 60
            }
        }
        if let m = line.take(#"in\s+(half\s+an|an?|\d+)\s*(hours?|hrs?|minutes?|mins?)(\s+and\s+a\s+half)?"#) {
            let amount = Self.amount(m[1]) + (m[3] == nil ? 0 : 0.5)
            let wait = amount * (m[2]?.first == "h" ? 3600 : 60)
            let start = Date(timeIntervalSinceReferenceDate: ((now + wait).timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
            reading.slot = Slot(start: start, end: start + (length ?? 3600))
            (reading.saysDay, reading.saysTime) = (true, true)
            reading.title = line.title
            return reading
        }

        let today = calendar.startOfDay(for: now)
        func ahead(_ n: Int) -> Date { calendar.startOfDay(for: calendar.date(byAdding: .day, value: n, to: today) ?? today) }
        /// Days from today to the next one of that name.
        func wait(for name: String?) -> Int? {
            guard let index = name.flatMap({ Self.week.firstIndex(of: $0.prefix(3).lowercased()) }) else { return nil }
            return (index + 1 - calendar.component(.weekday, from: today) + 7) % 7
        }
        // Before times, or "from 5 to 8 February" would be hours.
        var day: Date?, isRange = true
        let suffix = "(?:st|nd|rd|th)?"
        let single = #"(?:\#(Self.dayNames)|today|tomorrow|(?:the\s+)?\d{1,2}\#(suffix)\s+(?:of\s+)?(?:\#(Self.monthNames))(?:,?\s+\d{4})?|\d{1,2}/\d{1,2}(?:/(?:\d{4}|\d{2}))?)"#
        func take(_ pattern: String, _ order: (first: Int, last: Int, month: Int)) -> (Date, Date)? {
            line.take(pattern, if: { self.span($0[order.first], $0[order.last], month: $0[order.month], year: $0[4]) != nil })
                .flatMap { span($0[order.first], $0[order.last], month: $0[order.month], year: $0[4]) }
        }
        if let (first, last) = take(#"(?:from\s+|on\s+)?(?:the\s+)?(\d{1,2})\#(suffix)\s*(?:-|–|to|until|till)\s*(?:the\s+)?(\d{1,2})\#(suffix)\s+(?:of\s+)?(\#(Self.monthNames))(?:,?\s+(\d{4}))?"#, (1, 2, 3))
            ?? take(#"(?<!\d )(?<!(?:st|nd|rd|th|of) )(?:from\s+|on\s+)?(\#(Self.monthNames))\s+(\d{1,2})\#(suffix)\s*(?:-|–|to|until|till)\s*(\d{1,2})\#(suffix)(?![\d:])(?:,?\s+(\d{4}))?"#, (2, 3, 1)) {
            day = first
            days = (calendar.dateComponents([.day], from: first, to: last).day ?? 0) + 1
        } else if let m = line.take(#"(?:from\s+)?(\#(Self.dayNames)|today|tomorrow)\s*(?:-|–|to|until|till)\s*(\#(Self.dayNames))"#), let last = wait(for: m[2]) {
            let start = wait(for: m[1]) ?? (m[1]?.lowercased() == "tomorrow" ? 1 : 0)
            day = ahead(start)
            days = (last - start + 7) % 7 + 1
        } else if let m = line.take(#"(?:(from|on)\s+)?(\#(single))\s*(?:-|–|to|until|till)\s*(\#(single))"#, if: { m in
            // "1/2 to 3/4 cup" is no date.
            (m[1] != nil || !"\(m[2] ?? "")\(m[3] ?? "")".contains("/")) && self.span(from: m[2], to: m[3]) != nil
        }),
                  let (first, last) = span(from: m[2], to: m[3]) {
            day = first
            days = (calendar.dateComponents([.day], from: first, to: last).day ?? 0) + 1
        } else {
            isRange = false
            func iso(_ m: [String?]) -> Date? {
                let numbers = m.dropFirst().compactMap { $0.flatMap { Int($0) } }
                return numbers.count == 3 ? date(day: numbers[2], month: numbers[1], year: numbers[0]) : nil
            }
            day = line.take(#"(?:(?:on|by|for)\s+)?(\d{4})-(\d{2})-(\d{2})"#, if: { iso($0) != nil }).flatMap(iso)
        }

        // MARK: Time
        let clock = #"(\d{1,2})(?:[:.](\d{2}))?\s*(am|pm|a\.m\.|p\.m\.)?|(noon|midday|midnight)"#
        // A number before a name is an address: "at 12 High Street".
        let notAddress = #"(?!\s+(?!(?:\#(Self.dayNames)|\#(Self.dayShorts)|\#(Self.monthNames)|Today|Tomorrow|Tonight|For|With|In|On)\b)(?-i:[A-Z][a-z]))"#
        // "Open until 18:00" doesn't say when it starts, so that stays in the title.
        let notEnd = "(?<!until |till )"
        var from: Clock?, to: Clock?
        let through = #"\s*(?:-|–|to|until|till)\s*"#
        let nearDay = #"(?:\#(Self.dayNames)|today|tomorrow|tonight)"#
        // Two bare numbers can be anything, unless words around them say it's a time.
        func isTime(_ m: [String?]) -> Bool { [m[2], m[3], m[4], m[6], m[7], m[8]].contains { $0 != nil } }
        // Written "at 10 to 12" can be ten minutes before, or two hours.
        var hours: (from: Clock, to: Clock)?
        if let m = line.take(#"at\s+(5|10|20|25)\s+to\s+(\d{1,2})\s*(am|pm)?(?![\d:.])"#, if: { (1...12).contains(Int($0[2] ?? "") ?? 0) }),
           let minutes = m[1].flatMap({ Int($0) }), let hour = m[2].flatMap({ Int($0) }) {
            from = Clock("\(hour == 1 ? 12 : hour - 1)", "\(60 - minutes)", hour == 12 ? nil : m[3], nil)
            if minutes <= 10, let start = Clock(m[1], nil, nil, nil), let end = Clock(m[2], nil, m[3], nil) {
                hours = (start.settled(before: end), end)
            }
        } else if let m = line.take(#"between\s+(?:\#(clock))\s+and\s+(?:\#(clock))(?![\d:/])"#)
            ?? line.take(#"(?:from|at|@)\s+(?:\#(clock))\#(through)(?:\#(clock))(?![\d:/])"#)
            ?? line.take(#"(?<![\d/.:£$€-])(?:\#(clock))\#(through)(?:\#(clock))(?![\d:/])"#, if: isTime)
            ?? line.take(#"(?<=(?:\#(nearDay)|\#(Self.monthNames)) )(?:\#(clock))\#(through)(?:\#(clock))(?![\d:/])"#)
            ?? line.take(#"(?:\#(clock))\#(through)(?:\#(clock))(?=\s+(?:on\s+)?\#(nearDay))"#)
            // The day beside them was taken out as one it repeats on.
            ?? line.take(#"(?<![\d/.:£$€-])(?:\#(clock))\#(through)(?:\#(clock))(?=\s*(?:$|,|(?:for|with|in|at|from)\b))"#, if: { _ in !weekdays.isEmpty }) {
            to = Clock(m[5], m[6], m[7], m[8])
            from = Clock(m[1], m[2], m[3], m[4])
            if let end = to { from = from?.settled(before: end) }
        } else if let m = line.take(#"(?:at|@|from|by|for)\s+(?:(\d{1,2})[:.](\d{2})\s*(am|pm|a\.m\.|p\.m\.)?|(\d{1,2})\s*(am|pm|a\.m\.|p\.m\.)|(noon|midday|midnight))"#) {
            from = Clock(m[1] ?? m[4], m[2], m[3] ?? m[5], m[6])
        } else if let m = line.take(#"(?:at|@|from|by)\s+(\d{1,2})(?![\d:./]*\d|\s*(?:%|st\b|nd\b|rd\b|th\b|\#(Self.monthNames)))\#(notAddress)"#) {
            from = Clock(m[1], nil, nil, nil)
        } else if let m = line.take(#"\#(notEnd)(?<![\d/.:£$€])(\d{1,2})(?:[:.](\d{2}))?\s*(am|pm|a\.m\.|p\.m\.)"#) {
            from = Clock(m[1], m[2], m[3], nil)
        } else if let m = line.take(#"\#(notEnd)(?<![\d/.:£$€])(\d{1,2}):(\d{2})(?![\d:])"#) {
            from = Clock(m[1], m[2], nil, nil)
        } else if let m = line.take("\(notEnd)(noon|midday|midnight)") {
            from = Clock(nil, nil, nil, m[1])
        }
        if from != nil, to == nil, let m = line.take(#"(?:until|till)\s+(?:\#(clock))"#) {
            to = Clock(m[1], m[2], m[3], m[4])
        }

        // MARK: Day
        var otherDay: Date?

        if let m = line.take(#"in\s+the\s+(morning|afternoon|evening)"#) { part = m[1] }
        if let m = line.take(#"(?<=(?:\#(Self.dayNames)|today|tomorrow) )(morning|afternoon|evening|night)"#) { part = m[1] }
        if let m = line.take(#"this\s+(morning|afternoon|evening)"#) { (part, day) = (m[1], today) }

        let namesDay = line.has(nearDay)
        let numeric = #"(\d{1,2})/(\d{1,2})(?:/(\d{4}|\d{2}))?"#
        let someDay = #"(?:\#(nearDay)|\d{1,2}\#(suffix)\s+(?:of\s+)?(?:\#(Self.monthNames))|(?:\#(Self.monthNames))\s+\d|\d{1,2}/\d)"#
        // From the day in focus, unless the line starts on another.
        let isUntil = from == nil && !line.has(#"\#(someDay).*(?:until|till)"#)
            && line.take(#"(?:until|till)(?=\s+(?:next\s+|the\s+)?\#(someDay))"#) != nil
        if day != nil {
            // "5 to 8 February", taken above.
        } else if let m = line.take(#"(?:(?:on|by|for|from)\s+)?(?:the\s+)?(\d{1,2})\#(suffix)\s+(?:of\s+)?(\#(Self.monthNames))(?:,?\s+(\d{4}))?"#, if: { self.date($0[1], month: $0[2], year: $0[3]) != nil }) {
            day = date(m[1], month: m[2], year: m[3])
        } else if let m = line.take(#"(?:(?:on|by|for|from)\s+)?(\#(Self.monthNames))\s+(?:the\s+)?(\d{1,2})\#(suffix)(?![\d:])(?:,?\s+(\d{4}))?"#, if: { self.date($0[2], month: $0[1], year: $0[3]) != nil }) {
            day = date(m[2], month: m[1], year: m[3])
        } else if let m = line.take(#"(?:on|by|for|from)\s+\#(numeric)(?![\d/])"#, if: { self.numericDate($0) != nil })
                    // Without such a word it could be a fraction: "1/2 kilo".
                    ?? line.take(#"\#(numeric)(?=\s*(?:$|,|(?:at|from|for|with|in)\b|\d))"#, if: { self.numericDate($0) != nil })
                    ?? line.take(#"^\s*\#(numeric)(?=\s)"#, if: { from != nil && !namesDay && self.numericDate($0) != nil }) {
            day = numericDate(m)
        } else if let m = line.take(#"(?:(?:on|by|for|from)\s+)?the\s+(\d{1,2})(?:st|nd|rd|th)"#), let number = m[1].flatMap({ Int($0) }) {
            day = (0..<62).lazy.map(ahead).first { calendar.component(.day, from: $0) == number }
        }
        // "A week from Tuesday", "a week on Friday": seven days after the rest.
        let weekLater = line.take(#"(?:a\s+)?week\s+(?:from|on)(?=\s+(?:today|tomorrow|\#(Self.dayNames)))"#) != nil
        if line.take(#"(?:the\s+)?day\s+after\s+tomorrow"#) != nil {
            day = day ?? ahead(2)
        } else if line.take(#"(?:(?:by|for|from)\s+)?tomorrow"#) != nil {
            day = day ?? ahead(1)
        } else if line.take(#"(?:(?:by|for|from)\s+)?today"#) != nil {
            day = day ?? today
        } else if line.take(#"(?:for\s+)?tonight"#) != nil {
            day = day ?? today
            part = "night"
        } else if let m = line.take(#"in\s+(an?|\d+)\s+(days?|weeks?)"#) {
            day = day ?? ahead(Int(Self.amount(m[1])) * (m[2]?.first == "w" ? 7 : 1))
        } else if let m = line.take(#"(?<!good |black |easter |at |tgi )(?:(?:by|for|from)\s+)?(?:(on|next|this|every|each|by|from)\s+)?(\#(Self.dayNames))s?"#)
                    ?? line.take(#"(on|next|this|every|each)\s+(\#(Self.dayShorts))"#)
                    ?? line.take(#"()(\#(Self.dayShorts))(?=\s*(?:$|,|at\b))"#),
                  let wait = wait(for: m[2]) {
            if day != nil {
                // A date says more than the weekday beside it.
            } else if m[1]?.lowercased() == "next" {
                // People mean either the coming one or the one in next week.
                let coming = wait == 0 ? 7 : wait
                let thisWeek = calendar.isDate(ahead(coming), equalTo: today, toGranularity: .weekOfYear)
                day = ahead(thisWeek ? coming + 7 : coming)
                otherDay = ahead(thisWeek ? coming : coming + 7)
            } else if wait == 0 {
                day = today
                otherDay = ahead(7)
            } else {
                day = ahead(wait)
            }
        }
        if weekLater {
            day = day.flatMap { calendar.date(byAdding: .day, value: 7, to: $0) }
            otherDay = nil
        }
        reading.saysDay = day != nil
        reading.saysTime = from != nil
        var chosen = calendar.startOfDay(for: day ?? self.day)
        if !weekdays.isEmpty {
            let from = day ?? (areNamed ? today : chosen)    // like a day named by itself
            chosen = Slot(start: from, end: from).onto(weekdays, in: calendar).start
        }
        if let lasting, reading.repeats?.until == nil, let end = calendar.date(byAdding: lasting.unit, value: lasting.count, to: chosen) {
            reading.repeats?.until = calendar.date(byAdding: .day, value: -1, to: end)
        }
        // "Every day from 5 to 8 February" is one day at a time.
        if days > 1, let repeats = reading.repeats, repeats.unit == .day || (isRange && !weekdays.isEmpty) {
            reading.repeats?.until = repeats.until ?? calendar.date(byAdding: .day, value: days - 1, to: day ?? chosen)
            days = 1
        }
        // "Monday to Friday from 9 to 5" is on each of them.
        if days > 1, isRange, to != nil, reading.repeats == nil {
            reading.repeats = Repeats(.day, until: calendar.date(byAdding: .day, value: days - 1, to: chosen))
            days = 1
        }

        // MARK: Together
        func slot(_ day: Date, _ from: Clock, _ to: Clock?) -> Slot {
            var slot = oneDay(day, from, to)
            // "From 5 to 7 January at 9" goes on to the last day.
            slot.end = calendar.date(byAdding: .day, value: days - 1, to: slot.end) ?? slot.end
            return slot
        }
        func oneDay(_ day: Date, _ from: Clock, _ to: Clock?) -> Slot {
            let start = time(from, on: day)
            guard var to else { return Slot(start: start, end: start + (length ?? 3600)) }
            if to.isBareTwelve, from.hour >= 12 { to.hour = 24 }
            var end = time(to, on: day)
            if end <= start, to.isOpen, to.hour < 12 { end = time(to.later, on: day) }
            if end <= start {
                end = calendar.date(byAdding: .day, value: 1, to: time(to, on: day)) ?? start + 3600
            }
            return Slot(start: start, end: end)
        }

        if var from {
            var others: [Slot] = []
            // Twelve at night is the midnight after it.
            if from.hour == 12, part == "evening" || part == "night" { from.hour = 24 }
            // So are the small hours, unless they have begun.
            let isLateNow = calendar.isDate(chosen, inSameDayAs: now) && calendar.component(.hour, from: now) < 5
            if part == "night", from.isOpen, from.hour < 5 {
                // Its days would be others.
                if reading.repeats == nil { others.append(slot(chosen, from.later, to)) }
                if !isLateNow { from.hour += 24 }
                from.isOpen = false
            }
            if from.isOpen {
                // Five to eleven could be either half of the day.
                let isLate = part.map { $0 != "morning" } ?? (evening || (!morning && from.hour < 8))
                var other = from
                if isLate || (part != "morning" && from.hour < 5) { from = from.later } else { other = from.later }
                // At ten in the morning, "at 9" today is tonight, unless there are more days to come.
                if part == nil, reading.repeats == nil, calendar.isDate(chosen, inSameDayAs: now), time(from, on: chosen) < now, time(other, on: chosen) > now {
                    swap(&from, &other)
                }
                if part == nil, (5...11).contains(min(from.hour, other.hour)), other != from { others.append(slot(chosen, other, to)) }
            }
            // "Every Friday and Saturday night at 1" is on Saturdays and Sundays.
            if from.hour >= 24, let days = reading.repeats?.days { reading.repeats?.days = Set(days.map { $0 % 7 + 1 }) }
            reading.slot = slot(chosen, from, to)
            if let otherDay { others.append(slot(otherDay, from, to)) }
            if reading.slot.start < now, calendar.isDate(chosen, inSameDayAs: now) {
                let next = Slot(start: ahead(1), end: ahead(1)).onto(weekdays, in: calendar).start
                others.append(slot(next, from, to))
            }
            if let hours { others.append(slot(chosen, hours.from, hours.to)) }
            reading.alternatives = others
        } else if let part {
            let hour = ["morning": 9, "afternoon": 14][part] ?? 19
            reading.slot = slot(chosen, Clock(hour: hour), nil)
            reading.alternatives = [wholeDays(chosen, 1)]
        } else if let length {
            // A length without a time: at the next full hour, or nine on another day.
            let hour = calendar.isDate(chosen, inSameDayAs: now) ? calendar.component(.hour, from: now) + 1 : 9
            let start = time(Clock(hour: hour), on: chosen)
            reading.slot = Slot(start: start, end: start + length)
            reading.length = length
            reading.alternatives = [wholeDays(chosen, 1)]
        } else if isUntil, chosen > self.day {
            reading.slot = wholeDays(self.day, (calendar.dateComponents([.day], from: self.day, to: chosen).day ?? 0) + 1)
        } else {
            reading.slot = wholeDays(chosen, days)
            if let otherDay { reading.alternatives = [wholeDays(otherDay, days)] }
        }
        reading.title = line.title
        return reading
    }

    // MARK: - Dates

    /// Takes out up to when something repeats: as many of the words after "until" as are a day and nothing more.
    private func lastDay(in line: inout Line) -> Date? {
        // "To" only from another date: "from 1 February to 3 March", and not "from 5 to 8 February".
        let until = line.has(#"from\s+.*\s+to"#) ? #"(?:until|till|(?<!\d |\dst |\dnd |\drd |\dth )to)"# : "(?:until|till)"
        if let m = line.take(#"\#(until)\s+(?:the\s+)?(?:end\s+of\s+)?(\#(Self.monthNames))(?:\s+(\d{4}))?(?!\s+\d)"#),
           // This month's first day has gone by, but not its last.
           let first = m[2] == nil && Self.months.firstIndex(of: m[1]?.prefix(3).lowercased() ?? "") == calendar.component(.month, from: now) - 1
            ? now : date("1", month: m[1], year: m[2]), let month = calendar.dateInterval(of: .month, for: first) {
            return calendar.startOfDay(for: month.end - 1)
        }
        for count in stride(from: 5, through: 1, by: -1) {
            var last: Date?
            if line.take(#"\#(until)\s+(\S+(?:\s+(?!until\b|till\b)\S+){\#(count - 1)})"#, if: { words in
                last = onlyDay(words[1])
                return last != nil
            }) != nil { return last }
        }
        return nil
    }

    private func wholeDays(_ first: Date, _ count: Int) -> Slot {
        Slot(start: first, end: calendar.startOfDay(for: calendar.date(byAdding: .day, value: count, to: first) ?? first + 86_400),
             isAllDay: true)
    }

    private func time(_ clock: Clock, on day: Date) -> Date {
        let day = clock.hour < 24 ? day : calendar.date(byAdding: .day, value: 1, to: day) ?? day
        return calendar.date(bySettingHour: clock.hour % 24, minute: clock.minute, second: 0, of: day) ?? day
    }

    /// Without a year, the next time that date comes round. Nil if there is no such date.
    private func date(_ day: String?, month: String?, year: String?) -> Date? {
        guard let day = day.flatMap({ Int($0) }), let name = month?.prefix(3).lowercased(),
              let month = Self.months.firstIndex(of: name) else { return nil }
        return date(day: day, month: month + 1, year: year.flatMap { Int($0) })
    }

    /// "27-30 December", or "28 to 3 January" across the turn of a month.
    private func span(_ first: String?, _ last: String?, month: String?, year: String?) -> (Date, Date)? {
        guard let first = first.flatMap({ Int($0) }), let end = date(last, month: month, year: year) else { return nil }
        let sameMonth = first <= calendar.component(.day, from: end)
        guard let near = calendar.date(byAdding: .month, value: sameMonth ? 0 : -1, to: end) else { return nil }
        let parts = calendar.dateComponents([.year, .month], from: near)
        guard let start = calendar.date(from: DateComponents(year: parts.year, month: parts.month, day: first)),
              calendar.component(.day, from: start) == first else { return nil }
        return (calendar.startOfDay(for: start), end)
    }

    /// "28 December to 3 January", or "tomorrow to 5/1", each a day by itself.
    private func span(from first: String?, to last: String?) -> (Date, Date)? {
        guard let first = onlyDay(first), let last = onlyDay(last) else { return nil }
        func moved(_ years: Int) -> Date { calendar.date(byAdding: .year, value: years, to: first) ?? first }
        // Begun last year, or the year was only said at the end.
        let years = first > last ? -1 : (0...8).last { moved($0) <= last } ?? 0
        return moved(years) <= last ? (moved(years), last) : nil
    }

    /// The day, of words that say one and nothing more.
    private func onlyDay(_ words: String?) -> Date? {
        let day = readPlain(words ?? "")
        guard day.saysDay, !day.saysTime, day.title.isEmpty, day.repeats == nil, day.slot == wholeDays(day.slot.start, 1) else { return nil }
        return calendar.startOfDay(for: day.slot.start)
    }

    private func numericDate(_ m: [String?]) -> Date? {
        guard let a = m[1].flatMap({ Int($0) }), let b = m[2].flatMap({ Int($0) }) else { return nil }
        let year = m[3].flatMap { Int($0) }.map { $0 < 100 ? 2000 + $0 : $0 }
        return dayFirst ? date(day: a, month: b, year: year) : date(day: b, month: a, year: year)
    }

    private func date(day: Int, month: Int, year: Int?) -> Date? {
        let thisYear = calendar.component(.year, from: now)
        // Up to eight years, for the 29th of February.
        for candidate in year.map({ [$0] }) ?? Array(thisYear...thisYear + 8) {
            let parts = DateComponents(year: candidate, month: month, day: day)
            guard let date = calendar.date(from: parts), calendar.component(.day, from: date) == day,
                  calendar.component(.month, from: date) == month else { continue }
            if year != nil || date >= calendar.startOfDay(for: now) { return calendar.startOfDay(for: date) }
        }
        return nil
    }

    // MARK: - Words

    private static func amount(_ text: String?) -> Double {
        guard let text = text?.lowercased() else { return 1 }
        return text.hasPrefix("half") ? 0.5 : Double(text) ?? 1
    }

    private static let week = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]
    private static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
    private static let dayNames = "monday|tuesday|wednesday|thursday|friday|saturday|sunday"
    private static let dayShorts = "mon|tues?|wed|thu(?:rs?)?|fri|sat|sun"
    private static let monthNames = "jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?"
}

/// A time of day as written.
private struct Clock: Equatable {
    /// 24 is the midnight that ends the day.
    var hour: Int
    var minute = 0
    /// Could be either half of the day.
    var isOpen = false
    /// Noon or midnight.
    var isBareTwelve = false

    init(hour: Int) { self.hour = hour }

    init?(_ hour: String?, _ minute: String?, _ half: String?, _ word: String?) {
        if let word = word?.lowercased() {
            self.hour = word == "midnight" ? 24 : 12
            return
        }
        guard let digits = hour, let number = Int(digits), number < 24 else { return nil }
        let minute = minute.flatMap { Int($0) } ?? 0
        guard minute < 60 else { return nil }
        self.hour = number
        self.minute = minute
        if let half = half?.lowercased().first {
            guard (1...12).contains(number) else { return }
            self.hour = number % 12 + (half == "p" ? 12 : 0)
        } else {
            isOpen = (1...11).contains(number) && !digits.hasPrefix("0")
            isBareTwelve = number == 12
        }
    }

    var later: Clock {
        var copy = self
        if copy.hour < 12 { copy.hour += 12 }
        copy.isOpen = false
        return copy
    }

    /// In "6-8pm" the half of the day follows from the end. "11-1pm" starts in the morning, and
    /// "10-2am" the evening before. Left open when the end is too.
    func settled(before end: Clock) -> Clock {
        guard !end.isOpen, !end.isBareTwelve, end.hour != 24 else { return self }
        let last = end.hour * 60 + end.minute
        var copy = self
        if isBareTwelve, last < 12 * 60 {
            copy.hour = 24
        } else if isOpen {
            if later.hour * 60 + minute < last || hour * 60 + minute >= last { copy = later }
            copy.isOpen = false
        }
        return copy
    }
}

/// The words of a line, from which what has been understood is taken out.
private struct Line {
    private var text: String

    init(_ text: String) {
        self.text = text
        replace(#"\b(?:one|1)(?: to |-to-|-)(?:one|1)\b(?!\s*[ap]m|[:.]\d)"#, "1:1")
        // As spoken: "half past three", "at one".
        let hours = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve"]
        for (index, word) in hours.enumerated() {
            replace(#"(?<=\b(?:at|past|to|from|until|till|in|for|between|and|by|half) )(?-i:\#(word))(?=\s*(?:$|[,.?!]|am\b|pm\b|o.?clock|to\b|until\b|till\b|and\b|on\b|in\b|for\b|with\b|today|tonight|tomorrow|next|this|thirty|fifteen|forty|hours?|minutes?|days?|weeks?|\w+day\b))"#, "\(index + 1)")
            replace(#"\b(?-i:\#(word))(?=\s*(?:am|pm|o.?clock)\b)"#, "\(index + 1)")
        }
        replace(#"(?<=\b\d{1,2}) thirty\b"#, ":30")
        replace(#"(?<=\b\d{1,2}) fifteen\b"#, ":15")
        replace(#"(?<=\b\d{1,2}) forty[ -]five\b"#, ":45")
        replace(#"\s*o.?clock\b"#, "")
        replace(#"\bat half (\d{1,2})\b"#, "at $1:30")
        for (word, minutes) in [("twenty[ -]five", 25), ("twenty", 20), ("ten", 10), ("five", 5)] {
            replace(#"\b(?:\#(word)|\#(minutes))(?: minutes)? past (\d{1,2})\b"#, String(format: "$1:%02d", minutes))
            // The digits stay as they are: "at 10 to 12" can also be two hours.
            replace(#"\bat \#(word)(?: minutes)? to (?=\d)"#, "at \(minutes) to ")
        }
        replace(#"\b(?:a\s+)?(?:half\s+past)\s+(\d{1,2})\b"#, "$1:30")
        replace(#"\b(?:a\s+)?(?:quarter\s+past)\s+(\d{1,2})\b"#, "$1:15")
        for hour in 1...12 { replace(#"\b(?:a\s+)?quarter\s+to\s+\#(hour)\b"#, "\(hour == 1 ? 12 : hour - 1):45") }
    }

    func has(_ words: String) -> Bool {
        EventReader.regex(#"\b(?:\#(words))\b"#)?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    /// Takes the first match out, and returns it with its groups.
    mutating func take(_ pattern: String, if isValid: ([String?]) -> Bool = { _ in true }) -> [String?]? {
        guard let regex = EventReader.regex(#"(?<!\w)(?:\#(pattern))(?![\w'’])"#) else { return nil }
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            let groups = (0..<match.numberOfRanges).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } }
            guard isValid(groups), let range = Range(match.range, in: text) else { continue }
            text.replaceSubrange(range, with: " ")
            return groups
        }
        return nil
    }

    /// What's left, tidied up.
    var title: String {
        var rest = self
        rest.replace(#"\(\s+\)"#, "")    // what was in them was taken out
        rest.replace(#"\s+"#, " ")
        rest.replace(#"\s+([,.;:?!])"#, "$1")
        rest.replace(",+", ",")
        rest.replace(#"^[\s,.;:\-–]+|[\s,;:.\-–]+$"#, "")
        // Words that led up to a time.
        rest.replace(#"(?:\s+(?:at|from|@|every|each|starting|and))+$"#, "")
        rest.replace(#"[\s,;:.\-–]+$"#, "")
        return rest.text.prefix(1).uppercased() + rest.text.dropFirst()
    }

    private mutating func replace(_ pattern: String, _ replacement: String) {
        guard let regex = EventReader.regex(pattern) else { return }
        text = regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: replacement)
    }
}

extension EventReader {
    /// Kept, because making them takes far longer than using them, and a line is read with every letter.
    private static let made = NSCache<NSString, NSRegularExpression>()

    static func regex(_ pattern: String) -> NSRegularExpression? {
        if let regex = made.object(forKey: pattern as NSString) { return regex }
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else {
            assertionFailure("Bad pattern: \(pattern)")
            return nil
        }
        made.setObject(regex, forKey: pattern as NSString)
        return regex
    }
}
