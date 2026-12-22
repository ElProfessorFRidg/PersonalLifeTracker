import SwiftUI
import SwiftData
import UIKit

/// Sessions qui attendent l'utilisateur, avec une confirmation en un tap.
struct TrustReviewList: View {
    @Environment(\.modelContext) private var context
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    let sessions: [WorkSession]

    var body: some View {
        PLTListGroup {
            ForEach(sessions) { (session: WorkSession) in
                row(session)
            }
        }
    }

    private func row(_ session: WorkSession) -> some View {
        HStack(spacing: 0) {
            NavigationLink {
                SessionDetailView(session: session)
            } label: {
                PLTRow(title: session.place?.name ?? session.activity.title, subtitle: subtitle(session),
                       showsChevron: session.isConfirmed, showsSeparator: false)
            }
            .buttonStyle(.plain)
            if !session.isConfirmed {
                DOPill(title: "C'est bon") { confirm(session) }
                    .padding(.trailing, Theme.Spacing.m)
            }
        }
        .overlay(alignment: .bottom) { DODivider() }
    }

    private func subtitle(_ session: WorkSession) -> String {
        let calendar: Calendar = session.calendar
        let end: String = session.endDate.map { Formatting.clock($0, calendar: calendar) } ?? "en cours"
        let when: String = "\(DonneesText.day(session.startDate, calendar: calendar)), \(Formatting.clock(session.startDate, calendar: calendar)) à \(end)"
        return session.hasUnresolvedDoubt ? "\(when)\nHeure à choisir" : when
    }

    private func confirm(_ session: WorkSession) {
        let ctx: ModelContext = context
        session.isConfirmed = true
        ctx.saveOrReport()
        HabitLearning.recordFeedback(for: session, store: HabitStore.shared)
        undoCenter?.register(message: "Session confirmée") {
            session.isConfirmed = false
            ctx.saveOrReport()
        }
    }
}

