import SwiftUI
import UIKit
import ActivityKit
import AppIntents

/// Écran du module : ce qui marche vraiment sur cet iPhone, deux réglages, et comment ajouter un widget.
struct WidgetsModuleView: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(ModuleStore.self) private var modules
    @AppStorage(LiveActivitySettings.enabledKey) private var liveActivityOn: Bool = true
    @AppStorage(LiveActivitySettings.showPlaceKey) private var showPlace: Bool = true
    @State private var isAuthorized: Bool = false
    /// Dernière lecture par un widget. Nil : aucun ne l'a encore fait.
    @State private var lastRead: Date? = nil

    private var service: LiveActivityService? { return LiveActivityService.shared }

    var body: some View {
        PLTHeroScreen(title: "Widgets et écran verrouillé") {
            ToolHeadline(headline)
        } content: {
            if !isOn {
                PLTBanner(kind: .info, title: "Module désactivé", message: "Les widgets restent vides.", actionTitle: "L'activer",
                          action: { modules.setEnabled(LiveActivityService.moduleID, true) })
            }
            stateSection
            howToSection
            siriSection
        }
        .toolSettings {
            PLTCard {
                Toggle("Affichage en direct pendant une session", isOn: $liveActivityOn)
                    .frame(minHeight: 44)
                Toggle("Montrer le nom du lieu", isOn: $showPlace)
                    .frame(minHeight: 44)
            }
        }
        .onAppear { refresh() }
        .onChange(of: scenePhase) { (_: ScenePhase, phase: ScenePhase) in
            if phase == .active { refresh() }
        }
        .onChange(of: liveActivityOn) { (_: Bool, _: Bool) in service?.sync() }
        .onChange(of: showPlace) { (_: Bool, _: Bool) in service?.sync() }
    }

    private var isOn: Bool { return modules.isActive(LiveActivityService.moduleID) }

    private var headline: String {
        if !isOn { return "Désactivé" }
        if !isAuthorized || !widgetsWork { return "À régler" }
        return service?.isShown == true ? "Affiché en ce moment" : "Prêt"
    }

    private func refresh() {
        isAuthorized = ActivityAuthorizationInfo().areActivitiesEnabled
        lastRead = WidgetReceipt.last()
        service?.sync()
    }

    // MARK: État réel

    private var stateSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            PLTListGroup {
                PLTRow(symbol: "lock.iphone", tone: isAuthorized ? .accent : .danger, title: "Affichage en direct",
                       subtitle: liveStatus)
                PLTRow(symbol: "square.grid.2x2.fill", tone: widgetsWork ? .accent : .danger, title: "Données des widgets",
                       subtitle: widgetStatus, showsSeparator: false)
            }
            if !isAuthorized {
                Button("Réglages de l'iPhone") {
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
        return liveActivityOn && service.hasRunningSession && !service.isShown && isOn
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

    private var widgetsWork: Bool { return service?.lastWriteSucceeded != false }

    private var widgetStatus: String {
        if !widgetsWork { return "Ta signature bloque le partage. Signe l'app en gardant les extensions." }
        guard let date = lastRead else { return "Envoyées, pas encore lues par un widget." }
        let calendar: Calendar = Calendar.current
        let clock: String = Formatting.clock(date, calendar: calendar)
        if calendar.isDateInToday(date) { return "Lues par un widget à \(clock)." }
        return "Lues par un widget \(DonneesText.dayTitle(date, calendar: calendar)) à \(clock)."
    }

    // MARK: Siri

    /// Les phrases déclarées dans `LifeTrackerShortcuts`, telles qu'il faut les dire.
    private static let phrases: [(symbol: String, text: String)] = [
        ("play.fill", "Démarre mon taf avec Life Tracker"),
        ("stop.fill", "Arrête ma session avec Life Tracker"),
        ("clock", "Mes heures de la semaine avec Life Tracker"),
        ("calendar", "Mon prochain créneau avec Life Tracker"),
        ("eurosign.circle", "Ma paie du mois avec Life Tracker"),
        ("text.bubble", "Demande à Life Tracker")
    ]

    private var siriSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            PLTSectionHeader(title: "Siri")
            PLTListGroup {
                ForEach(WidgetsModuleView.phrases, id: \.text) { phrase in
                    PLTRow(symbol: phrase.symbol, title: phrase.text, showsSeparator: phrase.text != WidgetsModuleView.phrases.last?.text)
                }
            }
            ShortcutsLink()
                .frame(maxWidth: .infinity)
        }
    }

    // MARK: Mode d'emploi

    private var howToSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            PLTSectionHeader(title: "Ajouter un widget")
            PLTListGroup {
                PLTRow(title: "Écran d'accueil", subtitle: "Appui long, Modifier, Ajouter un widget, Life Tracker")
                PLTRow(title: "Écran verrouillé", subtitle: "Appui long, Personnaliser, zone des widgets", showsSeparator: false)
            }
            DOMention(text: "iOS coupe l'affichage après 8 h.",
                      detail: "Ouvre l'app pour le relancer, ta session continue. Si une arrivée est détectée app fermée, iOS m'interdit de lancer l'affichage : touche la notification ou ouvre l'app.")
        }
    }
}
