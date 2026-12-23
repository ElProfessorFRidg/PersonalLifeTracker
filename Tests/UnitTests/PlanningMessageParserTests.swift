import XCTest
@testable import PersonalLifeTracker

final class PlanningMessageParserTests: XCTestCase {
    func testReadsAWeekOfMessageShiftsAndLeavesDaysOffUnchanged() {
        let calendar = TestCalendar.paris
        let week = makeDate(calendar, 2026, 11, 20, 11, 0)
        let text = """
        Ven. : de 6h à 10h
        Samedi 8h–12h / 14h–18h
        22/11 14h00/19h00
        Lundi OFF
        """
        let result = PlanningMessageParser.read(text, week: week, calendar: calendar)
        XCTAssertEqual(result.entries.map { calendar.component(.day, from: $0.day) }, [20, 21, 22])
        XCTAssertEqual(result.entries.flatMap(\.ranges).map(\.startMinutes), [360, 480, 840, 840])
        XCTAssertEqual(result.entries.flatMap(\.ranges).map(\.endMinutes), [600, 720, 1080, 1140])
        XCTAssertEqual(result.skippedLines, [])
    }

    func testSeparatesUnreadableLinesAndMarksAnOvernightShift() {
        let calendar = TestCalendar.paris
        let week = makeDate(calendar, 2026, 11, 20, 11, 0)
        let text = """
        Dimanche 22–02
        Vendredi 6–9 / 14–88
        Vendredi 21/11 8h–12h
        Samedi 8h–12h Marc
        """
        let result = PlanningMessageParser.read(text, week: week, calendar: calendar)
        XCTAssertEqual(result.entries.flatMap(\.ranges), [
            ShiftTimeRange(startMinutes: 1320, endMinutes: 1560, crossesMidnight: true)
        ])
        XCTAssertEqual(result.skippedLines, ["Vendredi 6–9 / 14–88", "Vendredi 21/11 8h–12h", "Samedi 8h–12h Marc"])
    }

    // MARK: - Messages écrits comme on parle (mercredi 23 décembre 2026)

    private let calendar: Calendar = TestCalendar.paris

    /// « 26 10:00-18:00 » par créneau, dans l'ordre du message.
    private func shifts(_ text: String, names: [String] = [], guessesWeek: Bool = true) -> [String] {
        let now: Date = makeDate(calendar, 2026, 12, 23, 10, 0)
        let result = PlanningMessageParser.read(text, week: now, calendar: calendar, now: now, guessesWeek: guessesWeek, names: names)
        return result.entries.flatMap { (entry: PlanningMessageParser.Entry) -> [String] in
            entry.ranges.map { (r: ShiftTimeRange) -> String in
                func clock(_ m: Int) -> String { return String(format: "%d:%02d", m / 60, m % 60) }
                return "\(calendar.component(.day, from: entry.day)) \(clock(r.startMinutes))-\(clock(r.endMinutes))"
            }
        }
    }

    func testReadsSentences() {
        XCTAssertEqual(shifts("Tu bosses samedi 10h 18h et dimanche 9h 13h"), ["26 10:00-18:00", "27 9:00-13:00"])
        XCTAssertEqual(shifts("Salut ! Ton planning : lundi 9h-13h, mardi repos, mercredi 14h/20h, samedi 8h30-12h30 et 14h-18h"),
                       ["21 9:00-13:00", "23 14:00-20:00", "26 8:30-12:30", "26 14:00-18:00"])
        XCTAssertEqual(shifts("Coucou, vendredi tu fais 17h/fermeture (21h30) et samedi ouverture 8h30 jusqu'à 14h"),
                       ["25 17:00-21:30", "26 8:30-14:00"])
        XCTAssertEqual(shifts("Peux tu faire 10h-14h samedi stp ?"), ["26 10:00-14:00"])
        XCTAssertEqual(shifts("9h-13h samedi, 14h-18h dimanche"), ["26 9:00-13:00", "27 14:00-18:00"])
        XCTAssertEqual(shifts("jeudi entre 9h et 13h, vendredi : idem"), ["24 9:00-13:00", "25 9:00-13:00"])
    }

