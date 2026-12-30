import XCTest
@testable import Lenda

/// Each line of another language says the same as one in English. Now is Monday 28 December 2026,
/// 10:20, and Wednesday the 30th is in focus.
final class WordingTests: XCTestCase {
    private func read(_ line: String, _ wording: Wording?) -> Reading {
        EventReader(now: TestDate.date(year: 2026, month: 12, day: 28, hour: 10, minute: 20),
                    day: TestDate.date(year: 2026, month: 12, day: 30),
                    calendar: TestDate.mondayCalendar, dayFirst: true, wording: wording).read(line)
    }

    private func check(_ lines: [(String, String, String)], in wording: Wording) {
        for (line, english, title) in lines {
            var expected = read(english, nil)
            expected.title = title
            XCTAssertEqual(read(line, wording), expected, line)
        }
    }

    func test_italian() {
        check([
            // Day and time
            ("Pranzo con Ana domani alle 13", "x tomorrow at 13:00", "Pranzo con Ana"),
            ("pranzo con Ana domani all'una", "x tomorrow at 1", "Pranzo con Ana"),
            ("Cena con Ana domani alle 8", "dinner tomorrow at 8", "Cena con Ana"),
            ("Colazione domani alle 8", "breakfast tomorrow at 8", "Colazione"),
            ("Dentista venerdì alle 15.30", "x Friday at 15:30", "Dentista"),
            ("Dentista venerdi ore 15", "x Friday at 15:00", "Dentista"),
            ("Dentista gio alle 15", "x Thursday at 15:00", "Dentista"),
            ("Chiamare la banca domani alle tre e mezza", "x tomorrow at 3:30", "Chiamare la banca"),
            ("Riunione alle 9 e un quarto", "x at 9:15", "Riunione"),
            ("Riunione alle 9 meno un quarto", "x at 8:45", "Riunione"),
            ("Riunione alle quattro meno dieci", "x at 3:50", "Riunione"),
            ("Pranzo a mezzogiorno di venerdì", "x at noon on Friday", "Pranzo"),
            ("Pranzo a mezzogiorno e mezzo", "x at 12:30", "Pranzo"),
            ("Treno verso le 21:15", "x at 21:15", "Treno"),
            ("Corsa domani alle 8 di sera", "x tomorrow at 8 in the evening", "Corsa"),
            ("Volo domani alle 2 di notte", "x tomorrow at 2 in the morning", "Volo"),
            ("Corsa domani mattina alle 7", "x tomorrow morning at 7", "Corsa"),
            ("Aperitivo stasera", "drinks tonight", "Aperitivo"),
            ("Spesa domattina", "x tomorrow morning", "Spesa"),
            ("Dentista dopodomani alle 14", "x day after tomorrow at 14:00", "Dentista"),
            ("Dentista venerdì prossimo alle 14", "x next Friday at 14:00", "Dentista"),
            // Dates
            ("Dentista il 5 gennaio alle 15", "x on 5 January at 15:00", "Dentista"),
            ("Dentista mar 5 gen alle 15", "x Tuesday 5 January at 15:00", "Dentista"),
            ("Capodanno il 1° gennaio", "x on 1 January", "Capodanno"),
            ("Pranzo 5/1 con Ana", "x on 5/1", "Pranzo con Ana"),
            ("Affitto il 15", "x on the 15th", "Affitto"),
            ("Vacanza dal 5 all'8 febbraio", "x from 5 to 8 February", "Vacanza"),
            ("Vacanza dal 28 dicembre al 3 gennaio", "x from 28 December to 3 January", "Vacanza"),
            ("Gita da venerdì a domenica", "x from Friday to Sunday", "Gita"),
            ("Vacanza fino a venerdì", "x until Friday", "Vacanza"),
            ("Consegnare la relazione entro venerdì", "x by Friday", "Consegnare la relazione"),
            // Length
            ("Palestra giovedì dalle 18 alle 20", "x Thursday from 18:00 to 20:00", "Palestra"),
            ("Porte aperte tra le 2 e le 4", "x between 2:00 and 4:00", "Porte aperte"),
            ("Corso domani alle 9 fino alle 11:30", "x tomorrow at 9 until 11:30", "Corso"),
            ("Nuoto domani alle 13 per un'ora e mezza", "x tomorrow at 13:00 for an hour and a half", "Nuoto"),
            ("Nuoto domani alle 13 per 90 minuti", "x tomorrow at 13:00 for 90 minutes", "Nuoto"),
            ("Chiamata tra due ore", "x in 2 hours", "Chiamata"),
            ("Chiamata fra mezz'ora", "x in half an hour", "Chiamata"),
            ("Viaggio tra due settimane", "x in 2 weeks", "Viaggio"),
            ("Conferenza il 5 gennaio per tre giorni", "x on 5 January for 3 days", "Conferenza"),
            // Repeats
            ("Yoga ogni martedì alle 18", "x every Tuesday at 18:00", "Yoga"),
            ("Yoga tutti i martedì alle 18", "x every Tuesday at 18:00", "Yoga"),
            ("Messa tutte le domeniche alle 11", "x every Sunday at 11", "Messa"),
            ("Palestra ogni martedì e giovedì alle 18", "x every Tuesday and Thursday at 18:00", "Palestra"),
            ("Lavoro dal lunedì al venerdì dalle 9 alle 17", "x every Monday to Friday from 9:00 to 17:00", "Lavoro"),
            ("Pillole ogni mattina", "x every morning", "Pillole"),
            ("Pillole tutti i giorni per un mese", "x every day for a month", "Pillole"),
            ("Rifiuti ogni due settimane", "x every 2 weeks", "Rifiuti"),
            ("Affitto il 1 di ogni mese", "x on the 1st of every month", "Affitto"),
            ("Compleanno di Anna 5 gennaio ogni anno", "x 5 January every year", "Compleanno di Anna"),
            ("Yoga ogni martedì alle 18 fino al 9 marzo", "x every Tuesday at 18:00 until 9 March", "Yoga"),
            ("Yoga ogni giorno fino a fine marzo", "x every day until the end of March", "Yoga"),
            ("Standup tutti i giorni feriali alle 9:30", "standup every weekday at 9:30", "Standup"),
            // Alerts
            ("Dentista domani alle 15 ricordami un'ora prima", "x tomorrow at 15:00 remind me an hour before", "Dentista"),
            ("Dentista domani alle 15, avvisami 30 minuti prima", "x tomorrow at 15:00, remind me 30 minutes before", "Dentista"),
            ("Dentista domani alle 15 ricordamelo un giorno e un'ora prima", "x tomorrow at 15:00 remind me 1 day and 1 hour before", "Dentista"),
            // Words that belong to the title
            ("Comprare i regali", "x", "Comprare i regali"),
            ("Cinema", "cinema", "Cinema"),
            ("Pranzo di Domenica Rossi domani alle 13", "x tomorrow at 13:00", "Pranzo di Domenica Rossi"),
            ("Cena con Gio alle 20", "dinner at 20:00", "Cena con Gio"),
            ("Leggere il capitolo 3 domani alle tre", "x tomorrow at 3", "Leggere il capitolo 3"),
            ("Regalo per tre amici", "x", "Regalo per tre amici"),
            ("Riunione in via Roma 12 domani alle 9", "x tomorrow at 9", "Riunione in via Roma 12"),
            ("Gita alle Cinque Terre sabato", "x Saturday", "Gita alle Cinque Terre"),
            ("Cena alle Tre Rose sabato alle 20", "dinner Saturday at 20:00", "Cena alle Tre Rose"),
            ("Regalo per le due nipoti", "x", "Regalo per le due nipoti"),
            ("Comprare vitamina E", "x", "Comprare vitamina E"),
            ("Riunione gruppo E venerdì alle 10", "x Friday at 10", "Riunione gruppo E"),
            ("Abbonamento Il Sole 24 Ore", "x", "Abbonamento Il Sole 24 Ore"),
            ("Riunione in via 20 settembre domani alle 10", "x tomorrow at 10", "Riunione in via 20 settembre"),
            ("Riunione in via XX Settembre 5 domani alle 10", "x tomorrow at 10", "Riunione in via XX Settembre 5"),
            ("Corso 5 maggio alle 10", "x 5 May at 10:00", "Corso"),
            ("Intervista al Corriere della Sera domani alle 10", "x tomorrow at 10", "Intervista al Corriere della Sera"),
            ("Turno di notte domani", "x tomorrow", "Turno di notte"),
            ("Cena da Domenica Rossi venerdì alle 20", "dinner Friday at 20:00", "Cena da Domenica Rossi"),
            ("Pranzo con Domenica alle 13", "x at 13:00", "Pranzo con Domenica"),
            ("Venerdì Santo il 26 marzo", "x on 26 March", "Venerdì Santo"),
            ("Negozio aperto fino alle 24", "x", "Negozio aperto fino alle 24"),
            ("Palestra lunedì e mercoledì alle 18", "x Monday at 18:00", "Palestra mercoledì"),
            // Half past, after any word before a time
            ("Riunione dalle nove e mezza alle undici domani", "x from 9:30 to 11 tomorrow", "Riunione"),
            ("Colloquio il 7 gennaio dalle 14 e 30 alle 16", "x on 7 January from 14:30 to 16:00", "Colloquio"),
            ("Treno domani alle 6 e 5", "x tomorrow at 6:05", "Treno"),
            // Written with a dot or a comma
            ("Dentista domani 15.30", "x tomorrow at 15:30", "Dentista"),
            ("Dentista domani alle 15,30", "x tomorrow at 15:30", "Dentista"),
            ("Dentista domani alle diciotto", "x tomorrow at 18:00", "Dentista"),
            ("Pranzo domani all'1", "x tomorrow at 1", "Pranzo"),
            ("Pranzo domenica verso l'una", "x Sunday at 1", "Pranzo"),
            ("Lavoro domani da mezzogiorno alle 15", "x tomorrow from 12:00 to 15:00", "Lavoro"),
            ("Festa sabato dalle 21 alle 24", "party Saturday from 21:00 to midnight", "Festa"),
            ("Riunione di due ore domani alle 15", "x for 2 hours tomorrow at 15:00", "Riunione"),
            ("Consegna entro le 18 di domani", "x by 18:00 tomorrow", "Consegna"),
            ("Riunione alle 10 di domani", "x tomorrow at 10", "Riunione"),
            ("Lavoro fino alle 18", "x", "Lavoro fino alle 18"),
            ("Lavoro domani dalle 2 alle 4 di notte", "x tomorrow from 02:00 to 04:00", "Lavoro"),
            ("Turno domani dalle 10 di sera alle 6 del mattino", "x tomorrow from 22:00 to 06:00", "Turno"),
            ("Domani alle 9 dentista", "x tomorrow at 9", "Dentista"),
            ("Domani alle 9 Dentista", "x tomorrow at 9", "Dentista"),
            ("Pagare domani 15.30 euro a Luca", "x tomorrow", "Pagare 15.30 euro a Luca"),
            ("Cena alle 20 circa", "dinner at 20:00", "Cena"),
            ("Dentista domani alle 15 con avviso di 30 minuti", "x tomorrow at 15:00 remind me 30 minutes before", "Dentista"),
            // More dates
            ("Ferie dal 5 al 12/8", "x from 5 to 12 August", "Ferie"),
            ("Dentista il 08/01/27 alle 10", "x on 8 January at 10", "Dentista"),
            ("Portare Domenica in palestra martedì alle 17", "x Tuesday at 17:00", "Portare Domenica in palestra"),
            ("Affitto il primo di ogni mese", "x on the 1st of every month", "Affitto"),
            ("Dentista il 5/1 alle 15", "x on 5/1 at 15:00", "Dentista"),
            ("Dentista lunedì 4 alle 10", "x on 4 January at 10", "Dentista"),
            ("Dentista Mar 5 alle 15", "x on 5 January at 15:00", "Dentista"),
            ("Dentista il 5 di marzo alle 10", "x on 5 March at 10", "Dentista"),
            ("Dentista dopo domani alle 15", "x day after tomorrow at 15:00", "Dentista"),
            ("Vacanza da sabato 2 a domenica 10 gennaio", "x from 2 to 10 January", "Vacanza"),
            ("Vacanza da domani al 5 gennaio", "x from 29 December to 5 January", "Vacanza"),
            ("Vacanza dal 10/8 al 20/8", "x from 10 to 20 August", "Vacanza"),
            ("Vacanza dal 23 dicembre 2026 al 6 gennaio 2027", "x from 23 December to 6 January", "Vacanza"),
            ("Vacanza dal primo al 15 agosto", "x from 1 to 15 August", "Vacanza"),
            ("Vacanza 2/1-6/1", "x from 2 to 6 January", "Vacanza"),
            ("Vacanza 5-12/8", "x from 5 to 12 August", "Vacanza"),
            ("Passare da 3 a 5/6 persone", "x", "Passare da 3 a 5/6 persone"),
            ("Comprare domani 10.50 metri di stoffa", "x tomorrow", "Comprare 10.50 metri di stoffa"),
            ("Turno sabato dalle 12 di notte alle 6", "x Saturday from midnight to 6", "Turno"),
            // More repeats
            ("Messa ogni domenica e martedì alle 9", "x every Sunday and Tuesday at 9", "Messa"),
            ("Lavoro da lunedì a venerdì dalle 9 alle 18", "x Monday to Friday from 9:00 to 18:00", "Lavoro"),
            ("Palestra ogni lunedì e il mercoledì alle 18", "x every Monday and Wednesday at 18:00", "Palestra"),
            ("Palestra tutti i lunedì e i mercoledì alle 18", "x every Monday and Wednesday at 18:00", "Palestra"),
            ("Compleanno di Marco 12 marzo tutti gli anni", "x 12 March every year", "Compleanno di Marco"),
            ("Affitto tutti i mesi", "x every month", "Affitto"),
            // In English, on a phone in Italian
            ("Lunch with Bob tomorrow at 1pm", "x tomorrow at 1pm", "Lunch with Bob"),
        ], in: .italian)
        // The small hours belong to the night before them.
        for (line, day, hour, minute) in [("Volo stanotte alle 2", 29, 2, 0), ("Volo domani notte alle 2", 30, 2, 0), ("Volo domani alle 2 di notte", 29, 2, 0),
                                          ("Festa domani a mezzanotte e mezza", 30, 0, 30)] {
            XCTAssertEqual(read(line, .italian).slot.start, TestDate.date(year: 2026, month: 12, day: day, hour: hour, minute: minute), line)
        }
        let nights = read("Discoteca ogni venerdì e sabato notte all'una", .italian)
        XCTAssertEqual(nights.repeats?.days, [7, 1])
        XCTAssertEqual(nights.slot.start, TestDate.date(year: 2027, month: 1, day: 2, hour: 1, minute: 0))
        let club = read("Club del libro ogni primo lunedì del mese", .italian)
        XCTAssertNil(club.repeats)
        XCTAssertTrue(club.mentionsRepeat)
    }

    /// With every letter, like the reader.
    func test_aLongLine_isReadInNoTime() {
        let line = "Palestra ogni lunedì alle 7 di sera con Ana e Bob fino alla fine di marzo, avvisami un'ora prima"
        _ = read(line, .italian)
        let start = Date()
        for _ in 0..<20 { _ = read(line, .italian) }
        XCTAssertLessThan(Date().timeIntervalSince(start) / 20, 0.016)
    }
}
