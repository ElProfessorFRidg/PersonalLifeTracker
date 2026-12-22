import SwiftUI
import UIKit
import ActivityKit

/// Écran du module : ce qui marche vraiment sur cet iPhone, deux réglages, et comment ajouter un widget.
struct WidgetsModuleView: View {
    @Environment(\.palette) private var palette
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(ModuleStore.self) private var modules
    @AppStorage(LiveActivitySettings.enabledKey) private var liveActivityOn: Bool = true
    @AppStorage(LiveActivitySettings.showPlaceKey) private var showPlace: Bool = true
    @State private var isAuthorized: Bool = false
    @State private var isGroupReachable: Bool = false

    private var service: LiveActivityService? { return LiveActivityService.shared }

    var body: some View {
        PLTScreen(title: "Widgets et écran verrouillé") {
            if !modules.isActive(LiveActivityService.moduleID) {
                PLTBanner(kind: .info, title: "Module désactivé", message: "Active-le dans Outils pour remplir les widgets.")
            }
            stateSection
            settingsSection
            howToSection
        }
        .onAppear { refresh() }
        .onChange(of: scenePhase) { (_: ScenePhase, phase: ScenePhase) in
            if phase == .active { refresh() }
        }
        .onChange(of: liveActivityOn) { (_: Bool, _: Bool) in service?.sync() }
        .onChange(of: showPlace) { (_: Bool, _: Bool) in service?.sync() }
    }

    private func refresh() {
        isAuthorized = ActivityAuthorizationInfo().areActivitiesEnabled
        isGroupReachable = WidgetAppGroup.containerURL() != nil
        service?.sync()
    }

    // MARK: État réel

    private var stateSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Sur cet iPhone")
            PLTListGroup {
                PLTRow(symbol: "lock.iphone", tone: isAuthorized ? .accent : .danger, title: "Affichage en direct",
                       subtitle: liveStatus)
                PLTRow(symbol: "square.grid.2x2.fill", tone: widgetsWork ? .accent : .danger, title: "Données des widgets",
                       subtitle: widgetStatus, showsSeparator: false)
            }
            if !isAuthorized {
                Button("Ouvrir les Réglages") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .buttonStyle(.pltSecondary)
            } else if canRelaunch {
                Button("Relancer l'affichage") { service?.relaunch() }
                    .buttonStyle(.pltPrimary)
            }
        }
    }

    private var canRelaunch: Bool {
        guard let service = service else { return false }
        return liveActivityOn && service.hasRunningSession && !service.isShown && modules.isActive(LiveActivityService.moduleID)
    }

    private var liveStatus: String {
        if !isAuthorized { return "Refusé par iOS. Active « Activités en direct » pour Life Tracker dans les Réglages." }
        if !liveActivityOn { return "Autorisé, mais coupé ici." }
        guard let service = service else { return "Autorisé." }
        if service.isShown { return "Affiché pour ta session en cours." }
        if !service.hasRunningSession { return "Autorisé. S'affichera pendant ta prochaine session." }
        switch service.problem {
        case .needsForeground: return "Autorisé. iOS attend que l'app soit ouverte pour l'afficher."
        case .tooMany: return "iOS en affiche déjà trop. Ferme une autre activité en direct."
        case .refused, .other: return "iOS a refusé de l'afficher."
        case nil: return "Autorisé, mais pas affiché. Tu l'as peut-être balayé."
        }
    }

    private var widgetsWork: Bool { return isGroupReachable && service?.lastWriteSucceeded != false }

    private var widgetStatus: String {
        if !isGroupReachable {
            return "Dossier partagé inaccessible : les widgets afficheront « Ouvre l'app ». Réinstalle avec AltStore en gardant les extensions."
        }
        return widgetsWork ? "Partagées avec tes widgets." : "Je n'arrive pas à les écrire. Rouvre l'app pour réessayer."
    }

    // MARK: Réglages

    private var settingsSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Réglages")
            PLTCard {
                Toggle("Affichage en direct pendant une session", isOn: $liveActivityOn)
                    .frame(minHeight: 44)
                Toggle("Montrer le nom du lieu", isOn: $showPlace)
                    .frame(minHeight: 44)
            }
            Text("Le suivi de tes heures marche pareil, avec ou sans cet affichage.")
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
        }
    }

    // MARK: Mode d'emploi

    private var howToSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Mode d'emploi")
            PLTListGroup {
                PLTRow(symbol: "plus.square", title: "Écran d'accueil",
                       subtitle: "Appui long sur l'écran, Modifier, Ajouter un widget, puis cherche Life Tracker.")
                PLTRow(symbol: "lock.fill", title: "Écran verrouillé",
                       subtitle: "Appui long sur l'écran verrouillé, Personnaliser, puis touche la zone des widgets.")
                PLTRow(symbol: "location.fill", title: "Arrivée détectée app fermée",
                       subtitle: "iOS m'interdit de lancer l'affichage tout seul. Touche la notification ou ouvre l'app et il part.")
                PLTRow(symbol: "clock.arrow.circlepath", title: "Plus de 8 h d'affilée",
                       subtitle: "iOS coupe l'affichage au bout de 8 h. Ouvre l'app pour le relancer, ta session continue.",
                       showsSeparator: false)
            }
        }
    }
}
