import Foundation
import SwiftData

// Assistant de configuration : lit l'état réel de l'app (SetupFactsBuilder) et retient le « Plus tard » (SetupDismissal). Aucune demande d'autorisation ici : elles passent par les écrans qui expliquent.

/// Transforme l'état réel en SetupFacts. Aucune écriture.
enum SetupFactsBuilder {
    @MainActor
    static func facts(capabilities: CapabilityService,
                      modules: ModuleStore,
                      places: [Place],
                      employers: [Employer],
                      contracts: [Contract],
                      payRates: [PayRate],
                      shifts: [PlannedShift],
                      sessionCount: Int) -> SetupFacts {
        let location: SetupLocationLevel
        switch capabilities.location {
        case .always: location = .always
        case .whenInUse: location = .whenInUse
        case .denied, .restricted: location = .denied
        case .notDetermined: location = .notDetermined
        }
        let notifications: SetupNotificationLevel
        switch capabilities.notifications {
        case .allowed, .provisional: notifications = .allowed
        case .denied: notifications = .denied
        case .notDetermined: notifications = .notDetermined
        }
        let hasTaf: Bool = places.contains { (p: Place) -> Bool in
            return OnboardingPlaceSlot.work.matches(type: p.type, alsoWorksHere: p.alsoWorksHere)
        }
        let hasHours: Bool = contracts.contains { (c: Contract) -> Bool in return c.weeklyHours > 0 }
        return SetupFacts(location: location,
                          notifications: notifications,
                          placeCount: places.count,
                          hasTafPlace: hasTaf,
                          employmentActive: modules.isActive("employment"),
                          payActive: modules.isActive("pay"),
                          contractHoursActive: modules.isActive("contract_hours"),
                          planningOCRActive: modules.isActive("planning_ocr"),
                          hasEmployer: !employers.isEmpty,
                          hasContract: !contracts.isEmpty,
                          hasContractWeeklyHours: hasHours,
                          hasPayRate: !payRates.isEmpty,
                          hasPlannedShift: !shifts.isEmpty,
                          hasSession: sessionCount > 0,
                          canAskAlways: !UserDefaults.standard.bool(forKey: OnboardingFlow.alwaysAskedKey),
                          isPreciseLocation: capabilities.hasPreciseLocation ?? true)
    }
}

/// « Plus tard » de la carte de l'Accueil, gardé dans UserDefaults avec les permissions déjà bloquées à ce moment-là.
struct SetupDismissal {
    static let dismissedKey: String = "plt.setup.dismissed"
    static let blockedKey: String = "plt.setup.dismissedBlocked"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = UserDefaults.standard) {
        self.defaults = defaults
    }

    var isDismissed: Bool {
        return defaults.bool(forKey: SetupDismissal.dismissedKey)
    }

    var blockedIDs: Set<String> {
        let list: [String] = (defaults.array(forKey: SetupDismissal.blockedKey) as? [String]) ?? []
        return Set(list)
    }

    func dismiss(blockedIDs: Set<String>) {
        defaults.set(true, forKey: SetupDismissal.dismissedKey)
        defaults.set(blockedIDs.sorted(), forKey: SetupDismissal.blockedKey)
    }

    func reset() {
        defaults.set(false, forKey: SetupDismissal.dismissedKey)
        defaults.set([String](), forKey: SetupDismissal.blockedKey)
    }
}

enum SetupAutomation {
    /// Montré en grisé tant qu'aucun employeur n'a de nom.
    static let draftEmployerName: String = "Mon employeur"
}
