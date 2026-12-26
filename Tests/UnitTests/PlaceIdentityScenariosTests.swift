import XCTest
@testable import PersonalLifeTracker

/// Quelques semaines de vie simulées, avec du retard et des oublis reproductibles. Lieux et personnes inventés.
struct PlaceIdentityWorld {
    let calendar: Calendar = TestCalendar.paris
    /// Lundi de la première semaine : 5 octobre 2026, soit 45 jours d'historique jusqu'au 19 novembre.
    let first: Date = makeDate(TestCalendar.paris, 2026, 10, 5, 0, 0)
    var visits: [String: [PlaceVisitObservation]] = [:]
    var context: SchedulePlaceContext = SchedulePlaceContext()
    var poi: [String: (raw: String, category: PlaceType)] = [:]
    var names: [String: String] = [:]
    /// Lieux déjà enregistrés.
    var saved: [String: PlaceType] = [:]
    var now: Date
    /// Part des passages jamais livrés par iOS.
    var missing: Double = 0
    /// Écart d'heure maximal, en minutes.
    var wobble: Double = 10
    private var state: UInt64

    init(seed: UInt64 = 7, weeks: Int = 6) {
        state = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        now = TestCalendar.paris.date(byAdding: .day, value: 7 * weeks, to: first)!
    }

    mutating func random() -> Double {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Double(state >> 33) / Double(UInt64(1) << 31)
    }

    /// `weekday` : 1 lundi, 7 dimanche. Les heures peuvent dépasser 24 (lendemain).
    func at(_ week: Int, _ weekday: Int, _ hour: Double) -> Date {
        let extra: Int = Int(hour / 24)
        let day: Date = calendar.date(byAdding: .day, value: 7 * week + weekday - 1 + extra, to: first)!
        let minutes: Int = Int(((hour - Double(extra) * 24) * 60).rounded())
        return calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day)!
    }

    mutating func stay(_ place: String, _ week: Int, _ weekday: Int, _ from: Double, _ to: Double) {
        if random() < missing { return }
        let early: TimeInterval = (random() * 2 - 1) * wobble * 60
        let late: TimeInterval = (random() * 2 - 1) * wobble * 60
        let arrival: Date = at(week, weekday, from).addingTimeInterval(early)
        let departure: Date = at(week, weekday, to).addingTimeInterval(late)
        if departure <= now && departure > arrival {
            visits[place, default: []].append(PlaceVisitObservation(arrival: arrival, departure: departure, accuracy: 20))
        }
    }

    mutating func plan(_ week: Int, _ weekday: Int, _ from: Double, _ to: Double, employer: UUID? = nil, place: UUID? = nil) {
        context.shifts.append(SchedulePlaceShift(id: UUID(), start: at(week, weekday, from), end: at(week, weekday, to),
                                                 placeUID: place, employerUID: employer))
    }

    mutating func classes(_ week: Int, _ weekday: Int, _ from: Double, _ to: Double) {
        context.classDays.append(SchedulePlaceClassDay(start: at(week, weekday, from), end: at(week, weekday, to)))
    }

    /// Une nuit chez soi, du soir au matin.
    mutating func night(_ place: String, _ week: Int, _ weekday: Int, from: Double = 19, to: Double = 31.5) {
        stay(place, week, weekday, from, to)
    }

    func seen(_ place: String) -> [PlaceVisitObservation] {
        let cutoff: Date = now.addingTimeInterval(-PlaceDiscoveryRules.history)
        return (visits[place] ?? []).filter { (v: PlaceVisitObservation) -> Bool in return v.arrival >= cutoff }
    }

    func decide(_ place: String, lessons: [PlaceKindLesson] = [], nearby: [NearbyPlaceHint] = []) -> PlaceKindDecision {
        var others: [PlaceIdentityOther] = []
        for name in visits.keys.sorted() where name != place {
            let summary: PlaceIdentityNights = PlaceIdentityRules.summary(visits: seen(name), shifts: context.shifts, now: now,
                                                                          calendar: calendar)
            others.append(PlaceIdentityOther(isSavedHome: saved[name] == .domicile, nights: summary.nights, hours: summary.hours,
                                             classDays: SchedulePlaceRules.classMatch(visits: seen(name), context: context, now: now, calendar: calendar).classDates))
        }
        return PlaceKindClassifier.decide(PlaceKindSignals(
            visits: seen(place), name: names[place], poi: poi[place]?.raw, poiCategory: poi[place]?.category,
            latitude: 48.85, longitude: 2.35, nearby: nearby, lessons: lessons, calendar: calendar,
            schedule: context, others: others, now: now))
    }
}

