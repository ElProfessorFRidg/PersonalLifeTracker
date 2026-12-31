import CoreImage
import PDFKit
import XCTest
import SwiftUI
import SwiftData
import UIKit
@testable import PersonalLifeTracker

/// Les trois rendus possibles d'un écran.
enum ShotTheme: String {
    case light
    case dark
    case amoled

    var choice: ThemeChoice {
        switch self {
        case .light: return .light
        case .dark: return .dark
        case .amoled: return .amoled
        }
    }

    var scheme: ColorScheme {
        switch self {
        case .light: return .light
        case .dark, .amoled: return .dark
        }
    }

    static let twoThemes: [ShotTheme] = [.light, .dark]
    static let threeThemes: [ShotTheme] = [.light, .dark, .amoled]
}

/// Résultat d'un rendu, vérifié par les tests (une image absente ou de mauvaise taille fait échouer le test).
struct ShotResult {
    let fileName: String
    let rendered: Bool
    let pixelWidth: Int
    let pixelHeight: Int
    let expectedWidth: Int
    let expectedHeight: Int
    let fileWritten: Bool
    let looksBlank: Bool
    let yellowShare: Double
    let usedWithoutNavigationStack: Bool
}

/// Fond posé sous l'écran, dans l'environnement du thème (la palette vient de `.pltTheme()`).
private struct ShotBackdrop: View {
    @Environment(\.palette) private var palette
    let content: AnyView

    var body: some View {
        ZStack {
            palette.background.ignoresSafeArea()
            content
        }
    }
}

/// Captures PNG des vrais écrans SwiftUI avec ImageRenderer (échelle 2, largeur 390 pt), pour les comparer à la maquette.
/// Un écran par méthode : un échec n'arrête pas les autres. Voir notes/screenshots.md.
@MainActor
final class ScreenSnapshotTests: XCTestCase {

    private static let width: CGFloat = 390
    private static let scale: CGFloat = 2
    private static var retained: [AnyObject] = []
    private static var retainedContainers: [ModelContainer] = []

    // MARK: Tests, un par écran

    func test01Accueil() {
        let results: [ShotResult] = shoot("01-accueil", height: 2200, themes: ShotTheme.threeThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(AccueilView(onReviewPlaces: {}))
        }
        XCTAssertEqual(results.count, 3)
        assertRendered(results)
    }

    /// Rien aujourd'hui, un taf dans trois jours, une grosse semaine après : le prochain taf remplace le cadran vide.
    func test01AccueilRepos() {
        let now: Date = Date()
        let calendar: Calendar = Calendar.current
        let results: [ShotResult] = shoot("01b-accueil-repos", height: 1900, themes: ShotTheme.twoThemes, navigation: true) { (h: ScreenSnapshotSeedHandles) -> AnyView in
            guard let context = h.tafPlace.modelContext else { return AnyView(EmptyView()) }
            let day: DateInterval = FactPeriods.day(now, calendar: calendar)
            for s in (try? context.fetch(FetchDescriptor<WorkSession>())) ?? [] where (s.endDate ?? now) > day.start { context.delete(s) }
            // Refait à chaque thème : les deux partagent les données.
            for p in (try? context.fetch(FetchDescriptor<PlannedShift>())) ?? [] where p.end > day.start { context.delete(p) }
            let nextWeek: DateInterval = FactPeriods.week(now, calendar: calendar, offset: 1)
            let days: [Date] = [calendar.date(byAdding: .day, value: 3, to: day.start) ?? now] + (0..<6).map { (i: Int) -> Date in
                return calendar.date(byAdding: .day, value: i, to: nextWeek.start) ?? now
            }
            for d in Set(days) where d >= day.end {
                let start: Date = calendar.date(bySettingHour: 8, minute: 0, second: 0, of: d) ?? d
                context.insert(PlannedShift(start: start, end: start.addingTimeInterval(5 * 3600), activity: .work, placeUID: h.tafPlace.uid, employerUID: h.employer.uid))
            }
            return AnyView(AccueilView(onReviewPlaces: {}))
        }
        XCTAssertEqual(results.count, 2)
        assertRendered(results)
        for r in results { XCTAssertFalse(r.looksBlank, "\(r.fileName) : écran vide") }
    }

    func test02Lieux() {
        let results: [ShotResult] = shoot("02-lieux", height: 1700, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(LieuxView())
        }
        XCTAssertEqual(results.count, 2)
        assertRendered(results)
    }

    /// Des arrêts repérés : le domicile probable d'abord, puis un endroit sans type connu.
    func test02LieuxNouveaux() {
        defer { clearStops() }
        let now: Date = Date()
        let nights: [PlaceVisitObservation] = [4, 3, 2].map { (day: Int) -> PlaceVisitObservation in
            return PlaceVisitObservation(arrival: moment(now, daysAgo: day, 21, 40), departure: moment(now, daysAgo: day - 1, 7, 35), accuracy: 20)
        }
        let evenings: [PlaceVisitObservation] = [6, 2].map { (day: Int) -> PlaceVisitObservation in
            return PlaceVisitObservation(arrival: moment(now, daysAgo: day, 18, 30), departure: moment(now, daysAgo: day, 19, 45), accuracy: 20)
        }
        let home: DiscoveredPlace = stop(latitude: 48.8790, longitude: 2.3600, nights, name: nil, address: "3 rue des Lilas")
        let gym: DiscoveredPlace = stop(latitude: 48.8660, longitude: 2.3800, evenings, name: "Gymnase du Canal", address: "8 rue des Lettres")
        let results: [ShotResult] = shoot("02b-lieux-nouveaux", height: 2300, themes: ShotTheme.twoThemes, navigation: true) { (h: ScreenSnapshotSeedHandles) -> AnyView in
            return lieux(h, stops: [gym, home])
        }
        XCTAssertEqual(results.count, 2)
        assertRendered(results)
        for r in results { XCTAssertFalse(r.looksBlank, "\(r.fileName) : écran vide") }
    }

    /// Arrivée il y a 40 min dans un endroit inconnu : il est proposé en premier, sans type inventé.
    func test02LieuxIciInconnu() {
        defer { clearStops() }
        let now: Date = Date()
        let seen: PendingPlaceVisit = PendingPlaceVisit(latitude: 48.8660, longitude: 2.3800, arrival: now.addingTimeInterval(-2400), accuracy: 20)
        let results: [ShotResult] = shoot("02c-lieux-ici-inconnu", height: 1900, themes: ShotTheme.twoThemes, navigation: true) { (h: ScreenSnapshotSeedHandles) -> AnyView in
            h.ongoingSession.endDate = now.addingTimeInterval(-3600)
            return lieux(h, stops: [], arrival: seen)
        }
        XCTAssertEqual(results.count, 2)
        assertRendered(results)
        for r in results { XCTAssertFalse(r.looksBlank, "\(r.fileName) : écran vide") }
    }

    func test03LieuAjout() {
        // Feuille : elle porte sa propre NavigationStack.
        let results: [ShotResult] = shoot("03-lieu-ajout", height: 1400, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(LieuAjoutView())
        }
        XCTAssertEqual(results.count, 2)
        assertRendered(results)
    }

