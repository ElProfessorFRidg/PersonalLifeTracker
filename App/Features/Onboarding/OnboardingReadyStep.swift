import SwiftUI

/// Étape 7 : récap, avertissement si la localisation n'est pas "Toujours", bouton final.
struct OnboardingReadyStep: View {
    @Environment(ModuleStore.self) private var modules
    let permissions: PermissionRequester
    let place: OnboardingPlaceSummary?
    let goTo: (OnboardingStep) -> Void
    let onDone: () -> Void

    private var warnings: [OnboardingWarning] {
        return OnboardingFlow.warnings(location: permissions.location, notifications: permissions.notifications)
    }

    private var isPartial: Bool {
        return OnboardingFlow.isDetectionLimited(location: permissions.location)
    }

    private var modulesText: String {
        let n: Int = OnboardingFlow.offeredEnabledCount(enabled: modules.enabledIDs)
        return "\(n) sur \(OnboardingFlow.offeredModuleIDs.count)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            OnboardingHero(symbol: isPartial ? "exclamationmark" : "checkmark", kind: isPartial ? .warning : .ok)
            OnboardingTitle(title: isPartial ? "C'est prêt, presque" : "C'est prêt")

            PLTListGroup {
                PLTRow(symbol: "square.grid.2x2.fill", title: "Fonctions", value: modulesText,
                       showsChevron: true, action: { goTo(.modules) })
                PLTRow(symbol: "location.fill", tone: locationTone, title: "Localisation", value: locationValue,
                       showsChevron: true, action: { goTo(.location) })
                PLTRow(symbol: "bell.fill", tone: notificationsTone, title: "Notifications", value: notificationsValue,
                       showsChevron: true, action: { goTo(.notifications) })
                placeRow
            }

            ForEach(warnings, id: \.self) { warning in
                warningBanner(warning)
            }

            Button("Aller à l'accueil", action: onDone)
                .buttonStyle(.pltPrimary)
        }
    }

    @ViewBuilder
    private var placeRow: some View {
        if let place = place {
            PLTRow(symbol: place.typeTitle == PlaceType.cours.title ? "graduationcap.fill" : "briefcase.fill",
                   tone: place.typeTitle == PlaceType.cours.title ? .study : .work,
                   title: place.name,
                   subtitle: "\(place.typeTitle), zone de \(Int(place.radius)) m",
                   showsChevron: true,
                   showsSeparator: false,
                   action: { goTo(.firstPlace) })
        } else {
            PLTRow(symbol: "mappin.and.ellipse", tone: .neutral,
                   title: "Premier lieu", value: "Aucun",
                   showsChevron: true, showsSeparator: false,
                   action: { goTo(.firstPlace) })
        }
    }

    private var locationValue: String {
        switch permissions.location {
        case .always: return "Toujours"
        case .whenInUse: return "App ouverte"
        case .notDetermined: return "Pas demandée"
        case .denied, .restricted: return "Refusée"
        }
    }

    private var locationTone: PLTTone {
        return permissions.location == .always ? .accent : .danger
    }

    private var notificationsValue: String {
        switch permissions.notifications {
        case .authorized: return "Autorisées"
        case .denied: return "Refusées"
        case .notDetermined: return "Pas demandées"
        }
    }

    private var notificationsTone: PLTTone {
        return permissions.notifications == .authorized ? .accent : .neutral
    }

    @ViewBuilder
    private func warningBanner(_ warning: OnboardingWarning) -> some View {
        switch warning {
        case .locationNotAlways:
            PLTBanner(kind: .warning,
                      title: "Je te vois seulement quand l'app est ouverte",
                      message: "Sans « Toujours », je rate tes arrivées.",
                      actionTitle: "Ouvrir les réglages iOS",
                      action: { permissions.openSystemSettings() })
        case .locationDenied:
            PLTBanner(kind: .error,
                      title: "La localisation est refusée",
                      message: "Lance tes sessions à la main.",
                      actionTitle: "Ouvrir les réglages iOS",
                      action: { permissions.openSystemSettings() })
        case .notificationsDenied:
            // La ligne Notifications le dit déjà.
            EmptyView()
        }
    }
}
