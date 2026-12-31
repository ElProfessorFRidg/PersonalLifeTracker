import SwiftUI
import SwiftData
import UIKit

/// Sessions qui attendent l'utilisateur, avec une confirmation en un tap.
struct TrustReviewList: View {
    @Environment(\.modelContext) private var context
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @State private var errorMessage: String? = nil
    let sessions: [WorkSession]
    /// Qui a validé la session, quand on le sait.
    var origin: (WorkSession) -> String? = { _ in nil }

    var body: some View {
        if let errorMessage = errorMessage { PLTBanner(kind: .error, title: errorMessage) }
        PLTListGroup {
            ForEach(sessions.filter { !$0.isDeleted && $0.modelContext != nil }) { (session: WorkSession) in
                row(session)
            }
        }
    }

    private func row(_ session: WorkSession) -> some View {
        VStack(spacing: 0) {
            NavigationLink {
                SessionDetailView(session: session)
            } label: {
                PLTRow(title: session.place?.name ?? session.activity.title, subtitle: subtitle(session),
                       showsChevron: true, showsSeparator: false)
            }
            .buttonStyle(.pltRow)
            if !session.isConfirmed {
                SessionButtonPair {
                    Button("C'est bon") { confirm(session) }
                        .buttonStyle(.pltSecondary)
                    SessionPassedButton(session: session)
                }
                .padding(.horizontal, Theme.Spacing.m)
                .padding(.bottom, Theme.Spacing.m)
            }
        }
        .overlay(alignment: .bottom) { DODivider() }
    }

    private func subtitle(_ session: WorkSession) -> String {
        let calendar: Calendar = session.calendar
        let end: String = session.endDate.map { Formatting.clock($0, calendar: calendar) } ?? "en cours"
        let when: String = "\(AccueilRules.dayName(session.startDate, now: Date(), calendar: calendar)), \(Formatting.clock(session.startDate, calendar: calendar)) à \(end)"
        return [when, origin(session), session.hasUnresolvedDoubt ? (session.isConfirmed ? "Reste l'heure à choisir" : "Heure à choisir") : nil].compactMap { $0 }.joined(separator: "\n")
    }

    private func confirm(_ session: WorkSession) {
        guard SessionControls.acceptsTap() else { return }
        SessionControls.confirm(session, context: context, undo: undoCenter, report: { errorMessage = $0 })
    }
}

/// Écran `reliability_center` : est-ce que tout marche, et sinon quoi faire d'abord ?
struct ReliabilityCenterView: View {
    @Environment(ModuleStore.self) private var modules
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(FolderBackupService.lastSuccessKey) private var lastBackup: Double = 0
    @State private var capability: CapabilityService = CapabilityService()
    @State private var showsAddPlace: Bool = false

    var body: some View {
        FactsReader { facts in
            content(facts)
        }
        .onChange(of: scenePhase, initial: true) { (_: ScenePhase, phase: ScenePhase) in
            if phase == .active { capability.refresh() }
        }
        .sheet(isPresented: $showsAddPlace) {
            LieuAjoutView(initialType: .taf)
        }
    }

    private func toReview(_ facts: AppFacts) -> [SessionFact] {
        return facts.sessions.filter { $0.end != nil && (!$0.isConfirmed || $0.hasDoubt) }
    }

    private func input(_ facts: AppFacts) -> CenterInput {
        let now: Date = Date()
        let calendar: Calendar = Calendar.current
        var i: CenterInput = CenterInput()
        i.hasAlwaysLocation = capability.hasAlwaysLocation
        i.hasPreciseLocation = capability.hasPreciseLocation ?? true
        i.notificationsAllowed = capability.notifications == .allowed || capability.notifications == .provisional
        i.placeCount = facts.places.count
        i.toReview = toReview(facts).count
        i.weekScore = DataTrustRules.period(FactPeriods.week(now, calendar: calendar), facts: facts, now: now, calendar: calendar)?.score
        i.backupActive = FolderBackupService.isAutomatic
        i.sessionCount = facts.sessions.count
        if lastBackup > 0 {
            i.backupAgeDays = SnapshotPlan.ageInDays(of: Date(timeIntervalSince1970: lastBackup), now: now, calendar: calendar)
        }
        return i
    }