/// Semaines réalistes : qui habite où, qui travaille où, qui étudie où, et quand l'app doit se taire.
final class PlaceIdentityScenariosTests: XCTestCase {
    private let shop: (raw: String, category: PlaceType) = (raw: "MKPOICategoryFoodMarket", category: .courses)
    private let school: (raw: String, category: PlaceType) = (raw: "MKPOICategorySchool", category: .cours)

    private func assertSure(_ decision: PlaceKindDecision, _ type: PlaceType, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(decision.leaning, type, "\(decision.scores)", file: file, line: line)
        XCTAssertEqual(decision.verdict, .confident, "\(decision.scores)", file: file, line: line)
    }

    // MARK: Taf

    /// Lycée en semaine, supermarché de 14 h à 22 h le mercredi, le samedi et le dimanche. Une seule semaine.
    // MARK: Lieux qui ne sont ni le taf ni l'école

    private func student(weeks: Int = 5, seed: UInt64 = 3) -> PlaceIdentityWorld {
        var w = PlaceIdentityWorld(seed: seed, weeks: weeks)
        for k in 0..<weeks {
            for d in 1...7 { w.night("maison", k, d) }
            for d in 1...5 { w.stay("lycee", k, d, 8, 17); w.classes(k, d, 8, 17) }
        }
        return w
    }

    func testFriendBusStopAndGrandparentsAreNotWorkNorErrands() {
        var w = student()
        for k in 0..<5 {
            w.stay("ami", k, 5, 20, 25.5)
            w.stay("ami", k, 6, 20.5, 26)
            w.stay("famille", k, 7, 12, 17)
            for d in 1...5 { w.stay("arret", k, d, 7.4, 7.6) }
        }
        XCTAssertNotEqual(w.decide("ami").leaning, .taf)
        XCTAssertNil(w.decide("famille").leaning)
        XCTAssertNil(w.decide("arret").leaning)
        // Un planning connu qui ne colle à aucune de ces soirées : c'est une sortie.
        for k in 0..<5 { w.plan(k, 3, 18, 20) }
        XCTAssertEqual(w.decide("ami").leaning, .sortie)
        XCTAssertEqual(w.decide("ami").verdict, .ask)
    }

    /// Stage aux heures de cours, emploi du temps toujours actif : jamais « ton école » avec certitude.
    func testInternshipDuringClassHoursIsNotTheSchool() {
        for seed: UInt64 in [2, 11, 29] {
            var w = PlaceIdentityWorld(seed: seed, weeks: 6)
            for k in 0..<6 {
                for d in 1...7 { w.night("maison", k, d) }
                for d in 1...5 { w.stay(k < 3 ? "lycee" : "stage", k, d, k < 3 ? 8 : 9, 17); w.classes(k, d, 8, 17) }
            }
            XCTAssertEqual(w.decide("lycee").leaning, .cours)
            XCTAssertEqual(w.decide("lycee").verdict, .confident)
            XCTAssertNotEqual(w.decide("stage").leaning, .cours)
            XCTAssertEqual(w.decide("stage").verdict, .ask)
        }
    }

    /// Interne du lundi au vendredi : on y dort, mais c'est l'école. Habiter en face d'une école ne change rien au domicile.
    func testBoardingSchoolIsTheSchool() {
        for seed: UInt64 in [2, 11, 29] {
            var w = PlaceIdentityWorld(seed: seed, weeks: 6)
            w.poi["lycee"] = school
            for k in 0..<6 {
                w.stay("lycee", k, 1, 8, 24 * 4 + 17)
                for d in 1...5 { w.classes(k, d, 8, 17) }
                for d in 5...7 { w.night("maison", k, d) }
            }
            assertSure(w.decide("lycee"), .cours)
            XCTAssertEqual(w.decide("maison").leaning, .domicile)
            var next = student(seed: seed)
            next.poi["maison"] = school
            assertSure(next.decide("maison"), .domicile)
        }
    }

    /// Fournil de 5 h à midi en semaine, sans planning : pas une école.
    func testStartingBeforeDawnIsNotASchool() {
        for seed: UInt64 in [2, 11, 29] {
            var w = PlaceIdentityWorld(seed: seed, weeks: 5)
            w.poi["fournil"] = (raw: "MKPOICategoryBakery", category: .courses)
            for k in 0..<5 {
                for d in 2...6 { w.stay("fournil", k, d, 5, 12) }
                for d in 1...7 { w.night("maison", k, d, from: 14, to: 28.5) }
            }
            XCTAssertEqual(w.decide("fournil").leaning, .taf)
        }
    }

