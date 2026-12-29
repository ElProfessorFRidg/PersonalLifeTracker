import SwiftData
import SwiftUI

/// Démarrage du robot de test (Tests/UITests) : base vidée puis remplie de données inventées, un écran précis à l'ouverture.
/// Sans effet hors compilation Debug.
@MainActor
enum UITestLaunch {
#if DEBUG
    private static let arguments: [String] = ProcessInfo.processInfo.arguments
    static let isOn: Bool = arguments.contains("-plt.uitest")

    /// À appeler avant toute lecture des réglages ou de la base.
    static func prepare() {
        guard isOn, !arguments.contains("-plt.uitest.keep") else { return }
        if let name = Bundle.main.bundleIdentifier { UserDefaults.standard.removePersistentDomain(forName: name) }
        if let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            for file in ["default.store", "default.store-shm", "default.store-wal"] {
                try? FileManager.default.removeItem(at: folder.appendingPathComponent(file))
            }
        }
        AppSettings().hasCompletedOnboarding = !arguments.contains("-plt.uitest.onboarding")
        if arguments.contains("-plt.uitest.all") {
            let modules: ModuleStore = ModuleStore()
            for module in ModuleRegistry.all where module.id != "biometric_lock" && module.id != "vacation_mode" {
                modules.setEnabled(module.id, true)
            }
        }
    }

    static func fill(_ container: ModelContainer) {
        guard isOn, arguments.contains("-plt.uitest.demo") else { return }
        try? DemoStage.fill(container.mainContext, now: Date(), calendar: Calendar.current)
        if arguments.contains("-plt.uitest.team") { fillTeam(container.mainContext) }
    }

    /// Une équipe inventée autour de chaque créneau de taf : deux qui te croisent, une personne à un autre moment, une pas prévue.
    private static func fillTeam(_ context: ModelContext) {
        let calendar: Calendar = PlanningSupport.calendar
        let shifts: [PlannedShift] = ((try? context.fetch(FetchDescriptor<PlannedShift>())) ?? []).filter { $0.activity == .work }
        let mondays: [Date] = Array(Set(shifts.map { PlanningRules.weekStart(for: $0.start, calendar: calendar) }))
        var karim: EchMember = EchMember(name: "Karim", weeks: mondays)
        var marie: EchMember = EchMember(name: "Marie-Charlotte D.", weeks: mondays)
        var paul: EchMember = EchMember(name: "Paul", weeks: mondays)
        for shift in shifts {
            let hour: TimeInterval = 3600
            let isLate: Bool = calendar.component(.hour, from: shift.start) >= 12
            let apart: Date = isLate ? shift.start.addingTimeInterval(-4 * hour) : shift.end.addingTimeInterval(hour)
            karim.slots.append(EchTeamSlot(start: shift.start, end: shift.end))
            marie.slots.append(EchTeamSlot(start: shift.start.addingTimeInterval(hour), end: shift.end))
            paul.slots.append(EchTeamSlot(start: apart, end: apart.addingTimeInterval(2 * hour)))
        }
        EchStores.team.save([karim, marie, paul, EchMember(name: "Sam", weeks: mondays)])
    }

    /// Écran ouvert à la place des onglets, nil pour l'app normale.
    static var screen: AnyView? {
        guard isOn, let index = arguments.firstIndex(of: "-plt.uitest.screen"), index + 1 < arguments.count else { return nil }
        let name: String = arguments[index + 1]
        switch name {
        case "fonctionnalites": return AnyView(FonctionnalitesView())
        case "reglages": return AnyView(ReglagesView())
        case "icone_app": return AnyView(IconeAppView())
        case "sessions": return AnyView(SessionsView())
        case "session_ajout": return AnyView(UITestSheet { SessionAjoutView() })
        case "accueil": return AnyView(AccueilView(onReviewPlaces: {}))
        case "planning": return AnyView(PlanningView())
        case "lieux": return AnyView(LieuxView())
        case "stats": return AnyView(StatsView())
        case "outils": return AnyView(OutilsView())
        default: return AnyView(ModuleScreenHost(moduleID: name))
        }
    }
#else
    static let isOn: Bool = false
    static func prepare() {}
    static func fill(_ container: ModelContainer) {}
    static var screen: AnyView? { return nil }
#endif
}

/// Écran ouvert en feuille, comme dans l'app : son bouton « Fermer » a quelque chose à fermer.
private struct UITestSheet<Content: View>: View {
    @State private var isShown: Bool = true
    @ViewBuilder let content: () -> Content

    var body: some View {
        Color.clear.sheet(isPresented: $isShown, content: content)
    }
}
