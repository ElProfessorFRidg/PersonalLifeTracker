import XCTest
@testable import PersonalLifeTracker

/// Les SMS d'une agence ou d'un resto, reçus le mercredi 13 janvier 2027.
final class AgencyMessageTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris

    private func read(_ text: String, names: [String] = ["Léa"]) -> [String] {
        let now: Date = makeDate(cal, 2027, 1, 13, 11, 0)
        let result: PlanningMessageParser.Result = PlanningMessageParser.read(text, week: now, calendar: cal, now: now, guessesWeek: true, names: names)
        return result.entries.map { (entry: PlanningMessageParser.Entry) -> String in
            let hours: [String] = entry.ranges.map { "\(Double($0.startMinutes) / 60)-\(Double($0.endMinutes) / 60)" }
            return "\(cal.component(.day, from: entry.day)) " + hours.joined(separator: " ")
        } + result.cancelled.map { "\(cal.component(.day, from: $0)) repos" }
    }

    func testAMissionWithItsAddress() {
        XCTAssertEqual(read("Bonjour, mission confirmée du 18/01 au 22/01 de 13h à 20h chez Logistock, 12 rue des Lilas. Tenue de sécurité obligatoire."),
                       ["18 13.0-20.0", "19 13.0-20.0", "20 13.0-20.0", "21 13.0-20.0", "22 13.0-20.0"])
        XCTAssertEqual(read("Vacation du 19/01/2027 : 21h00 - 06h00, site Gare"), ["19 21.0-30.0"])
    }

    func testAMeetingHourIsNotAShift() {
        XCTAssertEqual(read("RDV lundi 18 à 7h45 à l'accueil, prise de poste 8h fin 16h"), ["18 8.0-16.0"])
        XCTAssertEqual(read("samedi 22 à 6h"), ["16 22.0-30.0"], "Une nuit reste une nuit")
    }

    func testDaysInAList() {
        XCTAssertEqual(read("le 20, 21 et 22 de 9 à 17"), ["20 9.0-17.0", "21 9.0-17.0", "22 9.0-17.0"])
        XCTAssertEqual(read("Horaires : 18/01 08:00-16:00 ; 19/01 08:00-16:00 ; 20/01 repos"), ["18 8.0-16.0", "19 8.0-16.0", "20 repos"])
        XCTAssertEqual(read("Poste du matin toute la semaine prochaine (6h-14h)").count, 5)
    }

    func testHoursBeforeTheirDayAfterARest() {
        XCTAssertEqual(read("tu es off jeudi, et tu fais 12h-20h vendredi à la place"), ["15 12.0-20.0", "14 repos"])
        XCTAssertEqual(read("off jeudi, 12h-20h vendredi, 10h-14h samedi"), ["15 12.0-20.0", "16 10.0-14.0", "14 repos"])
        XCTAssertEqual(read("Merci de venir samedi pour 9h, tu repars à 17h"), ["16 9.0-17.0"])
        XCTAssertEqual(read("Semaine du 18 au 24 janvier : Lu 06:00-13:30 Ma 06:00-13:30 Me RH Je 13:30-21:00 Ve 13:30-21:00 Sa RH Di RH"),
                       ["18 6.0-13.5", "19 6.0-13.5", "21 13.5-21.0", "22 13.5-21.0", "20 repos", "23 repos", "24 repos"])
    }

    func testANameAfterASentenceIsStillAName() {
        XCTAssertEqual(read("Léa samedi 9h-13h. Tom 14h-18h").first, "16 9.0-13.0")
    }

    /// Un créneau annulé, même avec ses heures, ne s'ajoute jamais.
    func testACancelledShiftIsNeverAdded() {
        XCTAssertEqual(read("Votre shift du samedi 16 janvier de 10:00 à 18:00 a été annulé"), ["16 repos"])
        XCTAssertEqual(read("Annulation du shift de samedi 10h-18h"), ["16 repos"])
        XCTAssertEqual(read("Samedi 10h-18h annulé, dimanche 9h-13h"), ["17 9.0-13.0", "16 repos"])
        XCTAssertEqual(read("ton samedi 9h-13h est annulé mais dimanche 9h-13h"), ["17 9.0-13.0", "16 repos"])
        XCTAssertEqual(read("lundi matin 8h-12h annulé"), ["18 repos"])
    }

    func testRosterCodesAndLetters() {
        XCTAssertEqual(read("18/01 M 19/01 M 20/01 R 21/01 S (M = 6h-14h, S = 14h-22h, R = repos)"), ["18 6.0-14.0", "19 6.0-14.0", "21 14.0-22.0", "20 repos"])
        XCTAssertEqual(read("S03 : Lu 18 9-13 14-18 / Ma 19 Repos / Me 20 9-13 14-18"), ["18 9.0-13.0 14.0-18.0", "20 9.0-13.0 14.0-18.0", "19 repos"])
        XCTAssertEqual(read("L 9-13 M 9-13 M repos J 9-13").count, 4)
    }

    func testOtherWaysToSayIt() {
        XCTAssertEqual(read("week-end du 23/24 : 10h-19h les deux jours"), ["23 10.0-19.0", "24 10.0-19.0"])
        XCTAssertEqual(read("Dimanche ouverture 8h30, fermeture 13h"), ["17 8.5-13.0"])
        XCTAssertEqual(read("RDV à 9h samedi pour l'inventaire jusqu'à 14h"), ["16 9.0-14.0"])
        XCTAssertEqual(read("T'es en repos mercredi et jeudi, sinon 10h-18h toute la semaine prochaine"), ["18 10.0-18.0", "19 10.0-18.0", "22 10.0-18.0", "20 repos", "21 repos"])
    }

    // MARK: Plusieurs lignes

    func testSharedHoursBelongToEveryone() {
        XCTAssertEqual(read("Samedi : Léa et Tom 9h-13h, Marc 13h-19h"), ["16 9.0-13.0"])
        XCTAssertEqual(read("Samedi : Tom, Marc et Léa 9h-13h"), ["16 9.0-13.0"])
        XCTAssertEqual(read("Samedi : Marc 9h-13h, Léa 13h-19h"), ["16 13.0-19.0"], "Marc a déjà ses heures")
        XCTAssertEqual(read("Samedi 9h-13h Léa, Tom 13h-19h"), ["16 9.0-13.0"])
    }

    func testMyRestUnderMyName() {
        XCTAssertEqual(read("Semaine 3\nLéa\nLundi 9h-17h\nMardi repos\nTom\nMercredi repos"), ["18 9.0-17.0", "19 repos"])
    }

    func testAnAnswerInTheNextMessage() {
        let chat: String = "[13/01/2027 10:02] Karim: Tu peux bosser samedi ?\n[13/01/2027 10:05] Léa: oui à quelle heure ?\n[13/01/2027 10:06] Karim: 9h-17h"
        XCTAssertEqual(read(chat), ["16 9.0-17.0"])
    }

    func testAMonthAsATitle() {
        XCTAssertEqual(read("Janvier\n16 : 10h-18h\n17 : 10h-18h\n23 : off\n24 : 12h-20h"), ["16 10.0-18.0", "17 10.0-18.0", "24 12.0-20.0", "23 repos"])
        XCTAssertEqual(read("Planning de janvier\n16 10h-18h"), ["16 10.0-18.0"])
    }

    func testStartAboveEnd() {
        XCTAssertEqual(read("Sam 16\n10:00\n18:00\nDim 17\n11:00\n19:00"), ["16 10.0-18.0", "17 11.0-19.0"])
        XCTAssertEqual(PlanningLines.joined("a\n9h\n12h\n14h"), "a\n9h\n12h\n14h", "Trois heures : on ne devine pas")
    }

    // MARK: Sans heures

    /// « Lundi matin » prend l'heure que tu fais d'habitude le matin, à vérifier.
    func testAMomentTakesYourUsualHours() {
        let calendar: Calendar = TestCalendar.paris
        func slot(_ day: Int, _ from: Int, _ to: Int) -> DateInterval { return DateInterval(start: makeDate(calendar, 2027, 1, day, from, 0), end: makeDate(calendar, 2027, 1, day, to, 0)) }
        let known: [DateInterval] = [slot(4, 9, 13), slot(5, 14, 20), slot(6, 9, 13), slot(8, 14, 20), slot(9, 9, 18), slot(2, 9, 18)]
        func hours(_ text: String) -> [String] {
            let now: Date = makeDate(calendar, 2027, 1, 13, 11, 0)
            return PlanningMessageParser.read(text, week: now, calendar: calendar, now: now, guessesWeek: true, known: known).entries.map { (entry: PlanningMessageParser.Entry) -> String in
                "\(calendar.component(.day, from: entry.day)) " + entry.ranges.map { "\($0.startMinutes / 60)-\($0.endMinutes / 60)" }.joined(separator: " ") + (entry.isGuessed ? " ?" : "")
            }
        }
        XCTAssertEqual(hours("jeudi matin, vendredi aprem, samedi journée"), ["14 9-13 ?", "15 14-20 ?", "16 9-18 ?"])
        XCTAssertEqual(hours("Jeudi 21 : matin\nSamedi 23 : journée"), ["21 9-13 ?", "23 9-18 ?"])
        XCTAssertEqual(hours("lundi matin 8h-12h, mardi aprem"), ["18 8-12", "19 14-20 ?"], "Une heure écrite passe avant")
        XCTAssertEqual(hours("samedi matin repos"), [])
        XCTAssertEqual(hours("tu peux venir samedi matin ?"), [], "Une question n'est pas un planning")
        XCTAssertEqual(hours("samedi soir on mange chez mamie"), [], "Jamais bossé le soir : rien à deviner")
    }

    // MARK: Ce qui remplace

    func testReplacedHoursAreNotASecondShift() {
        let calendar: Calendar = TestCalendar.paris
        let now: Date = makeDate(calendar, 2027, 1, 13, 11, 0)
        let known: [DateInterval] = [DateInterval(start: makeDate(calendar, 2027, 1, 16, 14, 0), end: makeDate(calendar, 2027, 1, 16, 18, 0))]
        func hours(_ text: String) -> [String] {
            return PlanningMessageParser.read(text, week: now, calendar: calendar, now: now, guessesWeek: true, known: known).entries.map { (entry: PlanningMessageParser.Entry) -> String in
                "\(calendar.component(.day, from: entry.day)) " + entry.ranges.map { "\($0.startMinutes / 60)-\($0.endMinutes / 60)" }.joined(separator: " ")
            }
        }
        for text in ["ton 14h-18h de samedi devient 10h-14h", "ton shift de samedi passe de 14h-18h à 10h-14h", "samedi c'est plus 14h-18h mais 10h-14h", "14h-18h samedi remplacé par 10h-14h", "samedi 10h-14h au lieu de 14h-18h"] {
            XCTAssertEqual(hours(text), ["16 10-14"], text)
        }
        XCTAssertEqual(hours("décale samedi de 14h à 16h"), ["16 16-20"], "Le créneau bouge, sa durée reste")
        XCTAssertEqual(hours("samedi 9h-12h et 14h-18h"), ["16 9-12 14-18"], "Une coupure garde ses deux moitiés")
    }

    /// Une annonce d'extra dit aussi le tarif : ni une heure, ni le nom de quelqu'un.
    func testARateIsNotAnHour() {
        let calendar: Calendar = TestCalendar.paris
        let now: Date = makeDate(calendar, 2027, 1, 13, 11, 0)
        for text in ["Extra vendredi 19h-minuit. Rémunération 12,50€/h. Tenue noire", "Extra vendredi 19h-minuit, 12.50€ de l'heure", "Dispo vendredi 19h-minuit ? Payé 13 €/h"] {
            let found = PlanningMessageParser.read(text, week: now, calendar: calendar, now: now, guessesWeek: true)
            XCTAssertEqual(found.entries.map { "\(calendar.component(.day, from: $0.day)) \($0.ranges.map { "\($0.startMinutes / 60)-\($0.endMinutes / 60)" })" }, ["15 [\"19-24\"]"], text)
            XCTAssertEqual(found.people, [], text)
        }
    }

    /// Le 13 janvier 2027 est en semaine 2, paire.
    func testEvenAndOddWeeksTakeTurns() {
        XCTAssertEqual(read("Semaine paire : lundi mardi 9h-17h\nSemaine impaire : jeudi vendredi 14h-20h"),
                       ["21 14.0-20.0", "22 14.0-20.0", "25 9.0-17.0", "26 9.0-17.0", "4 14.0-20.0", "5 14.0-20.0"])
        XCTAssertEqual(read("samedi 9h-17h (semaine paire)\ndimanche 10h-14h (semaine impaire)"), ["16 9.0-17.0", "24 10.0-14.0", "30 9.0-17.0", "7 10.0-14.0"])
        XCTAssertEqual(read("Semaine paire : samedi 9h-17h\nSemaine impaire : dimanche 10h-14h\njusqu'au 31 janvier"), ["16 9.0-17.0", "24 10.0-14.0", "30 9.0-17.0"])
        // « Semaine à venir » n'est pas une semaine A.
        XCTAssertEqual(read("Semaine à venir : lundi 9h-17h"), ["18 9.0-17.0"])
        XCTAssertEqual(read("1 semaine sur 2 le samedi 9h-17h"), ["16 9.0-17.0", "30 9.0-17.0", "13 9.0-17.0", "27 9.0-17.0"])
    }

    /// Tes créneaux déjà notés disent si la semaine en cours est la A ou la B.
    func testLettersFollowThePlanning() {
        let now: Date = makeDate(cal, 2027, 1, 13, 11, 0)
        let text: String = "Semaine A : samedi 9h-17h\nSemaine B : dimanche 14h-20h"
        func days(_ known: [DateInterval]) -> PlanningMessageParser.Result {
            return PlanningMessageParser.read(text, week: now, calendar: cal, now: now, guessesWeek: true, names: ["Léa"], known: known)
        }
        XCTAssertEqual(days([]).entries.first.map { cal.component(.day, from: $0.day) }, 16)
        XCTAssertTrue(days([]).isLetterGuessed)
        let known: DateInterval = DateInterval(start: makeDate(cal, 2027, 1, 17, 14, 0), end: makeDate(cal, 2027, 1, 17, 20, 0))
        XCTAssertEqual(days([known]).entries.map { cal.component(.day, from: $0.day) }, [17, 23, 31, 6])
        XCTAssertFalse(days([known]).isLetterGuessed)
    }

    func testEveryWeekExceptADate() {
        XCTAssertEqual(read("tous les samedis 9h-17h sauf le 23 et le 30 jusqu'au 15 février"), ["16 9.0-17.0", "6 9.0-17.0", "13 9.0-17.0"])
        XCTAssertEqual(read("chaque mardi 18h-22h sauf le 26/01"), ["19 18.0-22.0", "2 18.0-22.0", "9 18.0-22.0", "16 18.0-22.0"])
    }

    /// « Lundi : 9h » : la fin est celle que tu fais d'habitude, et reste à vérifier.
    func testALoneStartTakesTheUsualEnd() {
        let now: Date = makeDate(cal, 2027, 1, 13, 11, 0)
        let known: [DateInterval] = [4, 6].map { DateInterval(start: makeDate(cal, 2027, 1, $0, 9, 0), end: makeDate(cal, 2027, 1, $0, 13, 0)) }
        func entries(_ text: String) -> [PlanningMessageParser.Entry] {
            return PlanningMessageParser.read(text, week: now, calendar: cal, now: now, guessesWeek: true, names: ["Léa"], known: known).entries
        }
        XCTAssertEqual(entries("Jeudi : 9h\nVendredi : repos").map { $0.ranges.first?.endMinutes }, [13 * 60])
        XCTAssertEqual(entries("Jeudi : 9h").first?.isGuessed, true)
        XCTAssertTrue(entries("Jeudi : 14h").isEmpty, "Jamais fait : pas de fin inventée")
    }
}
