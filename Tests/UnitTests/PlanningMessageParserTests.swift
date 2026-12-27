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

    /// Des tournures de vrais messages, lues de travers jusqu'au 26 décembre.
    func testMoreBossMessages() {
        let calendar = TestCalendar.paris
        let now = makeDate(calendar, 2027, 1, 13, 11, 0)
        func read(_ text: String) -> [String] {
            return PlanningMessageParser.read(text, week: now, calendar: calendar, now: now, guessesWeek: true, names: ["Aubin"]).entries.flatMap { (e: PlanningMessageParser.Entry) in
                e.ranges.map { "\(calendar.component(.day, from: e.day)) \(Formatting.duration(minutes: $0.startMinutes))-\(Formatting.duration(minutes: $0.endMinutes))" }
            }
        }
        XCTAssertEqual(read("Aubin : ma 17-21, sa 9-13/14-18, di repos"), ["12 17 h-21 h", "16 9 h-13 h", "16 14 h-18 h"])
        XCTAssertEqual(read("Planning S3 : LU 14h-20h30 / JE 14h-20h30"), ["18 14 h-20 h 30", "21 14 h-20 h 30"])
        XCTAssertEqual(read("19/01 9h00 17h00 20/01 9h00 17h00 21/01 repos"), ["19 9 h-17 h", "20 9 h-17 h"])
        XCTAssertEqual(read("Je te mets 18h-23h ven et sam, dimanche tu te reposes"), ["15 18 h-23 h", "16 18 h-23 h"])
        XCTAssertEqual(read("8h-12h tous les matins de lundi à jeudi"), ["11 8 h-12 h", "12 8 h-12 h", "13 8 h-12 h", "14 8 h-12 h"])
        XCTAssertEqual(read("Demain 7h pile stp, on finit vers 15h"), ["14 7 h-15 h"])
        XCTAssertEqual(read("4h samedi à partir de 9h"), ["16 9 h-13 h"])
        XCTAssertEqual(read("Dimanche 14h pour 3h30"), ["17 14 h-17 h 30"])
        let either = PlanningMessageParser.read("Vendredi 14h-18h ou 15h-19h", week: now, calendar: calendar, now: now)
        XCTAssertEqual(either.entries.map { $0.ranges.count }, [1])
        XCTAssertEqual(either.entries.first?.isGuessed, true)
    }

    func testHoursInWordsAndWrongDates() {
        let calendar = TestCalendar.paris
        let week = makeDate(calendar, 2026, 11, 18, 11, 0)
        func read(_ text: String) -> [String] {
            return PlanningMessageParser.read(text, week: week, calendar: calendar, now: week).entries.flatMap { (e: PlanningMessageParser.Entry) in
                e.ranges.map { "\(calendar.component(.day, from: e.day)) \($0.startMinutes)-\($0.endMinutes)" }
            }
        }
        XCTAssertEqual(read("samedi 21 novembre de 10 heures à 18 heures 30"), ["21 600-1110"])
        XCTAssertEqual(read("samedi de 9 heures et demie à 18h et quart"), ["21 570-1095"])
        XCTAssertEqual(read("Tu commences à 8h demain et tu finis à midi"), ["19 480-720"])
        XCTAssertEqual(read("Samedi début 10h fin 18h"), ["21 600-1080"])
        XCTAssertEqual(read("Samedi midi 11h-15h"), ["21 660-900"])
        XCTAssertEqual(read("samedi midi 14h-18h"), ["21 840-1080"])
        XCTAssertEqual(read("Samedi : arrivée 9h45, départ 18h"), ["21 585-1080"])
        XCTAssertEqual(read("Début de service samedi 17h, fin de service 23h30"), ["21 1020-1410"])
        XCTAssertEqual(read("Lundi : 08.30-12.00"), ["16 510-720"])
        XCTAssertEqual(read("WE du 21-22 nov : samedi 9h/17h dimanche 10h/16h"), ["21 540-1020", "22 600-960"])
        XCTAssertEqual(read("21-22 nov 9h-17h"), ["21 540-1020", "22 540-1020"])
        XCTAssertEqual(read("Planning du 16/11 au 22/11 : lundi 9h-12h, mardi 14h-18h"), ["16 540-720", "17 840-1080"])
        XCTAssertEqual(read("du lundi 16 au vendredi 20 : 9h-12h").count, 5)
        XCTAssertEqual(read("horaires du 16 au 21 : L 9h-12h M 9h-12h M repos J 14h-18h S 9h-17h"), ["16 540-720", "17 540-720", "19 840-1080", "21 540-1020"])
        XCTAssertEqual(read("Samedi c'est 17h/21h et pas 18h/22h"), ["21 1020-1260"])
        XCTAssertEqual(read("tu prends mon dimanche 9h-13h"), ["22 540-780"])
        // Une ligne à relire s'affiche comme reçue.
        XCTAssertEqual(PlanningMessageParser.read("2main 14h ?", week: week, calendar: calendar, now: week).skippedLines, ["2main 14h ?"])
        // Le 21 novembre est un samedi : la ligne du vendredi reste à relire, jamais 21 h à 11 h.
        XCTAssertEqual(read("vendredi 21/11 -> CP"), [])
        XCTAssertEqual(PlanningMessageParser.read("samedi 21/11 -> CP\ndimanche 22/11 9h/18h", week: week, calendar: calendar, now: week).skippedLines, [])
        XCTAssertEqual(read("vendredi 22/6"), ["20 1320-1800"])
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
        // L'exception dite après les heures : ce jour-là n'est pas du taf, ou a les siennes.
        XCTAssertEqual(shifts("du lundi au vendredi 9h-12h sauf mercredi"), ["21 9:00-12:00", "22 9:00-12:00", "24 9:00-12:00", "25 9:00-12:00"])
        XCTAssertEqual(shifts("lundi mardi mercredi 9h-17h sauf mardi"), ["21 9:00-17:00", "23 9:00-17:00"])
        XCTAssertEqual(shifts("lundi à jeudi 9h-17h sauf mardi et mercredi 9h-12h"), ["21 9:00-17:00", "24 9:00-17:00", "22 9:00-12:00", "23 9:00-12:00"])
        XCTAssertEqual(shifts("du lundi au mercredi 9h-17h sauf mardi, vendredi 14h-18h"), ["21 9:00-17:00", "23 9:00-17:00", "25 14:00-18:00"])
        XCTAssertEqual(shifts("lundi à vendredi 9h-17h sauf mardi, jeudi"), ["21 9:00-17:00", "23 9:00-17:00", "25 9:00-17:00"])
        XCTAssertEqual(shifts("lundi mardi mercredi 9h-17h mais pas mardi"), ["21 9:00-17:00", "23 9:00-17:00"])
        XCTAssertEqual(shifts("lundi-mercredi-vendredi 17h30-20h"), ["21 17:30-20:00", "23 17:30-20:00", "25 17:30-20:00"])
        XCTAssertEqual(shifts("Repos lundi et mardi, mercredi 9h-13h"), ["23 9:00-13:00"])
        XCTAssertEqual(shifts("L 9h-13h\nM repos\nM 9-13h\nJ 14-18"), ["21 9:00-13:00", "23 9:00-13:00", "24 14:00-18:00"])
    }

    /// Mercredi 23 décembre 2026.
    func testListsTablesAndSpokenHours() {
        XCTAssertEqual(shifts("Les 24, 26 et 30 décembre de 10h à 18h"), ["24 10:00-18:00", "26 10:00-18:00", "30 10:00-18:00"])
        XCTAssertEqual(shifts("les 24 et 26 : 9h-12h"), ["24 9:00-12:00", "26 9:00-12:00"])
        // Un tableau collé : le total « 6,50 » n'est pas une heure, « Mer 06/01 » n'est pas 6 h à 1 h.
        XCTAssertEqual(shifts("Jeu 24/12\t09:00\t13:00\t4,00\nSam 26/12\t14:00\t20:30\t6,50"), ["24 9:00-13:00", "26 14:00-20:30"])
        XCTAssertEqual(shifts("26/12/2026;09:00;17:30;Magasin\n2026-12-27 10:00-14:00"), ["26 9:00-17:30", "27 10:00-14:00"])
        XCTAssertEqual(shifts("Dimanche 27/12 ouverture 8h45 fin 13h15"), ["27 8:45-13:15"])
        XCTAssertEqual(shifts("Tu peux venir à 14h au lieu de 16h demain ? tu finis à 20h"), ["24 14:00-20:00"])
        XCTAssertEqual(shifts("On se voit samedi à 9h ? Tu fais jusqu'à 17h"), ["26 9:00-17:00"])
        XCTAssertEqual(shifts("9:00 AM - 5:00 PM on Saturday"), ["26 9:00-17:00"])
    }

    func testAPastedTable() {
        let cal: Calendar = TestCalendar.paris
        let table: String = "Prénom\tJeu\tVen\tSam\nAubin\t9h-13h\tRepos\t14h-20h\nLéa\tRepos\t9h-13h\t9h-13h"
        let read = PlanningMessageParser.read(table, week: makeDate(cal, 2026, 12, 23, 10, 0), calendar: cal, now: makeDate(cal, 2026, 12, 23, 10, 0), guessesWeek: true, names: ["Aubin"])
        XCTAssertEqual(read.entries.map { cal.component(.day, from: $0.day) }, [24, 26])
        XCTAssertEqual(read.skippedLines, [])
        XCTAssertEqual(shifts("| Jeu | Ven | Sam |\n|---|---|---|\n| 9h00-13h00 | | 14h00-20h00 |\n| 14h00-18h00 | | |"), ["24 9:00-13:00", "24 14:00-18:00", "26 14:00-20:00"])
        XCTAssertEqual(PastedTable.flattened("Samedi 10h-18h ; dimanche 9h-13h"), "Samedi 10h-18h ; dimanche 9h-13h")
        XCTAssertEqual(shifts("Jeu. 24 déc.  09:00 – 13:00  Caisse\nSamedi, 26 décembre 14h-18h"), ["24 9:00-13:00", "26 14:00-18:00"])
        XCTAssertEqual(shifts("24/12 : 9h-13h\n25/12 : OFF\n02/01 : 14h-20h"), ["24 9:00-13:00", "2 14:00-20:00"])
    }

    func testATableAlignedWithSpaces() {
        let cal: Calendar = TestCalendar.paris
        let now: Date = makeDate(cal, 2026, 12, 23, 10, 0)
        let table: String = "Planning salle\n        Jeu 24   Ven 25   Sam 26\nAubin   OFF      18-23    12-15/19-00\nLéa     9-15     OFF      9-15"
        let read = PlanningMessageParser.read(table, week: now, calendar: cal, now: now, guessesWeek: true, names: ["Aubin"])
        XCTAssertEqual(read.entries.map { cal.component(.day, from: $0.day) }, [25, 26])
        XCTAssertEqual(read.entries.map { $0.ranges.count }, [1, 2])
        XCTAssertEqual(shifts("Jeu   Ven   Sam\n9-15     OFF      9-15"), ["24 9:00-15:00", "26 9:00-15:00"])
        // Une case manque : la colonne ne se devine pas.
        let short: String = "        Jeu   Ven   Sam\nAubin   18h-23h    12h-15h"
        XCTAssertEqual(PastedTable.flattened(short), short)
    }

    func testAnAppListWithDurations() {
        XCTAssertEqual(shifts("Jeu. 24/12\n09:00 - 14:00\nCaisse\n5h00\nVen. 25/12\nRepos hebdomadaire\nSam. 02/01\n14:00 - 20:30\n6h30"), ["24 9:00-14:00", "2 14:00-20:30"])
        let cal: Calendar = TestCalendar.paris
        let now: Date = makeDate(cal, 2026, 12, 23, 10, 0)
        let read = PlanningMessageParser.read("Jeu. 24/12\n09:00 - 14:00\nCaisse\n5h00", week: now, calendar: cal, now: now, guessesWeek: true, names: [])
        XCTAssertEqual(read.skippedLines, [])
    }

    func testServicesNamedThenTheirHours() {
        let noon: [String] = ["24 11:30-15:00", "25 18:30-23:00", "26 18:30-23:00"]
        XCTAssertEqual(shifts("Service du midi : jeudi\nService du soir : vendredi, samedi\n(midi 11h30-15h, soir 18h30-23h)"), noon)
        XCTAssertEqual(shifts("Midi = 11h30-15h, soir = 18h30-23h\nJeudi midi\nVendredi, samedi : soir"), noon)
        XCTAssertEqual(shifts("Jeudi midi et soir\nmidi 11h30-15h / soir 18h30-23h"), ["24 11:30-15:00", "24 18:30-23:00"])
        // Les heures du jour écrit au-dessus restent les siennes.
        XCTAssertEqual(shifts("Vendredi\nmatin 6h-13h / soir 18h-23h"), ["25 6:00-13:00", "25 18:00-23:00"])
    }

    func testDayNumberThenInitial() {
        XCTAssertEqual(shifts("DÉCEMBRE 2026\n24 J 9-13\n25 V R\n26 S 9-18\n27 D R"), ["24 9:00-13:00", "26 9:00-18:00"])
    }

    func testUntilADateRepeatsEachWeek() {
        XCTAssertEqual(shifts("Vendredi 9h-13h jusqu'au 8 janvier"), ["25 9:00-13:00", "1 9:00-13:00", "8 9:00-13:00"])
        XCTAssertEqual(shifts("Vendredi 9h-13h, puis congé jusqu'au 8 janvier"), ["25 9:00-13:00"])
        XCTAssertEqual(shifts("La semaine prochaine tu es du matin 6h-14h"), ["28 6:00-14:00", "29 6:00-14:00", "30 6:00-14:00", "31 6:00-14:00", "1 6:00-14:00"])
        XCTAssertEqual(shifts("La semaine prochaine tu fais samedi 6h-14h").count, 1)
    }

    func testCopiesAndRefusals() {
        XCTAssertEqual(shifts("Samedi 10h-18h, dimanche idem mais fin 17h"), ["26 10:00-18:00", "27 10:00-17:00"])
        XCTAssertEqual(shifts("jeudi 9h-12h30/13h30-17h vendredi même horaire"), ["24 9:00-12:30", "24 13:30-17:00", "25 9:00-12:30", "25 13:30-17:00"])
        XCTAssertEqual(shifts("tu bosses pas samedi mais dimanche 9h-13h"), ["27 9:00-13:00"])
        XCTAssertEqual(shifts("Du 28 au 31 : 8h30-15h sauf mercredi repos"), ["28 8:30-15:00", "29 8:30-15:00", "31 8:30-15:00"])
        XCTAssertEqual(shifts("tu fais 9h 17h samedi et dimanche tu fais 10h 14h"), ["26 9:00-17:00", "27 10:00-14:00"])
        XCTAssertEqual(shifts("9h-12h samedi 14h-18h"), ["26 9:00-12:00", "26 14:00-18:00"])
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

    /// Un « + » seul bloquait la lecture sans fin.
    func testAPlusSignNeverStopsTheReading() {
        let calendar: Calendar = TestCalendar.paris
        let now: Date = makeDate(calendar, 2026, 12, 26, 10, 0)
        func read(_ text: String) -> [String] {
            return PlanningMessageParser.read(text, week: now, calendar: calendar, now: now, guessesWeek: true).entries.map { (e: PlanningMessageParser.Entry) in
                "\(calendar.component(.day, from: e.day)) " + e.ranges.map { "\($0.startMinutes / 60)-\($0.endMinutes / 60)" }.joined(separator: " ")
            }
        }
        XCTAssertEqual(read("lundi 9h-12h + 14h-18h"), ["28 9-12 14-18"])
        XCTAssertEqual(read("lundi + mardi 9h-12h"), ["28 9-12", "29 9-12"])
        XCTAssertEqual(read("lundi 9h-12h, appelle au +33 6 12 34 56 78"), ["28 9-12"])
        XCTAssertEqual(read("+"), [])
    }

    /// Le 6 janvier 2027 est un mercredi.
    func testMessagesManagersReallySend() {
        let calendar: Calendar = TestCalendar.paris
        let now: Date = makeDate(calendar, 2027, 1, 6, 15, 0)
        func read(_ text: String) -> [String] {
            return PlanningMessageParser.read(text, week: now, calendar: calendar, now: now, guessesWeek: true).entries.map { (e: PlanningMessageParser.Entry) in
                "\(calendar.component(.day, from: e.day)) " + e.ranges.map { "\($0.startMinutes / 60)-\($0.endMinutes / 60)" }.joined(separator: " ")
            }
        }
        // Le repos dit après les heures ne prend pas ces heures.
        XCTAssertEqual(read("Tu taffes 9h à 17h samedi, je te mets off dimanche"), ["9 9-17"])
        XCTAssertEqual(read("9h-17h samedi, dimanche repos"), ["9 9-17"])
        XCTAssertEqual(read("9h-13h samedi et dimanche, off lundi"), ["9 9-13", "10 9-13"])
        // Deux semaines d'un coup, comptées depuis la première.
        XCTAssertEqual(read("1ère semaine : mardi 17h-20h, samedi 9h-19h. 2ème semaine : mercredi 14h-19h, samedi 9h-19h"), ["12 17-20", "16 9-19", "20 14-19", "23 9-19"])
        XCTAssertEqual(read("Première semaine\nsamedi 9h-19h\nDeuxième semaine\ndimanche 9h-13h"), ["9 9-19", "17 9-13"])
        // Une lettre par jour, un tiret pour le repos.
        XCTAssertEqual(read("S2 : L 9-13 / M - / Me 14-20 / J - / V 17-21 / S 9-18"), ["11 9-13", "13 14-20", "15 17-21", "16 9-18"])
        XCTAssertEqual(read("S 9h-18h D 9h-13h"), ["9 9-18", "10 9-13"])
        // Le lundi écrit après le samedi est le suivant.
        XCTAssertEqual(read("samedi 9h-13h, dimanche off, lundi 14h-18h"), ["9 9-13", "11 14-18"])
    }

    /// Le 13 janvier 2027 est un mercredi. Les heures, puis les jours sans taf.
    private func reading(_ text: String) -> String {
        let calendar: Calendar = TestCalendar.paris
        let now: Date = makeDate(calendar, 2027, 1, 13, 11, 0)
        let result = PlanningMessageParser.read(text, week: now, calendar: calendar, now: now, guessesWeek: true, names: ["Aubin"])
        let hours: [String] = result.entries.map { (e: PlanningMessageParser.Entry) in
            "\(calendar.component(.day, from: e.day)) " + e.ranges.map { "\($0.startMinutes / 60)-\($0.endMinutes / 60)" }.joined(separator: " ")
        }
        return (hours + result.cancelled.map { "\(calendar.component(.day, from: $0)) off" }).joined(separator: ", ")
    }

    func testClosedDaysAreDaysOff() {
        XCTAssertEqual(reading("Salut tous, le magasin sera fermé lundi 18. Julie tu fais mardi 9h-17h"), "19 9-17, 18 off")
        XCTAssertEqual(reading("On est fermé jeudi, tu viens vendredi 9h-17h"), "15 9-17, 14 off")
        XCTAssertEqual(reading("Samedi c'est mort on ferme, prends ta journée"), "16 off")
        XCTAssertEqual(reading("Samedi on ferme à 20h, tu fais 14h-20h"), "16 14-20")
    }

    func testStartAndEndSaidWithoutTheLetterH() {
        XCTAssertEqual(reading("Jeudi tu commences à 10 et tu finis à 18, 1h de pause"), "14 10-18")
        XCTAssertEqual(reading("Rdv à 8h devant le dépôt demain, fin prévue vers 16h"), "14 8-16")
    }

    func testStartWithALengthAndEnglishMonths() {
        XCTAssertEqual(reading("Nouveau créneau : sam. 16 janv. à 14:00 (8 h)"), "16 14-22")
        XCTAssertEqual(reading("samedi de 14h à 22h (8h)"), "16 14-22")
        XCTAssertEqual(reading("samedi 14:00 22:00 (8h)"), "16 14-22")
        XCTAssertEqual(reading("Shift: Sat 16 Jan 14:00-22:00"), "16 14-22")
        XCTAssertEqual(reading("Your shift: Saturday, January 16, 2:00 PM - 10:00 PM"), "16 14-22")
        XCTAssertEqual(reading("9h pile demain, jusqu'à 18h"), "14 9-18")
    }

    func testDaysOffWrittenAsAPeriod() {
        XCTAssertEqual(reading("OK pour ton congé du 25 au 28 janvier"), "25 off, 26 off, 27 off, 28 off")
        XCTAssertEqual(reading("Repos du 18 au 20 janvier, puis jeudi 21 9h-17h"), "21 9-17, 18 off, 19 off, 20 off")
        XCTAssertEqual(reading("Du 18 au 23 janvier 9h-17h sauf du 20 au 22"), "18 9-17, 19 9-17, 23 9-17, 20 off, 21 off, 22 off")
    }

    func testEachPersonKeepsTheirHoursOnOneLine() {
        XCTAssertEqual(reading("Aubin et Léa lundi 9h-13h, Tom mardi 14h-18h"), "18 9-13")
        XCTAssertEqual(reading("Aubin : lundi 9h-13h, mardi repos. Léa : lundi repos, mardi 9h-13h"), "18 9-13, 19 off")
        XCTAssertEqual(reading("Lundi repos pour Tom, toi 9h-17h"), "18 9-17")
        XCTAssertEqual(reading("Tom, lundi 9h-13h, samedi repos"), "18 9-13, 23 off")
    }

    func testARefusedDayOffRemovesNothing() {
        for text in ["Ton congé du 22 est refusé désolé", "Désolé, pas possible pour ton congé vendredi 22", "Je peux pas t'accorder ton congé du 22", "Ton congé de vendredi n'est pas validé", "Tes vacances du 18 au 22 sont refusées", "Vendredi 22 congé refusé"] {
            XCTAssertEqual(reading(text), "", text)
        }
        XCTAssertEqual(reading("Ton congé du 22 est refusé, tu viens 9h-13h"), "22 9-13")
        XCTAssertEqual(reading("Congé refusé. Samedi 14h-18h"), "16 14-18")
        XCTAssertEqual(reading("Ton congé du 22 est validé"), "22 off")
        XCTAssertEqual(reading("Lundi 18 repos, mardi impossible de te mettre donc repos, mercredi 9h-13h"), "20 9-13, 18 off, 19 off")
    }

    func testASwapKeepsOnlyYourNewDay() {
        XCTAssertEqual(reading("Tu peux échanger ton samedi avec Tom ? Il prend samedi et toi dimanche 9h-17h"), "17 9-17, 16 off")
        XCTAssertEqual(reading("Tu échanges ton samedi avec Léa, elle prend ton samedi et toi tu fais dimanche 10h-15h"), "17 10-15, 16 off")
    }

    func testTheNextDayAndTheRejectedHour() {
        XCTAssertEqual(reading("Vendredi 14-22, et le lendemain 10-16"), "15 14-22, 16 10-16")
        XCTAssertEqual(reading("Vendredi 22 14h-22h, le lendemain 10h-16h"), "22 14-22, 23 10-16")
        XCTAssertEqual(reading("Vendredi 14h-22h et repos le lendemain"), "15 14-22, 16 off")
        XCTAssertEqual(reading("Vendredi 22h-6h le lendemain"), "15 22-30")
        XCTAssertEqual(reading("RAPPEL : inventaire dimanche 6h !!! jusqu'à 11h"), "17 6-11")
        XCTAssertEqual(reading("Samedi tu commences à 14h, pas à 10h, et tu finis à 18h"), "16 14-18")
        for text in ["Pas de taf cette semaine", "Cette semaine tu bosses pas"] { XCTAssertTrue(reading(text).hasSuffix("15 off, 16 off, 17 off"), text) }
        XCTAssertEqual(reading("Pas de taf cette semaine sauf samedi 9h-13h").contains("16 off"), false)
    }

    func testADayAfterADatedDayIsInItsWeek() {
        XCTAssertEqual(reading("Lundi 18 repos, vendredi 9h-13h, samedi 10h-14h"), "22 9-13, 23 10-14, 18 off")
        XCTAssertEqual(reading("Lundi 18 9h-13h, mardi 9h-13h, mercredi 9h-13h"), "18 9-13, 19 9-13, 20 9-13")
        XCTAssertEqual(reading("Lundi 18 : 9h-13h\nMercredi : 14h-18h\nJeudi : repos"), "18 9-13, 20 14-18, 21 off")
        XCTAssertEqual(reading("Samedi 23 9h-13h, lundi 14h-18h"), "23 9-13, 25 14-18")
        // Dans la même semaine, l'ordre ne change rien.
        XCTAssertEqual(reading("Vendredi 15 9h-13h, jeudi 14h-18h"), "15 9-13, 14 14-18")
        XCTAssertEqual(reading("Pas de taf cette semaine sauf samedi 9h-13h"), "16 9-13")
    }

    func testDaysAsPlainNumbers() {
        XCTAssertEqual(reading("Pour la semaine du 18/01 : 18: 9h-17h, 19: repos, 20: 9h-13h, 22: 14h-21h"), "18 9-17, 20 9-13, 22 14-21, 19 off")
        // Le titre ne remplit pas toute la période.
        XCTAssertEqual(reading("Planning du 18 au 24 janvier : 18: 9h-17h, 19: repos, 20: 9h-13h"), "18 9-17, 20 9-13, 19 off")
        XCTAssertEqual(reading("Planning du 28 au 3 février\n28 : 9h-17h\n29 : repos\n1 : 10h-18h"), "28 9-17, 1 10-18, 29 off")
        XCTAssertEqual(reading("Samedi\nMatin : 9h-13h\n18:00 - 22:00"), "16 9-13 18-22")
    }

    func testDaysInOneLetterAboveTheHours() {
        XCTAssertEqual(reading("L 18  M 19  M 20\n9h-13h  14h-18h  OFF"), "18 9-13, 19 14-18, 20 off")
        XCTAssertEqual(reading("M 20  J 21  V 22\n9h-13h  14h-18h  OFF"), "20 9-13, 21 14-18, 22 off")
        XCTAssertEqual(reading("| L 18 | M 19 | M 20 | J 21 |\n| 9h-13h | OFF | 14h-18h | OFF |"), "18 9-13, 20 14-18, 19 off, 21 off")
    }

    func testTheWholeWeekEnd() {
        XCTAssertEqual(reading("Ce week-end 10h-18h"), "16 10-18, 17 10-18")
        XCTAssertEqual(reading("Tu es prévu ce week-end de 10h à 18h les deux jours"), "16 10-18, 17 10-18")
        XCTAssertEqual(reading("Ce week-end samedi 10h-18h"), "16 10-18")
        XCTAssertEqual(reading("Ce week-end tu fais 10h-14h et 16h-20h"), "16 10-14 16-20, 17 10-14 16-20")
        XCTAssertEqual(reading("Bon week-end, on se voit à 9h-12h"), "")
        XCTAssertEqual(reading("Tu peux venir ce week-end 10h-18h ?"), "16 10-18, 17 10-18")
    }

    func testTheShopHoursAreNotYours() {
        XCTAssertEqual(reading("Horaires d'ouverture du magasin : lundi au samedi 9h-19h30"), "")
        XCTAssertEqual(reading("Le magasin est ouvert samedi de 9h à 20h, tu viens 10h-18h"), "16 10-18")
        XCTAssertEqual(reading("Magasin ouvert dimanche, tu fais 9h-13h"), "17 9-13")
        XCTAssertEqual(reading("Le magasin est ouvert dimanche et tu fais 9h-13h"), "17 9-13")
    }

    func testAnOpenEndAsksTheUsualClosing() {
        let cal: Calendar = TestCalendar.paris
        let known: [DateInterval] = [5, 6, 8, 9].flatMap { (day: Int) -> [DateInterval] in
            [DateInterval(start: makeDate(cal, 2027, 1, day, 9, 0), end: makeDate(cal, 2027, 1, day, 13, 0)), DateInterval(start: makeDate(cal, 2027, 1, day, 17, 0), end: makeDate(cal, 2027, 1, day, 22, 30))]
        }
        XCTAssertEqual(ClosingHours.filled("Vendredi 14h -> fin de service", known: known, calendar: cal).text, "Vendredi 14h-22h30")
        XCTAssertEqual(ClosingHours.filled("Samedi de l'ouverture à 14h", known: known, calendar: cal).text, "Samedi 9h00-14h")
        XCTAssertTrue(ClosingHours.isOpenEnded("Vendredi 18h jusqu'à la fermeture"))
        XCTAssertFalse(ClosingHours.isOpenEnded("Vendredi 18h-22h"))
    }
}
