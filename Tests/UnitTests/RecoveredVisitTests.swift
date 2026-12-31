import XCTest
import CoreLocation
import SwiftData
@testable import PersonalLifeTracker

/// Par le vrai service : iOS n'a vu que la sortie, la journée est proposée.
@MainActor
final class RecoveredVisitTests: XCTestCase {
    private func sessions(_ context: ModelContext) throws -> [WorkSession] {
        return try context.fetch(FetchDescriptor<WorkSession>())
    }

    private func region(_ place: Place) -> CLCircularRegion {
        return CLCircularRegion(center: CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude), radius: place.radius,
                                identifier: place.uid.uuidString)
    }

    /// Le service répond sur l'acteur principal, un tour plus tard.
    private func settle(until isDone: () throws -> Bool) async throws {
        for _ in 0..<40 {
            if try isDone() { return }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
    }

    func testAnExitAloneProposesThePlannedShift() async throws {
        let saved: Data? = UserDefaults.standard.data(forKey: "plt.detection.openGuess")
        let guessed: [String]? = UserDefaults.standard.stringArray(forKey: "plt.detection.guessed")
        defer {
            UserDefaults.standard.set(saved, forKey: "plt.detection.openGuess")
            UserDefaults.standard.set(guessed, forKey: "plt.detection.guessed")
        }
        let container = try AppModelContainer.make(inMemory: true)
        let context: ModelContext = container.mainContext
        let shop = Place(name: "Magasin", type: .taf, latitude: 48.85, longitude: 2.35, radius: 120)
        let home = Place(name: "Maison", type: .domicile, latitude: 48.9, longitude: 2.35, radius: 120)
        context.insert(shop)
        context.insert(home)
        let start: Date = Date().addingTimeInterval(-4 * 3600)
        context.insert(PlannedShift(start: start, end: Date().addingTimeInterval(-300), activity: .work, placeUID: shop.uid))
        try context.save()
        let service = GeofenceService(container: container, notifier: DetectionNotifier(container: container))

        // Sortir de chez soi sans entrée vue ne propose rien.
        service.locationManager(CLLocationManager(), didExitRegion: region(home))
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertTrue(try sessions(context).isEmpty)

        service.locationManager(CLLocationManager(), didExitRegion: region(shop))
        try await settle { try !self.sessions(context).isEmpty }
        let session: WorkSession = try XCTUnwrap(sessions(context).first)
        XCTAssertEqual(session.startDate.timeIntervalSince(start), 0, accuracy: 1)
        XCTAssertNotNil(session.endDate)
        XCTAssertFalse(session.isConfirmed)
        XCTAssertEqual(session.source, .gps)

        // iOS livre deux fois la même sortie : une seule journée.
        service.locationManager(CLLocationManager(), didExitRegion: region(shop))
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(try sessions(context).count, 1)
    }
}
