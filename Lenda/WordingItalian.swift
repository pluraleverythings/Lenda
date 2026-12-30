import Foundation

extension Wording {
    static let italian = Wording(
        rules: italianRules,
        evening: "cena|aperitivo|festa|cinema|concerto|teatro|discoteca|serata",
        morning: "colazione|scuola",
        toPlace: #"(?:a|al|allo|alla|ai|agli|alle|da|dal|dallo|dalla|dai|dagli|dalle|in|nel|nello|nella|nei|negli|nelle|sul|sulla|presso)\s+|(?:all|dall|nell|sull)['’]\s*"#,
        until: #"fino\s+a\w*"#,
        loose: "alle|dalle|dal|da|al|a|ore|ogni|e|il|la|di|del|della|dell['’]|entro|per")

    private static let days = ["luned[iì]": "monday", "marted[iì]": "tuesday", "mercoled[iì]": "wednesday", "gioved[iì]": "thursday",
                               "venerd[iì]": "friday", "sabat[oi]": "saturday", "domenic(?:a|he)": "sunday"]
    private static let shortDays = ["lun": "monday", "mar": "tuesday", "mer": "wednesday", "gio": "thursday", "ven": "friday", "sab": "saturday", "dom": "sunday"]
    private static let months = ["gennaio": "january", "febbraio": "february", "marzo": "march", "aprile": "april", "maggio": "may", "giugno": "june",
                                 "luglio": "july", "agosto": "august", "settembre": "september", "ottobre": "october", "novembre": "november", "dicembre": "december"]
    private static let numbers = ["due": 2, "tre": 3, "quattro": 4, "cinque": 5, "sei": 6, "sette": 7, "otto": 8, "nove": 9, "dieci": 10, "undici": 11, "dodici": 12,
                                  "tredici": 13, "quattordici": 14, "quindici": 15, "sedici": 16, "diciassette": 17, "diciotto": 18, "diciannove": 19, "venti": 20,
                                  "ventuno": 21, "ventidue": 22, "ventitre": 23, "ventitré": 23, "ventiquattro": 24, "venticinque": 25, "ventisei": 26, "ventisette": 27,
                                  "ventotto": 28, "ventinove": 29, "trenta": 30, "trentuno": 31, "trentacinque": 35, "quaranta": 40, "quarantacinque": 45,
                                  "cinquanta": 50, "cinquantacinque": 55]
    private static let parts = ["mattin": "morning", "pomerigg": "afternoon", "ser": "evening", "nott": "night"]

    private static func part(_ word: String) -> String { parts.first { word.lowercased().hasPrefix($0.key) }?.value ?? "evening" }

    /// "2 ore e mezza", in three groups.
    private static let length = #"(un['’]\s?|una?\s|mezz['’]\s?|\d+\s?)(or[ae]|h|minut[oi]|min|giorn[oi]|settiman[ae]|mes[ei]|ann[oi])(\s+e\s+mezz[ao])?"#

    private static func plainLength(_ m: ArraySlice<String>) -> String {
        let m = Array(m), amount = m[0].trimmingCharacters(in: .whitespaces).lowercased(), unit = m[1].lowercased()
        let plain = unit == "h" || unit.hasPrefix("or") ? "hour" : unit.hasPrefix("min") ? "minute" : unit.hasPrefix("g") ? "day"
            : unit.hasPrefix("s") ? "week" : unit.hasPrefix("me") ? "month" : "year"
        let count = amount.hasPrefix("mezz") ? "half an" : amount.hasPrefix("un") ? (plain == "hour" ? "an" : "a") : amount
        return "\(count) \(plain)\(Int(amount).map { $0 != 1 } == true ? "s" : "")\(m[2].isEmpty ? "" : " and a half")"
    }

