import Foundation
import SwiftData

/// Zone de vacances trouvée toute seule avec l'adresse de l'école, tant que la zone n'a pas été choisie à la main.
@MainActor
enum SchoolZoneSync {
    static let chosenKey: String = "plt.school.zone_chosen"

    /// Choix fait dans l'écran, « Aucune » compris : on n'y touche plus.
    static func choose(_ zone: SchoolZone?, store: SchoolCalendarStore = SchoolCalendarStore()) {
        store.zone = zone
        store.defaults.set(true, forKey: chosenKey)
    }

    static func run(context: ModelContext, store: SchoolCalendarStore = SchoolCalendarStore()) {
        guard store.zone == nil, !store.defaults.bool(forKey: chosenKey) else { return }
        let places: [Place] = (try? context.fetch(FetchDescriptor<Place>())) ?? []
        guard let zone = SchoolZoneRules.zone(schools: places.filter { $0.type == .cours }.map { $0.address },
                                              homes: places.filter { $0.type == .domicile }.map { $0.address }) else { return }
        store.zone = zone
    }
}