    /// Deux bâtiments qui alternent restent tous les deux l'école.
    func testTwoSchoolBuildingsAreBothTheSchool() {
        var w = PlaceIdentityWorld(seed: 5, weeks: 5)
        for k in 0..<5 {
            for d in 1...7 { w.night("maison", k, d) }
            for d in 1...5 { w.stay(d <= 2 ? "annexe" : "lycee", k, d, 8, 17); w.classes(k, d, 8, 17) }
        }
        XCTAssertEqual(w.decide("annexe").leaning, .cours)
        XCTAssertEqual(w.decide("lycee").leaning, .cours)
    }

    func testStudentClosingShiftsInASupermarketIsWorkAfterOneWeek() {
        var world: PlaceIdentityWorld = PlaceIdentityWorld(weeks: 1)
        world.poi["magasin"] = shop
        for day in [3, 6, 7] {
            world.plan(0, day, 14, 22)
            world.stay("magasin", 0, day, 13.9, 22.1)
        }
        let decision: PlaceKindDecision = world.decide("magasin")
        assertSure(decision, .taf)
        XCTAssertEqual(decision.facts.first, "3 créneaux sur 3 correspondent")
    }

    func testStudentOpeningShiftsInASupermarketIsWorkAfterOneWeek() {
        var world: PlaceIdentityWorld = PlaceIdentityWorld(weeks: 1)
        world.poi["magasin"] = shop
        for day in [3, 6, 7] {
            world.plan(0, day, 6, 14)
            world.stay("magasin", 0, day, 5.85, 14.15)
        }
        let decision: PlaceKindDecision = world.decide("magasin")
        assertSure(decision, .taf)
        XCTAssertFalse(decision.isErrandToo)
    }

    /// Le même magasin sert aussi aux courses, hors créneau.
    func testShoppingWhereYouWorkKeepsWorkAndOffersBoth() {
        var world: PlaceIdentityWorld = PlaceIdentityWorld(weeks: 3)
        world.poi["magasin"] = shop
        for week in 0..<3 {
            for day in [3, 6] {
                world.plan(week, day, 14, 22)
                world.stay("magasin", week, day, 14, 22)
            }
            world.stay("magasin", week, 1, 18, 18.4)
        }
        let decision: PlaceKindDecision = world.decide("magasin")
        assertSure(decision, .taf)
        XCTAssertTrue(decision.isErrandToo)
    }

    /// Un autre supermarché, où l'on ne fait que passer.
    func testShopWhereYouOnlyBuyStaysShopping() {
        var world: PlaceIdentityWorld = PlaceIdentityWorld(weeks: 4)
        world.poi["autre magasin"] = shop
        for week in 0..<4 {
            for day in [3, 6] {
                world.plan(week, day, 14, 22)
                world.stay("magasin", week, day, 14, 22)
            }
            world.stay("autre magasin", week, 2, 18, 18.4)
        }
        assertSure(world.decide("autre magasin"), .courses)
        XCTAssertEqual(world.decide("autre magasin").scores[.taf], 0)
    }

    func testSplitShiftWithTheBreakSpentOutside() {
        var world: PlaceIdentityWorld = PlaceIdentityWorld(weeks: 1)
        for day in [4, 5, 6] {
            world.plan(0, day, 11, 15)
            world.plan(0, day, 19, 23)
            world.stay("resto", 0, day, 10.9, 15.1)
            world.stay("resto", 0, day, 18.9, 23.2)
        }
        let decision: PlaceKindDecision = world.decide("resto")
        assertSure(decision, .taf)
        XCTAssertEqual(decision.facts.first, "6 créneaux sur 6 correspondent")
    }

    /// La personne reste sur place entre les deux créneaux : un seul passage de 11 h à 23 h.
    func testSplitShiftWithTheBreakSpentInside() {
        var world: PlaceIdentityWorld = PlaceIdentityWorld(weeks: 1)
        for day in [4, 5, 6] {
            world.plan(0, day, 11, 15)
            world.plan(0, day, 19, 23)
            world.stay("resto", 0, day, 10.9, 23.2)
        }
        let decision: PlaceKindDecision = world.decide("resto")
        assertSure(decision, .taf)
        XCTAssertEqual(decision.facts.first, "6 créneaux sur 6 correspondent")
    }

    func testLateArrivalsAndOvertimeStillMatch() {
        var world: PlaceIdentityWorld = PlaceIdentityWorld(weeks: 2)
        for week in 0..<2 {
            for day in [2, 4] {
                world.plan(week, day, 9, 17)
                world.stay("bureau", week, day, 9.4, 18)
            }
        }
        assertSure(world.decide("bureau"), .taf)
        XCTAssertEqual(world.decide("bureau").facts.first, "4 créneaux sur 4 correspondent")
    }

