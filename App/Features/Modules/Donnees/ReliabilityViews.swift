import SwiftUI
import SwiftData
import UIKit

/// Sessions qui attendent l'utilisateur, avec une confirmation en un tap.
struct TrustReviewList: View {
    @Environment(\.modelContext) private var context
    @Environment(\.palette) private var palette
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    let sessions: [WorkSession]

    var body: some View {
        ForEach(sessions) { (session: WorkSession) in
            card(session)
        }
    }

    private func card(_ session: WorkSession) -> some View {
        let calendar: Calendar = session.calendar
        let end: String = session.endDate.map { Formatting.clock($0, calendar: calendar) } ?? "en cours"
        return PLTCard {
            Text(session.place?.name ?? session.activity.title)
                .font(.body.weight(.semibold))
                .foregroundStyle(palette.textPrimary)
            Text("\(DonneesText.day(session.startDate, calendar: calendar)), \(Formatting.clock(session.startDate, calendar: calendar)) à \(end)")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(palette.textSecondary)
            if session.hasUnresolvedDoubt {
                PLTChip("Heure à choisir", kind: .doubt)
            }
            if !session.isConfirmed {
                Button("C'est bon") { confirm(session) }
                    .buttonStyle(.pltPrimary)
            }
            NavigationLink("Voir ou corriger") {
                SessionDetailView(session: session)
            }
            .font(.subheadline.weight(.semibold))
            .frame(minHeight: 44)
        }
    }

    private func confirm(_ session: WorkSession) {
        let ctx: ModelContext = context
        session.isConfirmed = true
        try? ctx.save()
        HabitLearning.recordFeedback(for: session, store: HabitStore.shared)
        undoCenter?.register(message: "Session confirmée") {
            session.isConfirmed = false
            try? ctx.save()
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
            Text("Fiabilité")
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
            Text(status.title)
                .font(.title.weight(.bold))
                .foregroundStyle(palette.textPrimary)
            ReliabilityBadge(status.level)
            Text(ReliabilityCenterRules.rule)
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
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

    private func link<Target: View>(_ target: Target, symbol: String, tone: PLTTone = .accent, title: String, detail: String, isLast: Bool) -> some View {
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
            link(DiagnosticView(), symbol: "stethoscope", title: "Diagnostic de la détection", detail: "Permissions, horloge et journal", isLast: false)
            if modules.isActive("detection_help") {
                link(DepannageView(session: nil), symbol: "wrench.and.screwdriver", title: "Une session a été ratée ?", detail: "Je cherche pourquoi", isLast: false)
            }
            if modules.isActive("data_trust") {
                link(DataTrustView(), symbol: "checkmark.shield", title: "Score de tes données", detail: i.weekScore.map { "Cette semaine : \($0) %" } ?? "Rien à mesurer cette semaine", isLast: false)
            }
            if modules.isActive("folder_backup") {
                link(FolderBackupView(), symbol: "folder", title: "Sauvegarde dans un dossier", detail: backup, isLast: false)
            }
            link(InstantanesView(), symbol: "clock.arrow.circlepath", title: "Instantanés", detail: "Revenir à un jour précédent", isLast: true)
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
                              message: "Il démarre à ta première arrivée détectée. Vérifie que ton lieu de taf est bien dans l'onglet Lieux.")
            }
            if !s.isFinished {
                Button("Passer le rodage") { modules.setEnabled("break_in", false) }
                    .buttonStyle(.pltSecondary)
                Text("Je ne te poserai plus ces questions. Tu peux le réactiver dans Fonctionnalités.")
                    .font(.footnote)
                    .foregroundStyle(palette.textSecondary)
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
            Text(s.corrected == 0 ? "Aucune correction demandée depuis une notification." : "\(DonneesText.plural(s.corrected, "correction demandée", "corrections demandées")) depuis une notification.")
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
            Text(s.isFinished ? "Je te pose moins de questions maintenant." : "Pendant les 14 premiers jours, chaque confirmation m'aide à te suivre plus juste. Si je me trompe souvent, ça dure un peu plus.")
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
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
