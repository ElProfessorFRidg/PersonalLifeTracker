import XCTest
@testable import PersonalLifeTracker

/// Des vies simulées jour après jour, livrées comme iOS les livre : position bruitée, heures décalées, séjours coupés,
/// passages manquants, petites sorties. Tout passe par `PlaceDiscoveryRules.record`, puis par le classeur comme dans l'app.
/// Lieux et personnes inventés.
struct PlaceProfileSim {
    struct Stop {
        let place: String
        let arrival: Date
        let departure: Date
    }

    struct Reading {
        /// Avis sur chaque lieu réel proposé à l'écran.
        var shown: [String: PlaceKindDecision] = [:]
        /// Nombre de cartes proposées pour ce lieu réel.
        var cards: [String: Int] = [:]
        var candidates: [DiscoveredPlace] = []

        func said(_ place: String) -> String {
            guard let d = shown[place] else { return "-" }
            let kind: String = d.leaning?.rawValue ?? "?"
            return d.verdict == .confident ? kind.uppercased() : "\(kind)?"
        }
    }

    let calendar: Calendar = TestCalendar.paris
    /// Lundi 5 octobre 2026.
    let first: Date = makeDate(TestCalendar.paris, 2026, 10, 5, 0, 0)
    /// Position de chaque lieu en mètres (est, nord).
    var positions: [String: (x: Double, y: Double)] = [:]
    var stops: [Stop] = []
    var context: SchedulePlaceContext = SchedulePlaceContext()
    var poi: [String: (raw: String, category: PlaceType)] = [:]
    var missing: Double = 0.08
    private var state: UInt64

    init(seed: UInt64) {
        state = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
    }

    mutating func random() -> Double {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Double(state >> 33) / Double(UInt64(1) << 31)
    }

    mutating func between(_ a: Double, _ b: Double) -> Double { return a + (b - a) * random() }