    /// Poste de 22 h à 6 h, sommeil à la maison de 7 h à 15 h : ni l'un ni l'autre ne doit être inversé.
    func testNightWorkerKeepsHomeAndWorkApart() {
        var world: PlaceIdentityWorld = PlaceIdentityWorld(weeks: 3)
        for week in 0..<3 {
            for day in 1...4 {
                world.plan(week, day, 22, 30)
                world.stay("entrepôt", week, day, 21.8, 30.1)
                world.stay("maison", week, day + 1, 7, 21.2)
            }
            for day in 6...7 { world.night("maison", week, day, from: 20, to: 33) }
        }
        assertSure(world.decide("entrepôt"), .taf)
        assertSure(world.decide("maison"), .domicile)
        XCTAssertEqual(world.decide("entrepôt").scores[.domicile], 0)
    }

    /// Même poste de nuit, sans planning saisi : l'app demande, elle n'affirme pas que l'entrepôt est le domicile.
    func testNightWorkWithoutPlanningIsNeverAConfidentHome() {
        var world: PlaceIdentityWorld = PlaceIdentityWorld(weeks: 3)
        for week in 0..<3 {
            for day in 1...4 {
                world.stay("entrepôt", week, day, 21.8, 30.1)
                world.stay("maison", week, day + 1, 7, 21.2)
            }
            for day in 6...7 { world.night("maison", week, day, from: 20, to: 33) }
        }
        XCTAssertEqual(world.decide("entrepôt").verdict, .ask)
    }

    func testTwoEmployersAreTwoWorkplaces() {
        let first: UUID = UUID()
        let second: UUID = UUID()
        var world: PlaceIdentityWorld = PlaceIdentityWorld(weeks: 2)
        for week in 0..<2 {
            for day in [1, 3] {
                world.plan(week, day, 17, 21, employer: first)
                world.stay("pizzeria", week, day, 17, 21)
            }
            for day in [6, 7] {
                world.plan(week, day, 8, 13, employer: second)
                world.stay("marché", week, day, 8, 13)
            }
        }
        assertSure(world.decide("pizzeria"), .taf)
        assertSure(world.decide("marché"), .taf)
        XCTAssertEqual(world.decide("marché").facts.first, "4 créneaux sur 4 correspondent")
    }

    /// Un employeur, deux magasins en alternance : chacun ne voit que la moitié des créneaux.
    func testTwoSitesOfOneEmployerAreBothWork() {
        let employer: UUID = UUID()
        var world: PlaceIdentityWorld = PlaceIdentityWorld(weeks: 3)
        for week in 0..<3 {
            for (index, day) in [1, 2, 4, 5].enumerated() {
                world.plan(week, day, 9, 16, employer: employer)
                world.stay(index % 2 == 0 ? "site nord" : "site sud", week, day, 9, 16)
            }
        }
        assertSure(world.decide("site nord"), .taf)
        assertSure(world.decide("site sud"), .taf)
        XCTAssertEqual(world.decide("site nord").facts.first, "6 créneaux sur 12 correspondent")
    }

    /// Trois jours à la maison, deux au bureau. Un aller-retour à l'école le matin fait coller la maison au créneau.
    func testRemoteWorkKeepsHomeAsHome() {
        var world: PlaceIdentityWorld = PlaceIdentityWorld(weeks: 3)
        for week in 0..<3 {
            for day in 1...5 { world.plan(week, day, 9, 17) }
            for day in [1, 3] { world.stay("bureau", week, day, 9, 17) }
            for day in [2, 4, 5] { world.stay("maison", week, day, 8.9, 17.1) }
            for day in 1...7 { world.night("maison", week, day) }
        }
        assertSure(world.decide("maison"), .domicile)
        assertSure(world.decide("bureau"), .taf)
        XCTAssertLessThanOrEqual(world.decide("maison").scores[.taf] ?? 0, 40)
    }

    /// Arrêt maladie d'une semaine : les créneaux manqués ne comptent pas contre le lieu.
    func testSickLeaveDoesNotLowerTheMatch() {
        var world: PlaceIdentityWorld = PlaceIdentityWorld(weeks: 3)
        for week in 0..<3 {
            for day in [2, 4] {
                world.plan(week, day, 9, 17)
                if week != 1 { world.stay("bureau", week, day, 9, 17) }
            }
        }
        world.context.absences = [DateInterval(start: world.at(1, 1, 0), end: world.at(1, 7, 24))]
        XCTAssertEqual(world.decide("bureau").facts.first, "4 créneaux sur 4 correspondent")
        assertSure(world.decide("bureau"), .taf)
    }

