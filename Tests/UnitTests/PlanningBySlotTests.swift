import XCTest
@testable import PersonalLifeTracker

/// Le planning rangé par créneau, le SMS de l'intérim, la légende sur une ligne. Mercredi 13 janvier 2027.
final class PlanningBySlotTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.paris

    private func read(_ text: String, names: [String] = []) -> PlanningMessageParser.Result {
        let now: Date = makeDate(calendar, 2027, 1, 13, 11, 0)
        // Le lundi, comme dans l'app : la semaine de ce calendrier commence un dimanche.
        let week: Date = PlanningRules.weekStart(for: now, calendar: calendar)
        return PlanningMessageParser.read(text, week: week, calendar: calendar, now: now, guessesWeek: true, names: names)
    }

    private func days(_ result: PlanningMessageParser.Result) -> [String] {
        return result.entries.sorted { $0.day < $1.day }.map { (entry: PlanningMessageParser.Entry) -> String in
            "\(calendar.component(.day, from: entry.day)) " + entry.ranges.map { "\($0.startMinutes / 60)-\($0.endMinutes / 60)" }.joined(separator: " ")
        }
    }

    private let team: String = "Vendredi 15\n- ouverture (9h-15h) : Léa, Tom\n- fermeture (15h-22h) : Aubin, Karim\nSamedi 16\n- ouverture (9h-15h) : Aubin, Tom\n- fermeture (15h-22h) : Léa, Karim"

    func testEachOneFindsTheirSlots() {
        XCTAssertEqual(days(read(team, names: ["Aubin"])), ["15 15-22", "16 9-15"])
        XCTAssertEqual(days(read(team, names: ["Léa"])), ["15 9-15", "16 15-22"])
        XCTAssertTrue(read(team, names: ["Aubin"]).skippedLines.isEmpty)
    }

    func testAJobIsNotSomeone() {
        XCTAssertEqual(days(read("Lundi 18\n9h-15h : Caisse\nMardi 19\n9h-15h : Rayon", names: ["Aubin"])), ["18 9-15", "19 9-15"])
        XCTAssertEqual(PlanningBySlot.byPerson("Lundi 18\n9h-15h : Caisse"), "Lundi 18\n9h-15h : Caisse")
    }

    func testStartAndEndOnTwoLines() {
        XCTAssertEqual(days(read("Shift confirmé\nDate : 16/01/2027\nHeure de début : 18:00\nHeure de fin : 23:00\nLieu : Entrepôt B")), ["16 18-23"])
        XCTAssertEqual(days(read("Date : 16/01/2027\nPrise de poste : 6h\nFin de poste : 14h")), ["16 6-14"])
    }

    func testALetterAndItsDate() {
        XCTAssertEqual(days(read("L 18 6h-13h\nM 19 6h-13h\nM 20 13h-20h")), ["18 6-13", "19 6-13", "20 13-20"])
        XCTAssertEqual(days(read("L18 6h-13h\nM20 13h-20h")), ["18 6-13", "20 13-20"])
    }

    func testAWordLegend() {
        XCTAssertEqual(days(read("Mon planning\nL 18 : matin\nM 19 : matin\nM 20 : soir\n(matin = 6h-13h, soir = 13h-20h)")), ["18 6-13", "19 6-13", "20 13-20"])
    }

    func testTheSameHoursOnADatedDay() {
        XCTAssertEqual(days(read("Présence le samedi 16 janvier de 7h à 14h ainsi que le dimanche 17 janvier aux mêmes horaires")), ["16 7-14", "17 7-14"])
    }

    /// Le 23 tombe un samedi : c'est la date. Le 18 n'en est pas un : c'est l'heure.
    func testADateThenAnHour() {
        XCTAssertEqual(days(read("samedi 23 à 7h-12h")), ["23 7-12"])
        XCTAssertEqual(days(read("sam. 23 à 7h-12h")), ["23 7-12"])
        XCTAssertEqual(days(read("dimanche 24 à 6h, 5h de taf")), ["24 6-11"])
        XCTAssertEqual(days(read("samedi 18 à 22h")), ["16 18-22"])
        XCTAssertTrue(read("samedi 23 à 7h").entries.isEmpty)
    }

    func testARestDayThenAWorkDay() {
        let moved: PlanningMessageParser.Result = read("je te mets de repos dimanche et tu viens lundi 9h-17h à la place")
        XCTAssertEqual(days(moved), ["18 9-17"])
        XCTAssertEqual(moved.cancelled.map { calendar.component(.day, from: $0) }, [17])
        XCTAssertEqual(read("repos dimanche et lundi").cancelled.count, 2)
    }

    func testOtherRosterShapes() {
        let shapes: [String] = ["VENDREDI 15\n9H-15H : LÉA, AUBIN\n15H-22H : KARIM, TOM", "Vendredi 15\n9h-15h\nLéa\nAubin\n15h-22h\nKarim\nTom",
                                "*Vendredi 15/01*\n☀️ 9h-15h ➡️ Léa + Aubin\n🌙 15h-22h ➡️ Karim + Tom", "Vendredi 15\nMatin : 9h-15h\n- Léa\n- Aubin\nSoir : 15h-22h\n- Tom"]
        for text in shapes { XCTAssertEqual(days(read(text, names: ["Aubin"])), ["15 9-15"], text) }
        XCTAssertEqual(days(read("Vendredi 15 janvier 2027\nMatin 9h-13h : Léa et Aubin\nAprem 13h-19h : Tom\nSoir 19h-23h : Tom et Aubin", names: ["Aubin"])), ["15 9-13 19-23"])
        XCTAssertEqual(days(read("Vendredi 15\n9h-15h\nCaisse\nSamedi 16\n14h-18h\nRayon", names: ["Aubin"])), ["15 9-15", "16 14-18"])
        XCTAssertEqual(days(read("Vendredi 15\n9h-15h : CAISSE, RAYON", names: ["Aubin"])), ["15 9-15"])
    }

    /// Une coupure écrite fait deux services, une pause en minutes n'en fait qu'un.
    func testASplitShiftIsTwoRanges() {
        XCTAssertEqual(days(read("sam 23 11-23 (coupure 15-18)")), ["23 11-15 18-23"])
        XCTAssertEqual(days(read("Samedi 10h-22h coupure 14h-18h")), ["16 10-14 18-22"])
        XCTAssertEqual(days(read("Samedi 10h-19h pause de 15 à 20 min")), ["16 10-19"])
    }

    func testSeveralDatesOnOneLine() {
        XCTAssertEqual(days(read("Aubin 18/1 9-13 19/1 9-13 21/1 14-18", names: ["Aubin"])), ["18 9-13", "19 9-13", "21 14-18"])
        XCTAssertEqual(days(read("planning février : 2, 3, 5 et 6 de 9h à 14h")), ["2 9-14", "3 9-14", "5 9-14", "6 9-14"])
    }

    func testStartAndEndSaidInPassing() {
        XCTAssertEqual(days(read("Tu fais l'ouverture samedi (8h30) jusqu'à 14h")), ["16 8-14"])
        XCTAssertEqual(days(read("Rappel : inventaire dimanche 24 à 6h30, fin prévue 12h")), ["24 6-12"])
        XCTAssertEqual(days(read("merci d'être là à 9h45 pour 10h samedi, fin 18h")), ["16 10-18"])
        XCTAssertEqual(days(read("Dès lundi 18, tu commences à 7h30, fin 15h30 jusqu'à vendredi")), ["18 7-15", "19 7-15", "20 7-15", "21 7-15", "22 7-15"])
    }

    /// Les heures de Tom restent à Tom.
    func testSwappedHoursStayWithTheOtherOne() {
        let swap: PlanningMessageParser.Result = read("tu peux échanger ton samedi avec Tom ? il prend 10h-18h et toi dimanche 9h-15h")
        XCTAssertEqual(days(swap), ["17 9-15"])
        XCTAssertEqual(swap.cancelled.map { calendar.component(.day, from: $0) }, [16])
        XCTAssertEqual(read("le 18 tu fais 9h-15h et le 20 rien").cancelled.map { calendar.component(.day, from: $0) }, [20])
    }

    func testTheOtherEndDoesNotMove() {
        let now: Date = makeDate(calendar, 2027, 1, 13, 11, 0)
        let known: [DateInterval] = [DateInterval(start: makeDate(calendar, 2027, 1, 14, 9, 0), end: makeDate(calendar, 2027, 1, 14, 13, 0))]
        let late = PlanningAdjust.read("Demain viens plutôt à 10h, tu finiras à la même heure", known: known, now: now, calendar: calendar)
        XCTAssertEqual(late?.range.startMinutes, 600)
        XCTAssertEqual(late?.range.endMinutes, 780)
        // « Comme d'hab » ne recopie pas la semaine d'avant : l'autre bout ne bouge pas.
        let usual: PlanningMessageParser.Result = PlanningMessageParser.read("demain tu viens à 10h, tu finis comme d'hab", week: now, calendar: calendar, now: now, guessesWeek: true, names: [], known: known)
        XCTAssertEqual(days(usual), ["14 10-13"])
        let later: PlanningMessageParser.Result = PlanningMessageParser.read("demain tu arrives comme d'habitude et tu finis à 15h", week: now, calendar: calendar, now: now, guessesWeek: true, names: [], known: known)
        XCTAssertEqual(days(later), ["14 9-15"])
    }

    func testATrainingWithItsFullDateKeepsItsHours() {
        for line in ["Mardi 19/01 formation 9h-17h au siège", "Mardi 19 janvier : formation 9h-17h", "Mardi 19/01/2027 formation 9h-17h"] {
            XCTAssertEqual(days(read(line)), ["19 9-17"], line)
        }
        XCTAssertEqual(read("Mardi 19/01 formation").cancelled.map { calendar.component(.day, from: $0) }, [19])
    }

    /// « MAR » en majuscules se lisait « MA » puis « R » : mardi repos, et toute la semaine glissait d'un jour.
    func testCapitalDaysStayOnTheirDay() {
        let wanted: [String] = ["19 9-13", "20 14-20", "22 9-13", "23 10-19"]
        for text in ["Semaine du 18/01\nLUN repos, MAR 9-13, MER 14-20, JEU repos, VEN 9-13, SAM 10-19, DIM repos",
                     "Semaine du 18/01\nLUN\tMAR\tMER\tJEU\tVEN\tSAM\tDIM\nR\t9-13\t14-20\tR\t9-13\t10-19\tR",
                     "SEMAINE DU 18/01 AU 24/01\nLUN MAR MER JEU VEN SAM DIM\nR 9-13 14-20 R 9-13 10-19 R",
                     "Semaine du 18/01\nL M M J V S D\nR 9h - 13h 14h - 20h R 9h - 13h 10h - 19h R"] {
            let result: PlanningMessageParser.Result = read(text)
            XCTAssertEqual(days(result), wanted, text)
            XCTAssertEqual(result.cancelled.map { calendar.component(.day, from: $0) }.sorted(), [18, 21, 24], text)
        }
        // Un tiret seul est un jour vide, pas la suite d'une heure.
        XCTAssertEqual(days(read("Semaine du 18/01\nLun Mar Mer Jeu Ven\n9-13 - 14-18 - 9-13")), ["18 9-13", "20 14-18", "22 9-13"])
    }

    /// « Du 15 au 22 février », reçu en janvier : une semaine, pas cinq.
    func testAMonthSaidOnceCountsForBothEnds() {
        func off(_ text: String) -> [Date] { return read(text).cancelled.sorted() }
        XCTAssertEqual(off("Vacances du 15 au 22 février").first, makeDate(calendar, 2027, 2, 15, 0, 0))
        XCTAssertEqual(off("Vacances du 15 au 22 février").count, 8)
        XCTAssertEqual(off("Congé accepté du 1er au 5 février").count, 5)
        XCTAssertEqual(off("Congés du lundi 15 au vendredi 19 février").count, 5)
        XCTAssertEqual(off("Congés du 28 au 3 février").first, makeDate(calendar, 2027, 1, 28, 0, 0))
        XCTAssertEqual(read("Du 1er au 5 février 9h-17h").entries.count, 5)
    }

    func testTheWeekNumberCountsWhereverItIs() {
        for text in ["Horaires semaine 4 : 9h-17h du lundi au vendredi", "9h-17h du lundi au vendredi semaine 4"] {
            XCTAssertEqual(days(read(text)), ["25 9-17", "26 9-17", "27 9-17", "28 9-17", "29 9-17"], text)
        }
        XCTAssertEqual(days(read("Lundi 9h-17h, mardi 10h-18h (semaine 4)")), ["25 9-17", "26 10-18"])
    }

    func testTrainingIsWorkAndNobodyIsCalledFinally() {
        XCTAssertEqual(days(read("Formation le 20/01 de 9h à 17h au siège")), ["20 9-17"])
        XCTAssertTrue(read("Formation le 20/01 de 9h à 17h au siège").cancelled.isEmpty)
        XCTAssertTrue(read("Mercredi : formation").entries.isEmpty)
        for text in ["Finalement samedi c'est repos pour toi", "Désolé samedi repos", "J'ai enlevé ton samedi", "J'ai enlevé ton samedi 9h-15h", "Je t'enlève de samedi"] {
            XCTAssertEqual(read(text).cancelled.map { calendar.component(.day, from: $0) }, [16], text)
            XCTAssertTrue(read(text).entries.isEmpty, text)
        }
        XCTAssertEqual(read("Absence validée le 22/01").cancelled.map { calendar.component(.day, from: $0) }, [22])
    }

    /// Ce que le chef écrit pour dire « ne viens pas » ou « c'est quelqu'un d'autre ».
    func testNotComingIsSaidInManyWays() {
        for text in ["Pas la peine de venir samedi", "Reste chez toi samedi", "Plus obligé de venir samedi", "Tom prend ton samedi 10h-18h",
                     "Léa récupère ton créneau de samedi", "Je te donne ton samedi", "Viens pas samedi"] {
            XCTAssertEqual(read(text).cancelled.map { calendar.component(.day, from: $0) }, [16], text)
            XCTAssertTrue(read(text).entries.isEmpty, text)
        }
        XCTAssertTrue(read("Pas la peine de venir samedi avant 11h").cancelled.isEmpty)
        XCTAssertTrue(read("Pas besoin de toi samedi avant 11h").cancelled.isEmpty)
    }

    func testTheHoursOfSomeoneElseAreNotMine() {
        XCTAssertEqual(days(read("Tom fait samedi 9h-15h et toi 15h-19h")), ["16 15-19"])
        XCTAssertEqual(days(read("Tom bosse samedi, tu fais dimanche 9h-15h")), ["17 9-15"])
        XCTAssertEqual(days(read("Tom vient samedi, toi aussi 9h-15h")), ["16 9-15"])
        let swap: PlanningMessageParser.Result = read("Échange : tu fais le samedi de Léa 9h-15h et elle fait ton vendredi")
        XCTAssertEqual(days(swap), ["16 9-15"])
        XCTAssertEqual(swap.cancelled.map { calendar.component(.day, from: $0) }, [15])
    }

    func testShortWritings() {
        let line: PlanningMessageParser.Result = read("Planning : L 9-17 M 9-17 Me R J 14-20 V 14-20 S 9-13 D R")
        XCTAssertEqual(days(line), ["11 9-17", "12 9-17", "14 14-20", "15 14-20", "16 9-13"])
        XCTAssertEqual(line.cancelled.map { calendar.component(.day, from: $0) }, [13, 17])
        XCTAssertEqual(days(read("L: 0900-1700, Ma: 1400-2000")), ["18 9-17", "19 14-20"])
        XCTAssertEqual(days(read("Jeu 21 : 14h..20h")), ["21 14-20"])
        XCTAssertEqual(days(read("Année 2026-2027 : lundi 9h-17h")), ["18 9-17"])
        XCTAssertEqual(days(read("Tu ouvres samedi à 7h et tu fermes à 14h")), ["16 7-14"])
    }

    func testOpeningAndClosingMoveOneEnd() {
        let now: Date = makeDate(calendar, 2027, 1, 13, 11, 0)
        let known: [DateInterval] = [DateInterval(start: makeDate(calendar, 2027, 1, 16, 10, 0), end: makeDate(calendar, 2027, 1, 16, 18, 0))]
        func hours(_ text: String) -> String {
            let found = PlanningAdjust.read(text, known: known, now: now, calendar: calendar)
            return "\((found?.range.startMinutes ?? 0) / 60)-\((found?.range.endMinutes ?? 0) / 60)"
        }
        XCTAssertEqual(hours("Tu ouvres samedi à 7h"), "7-18")
        XCTAssertEqual(hours("Tu fermes samedi à 20h"), "10-20")
        XCTAssertEqual(hours("On ferme plus tôt samedi, fin 17h"), "10-17")
        XCTAssertEqual(hours("RDV 9h samedi"), "9-18")
    }

    /// « Toute la semaine prochaine repos » effaçait la semaine en cours.
    func testAWeekOffIsTheRightWeek() {
        for text in ["Toute la semaine prochaine repos", "Semaine prochaine : repos", "Tu ne travailles pas la semaine prochaine", "Congés semaine prochaine"] {
            XCTAssertEqual(read(text).cancelled.map { calendar.component(.day, from: $0) }.sorted(), [18, 19, 20, 21, 22, 23, 24], text)
        }
        XCTAssertEqual(read("Semaine prochaine lundi repos, mardi 9h-17h").cancelled.count, 1)
    }

    func testAClosedShopIsADayOff() {
        for text in ["Fermeture exceptionnelle samedi", "On ouvre pas samedi", "Le resto est fermé samedi", "Samedi fermé", "Oublie samedi", "Oublie samedi 10h-18h", "Grève samedi, reste chez toi"] {
            XCTAssertEqual(read(text).cancelled.map { calendar.component(.day, from: $0) }, [16], text)
            XCTAssertTrue(read(text).entries.isEmpty, text)
        }
        XCTAssertEqual(read("Magasin fermé du 1er au 7 février").cancelled.count, 7)
        // La fermeture est aussi un service.
        for text in ["Fermeture samedi", "Tu fermes samedi", "N'oublie pas samedi 10h-18h", "Samedi fermeture 14h-20h"] {
            XCTAssertTrue(read(text).cancelled.isEmpty, text)
        }
        let moved: PlanningMessageParser.Result = read("Au lieu de samedi tu viens dimanche 10h-18h")
        XCTAssertEqual(days(moved), ["17 10-18"])
        XCTAssertEqual(moved.cancelled.map { calendar.component(.day, from: $0) }, [16])
    }

    func testTwoDaysSwapWhenOneIsKnown() {
        let now: Date = makeDate(calendar, 2027, 1, 13, 11, 0)
        let known: [DateInterval] = [DateInterval(start: makeDate(calendar, 2027, 1, 16, 10, 0), end: makeDate(calendar, 2027, 1, 16, 18, 0))]
        for text in ["On inverse samedi et dimanche", "On inverse dimanche et samedi"] {
            let move: PlanningDayMove? = PlanningDayMove.find(text, known: known, now: now, calendar: calendar)
            XCTAssertEqual(move?.from.map { calendar.component(.day, from: $0) }, [16], text)
            XCTAssertEqual(move?.to.map { calendar.component(.day, from: $0.day) }, [17], text)
        }
    }

    func testAHalfDayOffAndAnEmptyLetter() {
        XCTAssertEqual(days(read("Lundi 18\nMatin 9h-13h\nAprès-midi repos\nMardi 19\nMatin repos\nAprès-midi 14h-18h")), ["18 9-13", "19 14-18"])
        XCTAssertTrue(read("Mardi 19 matin repos, après-midi 14h-18h").cancelled.isEmpty)
        // Le « M / » du mardi compte : le « M » d'après est bien mercredi.
        for off in ["/", "x", "-"] { XCTAssertEqual(days(read("L 9h-13h\nM \(off)\nM 14h-20h")), ["11 9-13", "13 14-20"], off) }
        XCTAssertEqual(days(read("Tu travailles :\nlundi 9h\nà 13h\nmercredi 14h\nà 20h")), ["11 9-13", "13 14-20"])
    }

    func testARangeSharedByNamesAndDays() {
        let text: String = "Ouverture 7h-14h : Aubin lundi mardi, Léa mercredi\nFermeture 14h-21h : Léa lundi mardi, Aubin mercredi"
        let mine: PlanningMessageParser.Result = PlanningMessageParser.read(text, week: makeDate(calendar, 2027, 1, 13, 0, 0), calendar: calendar, now: makeDate(calendar, 2027, 1, 13, 11, 0), names: ["Aubin"])
        XCTAssertEqual(days(mine), ["11 7-14", "12 7-14", "13 14-21"])
    }

    /// Dit un mercredi, « mercredi prochain » n'est pas aujourd'hui, même pour un repos.
    func testNextWednesdayOffIsNotToday() {
        for text in ["repos mercredi prochain", "mercredi prochain repos", "tu bosses pas mercredi prochain", "le magasin est fermé mercredi prochain"] {
            let result: PlanningMessageParser.Result = read(text)
            XCTAssertTrue(result.entries.isEmpty, text)
            XCTAssertEqual(result.cancelled.map { calendar.component(.day, from: $0) }, [20], text)
        }
    }

    /// « Bonjour Sam » est un prénom, « salut sam 10-18 » reste samedi.
    func testSamIsSometimesSomeone() {
        XCTAssertEqual(days(read("Bonjour Sam, voici vos horaires : le 15/01 de 08h00 à 12h00, le 16/01 de 14h00 à 19h00")), ["15 8-12", "16 14-19"])
        XCTAssertEqual(days(read("Salut Sam tu bosses vendredi 17-21 et dimanche 10-18")), ["15 17-21", "17 10-18"])
        XCTAssertEqual(days(read("Salut Sam, demain 14h-18h ça te va ?")), ["14 14-18"])
        for text in ["salut sam 10-18 et dim 10-18", "Salut, sam 10-18 et dim 10-18", "Salut Sam et dim 10-18"] { XCTAssertEqual(days(read(text)), ["16 10-18", "17 10-18"], text) }
        XCTAssertEqual(days(read("Salut Sam 14-18 ?")), ["16 14-18"])
        // Vendredi est passé.
        XCTAssertEqual(days(read("Merci Sam pour vendredi, dimanche 10-18")), ["17 10-18"])
        XCTAssertEqual(days(read("Merci pour samedi 10-18")), ["16 10-18"])
    }

    func testTheSameHoursThenTheirDays() {
        for text in ["Samedi 10-18, idem dimanche et lundi", "samedi 10-18 mêmes horaires dimanche lundi", "samedi 10-18 pareil pour dimanche et lundi"] {
            XCTAssertEqual(days(read(text)), ["16 10-18", "17 10-18", "18 10-18"], text)
        }
        XCTAssertEqual(days(read("samedi 10-18, idem dimanche, lundi 9-12")), ["16 10-18", "17 10-18", "18 9-12"])
        XCTAssertEqual(days(read("vendredi 9-12, idem samedi 14-18")), ["15 9-12", "16 14-18"])
        XCTAssertEqual(read("samedi 10-18, idem dimanche, lundi repos").cancelled.map { calendar.component(.day, from: $0) }, [18])
    }

    /// Le jour remplacé part, avec ses anciennes heures.
    func testNewHoursOnAnotherDay() {
        for text in ["vendredi 9-13 au lieu de samedi", "vendredi 9-13 au lieu de samedi 10-18", "vendredi au lieu de samedi 9-13", "vendredi 9h-13h à la place de samedi"] {
            XCTAssertEqual(days(read(text)), ["15 9-13"], text)
            XCTAssertEqual(read(text).cancelled.map { calendar.component(.day, from: $0) }, [16], text)
        }
        XCTAssertTrue(read("samedi 14h-18h au lieu de 10h-18h").cancelled.isEmpty)
    }

    func testADayBetweenTheWordAndItsHour() {
        for text in ["Tu commences samedi à 8h et tu pars à 14h", "Tu fais l'ouverture samedi donc 8h, et tu pars à 14h", "samedi tu arrives à 8h et on finit à 14h"] { XCTAssertEqual(days(read(text)), ["16 8-14"], text) }
        XCTAssertEqual(days(read("samedi 10h-18h, le camion arrive à 11h")), ["16 10-18"])
        XCTAssertEqual(days(read("samedi 9h-17h, tu pars à 16h si c'est calme")), ["16 9-17"])
    }

    /// Une adresse et un endroit ne sont ni des dates ni des collègues.
    func testAPlaceIsNotADay() {
        for text in ["Samedi 16 au magasin de la rue du 8 mai, 9h-17h", "RDV samedi place du 14 juillet, 9h-17h", "Samedi 9h-17h au 14 rue du 11 novembre 1918", "Samedi 16 rue Pasteur 9h-17h", "Samedi 16 au 12 avenue de Paris 9h-17h"] {
            XCTAssertEqual(days(read(text)), ["16 9-17"], text)
        }
        XCTAssertEqual(days(read("Samedi 16 au magasin, lundi 9-17")), ["16 9-17", "18 9-17"])
        XCTAssertEqual(days(read("samedi au lundi 9-17")), ["16 9-17", "17 9-17", "18 9-17"])
        XCTAssertEqual(days(read("Boutique rue Gambetta : jeudi 9-12, vendredi 9-12")), ["14 9-12", "15 9-12"])
    }

    /// Les jours d'un collègue ne sont pas les tiens dès qu'une ligne dit « Toi ».
    func testTheLineSayingYou() {
        XCTAssertEqual(days(read("Léa : lun mar mer 9h-17h\nToi : jeu ven 12h-20h, sam 9h-17h")), ["14 12-20", "15 12-20", "16 9-17"])
        XCTAssertEqual(days(read("Léa : lundi 9h-17h\nToi : jeudi 12h-20h")), ["14 12-20"])
        XCTAssertEqual(days(read("Pour toi : jeudi 12h-20h\nLéa : lundi 9h-17h")), ["14 12-20"])
        XCTAssertEqual(days(read("Bonjour Léa,\nTu bosses jeudi 9h-17h\nTu fais aussi samedi 10h-18h")), ["14 9-17", "16 10-18"])
    }

    /// « M 19/01 RH » : un repos le 19, pas un service de 19 h à 1 h.
    func testTheDateNamesTheLetter() {
        let read = self.read("L 18/01 09:00 13:00\nM 19/01 RH\nM 20/01 CP\nJ 21/01 12:00 20:00\nD 24/01")
        XCTAssertEqual(days(read), ["18 9-13", "21 12-20"])
        XCTAssertEqual(read.cancelled.map { calendar.component(.day, from: $0) }, [19, 20])
    }

    /// Plusieurs personnes sur la même ligne, l'ancien horaire rappelé, des dates à points.
    func testEachPartOfTheLine() {
        XCTAssertEqual(days(read("Samedi : Léa 9h-14h, toi 14h-20h")), ["16 14-20"])
        XCTAssertEqual(days(read("Samedi toi 9h-14h, Léa 14h-20h")), ["16 9-14"])
        XCTAssertEqual(days(read("Samedi : Léa 9h-14h, toi 14h-20h\nDimanche : Léa 9h-13h")), ["16 14-20"])
        XCTAssertEqual(days(read("Samedi tu bosses avec Léa 9h-14h, dimanche avec Tom 10h-15h")), ["16 9-14", "17 10-15"])
        XCTAssertEqual(days(read("Samedi c'est 11h-19h et plus 10h-18h\nDimanche reste pareil 9h-13h")), ["16 11-19", "17 9-13"])
        XCTAssertEqual(days(read("Samedi 9h-13h, dimanche pareil")), ["16 9-13", "17 9-13"])
        XCTAssertEqual(days(read("18.01. 08:00-16:30\n19.01. repos\n20.01. 12:00-20:00")), ["18 8-16", "20 12-20"])
    }

    /// Une liste de mois avec « R », un jour cité avant, une ligne de total.
    func testMonthListsAndTotals() {
        let month = self.read("Janvier 2027\n18 14h-21h\n19 R\n20 14h-21h\n22 R")
        XCTAssertEqual(days(month), ["18 14-21", "20 14-21"])
        XCTAssertEqual(month.cancelled.map { calendar.component(.day, from: $0) }, [19, 22])
        XCTAssertEqual(days(read("Disponibilités demandées : samedi 16 et dimanche 17\nTu fais samedi 16 de 10h à 15h")), ["16 10-15"])
        XCTAssertEqual(days(read("Samedi\net dimanche 9h-13h")), ["16 9-13", "17 9-13"])
        let sheet = self.read("18/01 lundi 08:30 12:30 13:30 17:30 8:00\n20/01 mercredi REPOS 0:00\nTotal semaine 8:00")
        XCTAssertEqual(sheet.skippedLines, [])
        XCTAssertEqual(days(sheet), ["18 8-12 13-17"])
        XCTAssertEqual(days(read("Total semaine 35h : samedi 9-17")), ["16 9-17"])
    }

    /// « Lundi de la semaine pro », « lundi en 8 », « tu bosses plus demain ».
    func testWhichWeek() {
        for text in ["Lundi de la semaine pro 9h-13h", "lundi semaine prochaine 9h-13h", "la semaine pro lundi 9h-13h"] { XCTAssertEqual(days(read(text)), ["18 9-13"], text) }
        XCTAssertEqual(days(read("Tu commences lundi en 8 à 9h jusqu'à 17h")), ["25 9-17"])
        XCTAssertEqual(days(read("mercredi en huit 10h-18h")), ["20 10-18"])
        func off(_ text: String) -> [Int] { return read(text).cancelled.map { calendar.component(.day, from: $0) } }
        XCTAssertEqual(off("Vendredi de la semaine pro repos"), [22])
        XCTAssertEqual(off("la semaine prochaine jeudi et vendredi off"), [21, 22])
        XCTAssertEqual(off("repos vendredi la semaine prochaine"), [22])
        XCTAssertEqual(off("la semaine prochaine tu bosses pas").count, 7)
        XCTAssertEqual(off("demain tu bosses plus"), [14])
        XCTAssertEqual(days(read("tu bosses plus de 8h samedi, 9h-18h")), ["16 9-18"])
    }

    func testAWishFindsItsWeek() {
        let now: Date = makeDate(calendar, 2027, 1, 13, 11, 0)
        guard case .moment(let moment)? = QuickWish.read("dentiste lundi en 8 à 15h", categories: [], isRunning: false, now: now, calendar: calendar) else { return XCTFail("rien") }
        XCTAssertEqual(moment.start, makeDate(calendar, 2027, 1, 25, 15, 0))
        guard case .moment(let next)? = QuickWish.read("dentiste mardi de la semaine pro 15h", categories: [], isRunning: false, now: now, calendar: calendar) else { return XCTFail("rien") }
        XCTAssertEqual(next.name, "Dentiste")
        XCTAssertEqual(next.start, makeDate(calendar, 2027, 1, 19, 15, 0))
    }

    /// Un tableau copié, des heures l'une sous l'autre.
    func testCopiedTables() {
        XCTAssertEqual(days(read("| Jour | Début | Fin | Pause |\n|---|---|---|---|\n| Lundi 18 | 9h | 17h | 1h |\n| Mardi 19 | 9h | 12h | 13h | 17h | 7h |\n| Mercredi 20 | - | - | - |")), ["18 9-17", "19 9-12 13-17"])
        XCTAssertEqual(days(read("LUN 18\n09:00\n13:00\n4h00\nMAR 19\nRepos\nMER 20\n14:00\n18:00\n4h00")), ["18 9-13", "20 14-18"])
        XCTAssertEqual(days(read("Lundi 18\n9h\n13h\n14h\n18h")), ["18 9-13 14-18"])
        XCTAssertEqual(days(read("Lun 18/01 | 09:00 | 13:00 | 14:00 | 18:00\nMar 19/01 | RH")), ["18 9-13 14-18"])
    }

    /// « Du 18 au 23, repos jeudi » : jeudi n'est pas travaillé.
    func testADayOffInsideARange() {
        for text in ["Lundi 18 au samedi 23 : 14h-21h, repos jeudi", "Du 18 au 23/01 : 14h-21h (repos le 21)", "Lundi 18 au samedi 23 : 14h-21h, jeudi repos"] {
            XCTAssertEqual(days(read(text)), ["18 14-21", "19 14-21", "20 14-21", "22 14-21", "23 14-21"], text)
            XCTAssertEqual(read(text).cancelled.map { calendar.component(.day, from: $0) }, [21], text)
        }
        let week = self.read("Du lundi au vendredi 9h-17h. Samedi repos")
        XCTAssertEqual(days(week).count, 5)
        XCTAssertEqual(week.cancelled.map { calendar.component(.day, from: $0) }, [16])
    }

    /// Deux équipes : laquelle est la tienne ? Une seule : la tienne.
    func testTwoTeams() {
        let two = self.read("Équipe A : lundi mardi 6h-14h\nÉquipe B : lundi mardi 14h-22h")
        XCTAssertEqual(days(two), [])
        XCTAssertEqual(two.people, ["Équipe-A", "Équipe-B"])
        XCTAssertEqual(days(read("Équipe A\nlundi 18 6h-14h")), ["18 6-14"])
    }

    /// « Tom bosse à ta place » : ton jour s'enlève, celui d'à côté reste.
    func testSomeoneInYourPlace() {
        func off(_ text: String) -> [Int] { return read(text).cancelled.map { calendar.component(.day, from: $0) } }
        for text in ["Samedi c'est Tom qui bosse à ta place", "Tom fait ton service samedi", "Samedi Léa prend ton créneau", "Finalement samedi c'est Léa qui te remplace"] {
            XCTAssertEqual(off(text), [16], text)
        }
        XCTAssertEqual(off("Tom vient à ta place samedi, toi tu fais vendredi 9h-13h"), [16])
        XCTAssertEqual(days(read("Tom vient à ta place samedi, toi tu fais vendredi 9h-13h")), ["15 9-13"])
        for text in ["Qui prend ton service samedi ?", "Si Tom vient à ta place samedi, préviens-moi", "Samedi personne fait ton service", "Samedi tu prends ton service à 10h"] {
            XCTAssertEqual(off(text), [], text)
        }
    }

    /// « Vendredi c'est 16h finalement » : le début change, la fin prévue reste.
    func testOneNewHour() {
        let now: Date = makeDate(calendar, 2027, 1, 13, 11, 0)
        let known: [DateInterval] = [DateInterval(start: makeDate(calendar, 2027, 1, 15, 17, 0), end: makeDate(calendar, 2027, 1, 15, 21, 0))]
        for text in ["Vendredi c'est 16h finalement", "Finalement vendredi 16h", "Vendredi plutôt 16h"] {
            let range: ShiftTimeRange? = PlanningAdjust.read(text, known: known, now: now, calendar: calendar)?.range
            XCTAssertEqual(range?.startMinutes, 16 * 60, text)
            XCTAssertEqual(range?.endMinutes, 21 * 60, text)
        }
        XCTAssertNil(PlanningAdjust.read("Vendredi c'est 16h", known: known, now: now, calendar: calendar))
        XCTAssertNil(PlanningAdjust.read("Vendredi plutôt 22h", known: known, now: now, calendar: calendar))
    }

    /// Trois jours écrits à la suite : aucun ne se perd.
    func testDaysInARow() {
        for text in ["18-19-21 janvier 9h-17h", "18/19/21 janvier 9h-17h", "Les 18, 19 et 21 9h-17h", "les 18-19-21 9h-17h", "18, 19, 21 janvier 9h-17h"] {
            XCTAssertEqual(days(read(text)), ["18 9-17", "19 9-17", "21 9-17"], text)
        }
        XCTAssertEqual(days(read("18-01-2027 9h-17h")), ["18 9-17"])
        XCTAssertEqual(days(read("18/01-19/01-21/01 9h-17h")), ["18 9-17", "19 9-17", "21 9-17"])
        XCTAssertEqual(days(read("Les samedis 16, 23 et 30 9h-17h")), ["16 9-17", "23 9-17", "30 9-17"])
        XCTAssertEqual(days(read("Le week-end du 16 9h-17h")), ["16 9-17", "17 9-17"])
        XCTAssertEqual(days(read("Le 18 et 19 9-17")), ["18 9-17", "19 9-17"])
        XCTAssertEqual(days(read("18/01/27 9h-17h")), ["18 9-17"])
        // « Le 30 », dit le 13 janvier : ce mois-ci, pas le 30 décembre.
        XCTAssertEqual(read("Le 30 9h-17h").entries.first.map { calendar.component(.month, from: $0.day) }, 1)
        // Un début lundi, une fin mardi : pas une journée de douze heures.
        XCTAssertEqual(days(read("Ouverture 9h lundi, fermeture 21h mardi")), [])
        XCTAssertEqual(days(read("Samedi de neuf heures et demie à dix-huit heures")), ["16 9-18"])
    }
}