    func test04LieuDetail() {
        let results: [ShotResult] = shoot("04-lieu-detail", height: 1700, themes: ShotTheme.twoThemes, navigation: true) { (h: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(LieuDetailView(place: h.tafPlace))
        }
        XCTAssertEqual(results.count, 2)
        assertRendered(results)
    }

    /// Un centre équestre où tu es passé sans session : son cheval sur la carte, et le passage compté.
    func test04LieuActivite() {
        // Le jeu d'exemple sert aux deux thèmes : le lieu n'est posé qu'une fois.
        var known: Place?
        let results: [ShotResult] = shoot("04e-lieu-activite", height: 1500, themes: ShotTheme.twoThemes, navigation: true) { (h: ScreenSnapshotSeedHandles) -> AnyView in
            if let known = known { return AnyView(LieuDetailView(place: known)) }
            let place: Place = Place(name: "Centre équestre du Canal", type: .sport, latitude: 48.8885, longitude: 2.3695, radius: 80, address: "4 rue des Lilas")
            guard let context = h.tafPlace.modelContext else { return AnyView(EmptyView()) }
            context.insert(place)
            known = place
            let now: Date = Date()
            for days in [2, 9] {
                context.insert(DetectionEvent(kind: .visitNoted, date: self.moment(now, daysAgo: days, 10, 5), placeUID: place.uid))
                context.insert(DetectionEvent(kind: .regionExited, date: self.moment(now, daysAgo: days, 11, 20), placeUID: place.uid))
            }
            return AnyView(LieuDetailView(place: place))
        }
        XCTAssertEqual(results.count, 2)
        assertRendered(results)
    }

    /// Tous les dessins, puis des lieux de toutes sortes sur la carte.
    func test04Icones() {
        let grid: [ShotResult] = shoot("04f-icones", height: 2200, themes: ShotTheme.twoThemes, navigation: false) { (h: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(PlaceIconPicker(place: h.tafPlace))
        }
        var added: Bool = false
        let map: [ShotResult] = shoot("04g-lieux-carte", height: 1500, themes: ShotTheme.twoThemes, navigation: true) { (h: ScreenSnapshotSeedHandles) -> AnyView in
            let around: [(String, PlaceType, Double, Double)] = [("Centre équestre", .sport, 0.004, -0.004), ("Gare du Nord", .autre, -0.003, -0.006),
                                                                 ("Bar des Amis", .sortie, 0.002, 0.005), ("Piscine", .sport, -0.004, 0.003)]
            for (name, type, north, east) in around where !added {
                h.tafPlace.modelContext?.insert(Place(name: name, type: type, latitude: 48.8885 + north, longitude: 2.3695 + east, radius: 60))
            }
            added = true
            return AnyView(LieuxView())
        }
        XCTAssertEqual(grid.count + map.count, 4)
        assertRendered(grid)
        assertRendered(map)
        for icon in PlaceIcons.all { XCTAssertNotNil(UIImage(named: icon.asset), icon.id) }
    }

    /// Un lieu nommé faute de mieux : de vrais noms à toucher, dans l'onglet puis dans « Renommer ».
    func test04LieuNom() {
        let tab: [ShotResult] = shoot("04b-lieux-nom", height: 1900, themes: ShotTheme.twoThemes, navigation: true) { (h: ScreenSnapshotSeedHandles) -> AnyView in
            h.tafPlace.name = "Taf"
            return AnyView(LieuxView())
        }
        let rename: [ShotResult] = shoot("04c-lieu-renommer", height: 800, themes: ShotTheme.twoThemes, navigation: false) { (h: ScreenSnapshotSeedHandles) -> AnyView in
            h.tafPlace.name = "Taf"
            return AnyView(LieuRenommerView(place: h.tafPlace))
        }
        XCTAssertEqual(tab.count + rename.count, 4)
        assertRendered(tab + rename)
    }

    func test05Sessions() {
        let results: [ShotResult] = shoot("05-sessions", height: 1700, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(SessionsView())
        }
        XCTAssertEqual(results.count, 2)
        assertRendered(results)
    }

    func test06SessionDetail() {
        let results: [ShotResult] = shoot("06-session-detail", height: 1700, themes: ShotTheme.twoThemes, navigation: true) { (h: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(SessionDetailView(session: h.ongoingSession))
        }
        XCTAssertEqual(results.count, 2)
        assertRendered(results)
    }

    /// Une session finie, puis tout l'historique du lieu.
    func test06SessionFinie() {
        let done: [ShotResult] = shoot("06b-session-finie", height: 1700, themes: ShotTheme.twoThemes, navigation: true) { (h: ScreenSnapshotSeedHandles) -> AnyView in
            let finished: [WorkSession] = h.tafPlace.sessions.filter { $0.endDate != nil && $0.isConfirmed }
            return AnyView(SessionDetailView(session: finished.max(by: { $0.startDate < $1.startDate }) ?? h.ongoingSession))
        }
        let all: [ShotResult] = shoot("04d-lieu-sessions", height: 1200, themes: ShotTheme.twoThemes, navigation: true) { (h: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(LieuSessionsView(place: h.tafPlace))
        }
        XCTAssertEqual(done.count + all.count, 4)
        assertRendered(done + all)
    }

    func test07SessionAjout() {
        let results: [ShotResult] = shoot("07-session-ajout", height: 1200, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(SessionAjoutView())
        }
        XCTAssertEqual(results.count, 2)
        assertRendered(results)
    }

    func test08Doute() {
        let results: [ShotResult] = shoot("08-doute", height: 1700, themes: ShotTheme.twoThemes, navigation: true) { (h: ScreenSnapshotSeedHandles) -> AnyView in
            // Le choix de l'heure pleine se fait maintenant dans le détail de la session.
            return AnyView(SessionDetailView(session: h.doubtSession))
        }
        XCTAssertEqual(results.count, 2)
        assertRendered(results)
    }

    func test09Planning() {
        let results: [ShotResult] = shoot("09-planning", height: 1700, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(PlanningView())
        }
        XCTAssertEqual(results.count, 2)
        assertRendered(results)
    }

    /// Quatre semaines de vrais horaires : samedis 14 à 18 h une semaine, 8 à 13 h l'autre, un oubli vendredi dernier.
    private func addPlanningHistory(_ h: ScreenSnapshotSeedHandles) -> PlannedShift? {
        guard let context = h.tafPlace.modelContext else { return nil }
        let calendar: Calendar = PlanningSupport.calendar
        let week: Date = PlanningRules.weekStart(for: Date(), calendar: calendar)
        // Le contenu peut être construit deux fois : les créneaux ne sont posés qu'une fois.
        let known: [PlannedShift] = ((try? context.fetch(FetchDescriptor<PlannedShift>())) ?? []).filter { $0.note == "historique" }
        if !known.isEmpty { return known.first(where: { calendar.component(.hour, from: $0.start) == 17 }) }
        func add(_ offset: Int, _ from: Int, _ to: Int) -> PlannedShift? {
            guard let day = calendar.date(byAdding: .day, value: offset, to: week),
                  let start = calendar.date(bySettingHour: from, minute: 0, second: 0, of: day),
                  let end = calendar.date(bySettingHour: to, minute: 0, second: 0, of: day) else { return nil }
            let shift: PlannedShift = PlannedShift(start: start, end: end, activity: .work, placeUID: h.tafPlace.uid)
            shift.note = "historique"
            context.insert(shift)
            return shift
        }
        _ = [add(-23, 14, 18), add(-16, 8, 13), add(-9, 14, 18), add(-2, 8, 13), add(13, 10, 14)]
        let missed: PlannedShift? = add(-10, 17, 21)
        try? context.save()
        return missed
    }

    func test09PlanningMois() {
        let results: [ShotResult] = shoot("09b-planning-mois", height: 1700, themes: ShotTheme.twoThemes, navigation: true) { (h: ScreenSnapshotSeedHandles) -> AnyView in
            _ = addPlanningHistory(h)
            return AnyView(PlanningView(startsOnMonth: true))
        }
        XCTAssertEqual(results.count, 2)
        assertRendered(results)
    }

    func test09PlanningAjout() {
        let results: [ShotResult] = shoot("09c-planning-ajout", height: 1000, themes: ShotTheme.twoThemes, navigation: false) { (h: ScreenSnapshotSeedHandles) -> AnyView in
            _ = addPlanningHistory(h)
            let calendar: Calendar = PlanningSupport.calendar
            let day: Date = calendar.date(byAdding: .day, value: 5, to: PlanningRules.shiftWeek(PlanningSupport.currentWeekStart(), by: 1, calendar: calendar)) ?? Date()
            return AnyView(FactsReader { (facts: AppFacts) in
                PlanningAddView(data: PlanningHorizonData(facts: facts, active: [], now: Date(), calendar: calendar), day: day, isPicked: true,
                                openFull: { _, _ in }, onSaved: { _ in })
            })
        }
        XCTAssertEqual(results.count, 2)
        assertRendered(results)
    }

    /// Fonctions comme au premier jour : celles qui sonnent sont coupées et montrent leur interrupteur.
    private var defaultModules: ModuleStore {
        return ModuleStore(defaults: UserDefaults(suiteName: "PLTScreenshots.\(UUID().uuidString)") ?? UserDefaults.standard)
    }

    /// Une semaine sur deux : lundi 9 à 13 h et mercredi 14 à 18 h, puis mardi 17 à 21 h et samedi 8 à 13 h. La semaine prochaine est vide.
    private func addAlternatingWeeks(_ h: ScreenSnapshotSeedHandles) {
        guard let context = h.tafPlace.modelContext else { return }
        let known: [PlannedShift] = (try? context.fetch(FetchDescriptor<PlannedShift>())) ?? []
        // Le contenu peut être construit deux fois : le planning n'est remplacé qu'une fois.
        if known.contains(where: { $0.note == "rythme" }) { return }
        for shift in known { context.delete(shift) }
        for leave in (try? context.fetch(FetchDescriptor<LeaveEntry>())) ?? [] { context.delete(leave) }
        for session in (try? context.fetch(FetchDescriptor<WorkSession>())) ?? [] { context.delete(session) }
        let calendar: Calendar = PlanningSupport.calendar
        let week: Date = PlanningRules.weekStart(for: Date(), calendar: calendar)
        for back in 0..<5 {
            let monday: Date = PlanningRules.shiftWeek(week, by: -back, calendar: calendar)
            let slots: [(day: Int, from: Int, to: Int)] = back % 2 == 0 ? [(0, 9, 13), (2, 14, 18)] : [(1, 17, 21), (5, 8, 13)]
            for slot in slots {
                guard let day = calendar.date(byAdding: .day, value: slot.day, to: monday),
                      let start = calendar.date(bySettingHour: slot.from, minute: 0, second: 0, of: day),
                      let end = calendar.date(bySettingHour: slot.to, minute: 0, second: 0, of: day) else { continue }
                let shift: PlannedShift = PlannedShift(start: start, end: end, activity: .work, placeUID: h.tafPlace.uid)
                shift.note = "rythme"
                context.insert(shift)
            }
        }
        try? context.save()
    }

    func test27QuoiDeNeuf() {
        let results: [ShotResult] = shoot("27-quoi-de-neuf", height: 1700, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(NewsView())
        }
        XCTAssertEqual(results.count, 2)
        assertRendered(results)
    }

    /// Les treize pin's à tous leurs paliers, un pin's en grand, puis l'image envoyée.
    func test32Trophees() {
        let sheet: [ShotResult] = shoot("32-trophees-pins", height: 1500, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(VStack(spacing: 14) {
                ForEach(TropheeKind.allCases) { (kind: TropheeKind) in
                    HStack(spacing: 6) {
                        ForEach(0...min(5, kind.levels.count), id: \.self) { (level: Int) in TropheePin(kind: kind, level: level == 5 ? kind.levels.count : level, size: 58) }
                        TropheePin(kind: kind, level: 2, size: 58, engraved: ["12 octobre", "2026"])
                    }
                }
            }.padding())
        }
        XCTAssertEqual(sheet.count, 2)
        assertRendered(sheet)
        let day: Date = Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 12)) ?? Date()
        let trophee: Trophee = Trophee(kind: .contract, count: 13, dates: [day, day, day])
        let detail: [ShotResult] = shoot("32-trophee-detail", height: 900, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(TropheeDetailView(trophee: trophee))
        }
        assertRendered(detail)
        let card: [ShotResult] = shoot("32-trophee-image", height: 500, themes: [ShotTheme.dark], navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(TropheeCard(trophee: trophee, date: "12 octobre 2026"))
        }
        assertRendered(card)
    }

    /// Le bocal d'épargne vide, à la première pièce, à moitié, presque plein et fermé.
    func test38Plantes() {
        let sheet: [ShotResult] = shoot("38-plantes", height: 1180, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(VStack(spacing: 8) {
                ForEach(FocusSpecies.allCases, id: \.self) { (species: FocusSpecies) in
                    HStack(spacing: 8) {
                        ForEach([0.12, 0.35, 0.65, 1], id: \.self) { (growth: Double) in PLTPlant(species: species, seed: 3, growth: growth) }
                    }
                    .frame(height: 120)
                }
                PLTPlant(species: .cherry, seed: 8, growth: 1).frame(height: 260)
            }.padding())
        }
        XCTAssertEqual(sheet.count, 2)
        assertRendered(sheet)
    }

    func test38Jardin() {
        let old: [FocusPlant] = QuoStores.garden.load(defaultValue: [])
        defer { QuoStores.garden.save(old) }
        let now: Date = Date()
        QuoStores.garden.save((0..<9).map { (i: Int) -> FocusPlant in
            FocusPlant(id: i + 1, date: now.addingTimeInterval(Double(i - 9) * 4 * 3600), minutes: [25, 45, 60, 15][i % 4], species: i % 6, growth: i == 4 ? 0.5 : 1)
        })
        let page: [ShotResult] = shoot("38-jardin", height: 1300, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(FocusTimerView())
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    func test39Examens() {
        let store: ExamModeStore = ExamModeStore()
        let old: ExamPeriod? = store.period()
        defer { store.save(old) }
        store.save(OfficialExams.all.first(where: { $0.id == "techno" }).flatMap { OfficialExams.period($0.series[0], calendar: Calendar.current) })
        let page: [ShotResult] = shoot("39-examens", height: 1300, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ExamModeView())
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    func test40NoteAuBac() {
        let old: BacGrades = BacGrades.load()
        defer { old.save() }
        BacGrades(track: .techno, target: 1400,
                  notes: ["french_written": 1100, "french_oral": 1400, "maths_exam": 1650, "specialty_first": 1520, "history_1": 1210, "language_a_1": 1380,
                          "language_b_1": 1190, "science_1": 1610, "civics_1": 1500],
                  names: ["specialty_1": "Physique-chimie et maths", "specialty_2": "2I2D"],
                  options: [BacGrades.Option(weight: 4)]).save()
        let page: [ShotResult] = shoot("40-note-au-bac", height: 2500, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(BacGradeView())
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    func test41Parcoursup() {
        let old: ParcoursupData = ParcoursupData.load()
        defer { old.save() }
        ParcoursupData(wishes: [
            ParcoursupData.Wish(name: "BUT GEII, Lyon 1", state: .confirmed),
            ParcoursupData.Wish(name: "BTS Électrotechnique, Villefranche"),
            ParcoursupData.Wish(name: "BUT Génie mécanique, Grenoble", isApprentice: true)
        ]).save()
        let page: [ShotResult] = shoot("41-parcoursup", height: 1700, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ParcoursupView())
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    func test42Candidatures() {
        let old: JobHuntData = JobHuntData.load()
        defer { old.save() }
        let now: Date = Date()
        JobHuntData(applications: [
            JobHuntData.Application(name: "Boulangerie Martin", sent: now.addingTimeInterval(-9 * 86_400)),
            JobHuntData.Application(name: "Librairie du Quai", sent: now.addingTimeInterval(-5 * 86_400), interview: now.addingTimeInterval(86_400), state: .interview),
            JobHuntData.Application(name: "Cinéma Lumière", sent: now.addingTimeInterval(-86_400)),
            JobHuntData.Application(name: "Piscine municipale", sent: now.addingTimeInterval(-20 * 86_400), state: .no)
        ]).save()
        let page: [ShotResult] = shoot("42-candidatures", height: 1100, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(CTJobHuntView())
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    func test43Sac() {
        let old: QuoChecklist = QuoStores.checklist.load(defaultValue: QuoChecklist())
        defer { QuoStores.checklist.save(old) }
        var list: QuoChecklist = QuoChecklist()
        list.workItems = ["Clés", "Badge", "Tenue", "Gourde", "Doudou"]
        list.studyItems = ["Ordi", "Cahier", "Trousse"]
        // Les coches valent pour le jour du prochain créneau de l'exemple : 18 h aujourd'hui, sinon demain.
        let isTonight: Bool = Calendar.current.component(.hour, from: Date()) < 18
        list.checkedDay = QuoText.dayKey(isTonight ? Date() : Date().addingTimeInterval(86_400), calendar: Calendar.current)
        list.checked = ["Badge", "Tenue"]
        QuoStores.checklist.save(list)
        let open: [ShotResult] = shoot("43-sac", height: 1100, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(DepartureChecklistView())
        }
        list.checked = Set(list.workItems)
        QuoStores.checklist.save(list)
        let full: [ShotResult] = shoot("43-sac-plein", height: 1100, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(DepartureChecklistView())
        }
        XCTAssertEqual(open.count + full.count, 4)
        assertRendered(open + full)
    }

    func test49Balance() {
        let page: [ShotResult] = shoot("49-balance", height: 720, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ScrollView { VStack(spacing: 32) {
                EchScaleView(balance: EchBalance(owedToMe: 240, iOwe: 720))
                EchScaleView(balance: EchBalance(owedToMe: 360, iOwe: 0))
                EchScaleView(balance: EchBalance(owedToMe: 180, iOwe: 180))
            }.padding(16) })
        }
        XCTAssertEqual(EchScaleView.blocks(0), 0)
        XCTAssertEqual(EchScaleView.blocks(120), 1)
        XCTAssertEqual(EchScaleView.blocks(121), 2)
        XCTAssertEqual(EchScaleView.tilt(EchBalance(owedToMe: 900, iOwe: 0)), 13)
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    func test53SemaineType() {
        let page: [ShotResult] = shoot("53-semaine-type", height: 280, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(BLWeekShapeView(now: [0, 180, 0, 240, 210, 480, 120], before: [120, 180, 0, 0, 240, 360, 0], tone: .work).padding(16))
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    func test52WidgetPlanning() {
        let calendar: Calendar = Calendar.current
        let today: Date = calendar.startOfDay(for: Date())
        let slots: [WidgetSnapshot.Slot] = [(0, 18, 21, ActivityType.work), (1, 8, 12, .education), (1, 14, 17, .education), (2, 9, 14, .work), (3, 8, 12, .education),
                                            (4, 17, 21, .work), (5, 10, 18, .work)].map { (item: (Int, Int, Int, ActivityType)) -> WidgetSnapshot.Slot in
            let day: Date = calendar.date(byAdding: .day, value: item.0, to: today) ?? today
            return WidgetSnapshot.Slot(start: day.addingTimeInterval(Double(item.1) * 3600), end: day.addingTimeInterval(Double(item.2) * 3600), activityRaw: item.3.rawValue)
        }
        func tile(_ slots: [WidgetSnapshot.Slot], _ size: WidgetPlanFace.Size) -> some View {
            WidgetPlanFace(slots: slots, now: today.addingTimeInterval(9 * 3600), calendar: calendar, size: size)
                .padding(16)
                .frame(width: size == .small ? 158 : 338, height: size == .large ? 354 : 158)
                .background(Theme.dark.heroNeutral, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        let page: [ShotResult] = shoot("52-widget-planning", height: 940, themes: [ShotTheme.light], navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(VStack(spacing: 22) {
                HStack(spacing: 22) {
                    tile(slots, .small)
                    tile([], .small)
                }
                tile(slots, .medium)
                tile(slots, .large)
                tile([], .medium)
            }.padding(.vertical, 20))
        }
        XCTAssertEqual(page.count, 1)
        assertRendered(page)
    }

    func test51PieceRognee() {
        let page: [ShotResult] = shoot("51-piece", height: 380, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ScrollView { VStack(spacing: 16) {
                ForEach([1000, 0], id: \.self) { (cost: Int) in
                    if let rate = ArgentTrueRate.compute(netCents: 9480, costCents: cost, workSeconds: 36_000, sessionCount: 3, workDays: 3, oneWayMinutes: 25, prepMinutes: 0) {
                        BittenCoinView(rate: rate, money: { MoneyFormat.format(amount: Double($0) / 100, symbol: "€", fractionDigits: 2) })
                    }
                }
            }.padding(16) })
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    func test48CompteursAnnee() {
        let page: [ShotResult] = shoot("48-compteurs", height: 420, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(CTYearGrid(lines: [
                CTYearGrid.Line(title: "Dimanches", months: [2, 3, 1, 0, 2, 4, 4, 5, 2, 1, 3, 0]),
                CTYearGrid.Line(title: "Jours fériés", months: [1, 0, 0, 1, 2, 0, 1, 1, 0, 0, 1, 0]),
                CTYearGrid.Line(title: "Soirées (après 20 h)", months: [8, 9, 6, 7, 11, 14, 17, 12, 8, 6, 9, 0]),
                CTYearGrid.Line(title: "Nuits (22 h à 6 h)", months: [0, 0, 0, 0, 0, 1, 2, 0, 0, 0, 0, 0])
            ], current: 10).padding(16))
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    func test47FicheComparee() {
        let page: [ShotResult] = shoot("47-fiche-comparee", height: 620, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            let drawn: [ArgentSlipLine] = [
                ArgentSlipLine(label: "Heures payées", paid: "50 h", expected: "56 h", status: .likely, detail: "La fiche paie moins d'heures que l'estimation.", ratio: 50.0 / 56),
                ArgentSlipLine(label: "Brut total", paid: "660 €", expected: "658 €", status: .match, detail: "", ratio: 660.0 / 658),
                ArgentSlipLine(label: "Primes", paid: "60 €", expected: "40 €", status: .check, detail: "La fiche est au-dessus de l'estimation.", ratio: 1.5)
            ]
            return AnyView(SlipLinesView(lines: drawn).padding(16))
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    func test54Route() {
        let page: [ShotResult] = shoot("54-route", height: 520, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ScrollView { VStack(spacing: 32) {
                PLTRoute(start: "17:30", end: "18:00", travelMinutes: 20, marginMinutes: 10, traveller: "figure.walk", destination: "briefcase.fill")
                PLTRoute(start: "17:30", end: "18:00", travelMinutes: 20, marginMinutes: 10, progress: 0.45, traveller: "car.fill", destination: "book.fill")
                PLTRoute(start: "17:30", end: "18:00", travelMinutes: 20, marginMinutes: 10, progress: 0.8, isLate: true, traveller: "tram.fill", destination: "briefcase.fill")
                PLTRoute(start: "21:00", end: "22:25", travelMinutes: 85, traveller: "car.fill", destination: "house.fill")
            }.padding(16) })
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    func test56Matinee() {
        let page: [ShotResult] = shoot("56-matinee", height: 420, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ScrollView { VStack(spacing: 24) {
                WakeMorningView(prep: 60, travel: 30, traveller: "figure.walk", destination: "briefcase.fill", onMove: { (_: Int?) in })
                WakeMorningView(prep: 120, travel: 55, traveller: "tram.fill", destination: "book.fill", onMove: { (_: Int?) in })
                WakeMorningView(prep: 10, travel: 0, traveller: "car.fill", destination: "briefcase.fill", onMove: { (_: Int?) in })
            }.padding(16) })
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    func test57Ciel() {
        let page: [ShotResult] = shoot("57-ciel", height: 340, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(DaySkyView(days: [
                DaySky(id: Date(timeIntervalSince1970: 0), name: "Vendredi", blocks: [
                    DaySky.Block(range: 0.11...0.33, activity: .education, start: "08:00"), DaySky.Block(range: 0.67...0.83, activity: .work, start: "18:00")
                ], now: 0.5),
                DaySky(id: Date(timeIntervalSince1970: 1), name: "Samedi", blocks: [DaySky.Block(range: 0.2...0.66, activity: .work, start: "09:30")], now: nil),
                DaySky(id: Date(timeIntervalSince1970: 2), name: "Dimanche", blocks: [], now: nil)
            ]).padding(16))
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    func test58Feries() {
        var cal: Calendar = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Paris") ?? .current
        let days: [[Bool]] = HolidayWeekView.days(BilansStats.holidays(year: 2027, calendar: cal), calendar: cal)
        XCTAssertEqual(days.map { $0.count }, [3, 0, 1, 2, 1, 3, 1])
        XCTAssertEqual(HolidayWeekView.spoken(days), "7 fériés en semaine, 2 ponts possibles")
        let page: [ShotResult] = shoot("58-feries", height: 220, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ScrollView { PLTCard { HolidayWeekView(days: days) }.padding(16) })
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    func test61JourJ() {
        let calendar: Calendar = PlanningSupport.calendar
        let now: Date = Date()
        let target: BigDay = BigDay(name: "Concert", date: calendar.date(byAdding: .day, value: 12, to: calendar.startOfDay(for: now)) ?? now)
        var facts: AppFacts = AppFacts()
        for offset in [1, 3, 4, 8, 10] {
            guard let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now)) else { continue }
            facts.shifts.append(ShiftFact(start: day.addingTimeInterval(14 * 3600), end: day.addingTimeInterval(18 * 3600), activity: offset == 4 ? .education : .work))
        }
        let page: [ShotResult] = shoot("61-jour-j", height: 560, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ScrollView { VStack(spacing: 16) {
                BigDayBlock(name: target.name, symbol: BigDays.symbol(target), left: 12, pages: [12])
                PLTCard { BigDayGrid(days: BigDays.grid(target, now: now, calendar: calendar), target: target, facts: facts, now: now, calendar: calendar) }
            }.padding(16) })
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    func test63Devoirs() {
        let calendar: Calendar = PlanningSupport.calendar
        let today: Date = calendar.startOfDay(for: Date())
        func item(_ subject: String, _ text: String, _ days: Int, _ minutes: Int, done: Bool = false) -> Homework {
            return Homework(subject: subject, text: text, due: calendar.date(byAdding: .day, value: days, to: today) ?? today, minutes: minutes, doneAt: done ? Date() : nil)
        }
        defer { HomeworkData().save() }
        // Un contrôle dans une matière déjà notée : la note à viser passe devant.
        HomeworkData(items: [item("Maths", "contrôle chapitre 4", 2, 60), item("Anglais", "vocabulaire, unité 3", 3, 15)]).save()
        GradesData(items: [Grade(subject: "Maths", value: 1200, date: today)]).save()
        defer { GradesData().save() }
        let test: [ShotResult] = shoot("63b-devoirs-controle", height: 1100, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in AnyView(HomeworkView()) }
        XCTAssertEqual(test.count, 2)
        assertRendered(test)
        HomeworkData(items: [item("Maths", "ex 12 et 14 p 45", 1, 45), item("Anglais", "vocabulaire, unité 3", 1, 15), item("Physique-Chimie", "compte rendu du TP", 4, 60),
                             item("Philo", "lire le texte de Kant", 6, 30), item("SVT", "schéma du cœur", 1, 30, done: true)]).save()
        let page: [ShotResult] = shoot("63-devoirs", height: 1500, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in AnyView(HomeworkView()) }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    func test65Pourboires() {
        defer { TipsData().save() }
        let page: [ShotResult] = shoot("65-pourboires", height: 1500, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            AnyView(FactsReader { (facts: AppFacts) in
                TipsSeed(facts: facts) { TipsView() }
            })
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
        let glass: [ShotResult] = shoot("65b-verre", height: 700, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            let pieces: [Int] = [2000, 1000, 500, 200, 200, 100, 50, 200, 100, 20, 50, 200, 100, 100, 50]
            return AnyView(ScrollView { TipGlass(drops: pieces.enumerated().map { TipGlass.Drop(id: $0.offset, piece: $0.element) }).padding(40) })
        }
        XCTAssertEqual(glass.count, 2)
        assertRendered(glass)
    }

    func test66JePars() {
        let page: [ShotResult] = shoot("66-je-pars", height: 2300, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in AnyView(LeavingJobView()) }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
        let all: [String] = ContractRules.endChecklist.map { $0.id }
        let boxes: [ShotResult] = shoot("66b-carton", height: 900, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            AnyView(ScrollView {
                VStack(spacing: 30) {
                    LeavingBox(checked: [])
                    LeavingBox(checked: Set(all.prefix(5)))
                    LeavingBox(checked: Set(all))
                }
                .padding(30)
            })
        }
        XCTAssertEqual(boxes.count, 2)
        assertRendered(boxes)
    }

    func test69TasseEtValise() {
        let steps: [QuoPrepStep] = QuoPrepRules.all
        let page: [ShotResult] = shoot("69-tasse-valise", height: 1280, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ScrollView { VStack(spacing: 24) {
                BreakCup(start: nil, action: {})
                BreakCup(start: Date().addingTimeInterval(-11 * 60), action: {})
                TripSuitcase(steps: steps, done: [], onToggle: { (_: String) in })
                TripSuitcase(steps: steps, done: ["leave", "employer", "planning"], onToggle: { (_: String) in })
                TripSuitcase(steps: steps, done: Set(steps.map { $0.id }), onToggle: { (_: String) in })
            }.padding(16) })
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    func test72Fiches() {
        let cal: Calendar = Calendar.current
        let today: Date = cal.startOfDay(for: Date())
        func card(_ front: String, _ back: String, _ box: Int, _ days: Int, _ subject: String = "SVT") -> Flashcard {
            return Flashcard(subject: subject, front: front, back: back, box: box, due: cal.date(byAdding: .day, value: days, to: today) ?? today)
        }
        let cards: [Flashcard] = [card("Mitose", "Une cellule donne deux cellules identiques", 0, -1), card("Allèle", "Une version d'un gène", 1, 0), card("Méiose", "Quatre cellules, deux fois moins de chromosomes", 0, 0),
                                  card("Ribosome", "Fabrique les protéines", 2, 2), card("to seek", "chercher", 4, 9, "Anglais"), card("ADN", "Porte l'information génétique", 3, 4)]
        FlashcardData(cards: cards).save()
        defer { FlashcardData().save() }
        let page: [ShotResult] = shoot("72-fiches", height: 1500, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(FlashcardsView())
        }
        let faces: [ShotResult] = shoot("72-fiches-faces", height: 700, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ScrollView { VStack(spacing: 24) {
                FlashStack(card: cards[0], behind: 3, isTurned: .constant(true)) { (_: Bool) in }
                FlashFace(angle: 50, card: cards[0]).frame(height: 220)
            }.padding(16) })
        }
        XCTAssertEqual(page.count + faces.count, 4)
        assertRendered(page + faces)
    }

    func test77CahierDeStage() {
        let monday: Date = Date(timeIntervalSince1970: 1_797_811_200)
        func line(_ day: Int, _ minutes: Int, _ note: String, _ isValidated: Bool?) -> InternNotebook.Line {
            return InternNotebook.Line(day: monday.addingTimeInterval(Double(day) * 86_400), minutes: minutes, note: note, isValidated: isValidated)
        }
        let lines: [InternNotebook.Line] = [line(0, 420, "Câblage de l'armoire électrique", true), line(1, 435, "Essais sur le banc, relevés au multimètre", true),
                                            line(2, 420, "Schéma repris sur le logiciel", false), line(3, 410, "", nil)]
        let page: [ShotResult] = shoot("77-cahier-stage", height: 520, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ScrollView { InternNotebook(lines: lines, write: { _ in }, stamp: { _ in }, erase: { _ in }).padding(16) })
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    /// Un stage long doit être payé, un court avance vers ses 308 heures.
    func test84StagePaye() {
        let long: InternPay = InternPay(doneMinutes: 12_600, totalMinutes: 27_000, doneCents: 94_500, monthCents: 63_000, rateCents: 450, isDue: true)
        let short: InternPay = InternPay(doneMinutes: 6_300, totalMinutes: 12_600, doneCents: 47_250, monthCents: 47_250, rateCents: 450, isDue: false)
        let page: [ShotResult] = shoot("84-stage-paye", height: 900, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ScrollView {
                VStack(spacing: 16) {
                    InternPayCard(pay: long, contractID: UUID())
                    InternPayCard(pay: short, contractID: UUID())
                }.padding(16)
            })
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    /// Douze semaines au-dessus du contrat, puis sept.
    func test86ContratAAjuster() {
        let weeks: [Int] = [930, 1020, 780, 960, 1080, 900, 990, 1110, 840, 960, 1050, 1020]
        let page: [ShotResult] = shoot("86-contrat-a-ajuster", height: 1000, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ScrollView {
                VStack(spacing: 16) {
                    HoursRaiseCard(raise: HoursRaise(contractMinutes: 780, weeks: weeks))
                    HoursRaiseCard(raise: HoursRaise(contractMinutes: 780, weeks: Array(weeks.prefix(7))))
                }.padding(16)
            })
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    /// Une semaine d'arrêt payée au bout de trois jours, puis un seul jour.
    func test87ArretMaladie() {
        let week: SickPay = SickPay(dayCount: 7, paidDays: 4, dayCents: 1158, workedMinutes: 10_140, lostMinutes: 780, lostCents: 16_263,
                                    sendBy: Date().addingTimeInterval(172_800), hasTopUp: false)
        let day: SickPay = SickPay(dayCount: 1, paidDays: 0, dayCents: 1158, workedMinutes: 6_300, lostMinutes: 180, lostCents: 3_753,
                                   sendBy: Date().addingTimeInterval(172_800), hasTopUp: false)
        let page: [ShotResult] = shoot("87-arret-maladie", height: 1000, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ScrollView {
                VStack(spacing: 16) {
                    SickPayCard(pay: week)
                    SickPayCard(pay: day)
                }.padding(16)
            })
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    /// Un accident : payé tout de suite, plus au bout de 28 jours, et le message pour prévenir.
    func test88Accident() {
        let short: SickPay = SickPay(dayCount: 5, paidDays: 5, dayCents: 1_389, workedMinutes: 0, lostMinutes: 540, lostCents: 11_259,
                                     sendBy: Date().addingTimeInterval(86_400), hasTopUp: false, isAccident: true)
        let long: SickPay = SickPay(dayCount: 40, paidDays: 40, dayCents: 1_389, workedMinutes: 0, lostMinutes: 4_680, lostCents: 97_578,
                                    sendBy: Date().addingTimeInterval(86_400), hasTopUp: true, isAccident: true, lateDays: 12, lateCents: 1_829)
        let page: [ShotResult] = shoot("88-accident", height: 1000, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ScrollView {
                VStack(spacing: 16) {
                    SickPayCard(pay: short)
                    SickPayCard(pay: long)
                }.padding(16)
            })
        }
        let message: [ShotResult] = shoot("88-accident-message", height: 1000, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(WorkMessageView(kind: .accident))
        }
        XCTAssertEqual(page.count + message.count, 4)
        assertRendered(page + message)
    }

    /// Une vraie question : la réponse, le message prêt et la question d'après.
    func test93Demande() {
        for (index, question) in ["Je suis malade, je fais quoi ?", "J'ai droit au chômage ?", "Comment j'échange mon créneau ?"].enumerated() {
            let page: [ShotResult] = shoot("93-demande-\(index + 1)", height: 900, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
                return AnyView(AskView(asked: question))
            }
            XCTAssertEqual(page.count, 2)
            assertRendered(page)
        }
    }

    /// Une réponse en chiffres se dessine : jours, semaines, mois, comparaison, podium.
    func test96DemandeEnBarres() {
        for (index, question) in ["Combien j'ai bossé cette semaine ?", "Combien j'ai bossé le mois dernier ?", "Compare avec le mois dernier", "Ma plus grosse semaine ?"].enumerated() {
            let page: [ShotResult] = shoot("96-demande-barres-\(index + 1)", height: 900, themes: ShotTheme.twoThemes, navigation: true) { (h: ScreenSnapshotSeedHandles) -> AnyView in
                _ = addPlanningHistory(h)
                return AnyView(AskView(asked: question))
            }
            XCTAssertEqual(page.count, 2)
            assertRendered(page)
        }
        let year: [AskBar] = AskBars.marked([42, 38, 51, 47, 0, 63, 104, 98, 40, 44, 36, 52].enumerated().map { (index: Int, hours: Int) -> AskBar in
            AskBar(label: String(DonneesText.months[index].prefix(1)).uppercased(), spoken: DonneesText.months[index], value: Double(hours * 60), text: hours == 0 ? "" : "\(hours) h")
        })
        let drawn: [ShotResult] = shoot("96b-barres-annee", height: 420, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ScrollView { PLTHero(tone: .neutral) { AskBarsView(bars: year) }.padding(16) })
        }
        XCTAssertEqual(drawn.count, 2)
        assertRendered(drawn)
    }

    /// Les cinq coupons dépliés, le premier tamponné.
    func test92Coupons() {
        let cal: Calendar = Calendar.current
        let start: Date = cal.date(byAdding: .day, value: -80, to: cal.startOfDay(for: Date())) ?? Date()
        let contract: ContractFact = ContractFact(kind: .cdi, start: start, weeklyHours: 13, hourlyGross: 12.51)
        var facts: AppFacts = AppFacts()
        facts.contracts = [contract]
        let perks: [JobPerk] = JobPerks.list(contract: contract, facts: facts, birth: nil, nets: [], now: Date(), calendar: cal)
        let page: [ShotResult] = shoot("92-coupons", height: 2400, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ScrollView {
                VStack(spacing: 16) {
                    ForEach(perks) { (perk: JobPerk) in
                        JobPerkCoupon(perk: perk, contract: contract, isDone: perk.kind == .health, isOpened: perk.kind != .health, open: {}, toggle: {})
                    }
                }.padding(16)
            })
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    /// La route du permis : au départ de nuit, à mi-chemin avec des leçons prévues, et arrivée.
    func test94Permis() {
        let page: [ShotResult] = shoot("94-permis", height: 1200, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ScrollView {
                VStack(spacing: 24) {
                    PLTHero(tone: .neutral) { DrivingRoad(doneMinutes: 60, plannedMinutes: 0, goalMinutes: 1200, isNight: true) }
                    PLTHero(tone: .neutral) { DrivingRoad(doneMinutes: 690, plannedMinutes: 240, goalMinutes: 1200, isNight: false) }
                    PLTHero(tone: .neutral) { DrivingRoad(doneMinutes: 1800, plannedMinutes: 0, goalMinutes: 1800, isNight: false) }
                }
            })
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
        // L'écran entier, avec des leçons, un prix et la conduite accompagnée.
        let calendar: Calendar = PlanningSupport.calendar
        let now: Date = Date()
        let lessons: [DrivingLesson] = [-9, -2, 3, 10].compactMap { (days: Int) -> DrivingLesson? in
            calendar.date(byAdding: .day, value: days, to: now).flatMap { calendar.date(bySettingHour: 14, minute: 0, second: 0, of: $0) }.map { DrivingLesson(start: $0, minutes: 120) }
        }
        var data: DrivingData = DrivingData(earlierMinutes: 480, lessons: lessons, hourCents: 5_500)
        data.codeDay = calendar.date(byAdding: .month, value: -3, to: now)
        data.examDay = calendar.date(byAdding: .day, value: 40, to: now)
        data.accompaniedFrom = calendar.date(byAdding: .month, value: -2, to: now)
        data.kilometres = 850
        data.save()
        defer { DrivingData().save() }
        let full: [ShotResult] = shoot("94b-permis-rempli", height: 2700, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in AnyView(DrivingView()) }
        XCTAssertEqual(full.count, 2)
        assertRendered(full)
    }

    /// Mes rendez-vous : l'horloge du prochain, un taf qui tombe dessus, et la fiche vide.
    func test95RendezVous() {
        let calendar: Calendar = PlanningSupport.calendar
        let clocks: [ShotResult] = shoot("95-rendez-vous-horloge", height: 720, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ScrollView {
                VStack(spacing: 24) {
                    PLTHero(tone: .neutral) { AppointmentClock(startMinutes: 15 * 60, minutes: 60, symbol: "cross.case.fill") }
                    PLTHero(tone: .neutral) { AppointmentClock(startMinutes: 20 * 60 + 30, minutes: 180, symbol: "fork.knife") }
                }
            })
        }
        XCTAssertEqual(clocks.count, 2)
        assertRendered(clocks)
        let full: [ShotResult] = shoot("95b-rendez-vous-rempli", height: 1500, themes: ShotTheme.twoThemes, navigation: true) { (handles: ScreenSnapshotSeedHandles) -> AnyView in
            let days: [(day: Int, hour: Int, name: String, minutes: Int)] = [(2, 15, "Dentiste", 60), (4, 20, "Resto avec Léa", 120), (9, 18, "Foot", 90),
                                                                                    (16, 18, "Foot", 90), (23, 18, "Foot", 90), (30, 18, "Foot", 90), (37, 18, "Foot", 90)]
            // Le contenu peut être construit deux fois : les rendez-vous ne sont posés qu'une fois.
            let known: [PlannedShift] = (try? handles.tafPlace.modelContext?.fetch(FetchDescriptor<PlannedShift>())) ?? []
            if known.contains(where: { $0.activity == .personal }) { return AnyView(AppointmentsView()) }
            for one in days {
                guard let day = calendar.date(byAdding: .day, value: one.day, to: Date()),
                      let start = calendar.date(bySettingHour: one.hour, minute: 0, second: 0, of: day) else { continue }
                handles.tafPlace.modelContext?.insert(PersonalMoment(name: one.name, start: start, end: start.addingTimeInterval(Double(one.minutes) * 60), isGuessedEnd: false).shift)
            }
            if let day = calendar.date(byAdding: .day, value: 4, to: Date()), let start = calendar.date(bySettingHour: 17, minute: 0, second: 0, of: day) {
                handles.tafPlace.modelContext?.insert(PlannedShift(start: start, end: start.addingTimeInterval(5 * 3600), activity: .work))
            }
            return AnyView(AppointmentsView())
        }
        XCTAssertEqual(full.count, 2)
        assertRendered(full)
    }

    /// La liste remplie : en retard, aujourd'hui, au taf, un jour, et la corbeille de la semaine.
    func test97AFaire() {
        let calendar: Calendar = PlanningSupport.calendar
        let now: Date = Date()
        let today: Date = calendar.startOfDay(for: now)
        func day(_ offset: Int) -> Date? { return calendar.date(byAdding: .day, value: offset, to: today) }
        var data: TodosData = TodosData(items: [Todo(text: "Rendre le livre de philo", day: day(-1), made: now), Todo(text: "Appeler le garage", day: day(1), minutes: 14 * 60, made: now),
                                                Todo(text: "Payer le loyer", day: day(4), repeats: .month, made: now), Todo(text: "Demander mon planning", cue: .arriving, made: now),
                                                Todo(text: "Changer l'ampoule", made: now), Todo(text: "Rendre les clés", made: now, doneAt: now)])
        data.tosses = Array(repeating: now, count: 6)
        data.save()
        defer { TodosData().save() }
        let full: [ShotResult] = shoot("97-a-faire", height: 1900, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in AnyView(TodosView()) }
        XCTAssertEqual(full.count, 2)
        assertRendered(full)
    }

    /// Un trimestre rempli : le tableau, les matières et ce qu'il faut au prochain contrôle.
    func test99Moyennes() {
        let now: Date = Date()
        let marks: [(String, Int, Int, Int)] = [("Maths", 1100, 2000, 100), ("Anglais", 1500, 2000, 100), ("Maths", 1350, 2000, 200), ("Philo", 900, 2000, 100), ("Physique-chimie", 1625, 2000, 100), ("Philo", 750, 1000, 50), ("Maths", 1600, 2000, 100)]
        var data: GradesData = GradesData()
        data.items = marks.enumerated().map { (index: Int, one: (String, Int, Int, Int)) -> Grade in
            return Grade(subject: one.0, value: one.1, outOf: one.2, weight: one.3, date: now.addingTimeInterval(Double(index - 7) * 5 * 86_400))
        }
        data.save()
        defer { GradesData().save() }
        let full: [ShotResult] = shoot("99-moyennes", height: 1500, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in AnyView(GradesView()) }
        XCTAssertEqual(full.count, 2)
        assertRendered(full)
    }

    /// Un dessin par fête.
    func test110ObjetsDesFeries() {
        let shots: [ShotResult] = shoot("110-objets-feries", height: 1160, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            AnyView(ScrollView {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: Theme.Spacing.m) {
                    ForEach(FeastKind.allCases) { (kind: FeastKind) in FeastObject(kind: kind) }
                }.padding(Theme.Spacing.m)
            })
        }
        XCTAssertEqual(shots.count, 2)
        assertRendered(shots)
    }

    /// Les dessins de Demande-moi pour ce qui arrive.
    func test113CeQuiArrive() {
        let shots: [ShotResult] = shoot("113-ce-qui-arrive", height: 620, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            AnyView(ScrollView {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: Theme.Spacing.m) {
                    ForEach(LifeScene.allCases) { (scene: LifeScene) in LifeObject(scene: scene) }
                }.padding(Theme.Spacing.m)
            })
        }
        XCTAssertEqual(shots.count, 2)
        assertRendered(shots)
    }

    /// Demande-moi : un dessin, une règle, sa source, et le repos en barres.
    func test114DemandeMoiLaVraieVie() {
        let first: [ShotResult] = shoot("114-train-supprime", height: 900, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in AnyView(AskView(asked: "Grève demain")) }
        let second: [ShotResult] = shoot("114-repos-court", height: 900, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in AnyView(AskView(asked: "J'ai fini à minuit et je recommence à 7h")) }
        let third: [ShotResult] = shoot("114-message-du-jour-dit", height: 1100, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in AnyView(WorkMessageView(kind: .late, said: "J'aurai 25 min de retard")) }
        XCTAssertEqual(first.count + second.count + third.count, 6)
        assertRendered(first + second + third)
    }

    /// Des écrans qui ne disaient rien sans session en cours, et les notifications par thème.
    func test115EcransMoinsVides() {
        let first: [ShotResult] = shoot("115-gains-a-venir", height: 900, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in AnyView(ArgentLiveView()) }
        let second: [ShotResult] = shoot("115-prochaine-fin", height: 900, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in AnyView(EndOfDayCountdownView()) }
        let third: [ShotResult] = shoot("115-notifications", height: 2000, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in AnyView(SmartNotificationsView()) }
        XCTAssertEqual(first.count + second.count + third.count, 6)
        assertRendered(first + second + third)
    }

    /// Le haut de l'Accueil trois jours de fête : le dessin à droite de la phrase.
    func test112AccueilDesFetes() {
        let calendar: Calendar = TestCalendar.utc
        let days: [MotsInput] = [(12, 25), (7, 14), (5, 30)].map { MotsInput(now: makeDate(calendar, 2027, $0.0, $0.1, 10, 0), calendar: calendar) }
        let shots: [ShotResult] = shoot("112-accueil-fetes", height: 760, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            AnyView(ScrollView {
                VStack(alignment: .leading, spacing: 40) {
                    AccueilBonjour(input: days[0]) { EmptyView() }
                    AccueilBonjour(input: days[1]) { EmptyView() }
                    AccueilBonjour(input: days[2]) { EmptyView() }
                }.padding()
            })
        }
        XCTAssertEqual(shots.count, 2)
        assertRendered(shots)
    }

    /// Ce qui tombe sur l'Accueil un jour de fête, arrêté au même instant.
    func test111CeQuiTombe() {
        let shots: [ShotResult] = shoot("111-ce-qui-tombe", height: 1400, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            AnyView(LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: Theme.Spacing.s) {
                ForEach(Fete.allCases, id: \.self) { (fete: Fete) in FeteFrame(fete: fete, time: 2.6).frame(height: 330).clipped() }
            }.padding(Theme.Spacing.s))
        }
        XCTAssertEqual(shots.count, 2)
        assertRendered(shots)
    }

    /// L'afficheur et la liste, puis la partie avec son ticket.
    func test108PetitsObjets() {
        let shots: [ShotResult] = shoot("108-objets", height: 1650, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            AnyView(ScrollView {
                VStack(spacing: Theme.Spacing.m) {
                    HStack { PadlockDrawing(isLocked: false) { }; PadlockDrawing(isLocked: true) { } }
                    HStack { DoorHanger(side: .free); DoorHanger(side: .busy) }
                    HStack { DoorHanger(side: .soon); SleepingClock() }
                    HStack { HolidaySun(glasses: .off); HolidaySun(glasses: .on) }
                    HolidaySun(glasses: .ready)
                    HStack { AskBubble(isPuzzled: false); AskBubble(isPuzzled: true) }
                }.padding(Theme.Spacing.m)
            })
        }
        XCTAssertEqual(shots.count, 2)
        assertRendered(shots)
        let scenes: [ShotResult] = shoot("108b-scenes", height: 2360, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            AnyView(ScrollView {
                VStack(spacing: Theme.Spacing.m) {
                    PiggyBank(savedCents: 0)
                    HStack { RoughCloud(isTold: false); RoughCloud(isTold: true) }
                    OpenWallet()
                    CrewFaces(names: [])
                    CrewFaces(names: ["Lina", "Karim", "Tom"])
                    SwapSlots()
                    TearOffDay(date: makeDate(TestCalendar.paris, 2026, 12, 26, 10, 0), isChecked: true)
                    HStack { PaperFolder(isSafe: false); PaperFolder(isSafe: true) }
                    ForEach(TravelMode.allCases) { (mode: TravelMode) in TouchRoad(mode: mode) }
                }.padding(Theme.Spacing.m)
            })
        }
        XCTAssertEqual(scenes.count, 2)
        assertRendered(scenes)
    }

    func test109Resolutions() {
        let calendar: Calendar = TestCalendar.paris
        let start: Date = makeDate(calendar, 2026, 1, 1, 0, 0)
        var sport: Resolution = Resolution(kind: .own, target: 2, name: "Sport", start: start)
        sport.marks = (0..<70).map { start.addingTimeInterval(Double($0) * 4 * 86_400) }
        ResolutionsData(items: [Resolution(kind: .sundays, target: 2, start: start), sport]).save()
        defer { ResolutionsData().save() }
        let screen: [ShotResult] = shoot("109-resolutions", height: 1500, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in AnyView(ResolutionsView()) }
        XCTAssertEqual(screen.count, 2)
        assertRendered(screen)
        let lights: [ResolutionBulb.Light] = [.lit, .lit, .half, .lit, .dark, .lit, .lit, .half, .running, .ahead, .ahead, .off]
        let bulbs: [ResolutionBulb] = lights.enumerated().map { ResolutionBulb(id: $0.offset + 1, light: $0.element, held: 3, closed: 4) }
        let garland: [ShotResult] = shoot("109b-guirlande", height: 400, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            AnyView(ScrollView { PLTCard { GarlandView(bulbs: bulbs, picked: .constant(4)) }.padding() })
        }
        XCTAssertEqual(garland.count, 2)
        assertRendered(garland)
    }

    func test107CodesDeCaisse() {
        var data: TillCodesData = TillCodes.added(TillCodes.read("banane 4011, kiwi 4030, citron 4053, pomme golden 4020, baguette 12, avocat 4225").codes, to: TillCodesData())
        for _ in 0..<3 { data = TillCodes.answered(data.codes[0].id, isRight: true, in: data) }
        data.save()
        defer { TillCodesData().save() }
        let screen: [ShotResult] = shoot("107-codes-de-caisse", height: 1300, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in AnyView(TillCodesView()) }
        XCTAssertEqual(screen.count, 2)
        assertRendered(screen)
        let quiz: [ShotResult] = shoot("107b-entrainement", height: 1300, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            AnyView(TillQuizView(codes: [data.codes[0]]) { (_: String, _: Bool) in })
        }
        XCTAssertEqual(quiz.count, 2)
        assertRendered(quiz)
        let parts: [ShotResult] = shoot("107c-ticket", height: 900, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            let lines: [TillReceipt.Line] = data.codes.prefix(4).enumerated().map { TillReceipt.Line(id: $0.offset, name: $0.element.name, code: $0.element.code, isRight: $0.offset != 2) }
            return AnyView(ScrollView {
                VStack(spacing: Theme.Spacing.l) {
                    VStack(spacing: 0) {
                        TillReceipt(lines: lines)
                        TillDisplay(title: "Baguette", digits: "1", note: "2 à taper")
                    }
                    TillDisplay(title: "Avocat", digits: "4225", note: "C'était ça", isWrong: true)
                }.padding(Theme.Spacing.m)
            })
        }
        XCTAssertEqual(parts.count, 2)
        assertRendered(parts)
    }

    /// Quatre cartes empilées, puis chaque sorte de code sur sa plaque.
    func test104MesCartes() {
        let cards: [WalletCard] = [WalletCard(name: "Monoprix", code: "4006381333931", kind: .ean13, color: 2, uses: 9), WalletCard(name: "Carte étudiante", code: "ETU-20261234", kind: .qr, color: 3, uses: 6),
                                   WalletCard(name: "Bibliothèque", code: "A40156B", kind: .codabar, color: 1, uses: 3), WalletCard(name: "Fnac", code: "29012345678901234", kind: .code128, color: 6)]
        WalletCardsData(cards: cards).save()
        defer { WalletCardsData().save() }
        let deck: [ShotResult] = shoot("104-mes-cartes", height: 1300, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in AnyView(WalletCardsView()) }
        XCTAssertEqual(deck.count, 2)
        assertRendered(deck)
        let codes: [ShotResult] = shoot("104b-codes", height: 1500, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            AnyView(ScrollView { VStack(spacing: Theme.Spacing.m) { ForEach(cards) { (card: WalletCard) in WalletFlip(card: card) } }.padding(Theme.Spacing.m) })
        }
        XCTAssertEqual(codes.count, 2)
        assertRendered(codes)
        let form: [ShotResult] = shoot("104c-carte-a-ranger", height: 1300, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            AnyView(WalletCardForm(facts: AppFacts(), data: WalletCardsData(), card: cards[0]) { (_: WalletCard) in })
        }
        XCTAssertEqual(form.count, 2)
        assertRendered(form)
    }

    /// La balance chargée des deux côtés, des vieux prêts et un remboursement déjà rangé.
    func test100QuiDoitQuoi() {
        let now: Date = Date()
        func ago(_ days: Int) -> Date { return now.addingTimeInterval(Double(-days) * 86_400) }
        DebtsData(items: [Debt(who: "Paul", cents: 1500, why: "Resto", date: ago(23)), Debt(who: "Paul", cents: 850, why: "Ciné", date: ago(4)), Debt(who: "Léa", cents: 1200, why: "Pizza", date: ago(2)),
                          Debt(who: "Mon frère", cents: 2000, date: ago(6)), Debt(who: "Tom", cents: -1000, why: "Essence", date: ago(3)),
                          Debt(who: "Inès", cents: 700, why: "Cadeau de Hugo", date: ago(30), paidAt: ago(5))]).save()
        defer { DebtsData().save() }
        let full: [ShotResult] = shoot("100-qui-doit-quoi", height: 1500, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in AnyView(DebtsView()) }
        XCTAssertEqual(full.count, 2)
        assertRendered(full)
    }

    /// Le chemin jusqu'à la paie : ça tient, puis la salle vide le compte.
    func test106JusquALaPaie() {
        let now: Date = Date()
        let calendar: Calendar = Calendar.current
        func day(_ days: Int) -> Date { return calendar.date(byAdding: .day, value: days, to: calendar.startOfDay(for: now)) ?? now }
        let store: JSONFileStore<ArgentPayDateData> = ArgentStore.file("pay_date")
        let before: ArgentPayDateData = ArgentPayDateData.load()
        var dates: ArgentPayDateData = before
        // Le virement tombe dans une vingtaine de jours, quel que soit le jour de la capture.
        let rule: ArgentPayDayRule = ArgentPayDayRule(day: min(28, calendar.component(.day, from: day(20))), monthOffset: 0, shift: .none)
        SubscriptionsData(items: [Subscription(name: "Spotify", cents: 699, anchor: day(3), made: now), Subscription(name: "Salle de sport", cents: 2999, anchor: day(8), made: now)]).save()
        DebtsData(items: [Debt(who: "Paul", cents: 1500, why: "Resto", date: day(-9))]).save()
        defer {
            store.save(before)
            SubscriptionsData().save()
            DebtsData().save()
            UntilPaydayData().save()
        }
        for (name, cents) in [("106-jusqu-a-la-paie", 21_500), ("106b-ca-coince", 2_400)] {
            UntilPaydayData(cents: cents, at: now).save()
            let full: [ShotResult] = shoot(name, height: 1500, themes: ShotTheme.twoThemes, navigation: true) { (handles: ScreenSnapshotSeedHandles) -> AnyView in
                dates.rules[handles.employer.uid.uuidString] = rule
                store.save(dates)
                return AnyView(UntilPaydayView())
            }
            XCTAssertEqual(full.count, 2)
            assertRendered(full)
        }
    }

    /// Le seau percé : quatre filets, un essai qui finit, deux trous rebouchés.
    func test105MesAbonnements() {
        let now: Date = Date()
        func day(_ days: Int) -> Date { return now.addingTimeInterval(Double(days) * 86_400) }
        SubscriptionsData(items: [Subscription(name: "Salle de sport", cents: 2999, anchor: day(6), made: now), Subscription(name: "Netflix", cents: 1499, anchor: day(1), made: now),
                                  Subscription(name: "Spotify", cents: 699, anchor: day(15), made: now), Subscription(name: "Amazon Prime", cents: 6990, rhythm: .year, anchor: day(90), made: now),
                                  Subscription(name: "Disney+", cents: 699, anchor: day(4), isTrial: true, made: now),
                                  Subscription(name: "Canal+", cents: 1999, made: now, stoppedAt: day(-20)), Subscription(name: "Xbox", cents: 1099, made: now, stoppedAt: day(-50))]).save()
        defer { SubscriptionsData().save() }
        let full: [ShotResult] = shoot("105-mes-abonnements", height: 1700, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in AnyView(SubscriptionsView()) }
        XCTAssertEqual(full.count, 2)
        assertRendered(full)
        let item: Subscription = Subscription(name: "Disney+", cents: 699, anchor: day(4), isTrial: true, made: now)
        let sheet: [ShotResult] = shoot("105b-abonnement", height: 900, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            AnyView(SubscriptionSheet(item: item, now: now, calendar: PlanningSupport.calendar, save: { (_: Subscription) in }, stop: {}, resume: {}, remove: {}))
        }
        assertRendered(sheet)
    }

    /// « 2h de sport demain » et « ce week-end » : la journée, le trou et les autres heures.
    func test99bTrouverUnTrou() {
        let calendar: Calendar = PlanningSupport.calendar
        let now: Date = Date()
        let day: Date = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        var facts: AppFacts = AppFacts()
        facts.shifts = [ShiftFact(start: day.addingTimeInterval(9 * 3_600), end: day.addingTimeInterval(13 * 3_600), activity: .work)]
        let wishes: [TimeWish] = [TimeWish(name: "Sport", minutes: 120, days: [day]),
                                  TimeWish(name: "Réviser la philo", minutes: 90, days: (1...4).compactMap { calendar.date(byAdding: .day, value: $0, to: calendar.startOfDay(for: now)) })]
        let shots: [ShotResult] = shoot("99b-trouver-un-trou", height: 1000, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ScrollView { VStack(spacing: 16) { ForEach(wishes, id: \.name) { (wish: TimeWish) in TimeWishCard(wish: wish, facts: facts) } }.padding() })
        }
        XCTAssertEqual(shots.count, 2)
        assertRendered(shots)
    }

    /// Les cartes d'une phrase courte, dans la recherche.
    func test101PhrasesCourtes() {
        let now: Date = Date()
        let calendar: Calendar = Calendar.current
        let place: PlaceFact = PlaceFact(name: "Supérette")
        let contract: ContractFact = ContractFact(id: UUID(), kind: .cdi, start: now.addingTimeInterval(-90 * 86_400), end: nil, weeklyHours: 15, hourlyGross: nil, trialEnd: nil, employerID: nil, employerName: "Supérette", placeIDs: [])
        var facts: AppFacts = AppFacts()
        facts.places = [place]
        facts.contracts = [contract]
        let lines: [String] = ["resto vendredi soir", "faut que j'appelle la CAF", "mets 50 de côté pour la moto", "virement reçu 612,40", "je gagne 12,50 de l'heure", "code du casier 4512", "focus 25 min", "en retard de 10 min"]
        let wishes: [(line: String, wish: QuickWish)] = lines.compactMap { (line: String) in
            QuickWish.read(line, categories: [], facts: facts, isRunning: false, now: now, calendar: calendar).map { (line, $0) }
        }
        XCTAssertEqual(wishes.count, lines.count)
        let shots: [ShotResult] = shoot("101-phrases-courtes", height: 1100, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ScrollView { VStack(spacing: 12) { ForEach(wishes.indices, id: \.self) { (index: Int) in QuickWishCard(wish: wishes[index].wish, query: wishes[index].line, facts: facts) } }.padding() })
        }
        XCTAssertEqual(shots.count, 2)
        assertRendered(shots)
    }

    /// Ce qui se règle d'une phrase : heures du contrat, fin d'essai, jour de paie, prénom.
    func test101bReglagesEnUnePhrase() {
        let now: Date = Date()
        let calendar: Calendar = Calendar.current
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(id: UUID(), kind: .cdi, start: now.addingTimeInterval(-20 * 86_400), end: nil, weeklyHours: 15, hourlyGross: 12.5, trialEnd: nil, employerID: UUID(), employerName: "Supérette", placeIDs: [])]
        let lines: [String] = ["mon contrat passe à 20h à partir de lundi", "j'ai deux mois d'essai", "ma paie tombe le 5", "je suis payé en fin de mois", "je m'appelle Sam", "on m'a filé 15 balles de pourboire", "resto 18€ avec Tom", "mon chef s'appelle Karim", "j'ai postulé chez Fnac", "ajoute Léa à l'équipe", "je veux économiser 1000€ d'ici juin"]
        let wishes: [(line: String, wish: QuickWish)] = lines.compactMap { (line: String) in
            QuickWish.read(line, categories: ["Repas"], facts: facts, isRunning: false, now: now, calendar: calendar).map { (line, $0) }
        }
        XCTAssertEqual(wishes.count, lines.count)
        let shots: [ShotResult] = shoot("101b-reglages-phrase", height: 1240, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ScrollView { VStack(spacing: 12) { ForEach(wishes.indices, id: \.self) { (index: Int) in QuickWishCard(wish: wishes[index].wish, query: wishes[index].line, facts: facts) } }.padding() })
        }
        XCTAssertEqual(shots.count, 2)
        assertRendered(shots)
    }

    /// Une question de droit : la règle, « À vérifier » et le lien officiel.
    func test103Droit() {
        let shots: [ShotResult] = shoot("103-droit", height: 1000, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(AskView(asked: "Je peux refuser des heures sup ?"))
        }
        XCTAssertEqual(shots.count, 2)
        assertRendered(shots)
    }

    /// Date de paie : les paies reçues à côté de l'attendu, un mois en moins, et le dernier à remplir.
    func test102PaiesRecues() {
        let calendar: Calendar = Calendar.current
        let last: Date = ArgentPeriod.monthStart(Date(), calendar: calendar)
        let got: [Int?] = [38_200, 41_250, 40_100, 29_800, 46_000, nil]
        let expected: [Int] = [38_600, 40_900, 41_000, 39_500, 42_000, 41_800]
        let months: [PaidMonth] = got.indices.map { (index: Int) -> PaidMonth in
            PaidMonth(month: ArgentPeriod.addMonths(index - 5, to: last, calendar: calendar), key: "k\(index)", expectedCents: expected[index], receivedCents: got[index])
        }
        let shots: [ShotResult] = shoot("102-paies-recues", height: 1500, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            let money: ArgentMoney = ArgentMoney(settings: AppSettings(), hidden: false)
            return AnyView(ScrollView {
                VStack(spacing: 24) {
                    PaidMonthsCard(months: months, calendar: calendar, money: money) { _, _ in }
                    PaidMonthsCard(months: Array(months.prefix(4)), calendar: calendar, money: money) { _, _ in }
                }.padding(16)
            })
        }
        XCTAssertEqual(shots.count, 2)
        assertRendered(shots)
    }

    /// Congé pour un événement de famille : les jours de la loi et le message.
    func test91Famille() {
        let day: Date = Calendar.current.startOfDay(for: Date())
        let page: [ShotResult] = shoot("91-famille", height: 1500, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    FamilyLeaveSection(event: .constant(.death), start: day, end: day.addingTimeInterval(2 * 86_400))
                    FamilyLeaveSection(event: .constant(.mobilisation), start: day, end: day)
                }.padding(16)
            })
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    /// Férié tombé sur un jour à toi : la question, le rideau baissé, et avant trois mois.
    func test90FerieFerme() {
        let day: Date = Calendar.current.startOfDay(for: Date())
        let start: Date = day.addingTimeInterval(14 * 3600)
        let paid: ClosedHoliday = ClosedHoliday(name: "Noël", day: day, start: start, end: start.addingTimeInterval(4 * 3600))
        let early: ClosedHoliday = ClosedHoliday(name: "Lundi de Pentecôte", day: day, start: start, end: start.addingTimeInterval(4 * 3600),
                                                 paidFrom: day.addingTimeInterval(40 * 86_400))
        let page: [ShotResult] = shoot("90-ferie-ferme", height: 1300, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ScrollView {
                VStack(spacing: 16) {
                    ClosedHolidayCard(holiday: paid)
                    ClosedHolidayCard(holiday: paid, isClosed: true)
                    ClosedHolidayCard(holiday: early)
                }.padding(16)
            })
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    /// Le droit au chômage : ouvert, presque, et jamais après une démission.
    func test89Chomage() {
        let last: Date = Date().addingTimeInterval(40 * 86_400)
        let page: [ShotResult] = shoot("89-chomage", height: 1100, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ScrollView {
                VStack(spacing: 16) {
                    JobLossCard(right: JobLossRight(days: 185, lastDay: last, reached: Date(), isResignation: false))
                    JobLossCard(right: JobLossRight(days: 74, lastDay: last, reached: nil, isResignation: false))
                    JobLossCard(right: JobLossRight(days: 185, lastDay: last, reached: Date(), isResignation: true))
                }.padding(16)
            })
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    /// Dix minutes se voient autant qu'il faut, et une très longue rallonge laisse voir le créneau prévu.
    func testOverrunShareStaysReadable() {
        XCTAssertEqual(OverrunBar.share(planned: 480, extra: 10), 0.17, accuracy: 0.001)
        XCTAssertEqual(OverrunBar.share(planned: 60, extra: 60), 0.5, accuracy: 0.001)
        XCTAssertEqual(OverrunBar.share(planned: 60, extra: 480), 0.6, accuracy: 0.001)
    }

    func test78Depannages() {
        let rescues: [EchSwapRules.Rescue] = [
            EchSwapRules.Rescue(name: "Karim", count: 3, minutes: 780), EchSwapRules.Rescue(name: "Zoé", count: 2, minutes: 480),
            EchSwapRules.Rescue(name: "Inès", count: 1, minutes: 180)
        ]
        let page: [ShotResult] = shoot("78-depannages", height: 520, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ScrollView {
                VStack(spacing: 16) {
                    RescueWall(rescues: rescues)
                    OverrunBar(planned: 240, extra: 25)
                    TripRoad(mode: .car, km: 4.2, minutes: 25, start: "briefcase.fill")
                }
                .padding(16)
            })
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    func test79Bulles() {
        let replies: [OfferChat.Reply] = [
            OfferChat.Reply(title: "Oui", symbol: "hand.thumbsup.fill", text: EchOfferParser.accept(day: "samedi 19 décembre", hours: "de 14:00 à 19:00")),
            OfferChat.Reply(title: "Plus tard", symbol: "arrow.uturn.right", text: EchOfferParser.counter(day: "samedi 19 décembre", fromMinutes: 990)),
            OfferChat.Reply(title: "Non", symbol: "hand.thumbsdown.fill", text: EchOfferParser.refuse(day: "samedi 19 décembre"))
        ]
        let page: [ShotResult] = shoot("79-bulles", height: 640, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ScrollView { OfferChat(received: "Salut, tu peux venir samedi de 14h à 19h ? Zoé est malade", replies: replies).padding(16) })
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    func test80Changements() {
        let start: Date = Date(timeIntervalSince1970: 1_797_832_800)
        func slot(_ hours: Double, _ length: Double) -> HorSnapSlot {
            let from: Date = start.addingTimeInterval(hours * 3_600)
            return HorSnapSlot(id: UUID(), start: from, end: from.addingTimeInterval(length * 3_600), activity: "work")
        }
        let changes: [HorChange] = [.moved(from: slot(4, 5), to: slot(2, 5)), .added(slot(26, 4)), .removed(slot(50, 6))]
        let page: [ShotResult] = shoot("80-changements", height: 760, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ScrollView {
                VStack(spacing: 16) {
                    ForEach(changes.indices, id: \.self) { (i: Int) in
                        HorChangeCard(track: HorChangeTrack(changes[i], calendar: Calendar.current), keep: {}, undo: {})
                    }
                }
                .padding(16)
            })
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    func test81SemainesEnBarres() {
        let page: [ShotResult] = shoot("81-semaines-barres", height: 260, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ScrollView {
                VStack(spacing: 24) {
                    WeekStrip(planned: [0, 240, 0, 300, 0, 420, 0], done: [0, 255, 0, 300, 0, 390, 0], top: 420)
                    WeekStrip(planned: [240, 0, 240, 0, 0, 0, 0], done: [0, 0, 0, 0, 0, 360, 180], top: 420)
                }
                .padding(16)
            })
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    func test82Agenda() {
        let start: Date = Date(timeIntervalSince1970: 1_797_832_800)
        func item(_ id: Int, _ title: String, _ hours: Double, _ length: Double, clash: String? = nil, isBlocked: Bool? = false) -> AgendaItem {
            let from: Date = start.addingTimeInterval(hours * 3_600)
            return AgendaItem(id: id, title: title, start: from, end: from.addingTimeInterval(length * 3_600), isAllDay: false, clash: clash, isBlocked: isBlocked)
        }
        let items: [AgendaItem] = [item(0, "Dentiste", 2, 0.5, clash: "10:00 à 14:00"), item(1, "Handball", 9, 2, isBlocked: true), item(2, "Anniversaire d'Inès", 57, 4)]
        let page: [ShotResult] = shoot("82-agenda", height: 720, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ScrollView { VStack(spacing: 16) { AgendaDays(items: items) { _ in } }.padding(16) })
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    private var sampleCV: CVSheet {
        var data: CVData = CVData()
        data.name = "Léa Martin"
        data.headline = "Cherche un job étudiant le week-end"
        data.phone = "06 00 00 00 00"
        data.email = "lea@exemple.fr"
        data.languages = "Anglais B2, espagnol B1"
        data.assets = "Permis B, à l'aise en caisse"
        data.tint = 1
        let jobs: [CVEntry] = [
            CVEntry(id: "a", role: "Employée libre-service", place: "Supérette du Canal", period: "Depuis septembre 2026", missions: "Caisse, mise en rayon, ouverture du magasin.", isMeasured: true),
            CVEntry(id: "b", role: "", place: "Camping des Pins", period: "Juillet à août 2025", missions: "", isMeasured: true)
        ]
        return CVSheet(data: data, jobs: jobs, guessedName: nil, guessedSchool: CVSchool(title: "Bac STI2D", period: "En cours, 2027"))
    }

    func test76CV() {
        let sheet: CVSheet = sampleCV
        // La feuille la plus chargée possible : rien ne doit sortir du papier.
        var full: CVSheet = sampleCV
        full.jobs = (0..<CVSheet.maxJobs).map { (index: Int) -> CVEntry in
            CVEntry(id: "\(index)", role: "Équipier polyvalent en restauration rapide", place: "Restaurant du Port", period: "Juin à septembre 202\(index)",
                    missions: "Accueil et prise de commande, caisse, préparation en cuisine, réception des livraisons, nettoyage et fermeture du restaurant.", isMeasured: false)
        }
        full.schools = (0..<CVSheet.maxSchools).map { CVSchool(id: "\($0)", title: "Bac STI2D, mention bien", place: "Lycée du Canal", period: "2027") }
        full.hobbies = ["Handball", "Guitare", "Photo"]
        let page: [ShotResult] = shoot("76-cv", height: 1720, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ScrollView {
                VStack(spacing: 24) {
                    CVPreview(sheet: sheet) { _ in }
                    CVPreview(sheet: full) { _ in }
                    CVPreview(sheet: CVSheet(data: CVData(), jobs: [], guessedName: nil, guessedSchool: nil)) { _ in }
                }
                .padding(16)
            })
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    /// Une page A4, et du vrai texte : ce qui manque n'y est pas écrit.
    func testCVBecomesOnePagePDF() throws {
        let url: URL = try XCTUnwrap(CVPDF.write(sampleCV))
        XCTAssertEqual(url.lastPathComponent, "CV Léa Martin.pdf")
        let document: PDFDocument = try XCTUnwrap(PDFDocument(url: url))
        XCTAssertEqual(document.pageCount, 1)
        let box: CGRect = try XCTUnwrap(document.page(at: 0)).bounds(for: .mediaBox)
        XCTAssertEqual(box.width, 595, accuracy: 1)
        XCTAssertEqual(box.height, 842, accuracy: 1)
        let text: String = document.string ?? ""
        XCTAssertFalse(text.contains("Ton poste"), text)
        XCTAssertTrue(text.contains("Martin"), text)
    }

    func test75Equipe() {
        let cal: Calendar = Calendar.current
        let day: Date = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: Date())) ?? Date()
        func at(_ hour: Double) -> Date { return day.addingTimeInterval(hour * 3600) }
        func member(_ name: String, _ from: Double, _ to: Double) -> EchMember {
            var one: EchMember = EchMember(name: name)
            one.slots = [EchTeamSlot(start: at(from), end: at(to)), EchTeamSlot(start: at(from + 24), end: at(to + 24))]
            return one
        }
        let team: [EchMember] = [member("Karim", 8, 14), member("Zoé", 17.5, 21), member("Inès B.", 9, 17), member("Paul", 12, 15)]
        let page: [ShotResult] = shoot("75-equipe", height: 620, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ScrollView { TeamDays(team: team, mine: [ShiftFact(start: at(10), end: at(17.5))]).padding(16) })
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    /// L'équipe en entier là où un jour s'ouvre : le Planning, le créneau touché, le détail du jour.
    func test120EquipeDuJour() {
        let cal: Calendar = PlanningSupport.calendar
        let before: [EchMember] = EchStores.team.load(defaultValue: [])
        let day: Date = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: Date())) ?? Date()
        func at(_ hour: Double) -> Date { return day.addingTimeInterval(hour * 3600) }
        let hours: [(name: String, from: Double, to: Double)] = [("Karim", 14, 20), ("Zoé", 18, 22), ("Inès B.", 17, 21), ("Paul", 8, 13), ("Marie-Charlotte D.", 19, 21.5)]
        let monday: Date = PlanningRules.weekStart(for: day, calendar: cal)
        var team: [EchMember] = hours.map { (one: (name: String, from: Double, to: Double)) -> EchMember in
            EchMember(name: one.name, slots: [EchTeamSlot(start: at(one.from), end: at(one.to))], weeks: [monday])
        }
        team.append(EchMember(name: "Sam", weeks: [monday]))
        team.append(EchMember(name: "Lina", unread: [day]))
        EchStores.team.save(team)
        defer { EchStores.team.save(before) }
        let modules: ModuleStore = defaultModules
        modules.setEnabled("team_swaps", true)
        let week: [ShotResult] = shoot("120-planning-equipe", height: 1100, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(PlanningView().environment(modules))
        }
        let whole: [ShotResult] = shoot("120b-jour-equipe", height: 1500, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(PlanningJourView(day: day).environment(modules))
        }
        let sheet: [ShotResult] = shoot("120c-creneau-equipe", height: 1300, themes: ShotTheme.twoThemes, navigation: false) { (h: ScreenSnapshotSeedHandles) -> AnyView in
            let known: [PlannedShift] = (try? h.tafPlace.modelContext?.fetch(FetchDescriptor<PlannedShift>())) ?? []
            guard let shift = known.first(where: { cal.isDate($0.start, inSameDayAs: day) }) else { return AnyView(EmptyView()) }
            return AnyView(PlanningShiftSheet(shift: shift, seen: nil, isWaiting: false, clash: nil, moves: [], apply: { _ in }, open: { _ in },
                                              swap: nil, openDay: {}, refresh: {}).environment(modules))
        }
        XCTAssertEqual(week.count + whole.count + sheet.count, 6)
        assertRendered(week + whole + sheet)
    }

    /// Un abonnement sans remboursement : la part de l'employeur, et le message pour la demander.
    func test81Transport() {
        let store: JSONFileStore<ArgentTravelData> = ArgentStore.file("travel_cost")
        let before: ArgentTravelData = ArgentTravelData.load()
        let trip: ArgentTravelData = ArgentTravelData(mode: .transit, passCents: 7300, refundCents: 0)
        store.save(trip)
        defer { store.save(before) }
        let cost: [ShotResult] = shoot("81-transport", height: 1100, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ArgentTravelView())
        }
        let ask: [ShotResult] = shoot("81-transport-message", height: 852, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(WorkMessageView(kind: .transport, travel: trip))
        }
        let pay: [ShotResult] = shoot("81-paie-on-te-doit", height: 1500, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(PaieView())
        }
        let smic: [ShotResult] = shoot("81-smic-message", height: 852, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(WorkMessageView(kind: .minimum))
        }
        let off: DateInterval = DateInterval(start: Date().addingTimeInterval(40 * 86_400), duration: 5 * 86_400)
        let leave: [ShotResult] = shoot("81-conges-message", height: 852, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(WorkMessageView(kind: .leave, leave: off))
        }
        XCTAssertEqual(cost.count + ask.count + pay.count + smic.count + leave.count, 10)
        assertRendered(cost + ask + pay + smic + leave)
    }

    private func cityExample(_ month: Int, today: Int) -> [CityBlock] {
        let cal: Calendar = Calendar.current
        let first: Date = cal.date(from: DateComponents(year: 2026, month: month, day: 1)) ?? Date()
        let leading: Int = BilansStats.weekdayIndex(first, calendar: cal) - 1
        return (0..<30).map { (index: Int) -> CityBlock in
            let slot: Int = leading + index
            var one: CityBlock = CityBlock(day: cal.date(byAdding: .day, value: index, to: first) ?? first, number: index + 1, column: slot % 7, row: slot / 7)
            one.isToday = index == today
            one.isRunning = one.isToday
            one.ground = index < today ? .tree : (index == 26 || index == 27 ? .leave : .empty)
            if index < today && index % 3 != 1 { one.work = 120 + (index * 47) % 300 }
            if index < today && index % 4 == 0 { one.study = 180 }
            one.isLate = index % 2 == 0
            one.isDoubtful = index == 6
            if one.isToday { (one.work, one.planned) = (75, 165) }
            if index > today && index % 2 == 0 && one.ground == .empty { one.planned = 240 }
            return one
        }
    }

    /// Le widget de la ville, aux trois tailles et aux trois ciels.
    func test82WidgetVille() {
        func tile(_ size: WidgetCityFace.Size, _ width: CGFloat, _ height: CGFloat, hour: Int) -> some View {
            WidgetCityFace(title: "Décembre", blocks: cityExample(12, today: 22), size: size)
                .padding(16)
                .frame(width: width, height: height)
                .background { CitySky(hour: hour) }
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        let page: [ShotResult] = shoot("82-widget-ville", height: 860, themes: [ShotTheme.light], navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(VStack(spacing: 22) {
                HStack(spacing: 22) {
                    tile(.small, 158, 158, hour: 12)
                    tile(.small, 158, 158, hour: 23)
                }
                tile(.medium, 338, 158, hour: 20)
                tile(.large, 338, 354, hour: 23)
            }.padding(.vertical, 30))
        }
        XCTAssertEqual(page.count, 1)
        assertRendered(page)
    }

    /// La ville de l'année, à l'écran et sur l'image envoyée.
    func test85VilleAnnee() {
        let cal: Calendar = Calendar.current
        let districts: [CityDistrict] = (1...12).map { (month: Int) -> CityDistrict in
            CityDistrict(month: cal.date(from: DateComponents(year: 2026, month: month, day: 1)) ?? Date(), blocks: cityExample(month, today: month == 12 ? 22 : 31))
        }
        let page: [ShotResult] = shoot("85-ville-annee", height: 1200, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ScrollView {
                VStack(spacing: 24) {
                    PLTCard { CityYearView(districts: districts, open: { _ in }) }
                    CityYearPoster(title: "2026", districts: districts)
                }.padding(16)
            })
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    /// Le mois rejoué, au tiers, aux deux tiers et à la fin.
    func test83VilleRejouee() {
        let blocks: [CityBlock] = cityExample(11, today: 31)
        let map: CityMap = CityMap(width: 330, blocks: blocks)
        let page: [ShotResult] = shoot("83-ville-rejouee", height: 900, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(VStack(spacing: 24) {
                ForEach([0.33, 0.66, 1.0], id: \.self) { (progress: Double) in
                    CityReplayFrame(blocks: blocks, map: map, progress: progress).frame(width: 330, height: CGFloat(330 * CityMap.aspect))
                }
            }.padding(16))
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    /// La ville du mois, pleine : tours, arbres, parasol, prévu en pointillés, et la grue d'aujourd'hui.
    func test80Ville() {
        let cal: Calendar = Calendar.current
        let page: [ShotResult] = shoot("80-ville", height: 1240, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ScrollView {
                VStack(spacing: 24) {
                    PLTCard { CityView(blocks: cityExample(12, today: 22), selected: .constant(nil), replay: .constant(nil)) }
                    CityPoster(title: "Novembre 2026", blocks: cityExample(11, today: 31))
                    PLTCard { CityView(blocks: cityExample(5, today: 29), selected: .constant(cal.date(from: DateComponents(year: 2026, month: 5, day: 12))), replay: .constant(nil)) }
                }
                .padding(16)
            })
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    func test73Courses() {
        var items: [GroceryItem] = Groceries.read("tomates, 6 bananes, 2 baguettes, lait, yaourts, 500 g de pâtes, eau, éponges, glace vanille, steaks, riz, dentifrice")
        for index in [0, 1, 2, 3, 5, 6, 7, 9] { items[index].isTaken = true }
        GroceryData(items: items).save()
        defer { GroceryData().save() }
        let page: [ShotResult] = shoot("73-courses", height: 1900, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(GroceriesView())
        }
        GroceryData().save()
        let empty: [ShotResult] = shoot("73-courses-vide", height: 900, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(GroceriesView())
        }
        XCTAssertEqual(page.count + empty.count, 4)
        assertRendered(page + empty)
    }

    func test74PostItEtPique() {
        let id: UUID = UUID()
        func note(_ text: String, _ byte: UInt8, isShown: Bool, once: Bool = false, isHere: Bool = false) -> MemoNote {
            let memo: BLMemo = BLMemo(id: UUID(uuid: (byte, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1)), placeID: id, text: text, once: once)
            return MemoNote(memo: memo, place: "Supérette du Canal", isHere: isHere, isShown: isShown, until: once ? nil : "Jusqu'au 3 janvier", toggle: {}, done: {})
        }
        func paper(_ title: String, _ amount: String, _ isOwed: Bool) -> ExpenseSpike.Paper { return ExpenseSpike.Paper(id: title + amount, title: title, amount: amount, isOwed: isOwed) }
        let papers: [ExpenseSpike.Paper] = [paper("Transport", "2,15 €", false), paper("Repas", "9,80 €", false), paper("Tenue", "34,90 €", true),
                                            paper("Repas", "11,20 €", false), paper("Parking", "3,00 €", true)]
        let page: [ShotResult] = shoot("74-postit-pique", height: 1450, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ScrollView { VStack(spacing: 24) {
                HStack(alignment: .top, spacing: 16) {
                    note("", 0, isShown: false, isHere: true)
                    note("Casier 14, code derrière la porte", 1, isShown: true, once: true)
                }
                HStack(alignment: .top, spacing: 16) {
                    note("Entrée du personnel côté quai", 2, isShown: true)
                    note("", 3, isShown: false)
                }
                MemoBlank()
                ExpenseSpike(papers: papers)
                BadgeReader(time: "6 h 30", isSaved: false, isGuess: true, save: {})
                BadgeReader(time: "6 h 15", isSaved: true, isGuess: false, save: {})
            }.padding(16) })
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    func test71RouteEtSac() {
        let page: [ShotResult] = shoot("71-route-sac", height: 900, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ScrollView { VStack(spacing: 24) {
                ForEach(ArgentTravelMode.allCases, id: \.self) { (mode: ArgentTravelMode) in TripRoad(mode: mode, km: 12.5, minutes: 25) }
                DepartureBag(items: [], packed: [], ideas: ["Clés", "Badge", "Tenue", "Chaussures", "Carte"], tint: .green, onToggle: { (_: String) in })
                DepartureBag(items: ["Clés", "Badge"], packed: ["Clés"], ideas: ["Tenue", "Chaussures", "Carte"], tint: .green, onToggle: { (_: String) in })
            }.padding(16) })
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    func test70Correction() {
        let change: VoiceChange = VoiceChange(sessionID: nil, action: .delete, summary: "La session du jeudi 24 décembre finit à 21:30 ?")
        let page: [ShotResult] = shoot("70-correction", height: 420, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ScrollView { VStack(spacing: 24) {
                VoiceChangeCard(result: .change(change))
                VoiceChangeCard(result: .choose("6 h ou 18 h ?", [change]))
            }.padding(16) })
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    func test68Film() {
        let places: [PlaceFact] = [PlaceFact(name: "Fac de lettres", latitude: 48.80, longitude: 2.30), PlaceFact(name: "Marché du Canal", latitude: 48.846, longitude: 2.34),
                                   PlaceFact(name: "Supérette du Canal", latitude: 48.822, longitude: 2.40)]
        let day: Date = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_798_000_000))
        func session(_ place: Int, _ from: Double, _ to: Double, _ activity: ActivityType) -> SessionFact {
            return SessionFact(activity: activity, start: day.addingTimeInterval(from * 3600), end: day.addingTimeInterval(to * 3600), placeID: places[place].id)
        }
        let sessions: [SessionFact] = [session(0, 7.5, 11.5, .education), session(1, 11.75, 12.2, .shopping), session(2, 17.4, 22, .work)]
        let film: DayFilm? = DayFilm.make(day: day, sessions: sessions, places: places, now: day.addingTimeInterval(86_400), calendar: Calendar.current)
        XCTAssertNotNil(film)
        let page: [ShotResult] = shoot("68-film", height: 1160, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ScrollView { VStack(spacing: 16) {
                ForEach([7.8, 11.62, 15, 19, 23], id: \.self) { (hour: Double) in
                    if let film = film { DayFilmView(film: film, hour: hour) }
                }
            }.padding(16) })
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    func test67FondsDEcran() {
        let calendar: Calendar = Calendar.current
        let monday: Date = PlanningRules.weekStart(for: calendar.date(from: DateComponents(year: 2026, month: 12, day: 28)) ?? Date(), calendar: calendar)
        func shift(_ day: Int, _ from: Double, _ hours: Double, _ activity: ActivityType) -> ShiftFact {
            let start: Date = (calendar.date(byAdding: .day, value: day, to: monday) ?? monday).addingTimeInterval(from * 3600)
            return ShiftFact(start: start, end: start.addingTimeInterval(hours * 3600), activity: activity)
        }
        let shifts: [ShiftFact] = [shift(0, 18, 3, .work), shift(1, 8, 8, .education), shift(3, 8, 5, .education), shift(3, 18, 3.5, .work), shift(4, 8, 4, .education),
                                   shift(5, 9, 4, .work), shift(5, 14, 4, .work)]
        let relief: WeekRelief = WeekRelief(poster: WeekPoster(shifts: shifts, weekStart: monday, calendar: calendar))
        let all: [ShotResult] = shoot("67-fonds-d-ecran", height: 900, themes: [ShotTheme.dark], navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            AnyView(ScrollView {
                LazyVGrid(columns: [GridItem(.fixed(190)), GridItem(.fixed(190))], spacing: 8) {
                    ForEach(WallpaperScene.allCases) { (scene: WallpaperScene) in
                        WeekWallpaper(relief: relief, scene: scene)
                            .scaleEffect(0.48, anchor: .topLeading)
                            .frame(width: 187, height: 405, alignment: .topLeading)
                    }
                }
            })
        }
        XCTAssertEqual(all.count, 1)
        assertRendered(all)
        let page: [ShotResult] = shoot("67b-fond-choix", height: 900, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in AnyView(WeekWallpaperView(relief: relief)) }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
        XCTAssertEqual(WeekWallpaperView.render(relief, scene: .dusk)?.size, WeekWallpaper.size)
    }

    func test64OnSeVoitQuand() {
        let now: Date = Date()
        let calendar: Calendar = PlanningSupport.calendar
        let today: Date = calendar.startOfDay(for: now)
        func friend(_ name: String, _ hours: [(day: Int, from: Double, to: Double)]) -> MeetFriend {
            let busy: [DateInterval] = hours.map { (one: (day: Int, from: Double, to: Double)) -> DateInterval in
                let day: Date = today.addingTimeInterval(Double(one.day) * 86_400)
                return DateInterval(start: day.addingTimeInterval(one.from * 3600), end: day.addingTimeInterval(one.to * 3600))
            }
            return MeetFriend(name: name, token: MeetCode.make(name: name, busy: busy, now: now, calendar: calendar) { $0 < today.addingTimeInterval(12.5 * 86_400) }.token)
        }
        let lea: [(day: Int, from: Double, to: Double)] = (0..<12).filter { $0 % 7 != 2 }.map { (day: $0, from: Double(9 + $0 % 3), to: Double(17 + $0 % 4)) }
        MeetData(friends: [friend("Léa", lea), friend("Tom", [(day: 1, from: 8, to: 13), (day: 2, from: 18, to: 24), (day: 4, from: 14, to: 22)])]).save()
        defer { MeetData().save() }
        let page: [ShotResult] = shoot("64-on-se-voit-quand", height: 1900, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in AnyView(MeetUpView()) }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    /// Le code dessiné avec ses points arrondis se relit comme un code ordinaire.
    func testCodePlateCanBeScanned() throws {
        let mine: MeetCode = MeetCode(name: "Léa", firstDay: 2550, days: Array(repeating: UInt32(0x0F0F_A5A5), count: MeetCode.horizon))
        let dots: [[Bool]] = PLTCodePlate.read(mine.link)
        XCTAssertGreaterThan(dots.count, 20)
        let size: CGSize = CGSize(width: 600, height: 600)
        let image: UIImage = UIGraphicsImageRenderer(size: size).image { (drawing: UIGraphicsImageRendererContext) in
            UIColor.white.setFill()
            drawing.fill(CGRect(origin: .zero, size: size))
            UIColor.black.setFill()
            drawing.cgContext.addPath(CodeDots(dots: dots, growth: 1).path(in: CGRect(x: 60, y: 60, width: 480, height: 480)).cgPath)
            drawing.cgContext.fillPath(using: .evenOdd)
        }
        let detector: CIDetector = try XCTUnwrap(CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]))
        let found: [CIFeature] = detector.features(in: try XCTUnwrap(CIImage(image: image)))
        let text: String? = found.compactMap { ($0 as? CIQRCodeFeature)?.messageString }.first
        XCTAssertEqual(MeetCode.find(in: text ?? ""), mine)
    }

    func test62WidgetJourJ() {
        let now: Date = Date()
        let days: [WidgetSnapshot.BigDay] = [("Concert", "music.note", 12), ("Permis", "car.fill", 26), ("Vacances", "airplane", 41)].map {
            WidgetSnapshot.BigDay(name: $0.0, symbol: $0.1, date: now.addingTimeInterval(Double($0.2) * 86_400))
        }
        func tile(_ days: [WidgetSnapshot.BigDay], isWide: Bool) -> some View {
            WidgetBigDayFace(days: days, now: now, calendar: PlanningSupport.calendar, isWide: isWide)
                .padding(16)
                .frame(width: isWide ? 338 : 158, height: 158)
                .background(Theme.dark.heroNeutral, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        let page: [ShotResult] = shoot("62-widget-jour-j", height: 420, themes: [ShotTheme.light], navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(VStack(spacing: 22) {
                HStack(spacing: 22) {
                    tile(days, isWide: false)
                    tile([WidgetSnapshot.BigDay(name: "Anniversaire de Zoé", symbol: "gift.fill", date: now)], isWide: false)
                }
                tile(days, isWide: true)
            }.padding(.vertical, 30))
        }
        XCTAssertEqual(page.count, 1)
        assertRendered(page)
    }

    func test107WidgetPaie() {
        let calendar: Calendar = PlanningSupport.calendar
        let today: Date = calendar.startOfDay(for: Date())
        func tile(_ left: Int, dry: Int?) -> some View {
            WidgetPaydayFace(payday: WidgetSnapshot.Payday(dates: [today.addingTimeInterval(Double(left) * 86_400 + 7_200)], dry: dry.map { today.addingTimeInterval(Double($0) * 86_400 + 7_200) }), now: Date(), calendar: calendar)
                .padding(16)
                .frame(width: 158, height: 158)
                .background(Theme.dark.heroWork, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        let page: [ShotResult] = shoot("107-widget-paie", height: 420, themes: [ShotTheme.light], navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(VStack(spacing: 22) {
                HStack(spacing: 22) {
                    tile(18, dry: nil)
                    tile(12, dry: 7)
                }
                HStack(spacing: 22) {
                    tile(1, dry: nil)
                    tile(0, dry: nil)
                }
            }.padding(.vertical, 30))
        }
        XCTAssertEqual(page.count, 1)
        assertRendered(page)
    }

    func test98WidgetAFaire() {
        let now: Date = Date()
        let calendar: Calendar = PlanningSupport.calendar
        let day: Date = calendar.startOfDay(for: now)
        let tasks: [WidgetSnapshot.TodoLine] = [WidgetSnapshot.TodoLine(id: "1", text: "Rendre le livre de philo", day: day.addingTimeInterval(-86_400)), WidgetSnapshot.TodoLine(id: "2", text: "Appeler le garage", day: day, minutes: 14 * 60),
                                            WidgetSnapshot.TodoLine(id: "3", text: "Demander mon planning", cue: "En arrivant au taf"), WidgetSnapshot.TodoLine(id: "4", text: "Payer le loyer", day: day.addingTimeInterval(4 * 86_400)),
                                            WidgetSnapshot.TodoLine(id: "5", text: "Changer l'ampoule de la salle de bain")]
        func tile(_ tasks: [WidgetSnapshot.TodoLine], _ size: WidgetTodoFace.Size) -> some View {
            WidgetTodoFace(tasks: tasks, now: now, calendar: calendar, size: size)
                .padding(16)
                .frame(width: size == .small ? 158 : 338, height: size == .large ? 354 : 158)
                .background(Theme.dark.heroNeutral, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        let page: [ShotResult] = shoot("98-widget-a-faire", height: 800, themes: [ShotTheme.light], navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(VStack(spacing: 22) {
                HStack(spacing: 22) {
                    tile(tasks, .small)
                    tile([], .small)
                }
                tile(tasks, .medium)
                tile(tasks, .large)
            }.padding(.vertical, 30))
        }
        XCTAssertEqual(page.count, 1)
        assertRendered(page)
    }

    func test60Tri() {
        let page: [ShotResult] = shoot("60-tri", height: 844, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ToolSortView(isStudent: true))
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    func test59Duel() {
        let mine: JobOffer = JobOffer(name: "Supérette du Canal", rateCents: 1_251, weeklyMinutes: 780, days: 4, tripMinutes: 15, weeklyCostCents: 0)
        let offer: JobOffer = JobOffer(name: "Cinéma Lumière", rateCents: 1_340, weeklyMinutes: 900, days: 3, tripMinutes: 40, weeklyCostCents: 900)
        let rounds: [JobDuel.Round] = JobDuel.rounds(mine: JobDuel.score(mine, netRatio: 0.79), offer: JobDuel.score(offer, netRatio: 0.79))
        let page: [ShotResult] = shoot("59-duel", height: 320, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ScrollView { PLTCard {
                JobDuelBars(names: (mine: "Supérette du Canal", offer: "Cinéma Lumière"), rounds: rounds, money: { "\($0 / 100) €" })
            }.padding(16) })
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    func test55Arrivees() {
        let page: [ShotResult] = shoot("55-arrivees", height: 300, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ScrollView { VStack(spacing: 24) {
                BLArrivalDots(deltas: [-6, -5, -4, -4, -3, -3, -3, -2, -1, 0, 0, 2, 4, 9], tone: .work)
                BLArrivalDots(deltas: [-12, -2, 0, 5, 45], tone: .study)
            }.padding(16) })
        }
        XCTAssertEqual(BLArrivalDots.reach([-3, 4]), 10)
        XCTAssertEqual(BLArrivalDots.reach([-12, 45]), 30)
        XCTAssertEqual(BLArrivalDots.dots([-4, -4, 50], reach: 10).map { $0.level }, [0, 1, 0])
        XCTAssertEqual(BLArrivalDots.dots([50], reach: 30), [BLArrivalDots.Dot(at: 1, level: 0)])
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    func test46Trajets() {
        let page: [ShotResult] = shoot("46-trajets", height: 300, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ScrollView { VStack(spacing: 24) {
                TripDotsView(minutes: [16, 17, 17, 18, 18, 18, 19, 21, 26], median: 18, estimate: 14)
                TripDotsView(minutes: [22, 25], median: 24, estimate: nil)
            }.padding(16) })
        }
        XCTAssertEqual(TripDotsView.stacked([18, 18, 18, 18, 17]).map { $0.level }, [0, 0, 1, 2])
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    func test45SessionTrace() {
        let page: [ShotResult] = shoot("45-session-creneau", height: 420, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            let traces: [SessionTrace] = [
                SessionTrace(planned: 0.1...0.9, done: 0...1, pauses: [0.45...0.52], startText: "20 min en avance", endText: "20 min de plus"),
                SessionTrace(planned: 0...1, done: 0.08...0.85, pauses: [], startText: "10 min de retard", endText: "30 min avant la fin")
            ]
            return AnyView(ScrollView { VStack(spacing: 24) { ForEach(traces, id: \.startText) { SessionTraceView(trace: $0, tone: .work) } }.padding(16) })
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    func test44Souffle() {
        let page: [ShotResult] = shoot("44-souffle", height: 852, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(BreathView())
        }
        XCTAssertEqual(page.count, 2)
        assertRendered(page)
    }

    func test36Bocal() {
        let sheet: [ShotResult] = shoot("36-bocal", height: 700, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(VStack(spacing: 24) {
                HStack(spacing: 12) {
                    ForEach([0, 500, 12_000, 20_000, 40_000], id: \.self) { (cents: Int) in PLTCoinJar(savedCents: cents, targetCents: 40_000) }
                }
                PLTCoinJar(savedCents: 26_000, targetCents: 40_000).frame(width: 220)
            }.padding())
        }
        XCTAssertEqual(sheet.count, 2)
        assertRendered(sheet)
        var data: ArgentSavingsData = ArgentSavingsData()
        data.goals = [ArgentGoal(name: "Permis", targetCents: 120_000, savedCents: 46_000, monthlyCents: 10_000), ArgentGoal(name: "Vélo", targetCents: 20_000, savedCents: 20_000)]
        let store: JSONFileStore<ArgentSavingsData> = ArgentStore.file("savings")
        let before: ArgentSavingsData = ArgentSavingsData.load()
        store.save(data)
        defer { store.save(before) }
        assertRendered(shoot("36-epargne", height: 900, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ArgentSavingsView())
        })
    }

    /// Le sablier de l'arrivée à la fin, puis retourné.
    func test37Sablier() {
        let now: Date = Date()
        let sheet: [ShotResult] = shoot("37-sablier", height: 700, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(VStack(spacing: 24) {
                HStack(spacing: 10) {
                    ForEach([0.02, 0.35, 0.7, 0.97], id: \.self) { (done: Double) in
                        PLTHourglass(start: now.addingTimeInterval(-done * 10_000), end: now.addingTimeInterval((1 - done) * 10_000), tone: .work, isTurned: false)
                    }
                }
                PLTHourglass(start: now.addingTimeInterval(-3000), end: now.addingTimeInterval(7000), tone: .study, isTurned: true).frame(height: 320)
            }.padding())
        }
        XCTAssertEqual(sheet.count, 2)
        assertRendered(sheet)
    }

    /// Le cadran sous le doigt : une session, un créneau prévu, du temps libre.
    func test34Cadran() {
        let calendar: Calendar = Calendar.current
        let day: Date = calendar.date(from: DateComponents(year: 2026, month: 11, day: 16)) ?? Date()
        func at(_ hour: Double) -> Date { return day.addingTimeInterval(hour * 3600) }
        let sessions: [SessionFact] = [SessionFact(activity: .education, start: at(8), end: at(12), placeName: "Fac de lettres")]
        let slots: [AccueilSlot] = [AccueilSlot(start: at(18), end: at(21.5), activity: .work)]
        let now: Date = at(14.4)
        let results: [ShotResult] = shoot("34-cadran", height: 1560, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(VStack(spacing: 24) {
                ForEach([9.75, 16.25, 19.5], id: \.self) { (hour: Double) in
                    PLTDayDial(segments: AccueilRules.dial(sessions: sessions, slots: slots, now: now, calendar: calendar),
                               nowHour: 14.4, summary: "", touched: hour,
                               read: { (h: Double) -> DialReading in
                                   AccueilRules.reading(hour: h, sessions: sessions, slots: slots, now: now, calendar: calendar,
                                                        name: { (_: AccueilSlot) -> String in "Supérette du Canal" })
                               }) {
                        PLTHeroFigure("4 h")
                    }
                }
            }.padding(.top, 60).padding(.horizontal, 16))
        }
        XCTAssertEqual(results.count, 2)
        assertRendered(results)
    }

    /// Passé huit minutes au taf : la question du Rodage et la carte à confirmer montrent aussi la réponse « non ».
    func test118JustePasse() {
        func addVisit(_ handles: ScreenSnapshotSeedHandles) {
            guard let context = handles.tafPlace.modelContext else { return }
            let calendar: Calendar = Calendar.current
            let yesterday: Date = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: Date())) ?? Date()
            let start: Date = calendar.date(bySettingHour: 18, minute: 13, second: 0, of: yesterday) ?? yesterday
            let known: [WorkSession] = (try? context.fetch(FetchDescriptor<WorkSession>())) ?? []
            if known.contains(where: { $0.startDate == start }) { return }
            context.insert(WorkSession(activity: .work, start: start, end: start.addingTimeInterval(8 * 60), place: handles.tafPlace, source: .gps, isConfirmed: false))
            try? context.save()
        }
        let screen: [ShotResult] = shoot("118-juste-passe", height: 1100, themes: ShotTheme.twoThemes, navigation: true) { (handles: ScreenSnapshotSeedHandles) -> AnyView in
            addVisit(handles)
            return AnyView(BreakInView())
        }
        let cards: [ShotResult] = shoot("118b-juste-passe-carte", height: 1100, themes: ShotTheme.twoThemes, navigation: true) { (handles: ScreenSnapshotSeedHandles) -> AnyView in
            addVisit(handles)
            return AnyView(SessionsView(filter: .toConfirm))
        }
        XCTAssertEqual(screen.count + cards.count, 4)
        assertRendered(screen + cards)
    }

    /// Le ticket de fin de service : un jour ordinaire, un férié, et le même en très grand texte.
    func test35Ticket() {
        let calendar: Calendar = Calendar.current
        func session(_ day: Int, _ from: Double, _ hours: Double, pause: Double = 0) -> SessionFact {
            let start: Date = (calendar.date(from: DateComponents(year: 2026, month: 12, day: day)) ?? Date()).addingTimeInterval(from * 3600)
            let rest: [BreakInterval] = pause > 0 ? [BreakInterval(start: start.addingTimeInterval(3600), end: start.addingTimeInterval(3600 + pause * 60))] : []
            return SessionFact(start: start, end: start.addingTimeInterval(hours * 3600), placeName: "Supérette du Canal", unpaid: rest)
        }
        let usual: SessionFact = session(22, 18, 3, pause: 10)
        let feast: SessionFact = session(25, 13, 5)
        var facts: AppFacts = AppFacts()
        facts.sessions = [session(14, 9, 6), session(15, 9, 3), usual, feast]
        // Chaque jour a sa paie et son total de semaine, comme dans l'app : 2 h 50, puis 5 h de plus.
        let ordinary: ShiftTicket? = ShiftTicket(session: usual, facts: facts, netCents: 2844, week: (done: 170, quota: 780), next: usual.end?.addingTimeInterval(75_600), calendar: calendar)
        let holiday: ShiftTicket? = ShiftTicket(session: feast, facts: facts, netCents: 5019, week: (done: 470, quota: 780), next: feast.end?.addingTimeInterval(75_600), calendar: calendar)
        let tickets: [ShiftTicket] = [ordinary, holiday].compactMap { $0 }
        XCTAssertEqual(tickets.count, 2)
        let results: [ShotResult] = shoot("35-ticket", height: 1500, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(VStack(spacing: 28) {
                ForEach(tickets) { (ticket: ShiftTicket) in ShiftTicketPrinter(ticket: ticket, money: ticket.id == ordinary?.id ? "≈ 28,44 €" : "≈ 50,19 €", isPrinted: true) }
                ForEach(tickets.prefix(1)) { (ticket: ShiftTicket) in
                    ShiftTicketPaper(ticket: ticket, money: "≈ 28,44 €").environment(\.dynamicTypeSize, .accessibility3).padding(.horizontal, 16)
                }
            }.padding(.top, 60))
        }
        XCTAssertEqual(results.count, 2)
        assertRendered(results)
    }

    /// Les trois affiches de la semaine, une semaine chargée, et au milieu du montage.
    func test33Affiches() {
        let calendar: Calendar = Calendar.current
        let monday: Date = PlanningRules.weekStart(for: calendar.date(from: DateComponents(year: 2026, month: 12, day: 28)) ?? Date(), calendar: calendar)
        func shift(_ day: Int, _ from: Double, _ hours: Double, _ activity: ActivityType) -> ShiftFact {
            let start: Date = (calendar.date(byAdding: .day, value: day, to: monday) ?? monday).addingTimeInterval(from * 3600)
            return ShiftFact(start: start, end: start.addingTimeInterval(hours * 3600), activity: activity)
        }
        let usual: [ShiftFact] = [shift(0, 18, 3, .work), shift(1, 8, 4, .education), shift(1, 18, 3, .work), shift(3, 8.5, 3.75, .education), shift(5, 9, 5, .work)]
        let full: [ShiftFact] = (0..<7).flatMap { [shift($0, 8, 4, .education), shift($0, 13.5, 1, .shopping), shift($0, 18, 6.5, .work)] }
        let results: [ShotResult] = shoot("33-affiches", height: 2500, themes: [ShotTheme.dark], navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(VStack(spacing: 12) {
                ForEach(0..<3, id: \.self) { (index: Int) in
                    let poster: WeekPoster = WeekPoster(shifts: index == 1 ? full : usual, weekStart: monday, calendar: calendar)
                    HStack(spacing: 6) {
                        ForEach(WeekPosterStyle.allCases) { (style: WeekPosterStyle) in
                            WeekPosterView(poster: poster, style: style, progress: index == 2 ? 0.45 : 1)
                                .scaleEffect(0.34, anchor: .topLeading)
                                .frame(width: 122, height: 153, alignment: .topLeading)
                        }
                    }
                }
                ForEach(WeekPosterStyle.allCases) { (style: WeekPosterStyle) in
                    WeekPosterView(poster: WeekPoster(shifts: usual, weekStart: monday, calendar: calendar), style: style)
                }
            }.padding(.top, 60))
        }
        XCTAssertEqual(results.count, 1)
        assertRendered(results)
        let sheet: [ShotResult] = shoot("33-partager", height: 844, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            var facts: AppFacts = AppFacts()
            facts.shifts = usual
            return AnyView(PlanningShareSheet(facts: facts, weekStart: monday))
        }
        XCTAssertEqual(sheet.count, 2)
        assertRendered(sheet)
    }

    /// Le widget « Pour toi » : petit, moyen, et sans rien à proposer.
    func test26WidgetPourToi() {
        let picks: [WidgetPick] = [
            WidgetPick(moduleID: "availability_planner", title: "Envoie tes dispos", reason: "6 h prévues sur 13 h", symbol: "calendar.badge.checkmark", toneName: "work"),
            WidgetPick(moduleID: "month_forecast", title: "Ta fin de mois", reason: "Encore 4 créneaux, 20 h", symbol: "chart.line.uptrend.xyaxis", toneName: "work"),
            WidgetPick(moduleID: "exam_mode", title: "Examen lundi", reason: "Dans 4 jours", symbol: "graduationcap.fill", toneName: "study")
        ]
        func tile(_ picks: [WidgetPick], _ size: WidgetPicksFace.Size) -> some View {
            WidgetPicksFace(picks: picks, quiet: "Taf demain 08:00", size: size)
                .padding(16)
                .frame(width: size == .small ? 158 : 338, height: 158)
                .background(Theme.dark.heroNeutral, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        let exam: String = String(repeating: "ffwffwf", count: 5) + "hhhhhhhhhhhhhh" + String(repeating: "ffwfffw", count: 4) + "fee"
        func examTile(_ path: String, _ size: WidgetPicksFace.Size) -> some View {
            WidgetExamFace(name: "Bac général", days: path.compactMap { ExamPathDay(rawValue: String($0)) })
                .padding(16)
                .frame(width: size == .small ? 158 : 338, height: 158)
                .background(Theme.dark.heroStudy, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        let results: [ShotResult] = shoot("26-widget-pour-toi", height: 1120, themes: [ShotTheme.light], navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(VStack(spacing: 22) {
                HStack(spacing: 22) {
                    tile(picks, .small)
                    tile([], .small)
                }
                tile(picks, .medium)
                HStack(spacing: 22) {
                    ForEach([0.42, 1], id: \.self) { (share: Double) in
                        WidgetJarFace(jar: WidgetSnapshot.Jar(name: "Permis", share: share, symbol: "€"))
                            .padding(16)
                            .frame(width: 158, height: 158)
                            .background(Theme.dark.heroWork, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    }
                }
                HStack(spacing: 22) {
                    ForEach([exam, String(exam.suffix(9))], id: \.self) { (path: String) in examTile(path, .small) }
                }
                examTile(exam, .medium)
            }.padding(.vertical, 40))
        }
        XCTAssertEqual(results.count, 1)
        assertRendered(results)
    }

    /// Semaine prochaine vide : elle se remplit en semaine B, seule ou avec les suivantes.
    func test09PlanningSemaineVide() {
        let results: [ShotResult] = shoot("09g-planning-semaine-vide", height: 1700, themes: ShotTheme.twoThemes, navigation: true) { (h: ScreenSnapshotSeedHandles) -> AnyView in
            addAlternatingWeeks(h)
            return AnyView(PlanningView())
        }
        XCTAssertEqual(results.count, 2)
        assertRendered(results)
    }

    /// Un créneau à venir : le réveil et l'heure de départ sont là, sans passer par Outils.
    func test09PlanningCreneauAVenir() {
        let results: [ShotResult] = shoot("09f-planning-creneau-a-venir", height: 900, themes: ShotTheme.twoThemes, navigation: false) { (h: ScreenSnapshotSeedHandles) -> AnyView in
            guard let shift = addPlanningHistory(h) else { return AnyView(EmptyView()) }
            let prep: ShiftPrep = ShiftPrep(wake: shift.start.addingTimeInterval(-5400), departure: shift.start.addingTimeInterval(-1500))
            return AnyView(PlanningShiftSheet(shift: shift, seen: nil, isWaiting: false, clash: nil, moves: [], prep: prep, apply: { _ in },
                                              open: { _ in }, swap: nil, refresh: {}).environment(defaultModules))
        }
        XCTAssertEqual(results.count, 2)
        assertRendered(results)
    }

    func test09PlanningCreneau() {
        let results: [ShotResult] = shoot("09d-planning-creneau", height: 900, themes: ShotTheme.twoThemes, navigation: false) { (h: ScreenSnapshotSeedHandles) -> AnyView in
            guard let shift = addPlanningHistory(h) else { return AnyView(EmptyView()) }
            let seen: DateInterval = DateInterval(start: shift.start.addingTimeInterval(-300), end: shift.end.addingTimeInterval(360))
            return AnyView(PlanningShiftSheet(shift: shift, seen: seen, isWaiting: true, clash: nil, moves: [], apply: { _ in }, open: { _ in },
                                              swap: nil, refresh: {}))
        }
        XCTAssertEqual(results.count, 2)
        assertRendered(results)
    }

    func test10Stats() {
        let results: [ShotResult] = shoot("10-stats", height: 1700, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(StatsView())
        }
        XCTAssertEqual(results.count, 2)
        assertRendered(results)
    }

    func test11Fonctionnalites() {
        let results: [ShotResult] = shoot("11-fonctionnalites", height: 2600, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(FonctionnalitesView())
        }
        XCTAssertEqual(results.count, 2)
        assertRendered(results)
    }

    func test12Reglages() {
        let results: [ShotResult] = shoot("12-reglages", height: 1700, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ReglagesView())
        }
        XCTAssertEqual(results.count, 2)
        assertRendered(results)
    }

    func test13OnboardingWelcome() {
        // Première étape : OnboardingView démarre toujours sur l'accueil (l'étape est un @State privé).
        let results: [ShotResult] = shoot("13-onboarding-bienvenue", height: 844, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(OnboardingView(onDone: {}))
        }
        XCTAssertEqual(results.count, 2)
        assertRendered(results)
    }

    func test14OnboardingModules() {
        // L'étape Modules est rendue seule (sans l'en-tête d'OnboardingView), car on ne peut pas piloter son @State privé.
        let results: [ShotResult] = shoot("14-onboarding-modules", height: 1700, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(
                ScrollView {
                    OnboardingModulesStep(onContinue: {})
                        .padding(.horizontal, Theme.Spacing.m)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            )
        }
        XCTAssertEqual(results.count, 2)
        assertRendered(results)
    }

    /// Chez toi, il n'y a jamais de session : la ligne lit le journal de la zone.
    func test02LieuxDomicile() {
        let now: Date = Date()
        let results: [ShotResult] = shoot("02d-lieux-domicile", height: 1500, themes: ShotTheme.twoThemes, navigation: true) { (h: ScreenSnapshotSeedHandles) -> AnyView in
            h.ongoingSession.endDate = now.addingTimeInterval(-3600)
            // Un seul domicile : les deux thèmes partagent les données.
            let saved: [Place] = (try? h.tafPlace.modelContext?.fetch(FetchDescriptor<Place>())) ?? []
            guard let context = h.tafPlace.modelContext, !saved.contains(where: { (p: Place) -> Bool in return p.type == .domicile }) else { return AnyView(LieuxView()) }
            let home: Place = Place(name: "Domicile", type: .domicile, latitude: 48.8790, longitude: 2.3600)
            context.insert(home)
            context.insert(DetectionEvent(kind: .visitNoted, date: moment(now, daysAgo: 1, 21, 40), placeName: home.name, placeUID: home.uid))
            context.insert(DetectionEvent(kind: .regionExited, date: moment(now, daysAgo: 0, 0, 5), placeName: home.name, placeUID: home.uid))
            return AnyView(LieuxView())
        }
        XCTAssertEqual(results.count, 2)
        assertRendered(results)
        for r in results { XCTAssertFalse(r.looksBlank, "\(r.fileName) : écran vide") }
    }

    /// Sans position dans le simulateur de test : l'adresse. « Tu es chez toi ? » est photographié par PremierLancementUITests.
    func test14OnboardingDomicile() {
        let results: [ShotResult] = shoot("14b-onboarding-domicile", height: 844, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(OnboardingPlacePage(slot: .home, permissions: PermissionRequester(), onDone: {}))
        }
        XCTAssertEqual(results.count, 2)
        assertRendered(results)
        for r in results { XCTAssertFalse(r.looksBlank, "\(r.fileName) : écran vide") }
    }

    func test15Diagnostic() {
        let now: Date = Date()
        let results: [ShotResult] = shoot("15-diagnostic", height: 1900, themes: ShotTheme.twoThemes, navigation: true) { (h: ScreenSnapshotSeedHandles) -> AnyView in
            // Ce qu'écrivaient les anciennes versions : la même chose à chaque ouverture. Une fois pour les deux thèmes.
            let wanted: String = DetectionEventKind.authorizationChanged.rawValue
            let written: Int = (try? h.tafPlace.modelContext?.fetchCount(FetchDescriptor<DetectionEvent>(predicate: #Predicate<DetectionEvent> { $0.kindRaw == wanted }))) ?? 0
            if let context = h.tafPlace.modelContext, written == 0 {
                for minutes in [5, 50, 95, 140] {
                    let date: Date = now.addingTimeInterval(TimeInterval(-60 * minutes))
                    context.insert(DetectionEvent(kind: .authorizationChanged, date: date, detail: DiagnosticRules.alwaysGranted))
                    context.insert(DetectionEvent(kind: .monitoringStarted, date: date, detail: "2 sur 2 lieux surveillés"))
                }
            }
            return AnyView(DiagnosticView())
        }
        XCTAssertEqual(results.count, 2)
        assertRendered(results)
    }

    func test16Emploi() {
        let results: [ShotResult] = shoot("16-emploi", height: 1700, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(EmploiView())
        }
        XCTAssertEqual(results.count, 2)
        assertRendered(results)
    }

    func test17Paie() {
        let results: [ShotResult] = shoot("17-paie", height: 1700, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(PaieView())
        }
        XCTAssertEqual(results.count, 2)
        assertRendered(results)
    }

    /// Un dimanche travaillé dont la convention laisse le taux au choix, et la pause payée proposée.
    func test17PaieAChoisir() {
        let screens: [(String, (ScreenSnapshotSeedHandles) -> AnyView)] = [
            ("17b-paie-a-choisir", { (_: ScreenSnapshotSeedHandles) -> AnyView in AnyView(PaieView()) }),
            ("17c-pause-payee", { (h: ScreenSnapshotSeedHandles) -> AnyView in AnyView(PaiePrimesView(employer: h.employer)) }),
            ("17d-primes-a-venir", { (_: ScreenSnapshotSeedHandles) -> AnyView in AnyView(ArgentPremiumPlannerView()) })
        ]
        for screen in screens {
            let results: [ShotResult] = shoot(screen.0, height: 1700, themes: ShotTheme.twoThemes, navigation: true) { (h: ScreenSnapshotSeedHandles) -> AnyView in
                h.employer.conventionID = "2216"
                ScreenSnapshotTests.addLastSunday(h)
                return screen.1(h)
            }
            XCTAssertEqual(results.count, 2)
            assertRendered(results)
        }
    }

    /// Le dernier dimanche du mois en cours, ou le premier jour du mois s'il n'y en a pas encore eu.
    private static func addLastSunday(_ h: ScreenSnapshotSeedHandles) {
        guard let context = h.tafPlace.modelContext else { return }
        let calendar: Calendar = Calendar.current
        let today: Date = calendar.startOfDay(for: Date())
        let back: Int = calendar.component(.weekday, from: today) - 1
        guard let sunday = calendar.date(byAdding: .day, value: back == 0 ? -7 : -back, to: today),
              let from = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: sunday), let to = calendar.date(bySettingHour: 13, minute: 0, second: 0, of: sunday) else { return }
        let one: WorkSession = WorkSession(activity: .work, start: from, end: to, place: nil, source: .gps)
        context.insert(one)
        one.place = h.tafPlace
        try? context.save()
    }

    /// Deux jobs en même temps : la paie de chacun et le total, la semaine face aux deux contrats.
    func test117DeuxJobs() {
        for name in ["117-deux-jobs-paie", "117b-deux-jobs-stats", "117c-deux-jobs-import"] {
            let results: [ShotResult] = shoot(name, height: 1300, themes: ShotTheme.twoThemes, navigation: true) { (h: ScreenSnapshotSeedHandles) -> AnyView in
                if let context = h.tafPlace.modelContext { ScreenSnapshotTests.addSecondJob(context) }
                if name.hasSuffix("import") { return AnyView(PlanningImportView(message: "Mercredi 10h-14h\nJeudi 9h-13h")) }
                return name.hasSuffix("paie") ? AnyView(PaieView()) : AnyView(StatsView())
            }
            XCTAssertEqual(results.count, 2)
            assertRendered(results)
        }
    }

    /// Une fois pour les deux thèmes.
    private static func addSecondJob(_ context: ModelContext) {
        if ((try? context.fetchCount(FetchDescriptor<Employer>())) ?? 0) > 1 { return }
        let calendar: Calendar = Calendar.current
        let today: Date = calendar.startOfDay(for: Date())
        func day(_ offset: Int, _ hour: Int) -> Date {
            return calendar.date(byAdding: .hour, value: hour, to: calendar.date(byAdding: .day, value: offset, to: today) ?? today) ?? today
        }
        let bakery: Place = Place(name: "Boulangerie", type: .taf, latitude: 48.8800, longitude: 2.3700)
        let employer: Employer = Employer(name: "Boulangerie du Lac")
        let contract: Contract = Contract(kind: .cdi, startDate: day(-60, 0), endDate: nil, weeklyHours: 8, employer: nil)
        contract.hourlyGrossRate = 13.2
        contract.placeUIDs = [bakery.uid]
        context.insert(bakery)
        context.insert(employer)
        context.insert(contract)
        contract.employer = employer
        context.insert(PayRate(contractUID: contract.uid, effectiveDate: day(-60, 0), hourlyGross: 13.2))
        for offset in [-4, 0] {
            let morning: WorkSession = WorkSession(activity: .work, start: day(offset, 0), end: day(offset, 4), place: nil, source: .gps)
            context.insert(morning)
            morning.place = bakery
        }
        context.insert(PlannedShift(start: day(2, 7), end: day(2, 12), activity: .work, placeUID: bakery.uid, employerUID: employer.uid))
        try? context.save()
    }

    /// Au-dessus du contrat, avec la convention choisie : les heures en plus ont leur taux.
    func test18ContratHeuresEnPlus() {
        let results: [ShotResult] = shoot("18b-heures-en-plus", height: 1700, themes: ShotTheme.twoThemes, navigation: true) { (h: ScreenSnapshotSeedHandles) -> AnyView in
            h.contract.weeklyHours = 5
            h.employer.conventionID = "2216"
            return AnyView(ContratHeuresView())
        }
        XCTAssertEqual(results.count, 2)
        assertRendered(results)
    }

    func test18ContratHeures() {
        let results: [ShotResult] = shoot("18-contrat-heures", height: 1700, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ContratHeuresView())
        }
        XCTAssertEqual(results.count, 2)
        assertRendered(results)
    }

    func test19Conges() {
        let results: [ShotResult] = shoot("19-conges", height: 1700, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(CongesView())
        }
        XCTAssertEqual(results.count, 2)
        assertRendered(results)
    }

    func test20Sauvegarde() {
        let results: [ShotResult] = shoot("20-sauvegarde", height: 1700, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(FolderBackupView())
        }
        XCTAssertEqual(results.count, 2)
        assertRendered(results)
    }

    func test21Outils() {
        let results: [ShotResult] = shoot("21-outils", height: 2400, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(OutilsView())
        }
        XCTAssertEqual(results.count, 2)
        assertRendered(results)
    }

    /// La recherche prépare le créneau ou le frais.
    func test28RechercheQuiAgit() {
        for (name, text) in [("28-recherche-creneau", "lundi 14h 18h"), ("28b-recherche-frais", "repas 8,50"), ("28c-recherche-rien", "xylophone")] {
            let results: [ShotResult] = shoot(name, height: 844, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
                return AnyView(OutilsView(query: text))
            }
            XCTAssertEqual(results.count, 2)
            assertRendered(results)
        }
    }

    func test23IconeApp() {
        let results: [ShotResult] = shoot("23-icone-app", height: 844, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(IconeAppView())
        }
        XCTAssertEqual(results.count, 2)
        assertRendered(results)
    }

    /// L'Accueil avec un prénom connu, au lieu du bouton « Ton prénom ? ».
    func test24Bonjour() {
        let name: String = "PLTBonjour.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: name) else { return XCTFail("réglages isolés impossibles") }
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set("Léa", forKey: FirstName.key)
        let results: [ShotResult] = shoot("24-bonjour", height: 1700, themes: ShotTheme.twoThemes, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(AccueilView(onReviewPlaces: {}).defaultAppStorage(defaults))
        }
        XCTAssertEqual(results.count, 2)
        assertRendered(results)
    }

    /// Toutes les pages d'une année inventée, puis une liste en très grand texte. Ses couleurs ne suivent pas le thème.
    func test25Retro() throws {
        let retro: Retro = try XCTUnwrap(RetroSample.year(TestCalendar.utc))
        for (i, page) in retro.pages.enumerated() {
            let results: [ShotResult] = shoot("25-retro-\(page.id)", height: 844, themes: [ShotTheme.light], navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
                return AnyView(RetroView(retro: retro, page: i, isStill: true))
            }
            assertRendered(results)
            for r in results { XCTAssertFalse(r.looksBlank, "\(r.fileName) : écran vide") }
        }
        let image: UIImage = RetroPoster.image(retro.jar)
        XCTAssertEqual(image.size, CGSize(width: 1080, height: 1920))
        let kept: [ShotResult] = shoot("25-retro-image", height: 693, themes: [ShotTheme.light], navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(Image(uiImage: image).resizable().scaledToFit())
        }
        assertRendered(kept)
        for r in kept { XCTAssertFalse(r.looksBlank, "\(r.fileName) : image vide") }
        // L'entrée de l'Accueil, avant et après l'avoir ouvert.
        let entry: [ShotResult] = shoot("25-retro-entree", height: 420, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(VStack(spacing: 24) {
                RetroInviteCard(offer: RetroOffer(retro: retro, isOpened: false), onOpen: {}, onHide: {})
                RetroInviteCard(offer: RetroOffer(retro: retro, isOpened: true), onOpen: {}, onHide: {})
            }.padding())
        }
        assertRendered(entry)
        // Un contrat fini : la valise.
        let job: Retro = try XCTUnwrap(RetroSample.job(TestCalendar.utc))
        for i in [0, 1, 3, job.pages.count - 1] {
            let results: [ShotResult] = shoot("25-retro-valise-\(job.pages[i].id)", height: 844, themes: [ShotTheme.light], navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
                return AnyView(RetroView(retro: job, page: i, isStill: true))
            }
            assertRendered(results)
            for r in results { XCTAssertFalse(r.looksBlank, "\(r.fileName) : écran vide") }
        }
        let suitcase: [ShotResult] = shoot("25-retro-valise-entree", height: 260, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(RetroCover(retro: job, action: {}).padding())
        }
        assertRendered(suitcase)
        for month in 1...12 {
            let own: Retro = try XCTUnwrap(RetroSample.month(month, TestCalendar.utc))
            for (name, page) in [("debut", 0), ("fin", own.pages.count - 1)] {
                let results: [ShotResult] = shoot("25-retro-m\(month < 10 ? "0" : "")\(month)-\(name)", height: 844, themes: [ShotTheme.light], navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
                    return AnyView(RetroView(retro: own, page: page, isStill: true))
                }
                assertRendered(results)
                for r in results { XCTAssertFalse(r.looksBlank, "\(r.fileName) : écran vide") }
            }
        }
        let all: [ShotResult] = shoot("25-retro-galerie", height: 900, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(ScrollView { VStack(spacing: 8) {
                RetroCover(retro: retro, action: {})
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    ForEach(1..<13, id: \.self) { (month: Int) in
                        RetroMonthCard(theme: RetroTheme(rawValue: month) ?? .bocal, title: "", action: {})
                    }
                }
            }.padding(16) })
        }
        assertRendered(all)
        let list: Int = try XCTUnwrap(retro.pages.firstIndex(where: { $0.id == "lieu" }))
        let large: [ShotResult] = shoot("25-retro-grand-texte", height: 844, themes: [ShotTheme.light], navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(RetroView(retro: retro, page: list, isStill: true).environment(\.dynamicTypeSize, .accessibility3))
        }
        assertRendered(large)
        for r in large { XCTAssertFalse(r.looksBlank, "\(r.fileName) : écran vide") }
    }

    /// Le haut de l'Accueil avec des phrases tirées des horaires : un samedi, un dimanche, la plus longue, puis en très grand texte.
    func test29Lexique() throws {
        let calendar: Calendar = TestCalendar.utc
        let facts: AppFacts = RetroSample.facts(calendar)
        func input(_ month: Int, _ day: Int, _ hour: Int) -> MotsInput {
            let now: Date = makeDate(calendar, 2026, month, day, hour, 0)
            var known: AppFacts = facts
            known.sessions = facts.sessions.filter { ($0.end ?? $0.start) <= now }
            return MotsInput(now: now, calendar: calendar, lexique: Lexique.lines(facts: known, now: now, calendar: calendar))
        }
        // Un samedi et un dimanche dont le numéro n'est pas un multiple de 3 : l'habitude ouvre.
        let days: [MotsInput] = [input(10, 24, 10), input(10, 25, 9)]
        for i in days { XCTAssertEqual(AccueilMots.phrase(i), i.lexique.first) }
        var long: MotsInput = days[0]
        long.lexique = [Lexique.filled("Avant 8 h 30, t'es déjà en cours {p} % du temps. La grasse mat attendra.", ["p": "100"])]
        let shots: [ShotResult] = shoot("29-lexique", height: 620, themes: ShotTheme.twoThemes, navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(VStack(alignment: .leading, spacing: 40) {
                AccueilBonjour(input: days[0]) { EmptyView() }
                AccueilBonjour(input: days[1]) { EmptyView() }
                AccueilBonjour(input: long) { EmptyView() }
            }.padding())
        }
        assertRendered(shots)
        let large: [ShotResult] = shoot("29-lexique-grand-texte", height: 844, themes: [ShotTheme.light], navigation: false) { (_: ScreenSnapshotSeedHandles) -> AnyView in
            return AnyView(AccueilBonjour(input: long) { EmptyView() }.padding().environment(\.dynamicTypeSize, .accessibility3))
        }
        assertRendered(large)
    }

    private static let tightScreens: [String] = ["accueil", "planning", "lieux", "stats", "outils", "recherche", "paie", "contrat", "emploi", "sessions", "reglages"]

    private func tightScreen(_ name: String) -> AnyView {
        switch name {
        case "accueil": return AnyView(AccueilView(onReviewPlaces: {}))
        case "planning": return AnyView(PlanningView())
        case "lieux": return AnyView(LieuxView())
        case "stats": return AnyView(StatsView())
        case "outils": return AnyView(OutilsView())
        case "recherche": return AnyView(OutilsView(query: "lundi 14h 18h"))
        case "paie": return AnyView(PaieView())
        case "contrat": return AnyView(ContratHeuresView())
        case "emploi": return AnyView(EmploiView())
        case "sessions": return AnyView(SessionsView())
        default: return AnyView(ReglagesView())
        }
    }

    /// Texte très agrandi dans les réglages d'iOS : rien ne doit se couper ni se chevaucher.
    /// 2 700 points au plus : au-delà de 8 192 pixels de haut, l'image sort vide.
    func test30GrandTexte() {
        for name in ScreenSnapshotTests.tightScreens {
            let results: [ShotResult] = shoot("30-grand-texte-\(name)", height: 2700, themes: [ShotTheme.light], navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
                return AnyView(self.tightScreen(name).environment(\.dynamicTypeSize, .accessibility2))
            }
            XCTAssertEqual(results.count, 1)
            assertRendered(results)
        }
    }

    /// Le plus petit écran possible : iPhone SE, affichage agrandi, 320 points de large.
    func test31PetitEcran() {
        for name in ScreenSnapshotTests.tightScreens {
            let results: [ShotResult] = shoot("31-petit-\(name)", height: 1300, themes: [ShotTheme.light], navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
                return AnyView(self.tightScreen(name).frame(width: 320))
            }
            XCTAssertEqual(results.count, 1)
            assertRendered(results)
        }
    }

    /// Un écran par fonction livrée : chacun doit se construire et montrer quelque chose. Puis le même en très grand texte (`mg-`).
    func test22ChaqueFonction() {
        for group in ModuleScreens.groups {
            for id in group.ids {
                let shown: [ShotTheme] = [ShotTheme.dark]
                let results: [ShotResult] = shoot("m-\(id)", height: 1100, themes: shown, navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
                    return AnyView(ModuleScreenHost(moduleID: id))
                }
                assertRendered(results)
                for r in results { XCTAssertFalse(r.looksBlank, "\(r.fileName) : écran vide") }
                let large: [ShotResult] = shoot("mg-\(id)", height: 2400, themes: [ShotTheme.light], navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
                    return AnyView(ModuleScreenHost(moduleID: id).environment(\.dynamicTypeSize, .accessibility2))
                }
                assertRendered(large)
            }
        }
    }

    /// Les mêmes écrans dans une app juste installée (`mv-`) : rien ne doit rester blanc ni montrer un chiffre inventé.
    /// À part des autres : lancé par « Captures extrêmes ».
    func test23SansDonnees() { XCTAssertGreaterThan(extremes("mv", .empty), 80) }

    /// Et avec un an de taf et des noms interminables (`ml-`).
    func test24NomsInterminables() { XCTAssertGreaterThan(extremes("ml", .heavy), 80) }

    private func extremes(_ prefix: String, _ kind: ScreenSeedKind) -> Int {
        seeding = kind
        var count: Int = 0
        for name in ScreenSnapshotTests.tightScreens {
            let results: [ShotResult] = shoot("\(prefix)-ecran-\(name)", height: 1300, themes: [ShotTheme.dark], navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
                return self.tightScreen(name)
            }
            assertRendered(results)
        }
        for id in ModuleScreens.groups.flatMap({ $0.ids }) {
            let results: [ShotResult] = shoot("\(prefix)-\(id)", height: 1100, themes: [ShotTheme.dark], navigation: true) { (_: ScreenSnapshotSeedHandles) -> AnyView in
                return AnyView(ModuleScreenHost(moduleID: id))
            }
            assertRendered(results)
            for r in results { XCTAssertFalse(r.looksBlank, "\(r.fileName) : écran vide") }
            count += results.count
        }
        return count
    }

    // MARK: Lieux repérés

    private static let stopsKey: String = "plt.discovery.stops.v1"
    private static let pendingKey: String = "plt.discovery.pending.v1"

    private func moment(_ now: Date, daysAgo: Int, _ hour: Int, _ minute: Int) -> Date {
        let calendar: Calendar = Calendar.current
        let day: Date = calendar.date(byAdding: .day, value: -daysAgo, to: now) ?? now
        return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
    }

    private func stop(latitude: Double, longitude: Double, _ visits: [PlaceVisitObservation], name: String?, address: String) -> DiscoveredPlace {
        return DiscoveredPlace(latitude: latitude, longitude: longitude, arrivals: visits.map { (v: PlaceVisitObservation) -> Date in return v.arrival },
                               visits: visits, context: DiscoveredPlaceContext(name: name, address: address, category: nil))
    }

    /// L'onglet Lieux avec des arrêts inventés, écrits là où l'app garde ceux d'iOS.
    private func lieux(_ h: ScreenSnapshotSeedHandles, stops: [DiscoveredPlace], arrival: PendingPlaceVisit? = nil) -> AnyView {
        guard let container = h.tafPlace.modelContext?.container else { return AnyView(EmptyView()) }
        clearStops()
        if let data = try? JSONEncoder().encode(stops) { UserDefaults.standard.set(data, forKey: ScreenSnapshotTests.stopsKey) }
        if let seen = arrival, let data = try? JSONEncoder().encode([seen]) { UserDefaults.standard.set(data, forKey: ScreenSnapshotTests.pendingKey) }
        let notifier: DetectionNotifier = DetectionNotifier(container: container)
        let service: GeofenceService = GeofenceService(container: container, notifier: notifier)
        ScreenSnapshotTests.retained.append(notifier)
        ScreenSnapshotTests.retained.append(service)
        return AnyView(LieuxView().environment(service))
    }

    private func clearStops() {
        UserDefaults.standard.removeObject(forKey: ScreenSnapshotTests.stopsKey)
        UserDefaults.standard.removeObject(forKey: ScreenSnapshotTests.pendingKey)
    }

    // MARK: Vérifications communes

    private func assertRendered(_ results: [ShotResult]) {
        for r in results {
            XCTAssertTrue(r.rendered, "\(r.fileName) : ImageRenderer n'a rendu aucune image")
            XCTAssertFalse(r.looksBlank, "\(r.fileName) : écran vide")
            XCTAssertEqual(r.pixelWidth, r.expectedWidth, "\(r.fileName) : largeur en pixels")
            XCTAssertEqual(r.pixelHeight, r.expectedHeight, "\(r.fileName) : hauteur en pixels")
            XCTAssertLessThan(r.yellowShare, 0.2, "\(r.fileName) : plus de 20 % de pixels jaunes (panneau interdit d'ImageRenderer)")
            XCTAssertTrue(r.fileWritten, "\(r.fileName) : le PNG n'a pas pu être écrit")
        }
    }

    // MARK: Rendu

    /// Rend l'écran dans chaque thème, écrit `<name>-<thème>.png` et un `<name>.report.txt`.
    /// `navigation` : enveloppe dans une NavigationStack (écrans poussés). Si l'image est unie (écran vide),
    /// un second essai sans NavigationStack est tenté et gardé s'il montre quelque chose.
    private var seeding: ScreenSeedKind = .usual

    private func shoot(_ name: String,
                       height: CGFloat,
                       themes: [ShotTheme],
                       navigation: Bool,
                       content: (ScreenSnapshotSeedHandles) -> AnyView) -> [ShotResult] {
        let container: ModelContainer
        let handles: ScreenSnapshotSeedHandles
        do {
            container = try AppModelContainer.make(inMemory: true)
            handles = try ScreenSnapshotSeed.seed(seeding, into: container, now: Date(), calendar: Calendar.current)
        } catch {
            XCTFail("\(name) : base en mémoire ou jeu d'exemple impossible : \(error)")
            return []
        }

        // GeofenceService : se construit sans démarrer (pas de start()), donc sans localisation ni région.
        let notifier: DetectionNotifier = DetectionNotifier(container: container)
        let geofence: GeofenceService = GeofenceService(container: container, notifier: notifier)
        let undo: UndoCenter = UndoCenter()
        let directory: URL = ScreenSnapshotTests.prepareDirectory()

        var results: [ShotResult] = []
        var reportLines: [String] = []
        for theme in themes {
            let suite: String = "PLTScreenshots.\(UUID().uuidString)"
            let defaults: UserDefaults = UserDefaults(suiteName: suite) ?? UserDefaults.standard
            let settings: AppSettings = AppSettings(defaults: defaults)
            settings.themeChoice = theme.choice
            let modules: ModuleStore = ModuleStore(defaults: defaults)
            for def in ModuleRegistry.all where def.isAvailable && !def.isMandatory {
                modules.setEnabled(def.id, true)
            }

            let fileName: String = "\(name)-\(theme.rawValue).png"
            let screen: AnyView = content(handles)
            var image: UIImage? = render(screen: screen, navigation: navigation, height: height, theme: theme,
                                         container: container, settings: settings, modules: modules,
                                         geofence: geofence, undo: undo)
            var yellowShare: Double = 0
            var blank: Bool = true
            if let first = image {
                let a: (uniform: Bool, yellowShare: Double) = ScreenSnapshotTests.analyze(first)
                blank = a.uniform
                yellowShare = a.yellowShare
            }
            var withoutNav: Bool = false
            if blank && navigation {
                let retry: UIImage? = render(screen: content(handles), navigation: false, height: height, theme: theme,
                                             container: container, settings: settings, modules: modules,
                                             geofence: geofence, undo: undo)
                if let retry = retry {
                    let a: (uniform: Bool, yellowShare: Double) = ScreenSnapshotTests.analyze(retry)
                    if !a.uniform && a.yellowShare <= yellowShare {
                        image = retry
                        blank = false
                        yellowShare = a.yellowShare
                        withoutNav = true
                    }
                }
            }

            var written: Bool = false
            var pixelWidth: Int = 0
            var pixelHeight: Int = 0
            if let image = image, let cg = image.cgImage {
                pixelWidth = cg.width
                pixelHeight = cg.height
                if let data = image.pngData() {
                    do {
                        try data.write(to: directory.appendingPathComponent(fileName), options: .atomic)
                        written = true
                    } catch {
                        written = false
                    }
                }
            }
            let result: ShotResult = ShotResult(fileName: fileName,
                                                rendered: image != nil,
                                                pixelWidth: pixelWidth,
                                                pixelHeight: pixelHeight,
                                                expectedWidth: Int(ScreenSnapshotTests.width * ScreenSnapshotTests.scale),
                                                expectedHeight: Int(height * ScreenSnapshotTests.scale),
                                                fileWritten: written,
                                                looksBlank: blank,
                                                yellowShare: yellowShare,
                                                usedWithoutNavigationStack: withoutNav)
            results.append(result)
            reportLines.append("\(fileName) : \(pixelWidth)x\(pixelHeight) px, image unie (vide) : \(blank ? "oui" : "non"), part de jaune interdit : \(Int(yellowShare * 100)) %, "
                               + "rendu sans NavigationStack : \(withoutNav ? "oui" : "non")")
            defaults.removePersistentDomain(forName: suite)
        }

        let report: String = reportLines.joined(separator: "\n") + "\n"
        try? report.write(to: directory.appendingPathComponent("\(name).report.txt"), atomically: true, encoding: .utf8)
        // Les conteneurs restent vivants jusqu'à la fin du processus : un contexte dont le conteneur a disparu peut planter dans son observateur de sauvegarde.
        ScreenSnapshotTests.retainedContainers.append(container)
        ScreenSnapshotTests.retained.append(geofence)
        ScreenSnapshotTests.retained.append(notifier)
        return results
    }

    /// Rendu par la vraie hiérarchie UIKit : UIHostingController dans une UIWindow, puis drawHierarchy.
    /// (ImageRenderer ne sait pas dessiner ScrollView, NavigationStack, List, Map : il montre un panneau jaune "interdit".)
    private static var isCold: Bool = true

    private func render(screen: AnyView,
                        navigation: Bool,
                        height: CGFloat,
                        theme: ShotTheme,
                        container: ModelContainer,
                        settings: AppSettings,
                        modules: ModuleStore,
                        geofence: GeofenceService,
                        undo: UndoCenter) -> UIImage? {
        let inner: AnyView = navigation ? AnyView(NavigationStack { screen }) : screen
        let root: AnyView = AnyView(
            ShotBackdrop(content: inner)
                .pltTheme()
                .environment(settings)
                .environment(modules)
                .environment(geofence)
                .environment(undo)
                .modelContainer(container)
                .environment(\.colorScheme, theme.scheme)
        )
        let style: UIUserInterfaceStyle = theme.scheme == .dark ? .dark : .light
        let frame: CGRect = CGRect(x: 0, y: 0, width: ScreenSnapshotTests.width, height: height)
        let host: UIHostingController<AnyView> = UIHostingController(rootView: root)
        host.overrideUserInterfaceStyle = style
        let scenes: [UIWindowScene] = UIApplication.shared.connectedScenes.compactMap { (s: UIScene) -> UIWindowScene? in s as? UIWindowScene }
        let window: UIWindow
        if let scene = scenes.first {
            window = UIWindow(windowScene: scene)
        } else {
            window = UIWindow(frame: frame)
        }
        window.frame = frame
        window.overrideUserInterfaceStyle = style
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.frame = frame
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        // Le premier écran sort d'une app froide : ses cartes arrivent encore quand les suivants sont déjà posés.
        RunLoop.main.run(until: Date().addingTimeInterval(ScreenSnapshotTests.isCold ? 3 : 0.6))
        ScreenSnapshotTests.isCold = false
        // Les couvertures des récaps se calculent à côté : on attend qu'elles soient posées.
        let limit: Date = Date().addingTimeInterval(20)
        while RetroCovers.shared.isBusy && Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.4)) }
        host.view.frame = frame
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))

        let format: UIGraphicsImageRendererFormat = UIGraphicsImageRendererFormat()
        format.scale = ScreenSnapshotTests.scale
        format.opaque = true
        // PNG en 8 bits : bien plus rapide à écrire et bien plus léger que les 16 bits par défaut.
        format.preferredRange = .standard
        let renderer: UIGraphicsImageRenderer = UIGraphicsImageRenderer(size: frame.size, format: format)
        let image: UIImage = renderer.image { (_: UIGraphicsImageRendererContext) in
            host.view.drawHierarchy(in: CGRect(origin: CGPoint.zero, size: frame.size), afterScreenUpdates: true)
        }
        window.isHidden = true
        window.rootViewController = nil
        return image
    }

    // MARK: Fichiers

    /// Dossier de sortie : PLT_SCREENSHOT_DIR si présent, sinon `<dépôt>/build/screens` déduit de #filePath
    /// (le simulateur partage le disque de l'hôte, et les variables d'environnement de xcodebuild ne sont pas transmises aux tests).
    static func prepareDirectory() -> URL {
        let fm: FileManager = FileManager.default
        var candidates: [URL] = []
        if let env = ProcessInfo.processInfo.environment["PLT_SCREENSHOT_DIR"], !env.isEmpty {
            candidates.append(URL(fileURLWithPath: env, isDirectory: true))
        }
        let repoRoot: URL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        candidates.append(repoRoot.appendingPathComponent("build", isDirectory: true).appendingPathComponent("screens", isDirectory: true))
        candidates.append(URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true).appendingPathComponent("screens", isDirectory: true))
        for url in candidates {
            do {
                try fm.createDirectory(at: url, withIntermediateDirectories: true)
                return url
            } catch {
                continue
            }
        }
        return URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
    }

    /// Analyse d'une image réduite : unie (une seule couleur) et part de pixels jaune "interdit" (#FFCC00 environ).
    private static func analyze(_ image: UIImage) -> (uniform: Bool, yellowShare: Double) {
        guard let cg = image.cgImage else { return (true, 0) }
        let w: Int = 78
        let h: Int = max(8, Int(Double(w) * Double(cg.height) / Double(max(cg.width, 1))))
        var buffer: [UInt8] = [UInt8](repeating: 0, count: w * h * 4)
        let space: CGColorSpace = CGColorSpaceCreateDeviceRGB()
        let drawn: Bool = buffer.withUnsafeMutableBytes { (ptr: UnsafeMutableRawBufferPointer) -> Bool in
            guard let ctx = CGContext(data: ptr.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .low
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        if !drawn { return (false, 0) }
        let r0: Int = Int(buffer[0])
        let g0: Int = Int(buffer[1])
        let b0: Int = Int(buffer[2])
        var uniform: Bool = true
        var yellow: Int = 0
        var i: Int = 0
        while i < buffer.count {
            let r: Int = Int(buffer[i])
            let g: Int = Int(buffer[i + 1])
            let b: Int = Int(buffer[i + 2])
            if abs(r - r0) > 1 || abs(g - g0) > 1 || abs(b - b0) > 1 { uniform = false }
            if r > 235 && g > 180 && g < 225 && b < 40 { yellow += 1 }
            i += 4
        }
        return (uniform, Double(yellow) / Double(w * h))
    }
}

/// Des pourboires posés sur les vrais services du jeu de données, avant d'ouvrir l'écran.
private struct TipsSeed<Content: View>: View {
    private let content: () -> Content

    init(facts: AppFacts, @ViewBuilder content: @escaping () -> Content) {
        self.content = content
        let done: [SessionFact] = facts.sessions.filter { $0.activity == .work && $0.end != nil }
        let calendar: Calendar = Calendar.current
        let tips: [Tip] = done.enumerated().map { (index: Int, session: SessionFact) -> Tip in
            let weekend: Bool = calendar.component(.weekday, from: session.start) == 7
            return Tip(date: session.end ?? session.start, cents: (weekend ? 2100 : 650) + index % 4 * 120, sessionID: session.id)
        }
        TipsData(tips: tips).save()
    }

    var body: some View { content() }
}