    /// Salle de sport trois fois par semaine, sans jamais coller au planning.
    func testGymNextToWorkIsNotWork() {
        var world: PlaceIdentityWorld = PlaceIdentityWorld(weeks: 4)
        for week in 0..<4 {
            for day in [1, 3, 5] {
                world.plan(week, day, 9, 17)
                world.stay("bureau", week, day, 9, 17)
                world.stay("salle", week, day, 18.2, 20.5)
            }
        }
        XCTAssertNotEqual(world.decide("salle").leaning, .taf)
        XCTAssertEqual(world.decide("salle").verdict, .ask)
        assertSure(world.decide("bureau"), .taf)
    }

    // MARK: École

    /// Lycée de 8 h à 17 h, déjeuner dehors, emploi du temps saisi : sûr dès la première semaine.
    func testHighSchoolWithTimetableIsSureAfterThreeDays() {
        var world: PlaceIdentityWorld = PlaceIdentityWorld(weeks: 1)
        world.now = world.at(0, 3, 23)
        for day in 1...3 {
            world.classes(0, day, 8, 17)
            world.stay("lycée", 0, day, 7.8, 12)
            world.stay("lycée", 0, day, 13.2, 17.1)
        }
        let decision: PlaceKindDecision = world.decide("lycée")
        assertSure(decision, .cours)
        XCTAssertEqual(decision.facts.first, "3 jours de cours sur 3")
    }

    /// Sans emploi du temps, les vacances de la Toussaint (17 octobre au 2 novembre 2026) font la différence.
    func testHighSchoolWithoutTimetableIsRecognisedByTheHolidays() {
        var world: PlaceIdentityWorld = PlaceIdentityWorld(weeks: 6)
        for week in [0, 1, 4, 5] {
            for day in 1...5 { world.stay("lycée", week, day, 8, 17) }
        }
        XCTAssertEqual(world.decide("lycée").verdict, .ask)
        for week in [2, 3] {
            for day in 1...5 { world.context.breakDays.insert(world.at(week, day, 0)) }
        }
        let decision: PlaceKindDecision = world.decide("lycée")
        assertSure(decision, .cours)
        XCTAssertTrue(decision.facts.contains("jamais pendant les vacances"))
    }

    /// Un bureau du lundi au vendredi ressemble à un lycée, sauf qu'on y va pendant les vacances.
    func testOfficeVisitedDuringSchoolHolidaysIsNotASchool() {
        var world: PlaceIdentityWorld = PlaceIdentityWorld(weeks: 6)
        for week in 0..<6 {
            for day in 1...5 { world.stay("bureau", week, day, 8.5, 17.5) }
        }
        for week in [2, 3] {
            for day in 1...5 { world.context.breakDays.insert(world.at(week, day, 0)) }
        }
        let decision: PlaceKindDecision = world.decide("bureau")
        XCTAssertNotEqual(decision.leaning, .cours)
        XCTAssertEqual(decision.verdict, .ask)
    }

    /// Alternance : trois jours au lycée, deux en entreprise.
    func testApprenticeHasASchoolAndAWorkplace() {
        var world: PlaceIdentityWorld = PlaceIdentityWorld(weeks: 2)
        for week in 0..<2 {
            for day in 1...3 {
                world.classes(week, day, 8, 16)
                world.stay("cfa", week, day, 8, 16)
            }
            for day in 4...5 {
                world.plan(week, day, 9, 17)
                world.stay("atelier", week, day, 9, 17)
            }
        }
        assertSure(world.decide("cfa"), .cours)
        assertSure(world.decide("atelier"), .taf)
        XCTAssertEqual(world.decide("cfa").scores[.taf] ?? 100, 0, accuracy: 0.5)
    }

    /// Surveillant dans un lycée : Plans dit école, le planning dit taf.
    func testWorkingInASchoolIsWork() {
        var world: PlaceIdentityWorld = PlaceIdentityWorld(weeks: 2)
        world.poi["collège"] = school
        for week in 0..<2 {
            for day in [1, 2, 4] {
                world.plan(week, day, 7.5, 13)
                world.stay("collège", week, day, 7.5, 13)
            }
        }
        XCTAssertEqual(world.decide("collège").leaning, .taf)
        XCTAssertEqual(world.decide("collège").facts.first, "6 créneaux sur 6 correspondent")
    }

    // MARK: Domicile

    /// Fin à 22 h, départ à 5 h 20 le lendemain : la nuit compte quand même.
    func testHomeOfSomeoneWhoClosesThenOpens() {
        var world: PlaceIdentityWorld = PlaceIdentityWorld(weeks: 2)
        for week in 0..<2 {
            for day in 1...5 { world.night("appart", week, day, from: 22.7, to: 29.3) }
        }
        let decision: PlaceKindDecision = world.decide("appart")
        assertSure(decision, .domicile)
        XCTAssertEqual(decision.facts.first, "10 nuits")
    }