    /// `day` : 0 = lundi 5 octobre. Les heures peuvent dépasser 24.
    func at(_ day: Int, _ hour: Double) -> Date {
        let extra: Int = Int(hour / 24)
        let date: Date = calendar.date(byAdding: .day, value: day + extra, to: first)!
        let minutes: Int = Int(((hour - Double(extra) * 24) * 60).rounded())
        return calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: date)!
    }

    /// Un séjour, arrivée et départ décalés. Parfois une sortie de 10 à 20 minutes au milieu, parfois rien n'est livré.
    mutating func stay(_ place: String, _ day: Int, _ from: Double, _ to: Double, wobble: Double = 10,
                       outing: Double = 0.25, canMiss: Bool = true) {
        if canMiss && random() < missing { return }
        let arrival: Date = at(day, from).addingTimeInterval(between(-wobble, wobble) * 60)
        let departure: Date = at(day, to).addingTimeInterval(between(-wobble, wobble) * 60)
        if departure <= arrival { return }
        let length: TimeInterval = departure.timeIntervalSince(arrival)
        if length > 2 * 3600 && random() < outing {
            let out: Date = arrival.addingTimeInterval(length * between(0.15, 0.7))
            let back: Date = out.addingTimeInterval(between(10, 20) * 60)
            stops.append(Stop(place: place, arrival: arrival, departure: out))
            stops.append(Stop(place: place, arrival: back, departure: departure))
        } else {
            stops.append(Stop(place: place, arrival: arrival, departure: departure))
        }
    }

    mutating func shift(_ day: Int, _ from: Double, _ to: Double) {
        context.shifts.append(SchedulePlaceShift(id: UUID(), start: at(day, from), end: at(day, to)))
    }

    mutating func lessons(_ day: Int, _ from: Double, _ to: Double) {
        context.classDays.append(SchedulePlaceClassDay(start: at(day, from), end: at(day, to)))
    }

    /// Ce que l'app dit à la fin du jour `days` (1 = fin du lundi), avec ou sans planning saisi.
    mutating func read(after days: Int, planning: Bool) -> Reading {
        let now: Date = at(days - 1, 23.75)
        var schedule: SchedulePlaceContext = SchedulePlaceContext()
        if planning { schedule = context }
        var candidates: [DiscoveredPlace] = []
        let ordered: [Stop] = stops.filter { (s: Stop) -> Bool in return s.departure <= now }
            .sorted { (a: Stop, b: Stop) -> Bool in return a.departure < b.departure }
        // Le bruit ne dépend que du passage : même relecture à 3, 7 ou 14 jours.
        for stop in ordered {
            var noise = PlaceProfileSim(seed: UInt64(stop.arrival.timeIntervalSince(first)))
            let spot = positions[stop.place]!
            let accuracy: Double = noise.between(10, 60)
            // L'écart réel reste le plus souvent sous la précision annoncée.
            let radius: Double = noise.between(0, accuracy * 0.7)
            let angle: Double = noise.between(0, 2 * Double.pi)
            let latitude: Double = 48.85 + (spot.y + radius * sin(angle)) / 111_195
            let longitude: Double = 2.35 + (spot.x + radius * cos(angle)) / (111_195 * cos(48.85 * Double.pi / 180))
            PlaceDiscoveryRules.record(in: &candidates, latitude: latitude, longitude: longitude, accuracy: accuracy,
                                       arrival: stop.arrival, departure: stop.departure, now: stop.departure)
        }
        for index in candidates.indices {
            if let known = poi[name(of: candidates[index])] {
                candidates[index].context = DiscoveredPlaceContext(name: nil, address: nil, category: known.category, poi: known.raw)
            }
        }
        return read(candidates, schedule: schedule, now: now)
    }

    func name(of c: DiscoveredPlace) -> String {
        let y: Double = (c.latitude - 48.85) * 111_195
        let x: Double = (c.longitude - 2.35) * 111_195 * cos(48.85 * Double.pi / 180)
        return positions.min { (a, b) -> Bool in
            return hypot(a.value.x - x, a.value.y - y) < hypot(b.value.x - x, b.value.y - y)
        }!.key
    }

    /// Copie de `PlaceDiscovery.read` sans SwiftData.
    private func read(_ candidates: [DiscoveredPlace], schedule: SchedulePlaceContext, now: Date) -> Reading {
        let memory: PlaceKindMemory = PlaceKindMemory()
        let plan: PlaceSuggestionPlan = PlaceSuggestionMerge.plan(
            candidates: candidates, places: [], now: now, calendar: calendar, learnedDistance: nil,
            leaning: { (c: DiscoveredPlace) -> PlaceType? in
                return PlaceKindClassifier.ownDecision(of: c, now: now, calendar: calendar, schedule: schedule).leaning
            },
            isSure: { (c: DiscoveredPlace) -> Bool in
                return PlaceKindClassifier.ownDecision(of: c, now: now, calendar: calendar, schedule: schedule).isProven
            })
        let presence: [UUID: PlaceIdentityOther] = PlaceIdentityRules.presence(candidates: candidates, places: [],
                                                                               schedule: schedule, now: now, calendar: calendar)
        var result: Reading = Reading()
        result.candidates = candidates
        var best: [String: Int] = [:]
        for item in plan.suggestions {
            let suggestion: DiscoveredPlace = item.suggestion
            let ids: Set<UUID> = Set(suggestion.mergedIDs ?? [suggestion.id])
            let others: [PlaceIdentityOther] = presence.filter { !ids.contains($0.key) }.map { $0.value }
            let decision: PlaceKindDecision = PlaceKindClassifier.identify(
                suggestion, places: [], contractPlaceUIDs: [], memory: memory, now: now, calendar: calendar,
                schedule: schedule, others: others)
            let place: String = name(of: suggestion)
            result.cards[place, default: 0] += 1
            if suggestion.arrivals.count > best[place] ?? -1 {
                best[place] = suggestion.arrivals.count
                result.shown[place] = decision
            }
        }
        return result
    }
}

// MARK: Profils

enum PlaceProfiles {
    static let names: [String] = ["lyceen", "etudiant", "interne", "parents", "alternant", "nuit", "maison", "batiments",
                                  "supermarche", "vacances"]

    static func make(_ name: String, seed: UInt64) -> PlaceProfileSim {
        var w = PlaceProfileSim(seed: seed)
        w.positions = ["maison": (0, 0), "maison B": (3000, 500), "ecole": (900, 900), "annexe": (1070, 960),
                       "taf": (-1500, 400), "courses": (500, -700), "parents": (9000, 9000), "gite": (60_000, 10_000)]
        for d in 0..<21 { day(name, d, &w) }
        return w
    }

    private static func home(_ w: inout PlaceProfileSim, _ d: Int, _ from: Double, _ to: Double, place: String = "maison") {
        w.stay(place, d, from, to, wobble: 20, outing: 0.2)
    }

    private static func school(_ w: inout PlaceProfileSim, _ d: Int, _ from: Double, _ to: Double, place: String = "ecole") {
        w.lessons(d, from, to)
        if w.random() < 0.4 && to - from > 6 {
            // Déjeuner dehors.
            w.stay(place, d, from - 0.1, 12, wobble: 8)
            w.stay(place, d, 13.1, to, wobble: 8)
        } else {
            w.stay(place, d, from - 0.1, to, wobble: 8)
        }
    }