    private static let italianRules: [Rule] = {
        let number = numbers.keys.sorted { $0.count > $1.count }.joined(separator: "|")
        let day = "(?:\(days.values.sorted().joined(separator: "|")))", month = "(?:\(months.values.sorted().joined(separator: "|")))"
        let near = "(?:\(day)|today|tomorrow)", date = #"(?:\#(near)|\d{1,2}\s+\#(month)(?:\s+\d{4})?|\d{1,2}/\d{1,2}(?:/\d{2,4})?)"#
        let ownDay = "(?:\(days.keys.sorted().joined(separator: "|")))"
        let ownMonth = "(?:\(months.keys.sorted().joined(separator: "|")))"
        /// Not what the number counts: "alle quattro stagioni".
        let noName = #"(?!\s+(?:stagioni|formaggi|terre|torri|porte))"#
        /// After a number that is a time or a day, and counts nothing.
        let alone = #"(?=\s*(?:$|[,;?!)])|\s+(?:e|d[ia]|del|della|in|nel|con|a|al|alla|per|fino|d?alle|ore|il|la|at|on|every|ogni|this|tonight|\#(near))\b)"#
        /// "Via 20 settembre", "Corso XX Settembre".
        let noStreet = #"(?<!\b(?:via|viale|piazza|piazzale|largo|metro)\s\d{1,2}\s)(?<!\b(?:via|viale|piazza|piazzale|largo|metro|corso)\s[ivx]{1,5}\s)"#
        /// Two groups. The hours of a clock, and not "alle 5%".
        let clock = #"(\d{1,2})(?:[:.,](\d{2}))?(?![\d:.,]*\d|\s*%)\#(noName)"#
        func time(_ m: [String], _ at: Int) -> String { m[at] == "24" ? "midnight" : "\(m[at]):\(m[at + 1].isEmpty ? "00" : m[at + 1])" }
        func digits(_ word: String) -> String { numbers[word.lowercased()].map(String.init) ?? word }

        var rules: [Rule] = [
            // MARK: Numbers, where they are about time
            Rule(#"(all|dall)['’]\s?una"#) { "\($0[1])e 1" },
            Rule(#"(verso|per|circa)\s+l['’]\s?una"#) { "\($0[1]) le 1" },
            Rule(#"(d?al)l['’]\s?1(?!\d|/|\s+(?:\#(ownMonth)|all['’]))"#) { "\($0[1])le 1" },
            Rule(#"(d?al)l['’]\s?(\d{1,2})"#) { "\($0[1]) \($0[2])" },
            Rule(#"l['’]\s?(\d{1,2})"#) { "il \($0[1])" },
            Rule(#"((?:d?alle|fino\s+alle)(?:\s+ore)?|ore|le|tra|fra|per|ogni)\s+(?-i:(\#(number))(?!\s+\p{Lu}\p{Ll}))\#(noName)"#) { "\($0[1]) \(digits($0[2]))" },
            Rule(#"(\#(number))\s+(or[ae]|minuti|giorni|settimane|mesi|anni)"#) { "\(digits($0[1])) \($0[2])" },
            Rule(#"(\#(number))(?=\s+(?:di\s+)?\#(ownMonth))"#) { digits($0[1]) },
            Rule(#"(dal|il)\s+primo(?=\s+(?:al|di\s+ogni))"#) { "\($0[1]) 1" },
            Rule(#"(\d{1,2})\s+di(?=\s+\#(ownMonth))"#) { $0[1] },
            // MARK: Clock
            Rule(#"((?:d?alle|le|ore)\s+\d{1,2})\s+(e|meno)\s+(\#(number))"#) { "\($0[1]) \($0[2]) \(digits($0[3]))" },
            Rule(#"((?:d?alle|le|ore)\s+\d{1,2})\s+e\s+(mezz[ao]|un\s+quarto|3\s+quarti|[0-5]?\d\#(alone))"#) { m in
                "\(m[1]):\(["m": "30", "u": "15"][m[2].lowercased().prefix(1)] ?? (Int(m[2]).map { String(format: "%02d", $0) } ?? "45"))"
            },
            Rule(#"((?:d?alle|le|ore)\s+)(\d{1,2})\s+meno\s+(un\s+quarto|5|10|15|20|25)"#) { m in
                let hour = Int(m[2]) ?? 1
                return "\(m[1])\(hour == 1 ? 12 : hour - 1):\(60 - (Int(m[3]) ?? 15))"
            },
            Rule(#"((?:d?alle|ore)\s+)(\d{1,2})(?:[:.,](\d{2}))?\s+d(?:i|el|ella)\s+(mattin[ao]|pomeriggio|sera|notte)"#) { m in
                if m[2] == "12", m[3].isEmpty, ["evening", "night"].contains(part(m[4])) { return m[1] + "24" }
                guard let hour = Int(m[2]), (1...11).contains(hour) else { return m[0] }
                let isEarly = part(m[4]) == "morning" || (part(m[4]) == "night" && hour < 6)
                return m[1] + String(format: "%02d:", isEarly ? hour : hour + 12) + (m[3].isEmpty ? "00" : m[3])
            },
            Rule(#"a\s+partire(?=\s+da)"#, ""),
            // Counted with the evening, twelve is the midnight after it.
            Rule(#"(?:a\s+)?mezzanotte\s+e\s+(?:mezz[ao]|30)"#, "at 12:30 in the evening"),
            Rule(#"da\s+mezzogiorno(?=\s+(?:alle|fino))"#, "dalle 12"),
            Rule(#"da\s+mezzanotte(?=\s+(?:alle|fino))"#, "dalle 00"),
            Rule(#"(?:a\s+)?mezzogiorno\s+e\s+(?:mezz[ao]|30)"#, "at 12:30"),
            Rule(#"fino\s+a\s+mezzogiorno"#, "until noon"),
            Rule(#"fino\s+a\s+mezzanotte"#, "until midnight"),
            Rule(#"(?:a\s+)?mezzogiorno"#, "at noon"),
            Rule(#"(?:a\s+)?mezzanotte"#, "at midnight"),
            // MARK: Days
            Rule(#"(?:il\s+)?\#(noStreet)primo\s+(?:di\s+)?(\#(ownMonth))"#) { "il 1 \($0[1])" },
            Rule(#"(\d{1,2})[°º]"#) { $0[1] },
            Rule(#"domani\s+l['’]\s?altro|dopo\s?domani"#, "day after tomorrow"),
            Rule("domattina", "tomorrow morning"),
            Rule("domani", "tomorrow"),
            Rule(#"stamattina|staman[ie]|questa\s+mattina|oggi\s+in\s+mattinata"#, "this morning"),
            Rule(#"(?:questo|oggi)\s+pomeriggio"#, "this afternoon"),
            Rule(#"stasera|stanotte|questa\s+(?:sera|notte)"#, "tonight"),
            Rule("oggi", "today"),
        ]
        rules += days.sorted { $0.key < $1.key }.map { name, plain in
            // Domenica is a name too, and these have one of their own.
            Rule(#"(?<!(?-i:con|da|di) (?-i:(?=D)))(?!(?<=\w )(?-i:Domenica(?:\s+\p{Lu}\p{Ll}|(?!\s+[ae]\b).*\b(?:\#(ownDay)|oggi|domani)\b)))\#(name)(?!\s+(?:sant[oa]|grass[oa]|delle\s+(?:ceneri|palme)))"#, plain)
        }
        rules += months.sorted { $0.key < $1.key }.map { Rule(noStreet + $0.key, $0.value) }
        rules += [
            Rule(#"(?<!\b(?:via|viale|piazza|largo) )(\d{1,2})\s+(gen|feb|mar|apr|mag|giu|lug|ago|set|sett|ott|nov|dic)\b\.?"#) { m in
                "\(m[1]) \(months.first { $0.key.hasPrefix(m[2].lowercased()) }?.value ?? m[2])"
            },
            // In small letters, because Gio is a name too.
            Rule(#"(?<!con )((?-i:gio)|lun|mar|mer|ven|sab|dom)\b\.?(?=\s+(?:\d|d?alle\b|ore\b|mattina|pomeriggio|sera|e\s+(?:lun|mar|mer|gio|ven|sab|dom)\b))"#) { shortDays[$0[1].lowercased()] ?? $0[1] },
            Rule(#"\#(day)\s+(\d{1,2}(?=\s+al?\s+(?:\#(day)\s+)?\d{1,2}\s+\#(month))|\d{1,2}\s+\#(month))"#) { $0[1] },
            Rule(#"(\#(day))\s+(\d{1,2})(?!\s+e\b)\#(alone)"#) { "\($0[1]) the \($0[2])th" },
            Rule(#"(\#(near)|\#(month)|\d/\d{1,2})\s+([01]?\d|2[0-3])\.([0-5]\d)(?![\d.]|\s*(?:euro|eur|dollari|sterline|kg|g|grammi|etti|litri|l|km|m|cm|metri|gradi)\b|\s*€)"#) { "\($0[1]) alle \($0[2]):\($0[3])" },
            Rule(#"(\#(near))\s+(mattina|pomeriggio|sera|notte)"#) { "\($0[1]) \(part($0[2]))" },
            // MARK: Alert
            Rule(#"(?:e\s+)?(?:(?:ricord|avvis|avvert|notific)[ai]m(?:i|elo)|(?:con\s+)?(?:un(?:a|['’])?\s*)?(?:promemoria|avviso|notifica))\s+(?:il\s+giorno|\#(length)(?:(?:\s+prima)?\s+e\s+\#(length))?)\s+prima(?!\s+d)"#) { m in
                "remind me \(m[2].isEmpty ? "1 day" : plainLength(m[1...3]))\(m[5].isEmpty ? "" : " and \(plainLength(m[4...6]))") before"
            },
            Rule(#"con\s+(?:un\s+)?(?:avviso|promemoria)\s+(?:di|a)\s+\#(length)(?:\s+prima)?"#) { "remind me \(plainLength($0[1...3])) before" },
            // MARK: Repeats
            Rule(#"(?:di|del)\s+(?:ogni\s+mese|mese)"#) { $0[0].lowercased().contains("ogni") ? "of every month" : "of the month" },
            Rule(#"(ogni\s+|il\s+)?(primo|secondo|terzo|quarto|ultimo|prima|seconda|terza|quarta|ultima)(?=\s+\#(day)\s+of)"#) { m in
                let nth = ["p": "first", "s": "second", "t": "third", "q": "fourth"][m[2].lowercased().prefix(1)] ?? "last"
                return "\(m[1].isEmpty ? "" : m[1].lowercased().hasPrefix("o") ? "every " : "the ")\(nth)"
            },
            Rule(#"il\s+(\d{1,2})(?=\s+of\s+every)"#) { "on the \($0[1])th" },
            Rule(#"(?:(?:tutti\s+i|ogni|nei)\s+)?giorn[io]\s+(?:feriali|feriale|lavorativi|lavorativo)"#, "every weekday"),
            Rule(#"(?:ogni|tutti\s+i|nei)\s+(?:weekend|week-end|fine\s+settimana)"#, "every weekend"),
            Rule(#"a\s+settimane\s+alterne|ogni\s+altra\s+settimana"#, "every other week"),
            Rule(#"quotidianamente|giornalmente|tutti\s+i\s+giorni"#, "every day"),
            Rule("settimanalmente", "every week"),
            Rule("mensilmente", "every month"),
            Rule("annualmente", "every year"),
            Rule(#"(\#(day))(?:\s*,|\s+e)\s+(?:il|i|la|le|ogni|tutti\s+i|tutte\s+le)(?=\s+\#(day))"#) { "\($0[1]) and" },
            Rule(#"tutt[ei]\s+(?:i|le|gli)\s+(settimane|mesi|anni)"#) { "every \(plainLength(["un ", $0[1], ""]).dropFirst(2))" },
            Rule(#"(?:ogni|tutt[ei]\s+(?:i|le))\s+(mattin[ae]|pomerigg(?:io|i)|ser[ae]|nott[ei])"#) { "every \(part($0[1]))" },
            Rule(#"ogni\s+2(?=\s+\#(day))"#, "every other"),
            Rule(#"ogni\s+(\d+\s+)?(giorn[oi]|settiman[ae]|mes[ei]|ann[oi])"#) { m in
                m[1].isEmpty ? "every \(plainLength(["un ", m[2], ""]).dropFirst(2))" : "every \(plainLength([m[1], m[2], ""]))"
            },
            Rule(#"(?:ogni|tutt[ei]\s+(?:i|le))(?=\s+\#(day))"#, "every"),
            // The days one works, and not from one Monday to one Friday.
            Rule(#"dal\s+(\#(day))\s+al\s+(\#(day))"#) { "every \($0[1]) to \($0[2])" },
            Rule(#"(\#(day))\s+e(?=\s+\#(day))"#) { "\($0[1]) and" },
            // MARK: From, to, on
            Rule(#"(?:(?:il|la)\s+)?(?:prossim[oa]\s+(\#(day))|(\#(day))\s+prossim[oa])"#) { "next \($0[1])\($0[2])" },
            Rule(#"quest[oa]\s+(\#(day))"#) { "this \($0[1])" },
            Rule(#"fino\s+a(?:lla)?\s+fine\s+(?:di\s+)?(\#(month))"#) { "until the end of \($0[1])" },
            Rule(#"fino\s+a(?:l|lla)?\s+(\#(date)|\#(month))"#) { "until \($0[1])" },
            // The month is that of the end, or the one before.
            Rule(#"(?:dal\s+(?=\d+\s+al\s)|(?=\d+\s*[-–]\s*\d+/\d+\#(alone)))(?<![\d/])(\d{1,2})\s*(?:al|-|–)\s*(\d{1,2})/(\d{1,2})"#) { m in
                guard let first = Int(m[1]), let last = Int(m[2]), let month = Int(m[3]) else { return m[0] }
                return "from \(first)/\(first <= last ? month : month == 1 ? 12 : month - 1) to \(last)/\(month)"
            },
            Rule(#"(?<!/)(\d{1,2}/\d{1,2})\s*[-–]\s*(\d{1,2}/\d{1,2})\#(alone)"#) { "from \($0[1]) to \($0[2])" },
            Rule(#"da(?:l|lla)?\s+(\#(date)|\d{1,2}(?=\s+al?\s+\d{1,2}\s+\#(month)))\s+a(?:l|lla)?\s+(\#(date))"#) { "from \($0[1]) to \($0[2])" },
            Rule(#"da(?:l|lla)?\s+(\#(date))"#) { "from \($0[1])" },
            Rule(#"entro\s+(?:il\s+|la\s+)?(\#(date))"#) { "by \($0[1])" },
            Rule(#"entro\s+il\s+(\d{1,2})\#(alone)"#) { "by the \($0[1])th" },
            Rule(#"per\s+(?:il\s+|la\s+)?(\#(date))"#) { "for \($0[1])" },
            Rule(#"(?:il|la|di)\s+(\#(date))"#) { "on \($0[1])" },
            Rule(#"(?<!\b(?:on|by|for|from|to|until) )(?<!/)(\d{1,2}/\d{1,2})(?=\s+(?:con|a|al|alla|da|dal|alle|dalle|in|per)\b)"#) { "on \($0[1])" },
            Rule(#"il\s+(\d{1,2})(?=\s*(?:$|,|alle\b|dalle\b|at\b))"#) { "on the \($0[1])th" },
            // MARK: Time
            Rule(#"dalle\s+(?:ore\s+)?\#(clock)\s+(?:alle|fino\s+alle)\s+(?:ore\s+)?\#(clock)"#) { "from \(time($0, 1)) to \(time($0, 3))" },
            Rule(#"dalle\s+(?:ore\s+)?\#(clock)\s+(?:a|fino\s+a|until|at)\s*(noon|midnight)"#) { "from \(time($0, 1)) to \($0[3])" },
            Rule(#"(?:tra|fra)\s+le\s+\#(clock)\s+e\s+le\s+\#(clock)"#) { "between \(time($0, 1)) and \(time($0, 3))" },
            Rule(#"(?:tra|fra)\s+le\s+\#(clock)\s+e\s+at\s+(noon|midnight)"#) { "from \(time($0, 1)) to \($0[3])" },
            Rule(#"fino\s+alle\s+(?:ore\s+)?\#(clock)"#) { "until \(time($0, 1))" },
            Rule(#"dalle\s+(?:ore\s+)?\#(clock)"#) { "from \(time($0, 1))" },
            Rule(#"(?:per|entro)\s+le\s+(?:ore\s+)?\#(clock)\#(alone)"#) { "by \(time($0, 1))" },
            Rule(#"(?:(?:verso|circa)\s+(?:al)?le|(?:intorno\s+)?alle|h\.?|ore|(?:alle|le)\s+ore)\s*(?:ore\s+)?\#(clock)"#) { "at \(time($0, 1))" },
            // Two at night is before the morning, and ten is after dinner.
            Rule(#"(at\s+[1-5]:\d\d)\s+di\s+notte"#) { "\($0[1]) in the morning" },
            Rule(#"(at\s+[\d:]+)\s+(?:circa|precise|in\s+punto)"#) { $0[1] },
            // Elsewhere it can be a name: "Corriere della Sera", "turno di notte".
            Rule(#"((?:at|to|until|from)\s+[\d:]+)\s+d(?:i|el|ella)\s+(mattin[ao]|pomeriggio|sera|notte)"#) { m in
                "\(m[1]) in the \(part(m[2]) == "night" ? "evening" : part(m[2]))"
            },
            Rule(#"(?:la|il|nel|in)\s+(?-i:(mattin(?:a|o|ata)|pomeriggio|sera|serata))"#) { "in the \(part($0[1]))" },
            // MARK: How long
            Rule(#"(?:tra|fra)\s+\#(length)"#) { "in \(plainLength($0[1...3]))" },
            Rule(#"di\s+(?=[\w'’]+\s?(?:ora|ore|h|minut[oi]|min|giorn[oi])\b)\#(length)"#) { "for \(plainLength($0[1...3]))" },
            Rule(#"per\s+\#(length)"#) { "for \(plainLength($0[1...3]))" },
            Rule("ogni", "every"),
        ]
        return rules
    }()
}