    /// Une semaine sur deux chez chaque parent.
    func testAlternatingCustodyGivesTwoHomes() {
        var world: PlaceIdentityWorld = PlaceIdentityWorld(weeks: 5)
        for week in 0..<5 {
            for day in 1...7 { world.night(week % 2 == 0 ? "maison A" : "maison B", week, day) }
        }
        assertSure(world.decide("maison A"), .domicile)
        assertSure(world.decide("maison B"), .domicile)
        // 35 soirs, le dernier n'est pas fini quand on regarde : 34 nuits, dont 14 chez B.
        XCTAssertEqual(world.decide("maison B").facts.first, "14 nuits sur 34")
    }

    /// Coloc en semaine, chez les parents le vendredi et le samedi soir.
    func testWeekendAtTheParentsIsNotHome() {
        var world: PlaceIdentityWorld = PlaceIdentityWorld(weeks: 5)
        for week in 0..<5 {
            for day in [1, 2, 3, 4, 7] { world.night("coloc", week, day) }
            for day in [5, 6] { world.night("parents", week, day) }
        }
        assertSure(world.decide("coloc"), .domicile)
        XCTAssertEqual(world.decide("coloc").facts.first, "24 nuits sur 34")
        XCTAssertEqual(world.decide("parents").verdict, .ask)
        XCTAssertNotEqual(world.decide("parents").leaning, .taf)
    }

    /// Deux nuits par semaine chez quelqu'un, en semaine : une question, pas un second domicile.
    func testTwoNightsAWeekAtSomeonesPlaceOnlyAsks() {
        var world: PlaceIdentityWorld = PlaceIdentityWorld(weeks: 5)
        for week in 0..<5 {
            for day in 1...7 { world.night(day == 3 || day == 4 ? "chez Sacha" : "maison", week, day) }
        }
        assertSure(world.decide("maison"), .domicile)
        XCTAssertEqual(world.decide("chez Sacha").verdict, .ask)
    }

    /// Dix nuits de vacances d'affilée ailleurs.
    func testHolidayStayIsNotASecondHome() {
        var world: PlaceIdentityWorld = PlaceIdentityWorld(weeks: 5)
        for week in 0..<5 {
            for day in 1...7 {
                let away: Bool = week == 2 || (week == 3 && day <= 3)
                world.night(away ? "gîte" : "maison", week, day, from: away ? 16 : 19, to: away ? 34 : 31.5)
            }
        }
        world.saved["maison"] = .domicile
        XCTAssertEqual(world.decide("gîte").verdict, .ask)
        world.saved = [:]
        XCTAssertEqual(world.decide("gîte").verdict, .ask)
        assertSure(world.decide("maison"), .domicile)
    }

    func testHotelIsNeverAConfidentHome() {
        var world: PlaceIdentityWorld = PlaceIdentityWorld(weeks: 1)
        world.poi["hôtel"] = (raw: "MKPOICategoryHotel", category: .autre)
        for day in 1...5 { world.night("hôtel", 0, day) }
        XCTAssertEqual(world.decide("hôtel").verdict, .ask)
        XCTAssertNotEqual(world.decide("hôtel").leaning, .domicile)
    }

    /// Cinq nuits à l'hôpital : ni domicile ni taf. Habiter à côté, plusieurs semaines : domicile.
    func testAFewNightsInHospitalAreNotHome() {
        var world: PlaceIdentityWorld = student()
        world.poi["hopital"] = (raw: "MKPOICategoryHospital", category: .autre)
        world.stay("hopital", 4, 1, 9, 24 * 5 + 11)
        XCTAssertNotEqual(world.decide("hopital").leaning, .domicile)
        XCTAssertEqual(world.decide("hopital").verdict, .ask)
        world.poi["maison"] = (raw: "MKPOICategoryHospital", category: .autre)
        XCTAssertEqual(world.decide("maison").leaning, .domicile)
    }

    /// Sorti d'un bar à 2 h du matin, trois samedis de suite.
    func testLateBarIsNotANight() {
        var world: PlaceIdentityWorld = PlaceIdentityWorld(weeks: 3)
        for week in 0..<3 { world.stay("bar", week, 6, 21, 26) }
        XCTAssertEqual(PlaceIdentityRules.nights(world.seen("bar"), calendar: world.calendar).count, 0)
        XCTAssertNotEqual(world.decide("bar").leaning, .domicile)
    }