    private static func day(_ name: String, _ d: Int, _ w: inout PlaceProfileSim) {
        let weekday: Int = d % 7  // 0 lundi
        let week: Int = d / 7
        let weekend: Bool = weekday >= 5
        switch name {
        case "lyceen":
            if !weekend {
                school(&w, d, 8, 17)
                home(&w, d, 17.5, 31.4)
            } else if weekday == 5 {
                w.shift(d, 10, 18); w.stay("taf", d, 9.85, 18.1)
                home(&w, d, 18.6, 34)
            } else {
                home(&w, d, 10, 31.4)
                if w.random() < 0.5 { w.stay("courses", d, 11, 11.4) }
            }
        case "etudiant":
            let evenings: [Int] = week % 2 == 0 ? [1, 3, 4] : [0, 3]
            if !weekend {
                let starts: [Double] = [9, 10, 8, 13, 9]
                let ends: [Double] = [16, 17, 12, 17, 15]
                school(&w, d, starts[weekday], ends[weekday])
                if evenings.contains(weekday) {
                    let from: Double = [17.5, 18, 19][Int(w.random() * 3)]
                    let to: Double = from + [3.5, 4, 5][Int(w.random() * 3)]
                    w.shift(d, from, to); w.stay("taf", d, from - 0.1, to + 0.1)
                    home(&w, d, to + 0.6, 31.5)
                } else {
                    home(&w, d, ends[weekday] + 0.7, 31.5)
                }
            } else {
                home(&w, d, 11, 34)
                if weekday == 5 { w.stay("courses", d, 15, 15.6) }
            }
        case "interne":
            if weekday == 0 {
                // Du lundi matin au vendredi après-midi sur place, mercredi après-midi parfois dehors.
                w.stay("ecole", d, 7.9, 24 * 2 + 13, wobble: 10, outing: 0, canMiss: false)
                w.stay("ecole", d + 2, 17, 24 * 2 + 16.5, wobble: 10, outing: 0, canMiss: false)
            }
            if !weekend { w.lessons(d, 8, 17) }
            if weekday == 4 { home(&w, d, 18, 24 * 3 + 7, place: "parents") }
        case "parents":
            let house: String = week % 2 == 0 ? "maison" : "maison B"
            if !weekend {
                school(&w, d, 8, 17)
                home(&w, d, 17.6, 31.3, place: house)
            } else if weekday == 5 {
                home(&w, d, 10, 34, place: house)
            } else {
                home(&w, d, 11, 31.3, place: house)
            }
        case "alternant":
            if !weekend {
                if week % 2 == 0 {
                    school(&w, d, 8.5, 17.5)
                } else {
                    w.shift(d, 9, 17)
                    w.stay("taf", d, 8.85, 12.1)
                    w.stay("taf", d, 13, 17.1)
                }
                home(&w, d, 18.2, 31.8)
            } else {
                home(&w, d, 12, 33)
            }
        case "nuit":
            if weekday < 4 {
                w.shift(d, 22, 30); w.stay("taf", d, 21.85, 30.1)
                home(&w, d, 30.7, 45.3)
            } else if weekday == 4 {
                home(&w, d, 30.7 - 24 + 24, 55)
            } else if weekday == 5 {
                home(&w, d, 33, 59)
            } else {
                home(&w, d, 36, 45.3)
            }
        case "maison":
            // Ne sort presque pas : un séjour de plusieurs jours, puis une course.
            if d % 4 == 0 {
                w.stay("maison", d, 11, 24 * 3 + 16, wobble: 20, outing: 0, canMiss: false)
                w.stay("courses", d + 3, 16.3, 17, canMiss: false)
                w.stay("maison", d + 3, 17.3, 24 + 10.5, wobble: 10, outing: 0, canMiss: false)
            }
        case "batiments":
            if !weekend {
                w.lessons(d, 8, 17)
                w.stay("ecole", d, 7.9, 9.9, wobble: 4, outing: 0)
                w.stay("annexe", d, 10.05, 11.95, wobble: 4, outing: 0)
                w.stay("ecole", d, 12.1, 14.9, wobble: 4, outing: 0)
                w.stay("annexe", d, 15.05, 17, wobble: 4, outing: 0)
                home(&w, d, 17.6, 31.3)
            } else {
                home(&w, d, 10, weekday == 6 ? 31.3 : 34)
            }
        case "supermarche":
            w.poi["taf"] = (raw: "MKPOICategoryFoodMarket", category: .courses)
            if [2, 4, 5].contains(weekday) {
                let from: Double = [9, 13, 15][Int(w.random() * 3)]
                w.shift(d, from, from + 6); w.stay("taf", d, from - 0.1, from + 6.1)
                home(&w, d, from + 6.6, 33)
            } else {
                if weekday == 0 || weekday == 3 { w.stay("taf", d, 18, 18.5) }
                home(&w, d, 19, 32.5)
            }
        default:
            // Vacances : la deuxième semaine est passée ailleurs.
            if week == 1 {
                if d == 7 { w.stay("gite", d, 15, 24 + 10, outing: 0, canMiss: false) }
                else { w.stay("gite", d, 16, 24 + 10.5); if w.random() < 0.6 { w.stay("courses B", d, 11, 11.5) } }
                w.positions["courses B"] = (61_000, 10_000)
            } else if !weekend {
                school(&w, d, 8, 17)
                home(&w, d, 17.5, 31.4)
            } else {
                home(&w, d, 10, 31.4)
            }
        }
    }
}