    private func content(_ facts: AppFacts) -> some View {
        let i: CenterInput = input(facts)
        let actions: [CenterAction] = ReliabilityCenterRules.actions(i)
        return PLTHeroScreen(title: "Centre de fiabilité") {
            ToolHeadline(ReliabilityCenterRules.status(i).title)
            CenterLightsView(lights: ReliabilityCenterRules.lights(i))
                .padding(.top, Theme.Spacing.s)
        } content: {
            if !actions.isEmpty {
                PLTListGroup {
                    ForEach(actions) { (action: CenterAction) in
                        actionRow(action, isLast: action.id == actions.last?.id)
                    }
                }
            }
            links(i)
            learning
        }
    }

    /// Ce que l'app apprend toute seule de tes passages.
    private var learning: some View {
        VStack(alignment: .leading, spacing: 12) {
            PLTSectionHeader(title: "Tes lieux")
            PLTCard {
                Toggle("Proposer les endroits où je vais souvent", isOn: choice("place_discovery"))
                    .frame(minHeight: 44)
                Toggle("Ajuster la taille de mes lieux", isOn: choice("place_calibration"))
                    .frame(minHeight: 44)
            }
            if modules.isActive("place_discovery") {
                DOMention(text: "Plans reçoit la position des arrêts pour trouver leur adresse.")
            }
        }
        .id("place_discovery")
    }

    private func choice(_ id: String) -> Binding<Bool> {
        return Binding<Bool>(get: { modules.isActive(id) }, set: { (on: Bool) in
            modules.setEnabled(id, on)
            if on { ModulePermissions.ask(for: id) }
        })
    }

    @ViewBuilder
    private func actionRow(_ action: CenterAction, isLast: Bool) -> some View {
        let symbol: String = action.isBlocking ? "xmark.octagon" : "arrow.right.circle"
        let tone: PLTTone = action.isBlocking ? .danger : .accent
        switch action.target {
        case .settings:
            PLTRow(symbol: symbol, tone: tone, title: action.title, subtitle: action.detail, showsChevron: true, showsSeparator: !isLast,
                   action: { openSettings() })
        case .places:
            PLTRow(symbol: symbol, tone: tone, title: action.title, subtitle: action.detail, showsChevron: true, showsSeparator: !isLast, action: { showsAddPlace = true })
        case .diagnostic:
            link(DiagnosticView(), symbol: symbol, tone: tone, title: action.title, detail: action.detail, isLast: isLast)
        case .review:
            link(SessionsView(filter: .toConfirm), symbol: symbol, tone: tone, title: action.title, detail: action.detail, isLast: isLast)
        case .backup:
            link(FolderBackupView(), symbol: symbol, tone: tone, title: action.title, detail: action.detail, isLast: isLast)
        }
    }

    private func link<Target: View>(_ target: Target, symbol: String, tone: PLTTone = .accent, title: String, detail: String?, isLast: Bool) -> some View {
        NavigationLink {
            target
        } label: {
            PLTRow(symbol: symbol, tone: tone, title: title, subtitle: detail, showsChevron: true, showsSeparator: !isLast)
        }
        .buttonStyle(.pltRow)
    }

    private func links(_ i: CenterInput) -> some View {
        let backup: String = i.backupAgeDays.map { $0 == 0 ? "Dernière : aujourd'hui" : "Dernière : il y a \($0) j" } ?? "Aucune dans un dossier"
        return VStack(alignment: .leading, spacing: 12) {
            PLTSectionHeader(title: "Voir en détail")
            PLTListGroup {
                link(DepannageView(session: nil), symbol: "wrench.and.screwdriver", title: "Une session a été ratée ?", detail: nil, isLast: false)
                link(DataTrustView(), symbol: "checkmark.shield.fill", title: "Score de tes données", detail: i.weekScore.map { "Cette semaine : \($0) %" } ?? "Rien cette semaine", isLast: false)
                link(DiagnosticView(), symbol: "stethoscope", title: "Diagnostic de la détection", detail: nil, isLast: false)
                link(FolderBackupView(), symbol: "folder.fill", title: "Sauvegarde", detail: FolderBackupService.isAutomatic ? backup : nil, isLast: true)
            }
        }
    }

