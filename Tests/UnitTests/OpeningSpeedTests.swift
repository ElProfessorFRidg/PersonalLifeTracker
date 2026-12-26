import SwiftData
import SwiftUI
import UIKit
import XCTest
@testable import PersonalLifeTracker

/// Deux ans d'heures dans la base, chaque écran ouvert deux fois et chronométré. Le classement part avec les captures (`vitesse.txt`).
@MainActor
final class OpeningSpeedTests: XCTestCase {
    /// Large : la CI est lente et partagée. Un écran au-delà bloque vraiment le téléphone.
    private static let limit: Double = 4000
    private static var retained: [AnyObject] = []

    func testEveryScreenOpensQuicklyWithTwoYearsOfHours() throws {
        let calendar: Calendar = Calendar.current
        let now: Date = Date()
        let container: ModelContainer = try AppModelContainer.make(inMemory: true)
        let handles: ScreenSnapshotSeedHandles = try ScreenSnapshotSeed.seed(into: container, now: now, calendar: calendar)
        try addYears(container.mainContext, handles: handles, now: now, calendar: calendar)
        let geofence: GeofenceService = GeofenceService(container: container, notifier: DetectionNotifier(container: container))
        let suite: String = "PLTSpeed.\(UUID().uuidString)"
        let defaults: UserDefaults = UserDefaults(suiteName: suite) ?? UserDefaults.standard
        let modules: ModuleStore = ModuleStore(defaults: defaults)
        for def in ModuleRegistry.all where def.isAvailable && !def.isMandatory { modules.setEnabled(def.id, true) }
        let settings: AppSettings = AppSettings(defaults: defaults)
        OpeningSpeedTests.retained = [container, geofence]

        func open(_ screen: AnyView) -> Double {
            let root: AnyView = AnyView(NavigationStack { screen }.pltTheme().sharesFacts().environment(settings).environment(modules).environment(geofence)
                .environment(UndoCenter()).modelContainer(container))
            let start: Double = CACurrentMediaTime()
            let host: UIHostingController<AnyView> = UIHostingController(rootView: root)
            let scene: UIWindowScene? = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
            let window: UIWindow = scene.map { UIWindow(windowScene: $0) } ?? UIWindow()
            window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
            window.rootViewController = host
            window.makeKeyAndVisible()
            host.view.layoutIfNeeded()
            // Les données arrivent au tour suivant : il compte aussi.
            RunLoop.main.run(until: Date())
            host.view.layoutIfNeeded()
            CATransaction.flush()
            let spent: Double = (CACurrentMediaTime() - start) * 1000
            window.isHidden = true
            window.rootViewController = nil
            return spent
        }

        var screens: [(name: String, make: () -> AnyView)] = [
            ("onglet accueil", { AnyView(AccueilView(onReviewPlaces: {})) }), ("onglet planning", { AnyView(PlanningView()) }),
            ("planning du mois", { AnyView(PlanningView(startsOnMonth: true)) }), ("onglet outils", { AnyView(OutilsView()) }),
            ("stats", { AnyView(StatsView()) }), ("paie", { AnyView(PaieView()) }), ("emploi", { AnyView(EmploiView()) }),
            ("sessions", { AnyView(SessionsView()) }), ("réglages", { AnyView(ReglagesView()) })
        ]
        for id in ModuleScreens.groups.flatMap({ $0.ids }) { screens.append(("fonction " + id, { AnyView(ModuleScreenHost(moduleID: id)) })) }
        // Le tout premier écran paie le démarrage de SwiftUI : il ne compte pas.
        _ = open(AnyView(ReglagesView()))
        var times: [(name: String, first: Double, again: Double)] = []
        // Ces écrans-là coûtaient cher à la toute première ouverture : elle se profile à part.
        let watched: Set<String> = ["onglet accueil", "onglet planning", "fonction recaps", "fonction last_minute_offer"]
        var profile: String = ""
        for screen in screens {
            let watcher: MainThreadSampler? = watched.contains(screen.name) ? MainThreadSampler() : nil
            watcher?.start()
            let first: Double = open(screen.make())
            watcher?.stop()
            if let watcher = watcher { profile += watcher.report("première fois, " + screen.name) }
            let again: Double = open(screen.make())
            times.append((name: screen.name, first: first, again: again))
        }
        times.sort { $0.again > $1.again }
        var lines: [String] = []
        for line in times { lines.append("\(Int(line.again)) ms, première fois \(Int(line.first)) ms : \(line.name)") }
        let report: String = lines.joined(separator: "\n") + "\n"
        try report.write(to: ScreenSnapshotTests.prepareDirectory().appendingPathComponent("vitesse.txt"), atomically: true, encoding: .utf8)
        // Où part le temps des plus lents : `profil.txt`, à côté.
        for line in times.prefix(8) {
            guard let screen = screens.first(where: { $0.name == line.name }) else { continue }
            let sampler: MainThreadSampler = MainThreadSampler()
            sampler.start()
            for _ in 0..<2 { _ = open(screen.make()) }
            sampler.stop()
            profile += sampler.report(screen.name)
        }
        try profile.write(to: ScreenSnapshotTests.prepareDirectory().appendingPathComponent("profil.txt"), atomically: true, encoding: .utf8)
        defaults.removePersistentDomain(forName: suite)
        for line in times { XCTAssertLessThan(line.again, OpeningSpeedTests.limit, "\(line.name) trop lent à ouvrir") }
    }

    /// Cinq créneaux et cinq sessions de taf par semaine, trois cours, sur deux ans.
    private func addYears(_ context: ModelContext, handles: ScreenSnapshotSeedHandles, now: Date, calendar: Calendar) throws {
        let today: Date = calendar.startOfDay(for: now)
        for offset in 8..<730 {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
            let weekday: Int = calendar.component(.weekday, from: day)
            if weekday > 1 && weekday < 5 {
                let start: Date = day.addingTimeInterval(8 * 3600 + Double(offset % 7) * 60)
                let lesson: WorkSession = WorkSession(activity: .education, start: start, end: start.addingTimeInterval(4 * 3600), place: nil, source: .gps, isConfirmed: true)
                context.insert(lesson)
                lesson.place = handles.coursPlace
            }
            if weekday == 1 || weekday == 4 { continue }
            let start: Date = day.addingTimeInterval(18 * 3600)
            let end: Date = start.addingTimeInterval(3 * 3600)
            context.insert(PlannedShift(start: start, end: end, activity: .work, placeUID: handles.tafPlace.uid, employerUID: handles.employer.uid))
            let work: WorkSession = WorkSession(activity: .work, start: start.addingTimeInterval(Double(offset % 11 - 5) * 60),
                                                end: end.addingTimeInterval(Double(offset % 13 - 4) * 60), place: nil, source: .gps, isConfirmed: true)
            context.insert(work)
            work.place = handles.tafPlace
        }
        if let start = calendar.date(byAdding: .day, value: -735, to: today) { handles.contract.startDate = start }
        try context.save()
    }
}