final class PlaceProfilesTests: XCTestCase {
    private let seeds: [UInt64] = [3, 17, 41]

    /// Ce que l'app dit à la fin du jour `days`, pour les trois tirages.
    private func readings(_ profile: String, _ days: Int, planning: Bool) -> [PlaceProfileSim.Reading] {
        return seeds.map { (seed: UInt64) -> PlaceProfileSim.Reading in
            var w = PlaceProfiles.make(profile, seed: seed)
            return w.read(after: days, planning: planning)
        }
    }

    /// Tirages où l'app dit autre chose que `said`, ou montre deux cartes pour ce lieu. Vide : tout est juste.
    private func mistakes(_ profile: String, _ days: Int, planning: Bool, _ place: String, _ said: [String]) -> [String] {
        return readings(profile, days, planning: planning).flatMap { (r: PlaceProfileSim.Reading) -> [String] in
            var found: [String] = []
            if !said.contains(r.said(place)) { found.append("\(profile) J\(days) \(place) : \(r.said(place))") }
            if (r.cards[place] ?? 0) > 1 { found.append("\(profile) J\(days) \(place) en double") }
            return found
        }
    }

    // MARK: Profils de vie

    /// Aucun profil ne doit voir un lieu affirmé faux, quel que soit le jour.
    func testNoProfileIsEverToldSomethingFalse() {
        let truth: [String: Set<String>] = [
            "maison": ["DOMICILE"], "maison B": ["DOMICILE"], "parents": ["DOMICILE"], "gite": [],
            "ecole": ["COURS"], "annexe": ["COURS"], "taf": ["TAF"], "courses": ["COURSES"], "courses B": ["COURSES"]]
        for profile in PlaceProfiles.names {
            for planning in [true, false] {
                for days in [3, 7, 14] {
                    for r in readings(profile, days, planning: planning) {
                        for (place, decision) in r.shown where decision.verdict == .confident {
                            XCTAssertTrue(truth[place]?.contains(r.said(place)) == true,
                                          "\(profile) J\(days) \(planning) \(place) : \(r.said(place))")
                        }
                    }
                }
            }
        }
    }

    func testHomeIsSureAfterOneWeek() {
        for profile in ["lyceen", "etudiant", "parents", "alternant", "nuit", "maison", "batiments", "supermarche", "vacances"] {
            XCTAssertEqual(mistakes(profile, 7, planning: true, "maison", ["DOMICILE"]), [])
        }
    }

    func testEveningJobAndSchoolWithPlanning() {
        XCTAssertEqual(mistakes("etudiant", 7, planning: true, "taf", ["TAF"]), [])
        XCTAssertEqual(mistakes("etudiant", 3, planning: true, "ecole", ["COURS"]), [])
        XCTAssertEqual(mistakes("supermarche", 7, planning: true, "taf", ["TAF"]), [])
        XCTAssertEqual(mistakes("alternant", 14, planning: true, "taf", ["TAF"]), [])
        // Un samedi que iOS n'a pas livré ne donne rien ; sinon la question nomme le taf.
        XCTAssertEqual(mistakes("lyceen", 7, planning: true, "taf", ["taf?", "-"]), [])
    }

    /// Une seule soirée qui colle au planning : la question nomme le taf.
    func testOneMatchingShiftAsksAboutWork() {
        XCTAssertEqual(mistakes("etudiant", 3, planning: true, "taf", ["taf?"]), [])
    }

    /// Sans planning : de jour on dort à la maison, de nuit on est au poste.
    func testNightWorkerWithoutPlanning() {
        XCTAssertEqual(mistakes("nuit", 14, planning: false, "maison", ["DOMICILE"]), [])
        XCTAssertEqual(mistakes("nuit", 14, planning: false, "taf", ["taf?"]), [])
    }

