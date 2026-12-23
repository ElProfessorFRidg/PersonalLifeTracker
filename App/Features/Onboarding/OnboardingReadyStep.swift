import SwiftUI
import SwiftData

/// Récap : ce qui est réglé, chaque ligne se corrige puis ramène ici.
struct OnboardingReadyStep: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(ModuleStore.self) private var modules
    @Query(sort: \Place.createdAt) private var places: [Place]
    @AppStorage("plt.planning.profileNames") private var profileNames: String = ""
    @State private var prompt: LocationPrompt = LocationPrompt()

    let permissions: PermissionRequester
    let goTo: (OnboardingStep) -> Void
    let onDone: () -> Void

    private var stage: LocationStage {
        return OnboardingFlow.locationStage(permissions.location, hasAskedAlways: prompt.hasAskedAlways, isPrecise: prompt.isPrecise)
    }

    @State private var showsCalendar: Bool = false
    @State private var isCalendarLinked: Bool = false
    @State private var showsTimetable: Bool = false

    private var courseCount: Int { return SchoolTimetableStore.shared.timetable.courses.count }

    private var modulesText: String {
        let n: Int = OnboardingFlow.offeredEnabledCount(enabled: modules.enabledIDs)
        return "\(n) sur \(OnboardingFlow.offeredModuleIDs.count)"
    }

    var body: some View {
        let isPartial: Bool = OnboardingFlow.isDetectionLimited(location: permissions.location, isPrecise: prompt.isPrecise)
        OnboardingPage(symbol: isPartial ? "exclamationmark" : "checkmark", kind: isPartial ? .warning : .ok,
                       title: isPartial ? "C'est prêt, presque" : "C'est prêt", actionTitle: "Aller à l'accueil", action: onDone) {
            PLTListGroup {
                PLTRow(symbol: "square.grid.2x2.fill", title: "Fonctions", value: modulesText,
                       showsChevron: true, action: { goTo(.modules) })
                PLTRow(symbol: "location.fill", tone: isPartial ? .danger : .accent, title: "Localisation",
                       value: stage == .approximate ? "Approximative" : permissions.location.etat, showsChevron: true, action: { goTo(.location) })
                placesRow
                if modules.isActive(OnboardingFlow.planningModuleID) {
                    nameRow
                    PLTRow(symbol: "calendar.badge.plus", tone: isCalendarLinked ? .accent : .neutral, title: "Calendrier de l'iPhone",
                           value: isCalendarLinked ? "Relié" : "Facultatif", showsChevron: true, isValuePlaceholder: !isCalendarLinked,
                           action: { showsCalendar = true })
                }
                if modules.isActive("school_timetable") {
                    PLTRow(symbol: "graduationcap.fill", tone: courseCount > 0 ? .accent : .neutral, title: "Emploi du temps",
                           value: courseCount > 0 ? "\(courseCount) cours" : "En photo", showsChevron: true, isValuePlaceholder: courseCount == 0,
                           action: { showsTimetable = true })
                }
                PLTRow(symbol: "bell.fill", tone: notificationsTone, title: "Notifications",
                       value: notificationsValue, showsChevron: true, showsSeparator: false, action: { goTo(.notifications) })
            }
            if isPartial { locationBanner }
        }
        .onAppear {
            prompt.refresh()
            isCalendarLinked = !CalendarPlanningSync.state.sources.isEmpty
        }
        .sheet(isPresented: $showsCalendar, onDismiss: { isCalendarLinked = !CalendarPlanningSync.state.sources.isEmpty }) {
            NavigationStack {
                CalendarPlanningView()
                    .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Terminé") { showsCalendar = false } } }
            }
        }
        .sheet(isPresented: $showsTimetable) {
            NavigationStack {
                SchoolTimetableView()
                    .toolbar { ToolbarItem(placement: .topBarLeading) { Button("Terminé") { showsTimetable = false } } }
            }
        }
        .onChange(of: scenePhase) { (_: ScenePhase, phase: ScenePhase) in
            if phase == .active { prompt.refresh() }
        }
    }

    private var placesRow: some View {
        let count: Int = OnboardingPlaces.bySlot(places).count
        return PLTRow(symbol: "mappin.and.ellipse", tone: count > 0 ? .accent : .neutral, title: "Lieux",
                      value: count > 0 ? "\(count) sur \(OnboardingPlaceSlot.allCases.count)" : "Aucun",
                      showsChevron: true, action: { goTo(.places) })
    }

    private var nameRow: some View {
        let name: String = PlaceRules.cleanedName(profileNames)
        return PLTRow(symbol: "calendar", tone: name.isEmpty ? .neutral : .accent, title: "Nom sur le planning",
                      value: name.isEmpty ? "À ajouter" : name, showsChevron: true, isValuePlaceholder: name.isEmpty,
                      action: { goTo(.planningName) })
    }

    private var warnings: [OnboardingWarning] {
        return OnboardingFlow.warnings(location: permissions.location, notifications: permissions.notifications)
    }

    private var notificationsTone: PLTTone {
        if warnings.contains(.notificationsDenied) { return .danger }
        return permissions.notifications == .authorized ? .accent : .neutral
    }

    private var notificationsValue: String {
        switch permissions.notifications {
        case .authorized: return "Autorisées"
        case .denied: return "Refusées"
        case .notDetermined: return "Pas demandées"
        }
    }

    /// Si iOS peut encore demander, la page qui explique ; sinon Réglages directement.
    private var locationBanner: some View {
        let stage: LocationStage = self.stage
        let canAsk: Bool = stage == .ask || stage == .askAlways
        let state: String = stage == .approximate ? "approximative" : permissions.location.etat.lowercased()
        return PLTBanner(kind: warnings.contains(.locationDenied) ? .error : .warning,
                         title: "Localisation : \(state)",
                         message: stage == .approximate ? "Active « Position exacte », sinon je ne reconnais pas tes lieux." : permissions.location.consequence,
                         actionTitle: canAsk ? "Autoriser" : "Réglages de l'iPhone",
                         action: { if canAsk { goTo(.location) } else { permissions.openSystemSettings() } })
    }
}