    func testReadsDatesAndRelativeDays() {
        XCTAssertEqual(shifts("sam 26/12 : 8h30 à 12h30\n28/12 17h00 21h00\n30/12 REPOS"), ["26 8:30-12:30", "28 17:00-21:00"])
        XCTAssertEqual(shifts("jeudi 24 décembre de 8h à 15h et le 31 8h-15h"), ["24 8:00-15:00", "31 8:00-15:00"])
        XCTAssertEqual(shifts("Hello tu peux venir demain de 17h à 21h ?"), ["24 17:00-21:00"])
        XCTAssertEqual(shifts("ce soir 18h-minuit"), ["23 18:00-24:00"])
        XCTAssertEqual(shifts("lundi 9/13 14/18"), ["28 9:00-13:00", "28 14:00-18:00"])
    }

    func testReadsSeveralDaysAtOnce() {
        XCTAssertEqual(shifts("lundi, mardi et jeudi 17h-21h"), ["21 17:00-21:00", "22 17:00-21:00", "24 17:00-21:00"])
        XCTAssertEqual(shifts("du lundi au vendredi sauf mercredi 9h-12h"), ["21 9:00-12:00", "22 9:00-12:00", "24 9:00-12:00", "25 9:00-12:00"])
        XCTAssertEqual(shifts("lundi-mercredi-vendredi 17h30-20h"), ["21 17:30-20:00", "23 17:30-20:00", "25 17:30-20:00"])
        XCTAssertEqual(shifts("Repos lundi et mardi, mercredi 9h-13h"), ["23 9:00-13:00"])
        XCTAssertEqual(shifts("L 9h-13h\nM repos\nM 9-13h\nJ 14-18"), ["21 9:00-13:00", "23 9:00-13:00", "24 14:00-18:00"])
    }

    func testFindsTheRightWeek() {
        // Lundi et mardi sont passés : le message parle de la semaine suivante.
        XCTAssertEqual(shifts("lundi 9h-13h\nmardi 14h-18h"), ["28 9:00-13:00", "29 14:00-18:00"])
        // Sauf si la semaine a été choisie.
        XCTAssertEqual(shifts("lundi 9h-13h", guessesWeek: false), ["21 9:00-13:00"])
        XCTAssertEqual(shifts("Semaine prochaine : jeudi 17-21"), ["31 17:00-21:00"])
        XCTAssertEqual(shifts("Planning du 28/12 au 03/01\nJeu 17h-21h"), ["31 17:00-21:00"])
        XCTAssertEqual(shifts("S52 : ven 17-21\nS53 : ven 17-21"), ["25 17:00-21:00", "1 17:00-21:00"])
    }

    func testBreaksTotalsAndPhoneNumbersAreNotShifts() {
        XCTAssertEqual(shifts("samedi 9h-17h pause 13h-14h soit 7h"), ["26 9:00-17:00"])
        XCTAssertEqual(shifts("Appelle-moi au 06 12 34 56 78, sinon samedi 9h-17h (1h de pause)"), ["26 9:00-17:00"])
        XCTAssertEqual(shifts("Le magasin ouvre à 9h et ferme à 20h"), [])
    }

    func testKeepsOnlyYourShiftsWhenTheMessageNamesSeveralPeople() {
        let team: String = "Tom : lundi 9h-13h, samedi 14h-18h\nMarc Dubois : samedi 9h-13h"
        XCTAssertEqual(shifts(team, names: ["Tom"]), ["21 9:00-13:00", "26 14:00-18:00"])
        XCTAssertEqual(shifts(team, names: ["Dubois"]), ["26 9:00-13:00"])
        XCTAssertEqual(shifts("Vendredi 9h-13h : Marc, Tom\nSamedi 9h-13h : Léa", names: ["Tom"]), ["25 9:00-13:00"])
        XCTAssertEqual(shifts(team), [])
        let now: Date = makeDate(calendar, 2026, 12, 23, 10, 0)
        XCTAssertEqual(PlanningMessageParser.read(team, week: now, calendar: calendar, now: now).people, ["Tom", "Marc Dubois"])
        // On te parle, ou d'un collègue : c'est bien ton créneau.
        XCTAssertEqual(shifts("Tom,\nsamedi 9h-13h"), ["26 9:00-13:00"])
        XCTAssertEqual(shifts("Tu remplaces Marc samedi 14h-18h avec Léa"), ["26 14:00-18:00"])
    }

    func testAPoliteLineIsNotALineToReview() {
        let now: Date = makeDate(calendar, 2026, 12, 23, 10, 0)
        let result = PlanningMessageParser.read("Bonjour,\nsamedi 9h-13h\ndimanche 9h\nBonne soirée", week: now, calendar: calendar, now: now)
        XCTAssertEqual(result.skippedLines, ["dimanche 9h"])
    }
}