    /// Interne : l'internat n'est jamais affirmé domicile après la première semaine, et les parents le deviennent.
    func testBoarderIsNotToldTheSchoolIsHome() {
        XCTAssertEqual(mistakes("interne", 7, planning: true, "ecole", ["cours?"]), [])
        XCTAssertEqual(mistakes("interne", 7, planning: false, "ecole", ["domicile?"]), [])
        XCTAssertEqual(mistakes("interne", 14, planning: true, "ecole", ["cours?"]), [])
        XCTAssertEqual(mistakes("interne", 14, planning: true, "parents", ["DOMICILE"]), [])
        XCTAssertEqual(mistakes("interne", 14, planning: false, "ecole", ["domicile?"]), [])
    }

    /// Des vacances ou l'autre parent ne font pas douter de la maison quand on en part en cours.
    func testTimeAwayDoesNotUnsettleHomeOnSchoolWeeks() {
        XCTAssertEqual(mistakes("vacances", 14, planning: true, "maison", ["DOMICILE"]), [])
        XCTAssertEqual(mistakes("vacances", 14, planning: true, "gite", ["domicile?"]), [])
        XCTAssertEqual(mistakes("parents", 14, planning: true, "maison", ["DOMICILE"]), [])
    }

    // MARK: Séjours coupés et relevés bruités

    private func record(_ list: inout [DiscoveredPlace], _ from: Double, _ to: Double, east: Double = 0, accuracy: Double = 20,
                        day: Int = 0) {
        let w = PlaceProfileSim(seed: 1)
        PlaceDiscoveryRules.record(in: &list, latitude: 48.85, longitude: 2.35 + east / (111_195 * cos(48.85 * Double.pi / 180)),
                                   accuracy: accuracy, arrival: w.at(day, from), departure: w.at(day, to), now: w.at(day, 23.5))
    }

    private func seconds(_ place: DiscoveredPlace) -> [TimeInterval] { return (place.visits ?? []).map { $0.duration } }

    /// 8 h, sorti à 9 h 40, revenu de 9 h 55 à 18 h : la journée entière compte.
    func testShortOutingExtendsTheStay() {
        var list: [DiscoveredPlace] = []
        record(&list, 8, 9 + 40.0 / 60)
        record(&list, 9 + 55.0 / 60, 18)
        XCTAssertEqual(list.count, 1)
        XCTAssertEqual(seconds(list[0]), [TimeInterval(36_000)])
        XCTAssertEqual(list[0].arrivals.count, 1)
    }

    /// Une longue sortie dans les deux heures : les deux durées restent, pour un seul passage compté.
    func testLongerOutingKeepsBothStays() {
        var list: [DiscoveredPlace] = []
        record(&list, 8, 8.25)
        record(&list, 9, 18)
        XCTAssertEqual(seconds(list[0]), [TimeInterval(900), TimeInterval(32_400)])
        XCTAssertEqual(list[0].arrivals.count, 1)
    }

    /// Morceaux livrés dans le désordre : un seul séjour.
    func testPiecesDeliveredOutOfOrderAreOneStay() {
        var list: [DiscoveredPlace] = []
        record(&list, 13, 18)
        record(&list, 8, 9)
        record(&list, 9.2, 12.7)
        XCTAssertEqual(seconds(list[0]), [TimeInterval(36_000)])
        XCTAssertEqual(list[0].arrivals, [PlaceProfileSim(seed: 1).at(0, 8)])
    }

    /// Deux fiches nées du même bâtiment (GPS bruité) : le passage entre les deux n'est pas perdu.
    func testFixBetweenTwoCardsOfOneBuildingIsNotDropped() {
        var list: [DiscoveredPlace] = []
        record(&list, 8, 12, east: -24)
        record(&list, 8, 12, east: 24, day: 1)
        XCTAssertEqual(list.count, 2)
        record(&list, 8, 12, east: 0, accuracy: 50, day: 2)
        XCTAssertEqual(list.flatMap { $0.arrivals }.count, 3)
    }

    /// Entre deux bâtiments distincts, l'app ne tranche toujours pas.
    func testFixBetweenTwoBuildingsStaysUnattributed() {
        var list: [DiscoveredPlace] = []
        record(&list, 8, 12, east: -40)
        record(&list, 8, 12, east: 40, day: 1)
        record(&list, 8, 12, east: 0, accuracy: 60, day: 2)
        XCTAssertEqual(list.count, 2)
        XCTAssertEqual(list.flatMap { $0.arrivals }.count, 2)
    }

}