/// Écran `reliability_center` : est-ce que tout marche, et sinon quoi faire d'abord ?
struct ReliabilityCenterView: View {
    @Environment(ModuleStore.self) private var modules
    @Environment(\.palette) private var palette
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \WorkSession.startDate, order: .reverse) private var sessions: [WorkSession]
    @AppStorage(FolderBackupService.lastSuccessKey) private var lastBackup: Double = 0
    @State private var capability: CapabilityService = CapabilityService()
    @State private var showsAddPlace: Bool = false

    var body: some View {
        PLTScreen(title: "Centre de fiabilité") {
            FactsReader { facts in
                content(facts)
            }
        }
        .onChange(of: scenePhase, initial: true) { (_: ScenePhase, phase: ScenePhase) in
            if phase == .active { capability.refresh() }
        }
        .sheet(isPresented: $showsAddPlace) {
            LieuAjoutView(locateOnOpen: false, initialType: .taf)
        }
    }

    private var toReview: [WorkSession] {
        return sessions.filter { $0.endDate != nil && (!$0.isConfirmed || $0.hasUnresolvedDoubt) }
    }

    private func input(_ facts: AppFacts) -> CenterInput {
        let now: Date = Date()
        let calendar: Calendar = Calendar.current
        var i: CenterInput = CenterInput()
        i.hasAlwaysLocation = capability.hasAlwaysLocation
        i.hasPreciseLocation = capability.hasPreciseLocation ?? true
        i.notificationsAllowed = capability.notifications == .allowed || capability.notifications == .provisional
        i.placeCount = facts.places.count
        i.toReview = toReview.count
        i.weekScore = DataTrustRules.period(FactPeriods.week(now, calendar: calendar), facts: facts, now: now, calendar: calendar)?.score
        i.backupActive = modules.isActive("folder_backup")
        i.sessionCount = facts.sessions.count
        if lastBackup > 0 {
            i.backupAgeDays = SnapshotPlan.ageInDays(of: Date(timeIntervalSince1970: lastBackup), now: now, calendar: calendar)
        }
        return i
    }

    @ViewBuilder
    private func content(_ facts: AppFacts) -> some View {
        let i: CenterInput = input(facts)
        let status: CenterStatus = ReliabilityCenterRules.status(i)
        let actions: [CenterAction] = ReliabilityCenterRules.actions(i)
        PLTCard {
            Text(status.title)
                .font(.title.weight(.bold))
                .foregroundStyle(palette.textPrimary)
        }
        if !actions.isEmpty {
            PLTSectionHeader(title: "À faire maintenant")
            PLTListGroup {
                ForEach(actions) { (action: CenterAction) in
                    actionRow(action, isLast: action.id == actions.last?.id)
                }
            }
        }
        if !toReview.isEmpty {
            PLTSectionHeader(title: "À vérifier")
            TrustReviewList(sessions: Array(toReview.prefix(3)))
        }
        links(i)
    }

    @ViewBuilder
    private func actionRow(_ action: CenterAction, isLast: Bool) -> some View {
        let symbol: String = action.isBlocking ? "xmark.octagon" : "arrow.right.circle"
        let tone: PLTTone = action.isBlocking ? .danger : .accent
        switch action.target {
        case .settings:
            PLTRow(symbol: symbol, tone: tone, title: action.title, subtitle: action.detail, showsChevron: true, showsSeparator: !isLast, action: openSettings)
        case .places:
            PLTRow(symbol: symbol, tone: tone, title: action.title, subtitle: action.detail, showsChevron: true, showsSeparator: !isLast, action: { showsAddPlace = true })
        case .diagnostic:
            link(DiagnosticView(), symbol: symbol, tone: tone, title: action.title, detail: action.detail, isLast: isLast)
        case .review:
            link(DataTrustView(), symbol: symbol, tone: tone, title: action.title, detail: action.detail, isLast: isLast)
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
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func links(_ i: CenterInput) -> some View {
        let backup: String = i.backupAgeDays.map { $0 == 0 ? "Dernière : aujourd'hui" : "Dernière : il y a \($0) j" } ?? "Aucune dans un dossier"
        PLTSectionHeader(title: "Voir en détail")
        PLTListGroup {
            link(DiagnosticView(), symbol: "stethoscope", title: "Diagnostic de la détection", detail: nil, isLast: false)
            if modules.isActive("detection_help") {
                link(DepannageView(session: nil), symbol: "wrench.and.screwdriver", title: "Une session a été ratée ?", detail: nil, isLast: false)
            }
            if modules.isActive("data_trust") {
                link(DataTrustView(), symbol: "checkmark.shield", title: "Score de tes données", detail: i.weekScore.map { "Cette semaine : \($0) %" } ?? "Rien cette semaine", isLast: false)
            }
            if modules.isActive("folder_backup") {
                link(FolderBackupView(), symbol: "folder", title: "Sauvegarde dans un dossier", detail: backup, isLast: false)
            }
            link(InstantanesView(), symbol: "clock.arrow.circlepath", title: "Instantanés", detail: nil, isLast: true)
        }
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
    }
}

/// Écran `break_in` : où j'en suis dans l'apprentissage, et 3 questions au plus.
struct BreakInView: View {
    @Environment(ModuleStore.self) private var modules
    @Environment(\.palette) private var palette
    @Query private var sessions: [WorkSession]
    @Query private var events: [DetectionEvent]

    private var state: BreakInState {
        return BreakInRules.state(sessions: sessions.map { $0.trustFact }, events: events.map { $0.trustEvent },
                                  now: Date(), calendar: Calendar.current)
    }

    var body: some View {
        let s: BreakInState = state
        return PLTScreen(title: "Rodage") {
            if s.hasDetections {
                progressCard(s)
                questions(s)
            } else {
                PLTEmptyState(symbol: "leaf", title: "Le rodage n'a pas commencé",
                              message: "Il démarre à ta première arrivée détectée.")
            }
            if !s.isFinished {
                Button("Passer le rodage") { modules.setEnabled("break_in", false) }
                    .buttonStyle(.pltSecondary)
            }
        }
    }

    private func progressCard(_ s: BreakInState) -> some View {
        PLTCard {
            Text(s.isFinished ? "Rodage terminé" : "\(s.confirmed) sur \(s.target) confirmations")
                .font(.title2.weight(.bold).monospacedDigit())
                .foregroundStyle(palette.textPrimary)
            if !s.isFinished {
                ProgressView(value: s.fraction)
                    .tint(palette.accent)
                    .accessibilityLabel("Progression du rodage")
            }
            if s.corrected > 0 {
                Text(DonneesText.plural(s.corrected, "correction", "corrections"))
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
            }
        }
    }

    @ViewBuilder
    private func questions(_ s: BreakInState) -> some View {
        let asked: [WorkSession] = s.questions.compactMap { (id: UUID) -> WorkSession? in sessions.first(where: { $0.uid == id }) }
        if !asked.isEmpty {
            PLTSectionHeader(title: "C'est juste ?")
            TrustReviewList(sessions: asked)
        }
    }
}
