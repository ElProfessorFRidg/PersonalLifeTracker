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

    private var modulesText: String {
        let n: Int = OnboardingFlow.offeredEnabledCount(enabled: modules.enabledIDs)
        return "\(n) sur \(OnboardingFlow.offeredModuleIDs.count)"
    }

    var body: some View {
        let isPartial: Bool = OnboardingFlow.isDetectionLimited(location: permissions.location)
        OnboardingPage(symbol: isPartial ? "exclamationmark" : "checkmark", kind: isPartial ? .warning : .ok,
                       title: isPartial ? "C'est prêt, presque" : "C'est prêt", actionTitle: "Aller à l'accueil", action: onDone) {
            PLTListGroup {
                PLTRow(symbol: "square.grid.2x2.fill", title: "Fonctions", value: modulesText,
                       showsChevron: true, action: { goTo(.modules) })
                PLTRow(symbol: "location.fill", tone: locationTone, title: "Localisation", value: locationValue,
                       showsChevron: true, action: { goTo(.location) })
                PLTRow(symbol: "bell.fill", tone: notificationsTone, title: "Notifications", value: notificationsValue,
                       showsChevron: true, action: { goTo(.notifications) })
                placeRow
            }

            ForEach(warnings, id: \.self) { (warning: OnboardingWarning) in
                warningBanner(warning)
            }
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

    private var locationValue: String { return permissions.location.etat }

    private var locationTone: PLTTone {
        return permissions.location == .always ? .accent : .danger
    }

    private func fixLocation() {
        if permissions.location == .notDetermined {
            goTo(.location)
        } else {
            permissions.openSystemSettings()
        }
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
        case .locationNotAlways, .locationDenied:
            PLTBanner(kind: warning == .locationDenied ? .error : .warning,
                      title: "Localisation : \(permissions.location.etat.lowercased())",
                      message: permissions.location.consequence,
                      actionTitle: permissions.location == .notDetermined ? "Autoriser" : "Ouvrir Réglages",
                      action: { fixLocation() })
        case .notificationsDenied:
            // La ligne Notifications le dit déjà.
            EmptyView()
        }
    }
}
