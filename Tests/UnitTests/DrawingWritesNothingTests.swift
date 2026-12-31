import XCTest
import SwiftData
@testable import PersonalLifeTracker

/// Compte les écritures.
private final class CountingDefaults: UserDefaults {
    var writes: Int = 0

    override func set(_ value: Any?, forKey defaultName: String) {
        writes += 1
        super.set(value, forKey: defaultName)
    }

    override func removeObject(forKey defaultName: String) {
        writes += 1
        super.removeObject(forKey: defaultName)
    }
}

/// Un écran qui écrit un réglage pendant son dessin se redessine sans fin : l'app se fige, puis reste noire à l'ouverture suivante.
final class DrawingWritesNothingTests: XCTestCase {
    private let suite: String = "PLTTests.\(UUID().uuidString)"

    override func tearDown() {
        UserDefaults.standard.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    func testReadingModulesWritesNothing() throws {
        let defaults: CountingDefaults = try XCTUnwrap(CountingDefaults(suiteName: suite))
        _ = ModuleStore(defaults: defaults)
        XCTAssertEqual(defaults.writes, 0)

        // Réglages d'une ancienne version : la mise à jour s'écrit une fois, plus jamais ensuite.
        defaults.set(Array(ModuleRegistry.mandatoryIDs), forKey: ModuleStore.defaultsKey)
        let store: ModuleStore = ModuleStore(defaults: defaults)
        XCTAssertNotNil(defaults.stringArray(forKey: ModuleStore.seenKey))
        defaults.writes = 0
        _ = ModuleStore(defaults: defaults)
        for module in ModuleRegistry.all {
            XCTAssertEqual(ModuleStore.isActive(module.id, in: defaults), store.isActive(module.id), module.id)
        }
        XCTAssertEqual(defaults.writes, 0)

        // Un choix, lui, est gardé.
        store.setEnabled("notes", !store.isEnabled("notes"))
        XCTAssertGreaterThan(defaults.writes, 0)
        XCTAssertEqual(ModuleStore(defaults: defaults).enabledIDs, store.enabledIDs)
    }

    /// Accueil et Lieux lisent les suggestions à chaque dessin.
    @MainActor
    func testReadingPlacesWritesNothing() throws {
        let defaults: CountingDefaults = try XCTUnwrap(CountingDefaults(suiteName: suite))
        defaults.set(ModuleRegistry.all.map { $0.id }, forKey: ModuleStore.defaultsKey)
        _ = ModuleStore(defaults: defaults)
        let container: ModelContainer = try AppModelContainer.make(inMemory: true)
        try DemoStage.fill(container.mainContext, now: Date(), calendar: Calendar.current)
        let service: PlaceDiscovery = PlaceDiscovery(container: container, defaults: defaults)
        let places: [Place] = try container.mainContext.fetch(FetchDescriptor<Place>())
        XCTAssertFalse(places.isEmpty)
        defaults.writes = 0
        _ = service.reading(places: places)
        _ = service.suggestions(excluding: places)
        _ = service.unplannedProblems()
        XCTAssertEqual(defaults.writes, 0)
    }

    /// Les messages « À savoir » de tous les modules, sur des données complètes.
    @MainActor
    func testEveryNudgeWritesNothing() throws {
        let container: ModelContainer = try AppModelContainer.make(inMemory: true)
        try DemoStage.fill(container.mainContext, now: Date(), calendar: Calendar.current)
        let facts: AppFacts = try FactsBuilder.load(context: container.mainContext, base: .exact)
        XCTAssertFalse(facts.sessions.isEmpty)
        // L'app hôte peut écrire en arrière-plan : seul ce fil compte.
        var writes: Int = 0
        let token: NSObjectProtocol = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: nil) { _ in
            if Thread.isMainThread { writes += 1 }
        }
        defer { NotificationCenter.default.removeObserver(token) }
        _ = ModuleScreens.nudges(facts: facts, active: Set(ModuleRegistry.all.map { $0.id }), now: Date(), calendar: Calendar.current)
        XCTAssertEqual(writes, 0)
        // Témoin : une vraie écriture est bien comptée.
        UserDefaults.standard.set(true, forKey: suite)
        UserDefaults.standard.removeObject(forKey: suite)
        XCTAssertGreaterThan(writes, 0)
    }
}