    /// Notifications jamais demandées : les Réglages n'ont pas encore leur ligne, on pose la question ici.
    private func openSettings() {
        if capability.hasAlwaysLocation && capability.hasPreciseLocation != false && capability.notifications == .notDetermined {
            Task { @MainActor in
                _ = await NotificationGate.repair()
                capability.refresh()
            }
            return
        }
        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
    }
}

/// Écran `break_in` : où j'en suis dans l'apprentissage, et 3 questions au plus.
struct BreakInView: View {
    @Environment(ModuleStore.self) private var modules
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Environment(\.dismiss) private var dismiss
    @Query private var sessions: [WorkSession]
    @Query private var events: [DetectionEvent]

    private var state: BreakInState {
        return BreakInRules.state(sessions: sessions.map { $0.trustFact }, events: events.map { $0.trustEvent },
                                  now: Date(), calendar: Calendar.current)
    }

    var body: some View {
        let s: BreakInState = state
        return PLTHeroScreen(title: "Rodage") {
            if !s.hasDetections {
                ToolHeadline("En attente de ta première arrivée détectée")
            } else if s.isFinished {
                ToolHeadline("Rodage terminé")
                if s.corrected > 0 { PLTHeroCaption(corrections(s)) }
            } else {
                gauge(s)
            }
        } content: {
            if s.hasDetections {
                questions(s)
                settled
            }
            if !s.isFinished {
                Button("Passer le rodage") { skip() }
                    .buttonStyle(.pltSecondary)
            }
        }
    }

    private func skip() {
        let store: ModuleStore = modules
        store.setEnabled("break_in", false)
        undoCenter?.register(message: "Rodage passé") { store.setEnabled("break_in", true) }
        dismiss()
    }

    private func corrections(_ s: BreakInState) -> String {
        return DonneesText.plural(s.corrected, "correction", "corrections")
    }

    private func gauge(_ s: BreakInState) -> some View {
        PLTArcGauge(done: Double(s.checked), target: Double(s.target), tone: .neutral,
                    summary: "\(s.checked) sur \(s.target) vérifiées") {
            VStack(spacing: Theme.Spacing.xs) {
                PLTHeroFigure("\(s.checked)", suffix: "/ \(s.target)")
                PLTHeroCaption(s.checked > 1 ? "vérifiées" : "vérifiée")
                if s.corrected > 0 { PLTHeroCaption(corrections(s)) }
            }
        }
    }

    /// Ce que la jauge compte déjà, et qui l'a validé.
    @ViewBuilder
    private var settled: some View {
        let recent: [WorkSession] = Array(sessions.filter { $0.source == .gps && $0.endDate != nil && $0.isConfirmed }
            .sorted { $0.startDate > $1.startDate }.prefix(BreakInRules.maxQuestions))
        if !recent.isEmpty {
            let known: [TrustEvent] = events.map { $0.trustEvent }
            VStack(alignment: .leading, spacing: 12) {
                PLTSectionHeader(title: "Déjà comptées")
                TrustReviewList(sessions: recent, origin: { BreakInRules.origin(of: $0.trustFact, events: known)?.text })
            }
        }
    }

    @ViewBuilder
    private func questions(_ s: BreakInState) -> some View {
        let asked: [WorkSession] = s.questions.compactMap { (id: UUID) -> WorkSession? in sessions.first(where: { $0.uid == id }) }
        if !asked.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                PLTSectionHeader(title: "C'est juste ?")
                TrustReviewList(sessions: asked)
            }
        }
    }
}