    /// Quatre jours sans sortir : une seule présence, plusieurs nuits.
    func testALongWeekendAtHomeCountsEveryNight() {
        var world: PlaceIdentityWorld = PlaceIdentityWorld(weeks: 1)
        world.stay("maison", 0, 1, 19, 24 * 3 + 9)
        XCTAssertEqual(PlaceIdentityRules.nights(world.seen("maison"), calendar: world.calendar).count, 3)
    }

    // MARK: Trop peu pour affirmer

    func testThinEvidenceNeverGivesACertainty() {
        var world: PlaceIdentityWorld = PlaceIdentityWorld(weeks: 1)
        world.plan(0, 2, 9, 17)
        world.stay("bureau", 0, 2, 9, 17)
        world.classes(0, 3, 8, 16)
        world.stay("lycée", 0, 3, 8, 16)
        world.night("maison", 0, 4)
        world.stay("magasin", 0, 5, 18, 18.4)
        for place in ["bureau", "lycée", "maison", "magasin"] {
            XCTAssertEqual(world.decide(place).verdict, .ask, place)
        }
    }

    /// Deux créneaux retrouvés : un bon indice, une question, pas une affirmation.
    func testTwoMatchingShiftsLeanButAsk() {
        var world: PlaceIdentityWorld = PlaceIdentityWorld(weeks: 1)
        for day in [2, 4] {
            world.plan(0, day, 9, 13)
            world.stay("boutique", 0, day, 9, 13)
        }
        let decision: PlaceKindDecision = world.decide("boutique")
        XCTAssertEqual(decision.leaning, .taf)
        XCTAssertEqual(decision.verdict, .ask)
        XCTAssertEqual(decision.question, "C'est ton taf ?")
    }

    // MARK: Ce que la personne a répondu

    /// Deux réponses au même endroit passent devant toutes les règles, et une réponse à 300 m n'y change rien.
    func testAnswersWinHereAndStayLocal() {
        var world: PlaceIdentityWorld = PlaceIdentityWorld(weeks: 2)
        for week in 0..<2 {
            for day in 1...7 { world.night("maison", week, day) }
        }
        func answers(_ latitude: Double) -> [PlaceKindLesson] {
            return ["a", "b"].map { (key: String) -> PlaceKindLesson in
                return PlaceKindLesson(key: key, latitude: latitude, longitude: 2.35, chosen: PlaceType.taf.rawValue,
                                       suggested: PlaceType.domicile.rawValue, patternKey: nil, date: world.now)
            }
        }
        XCTAssertEqual(world.decide("maison", lessons: answers(48.85)).leaning, .taf)
        assertSure(world.decide("maison", lessons: answers(48.85 + 300 / 111_194.93)), .domicile)
    }

    /// Domicile à 300 m du lieu de contrat : les nuits passent devant le voisinage.
    func testHomeThreeHundredMetersFromWorkIsHome() {
        var world: PlaceIdentityWorld = PlaceIdentityWorld(weeks: 2)
        for week in 0..<2 {
            for day in 1...7 { world.night("maison", week, day) }
            for day in [2, 4] { world.stay("maison", week, day, 12, 14.5) }
        }
        let contract: NearbyPlaceHint = NearbyPlaceHint(type: .taf, distance: 300, name: "Boulot", isContractPlace: true)
        let decision: PlaceKindDecision = world.decide("maison", nearby: [contract])
        assertSure(decision, .domicile)
        XCTAssertLessThan(decision.scores[.taf] ?? 100, 40)
    }

    // MARK: Simulation : beaucoup de vies, avec des passages perdus par iOS

    private struct Tally {
        var right: Int = 0
        var asked: Int = 0
        var wrong: Int = 0
        var total: Int { return right + asked + wrong }
        mutating func add(_ decision: PlaceKindDecision, expected: PlaceType) {
            if decision.verdict == .ask { asked += 1 } else if decision.leaning == expected { right += 1 } else { wrong += 1 }
        }
    }

    /// Étudiant qui dort chez soi, va au lycée, travaille dans un supermarché et fait ses courses ailleurs.
    private func studentLife(seed: UInt64, weeks: Int) -> PlaceIdentityWorld {
        var world: PlaceIdentityWorld = PlaceIdentityWorld(seed: seed, weeks: weeks)
        world.missing = 0.15
        world.wobble = 20
        world.poi["taf"] = shop
        world.poi["courses"] = shop
        for week in 0..<weeks {
            for day in 1...5 {
                world.classes(week, day, 8, day == 3 ? 12 : 17)
                world.stay("cours", week, day, 7.9, day == 3 ? 12.1 : 17.1)
            }
            let opens: Bool = world.random() < 0.5
            for day in [3, 6, 7] {
                let from: Double = day == 3 || !opens ? 14 : 6
                world.plan(week, day, from, from + 8)
                world.stay("taf", week, day, from, from + 8)
            }
            for day in 1...7 { world.night("domicile", week, day, from: day == 3 ? 22.5 : 19.5, to: opens && day >= 5 && day < 7 ? 29.5 : 31.3) }
            world.stay("courses", week, 2, 18, 18.5)
            world.stay("courses", week, 5, 18, 18.3)
        }
        return world
    }

    private func run(weeks: Int, lives: Int = 100) -> [PlaceType: Tally] {
        var result: [PlaceType: Tally] = [:]
        for seed in 1...lives {
            let world: PlaceIdentityWorld = studentLife(seed: UInt64(seed), weeks: weeks)
            for type in [PlaceType.taf, .cours, .domicile, .courses] {
                var tally: Tally = result[type] ?? Tally()
                tally.add(world.decide(type.rawValue), expected: type)
                result[type] = tally
            }
        }
        return result
    }

    func testAHundredStudentLivesAreNeverWronglyLabelled() {
        for weeks in 1...6 {
            let result: [PlaceType: Tally] = run(weeks: weeks)
            for type in [PlaceType.taf, .cours, .domicile, .courses] {
                let tally: Tally = result[type] ?? Tally()
                print("SIMULATION semaines=\(weeks) \(type.rawValue) justes=\(tally.right) questions=\(tally.asked) erreurs=\(tally.wrong)")
                XCTAssertEqual(tally.wrong, 0, "\(type.rawValue) après \(weeks) semaines")
                XCTAssertEqual(tally.total, 100)
            }
        }
    }

    func testMostPlacesAreKnownAfterTwoWeeks() {
        let result: [PlaceType: Tally] = run(weeks: 2)
        XCTAssertGreaterThanOrEqual(result[.taf]?.right ?? 0, 90)
        XCTAssertGreaterThanOrEqual(result[.cours]?.right ?? 0, 90)
        XCTAssertGreaterThanOrEqual(result[.domicile]?.right ?? 0, 90)
    }

    /// Vie de bureau : domicile en coloc, bureau en semaine, salle, médiathèque le soir, deux nuits chez quelqu'un, week-end chez les parents.
    /// `planned` : le planning de taf est saisi, avec un jour de télétravail.
    private func officeLife(seed: UInt64, weeks: Int, planned: Bool) -> PlaceIdentityWorld {
        var world: PlaceIdentityWorld = PlaceIdentityWorld(seed: seed, weeks: weeks)
        world.missing = 0.15
        world.wobble = 25
        for week in 0..<weeks {
            for day in 1...5 {
                if planned { world.plan(week, day, 9, 17.5) }
                if day == 5 { world.stay("domicile", week, day, 7.6, 17.8) } else { world.stay("taf", week, day, 9, 17.5) }
            }
            for day in [1, 3] { world.stay("salle", week, day, 18.2, 19.8) }
            for day in [2, 4] { world.stay("médiathèque", week, day, 18, 20.2) }
            let isAway: Bool = week % 2 == 1
            for day in 1...7 {
                if day == 3 || day == 4 {
                    world.night("ami", week, day, from: 20.5, to: 32.3)
                } else if isAway && (day == 5 || day == 6) {
                    world.night("parents", week, day, from: 20, to: 34)
                } else {
                    world.night("domicile", week, day, from: 20.7, to: 31.8)
                }
            }
        }
        return world
    }

    /// Seuls le bureau et le domicile ont le droit d'être affirmés, et jamais sous un autre nom.
    func testOfficeLivesNeverGiveAWrongCertainty() {
        for planned in [true, false] {
            for weeks in [1, 2, 4, 6] {
                var home: Tally = Tally()
                var work: Tally = Tally()
                var falseAlarms: [String] = []
                for seed in 1...50 {
                    let world: PlaceIdentityWorld = officeLife(seed: UInt64(seed), weeks: weeks, planned: planned)
                    home.add(world.decide("domicile"), expected: .domicile)
                    work.add(world.decide("taf"), expected: .taf)
                    for place in ["salle", "médiathèque", "ami", "parents"] where world.visits[place] != nil {
                        let decision: PlaceKindDecision = world.decide(place)
                        if decision.verdict == .confident { falseAlarms.append("\(place) \(decision.leaning?.rawValue ?? "") graine \(seed)") }
                    }
                }
                print("SIMULATION bureau planning=\(planned) semaines=\(weeks) domicile justes=\(home.right) questions=\(home.asked) erreurs=\(home.wrong), taf justes=\(work.right) questions=\(work.asked) erreurs=\(work.wrong), ailleurs=\(falseAlarms.count)")
                XCTAssertEqual(home.wrong + work.wrong, 0)
                XCTAssertEqual(falseAlarms, [])
            }
        }
    }
}
