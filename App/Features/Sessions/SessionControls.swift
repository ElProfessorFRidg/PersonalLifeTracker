import SwiftUI
import SwiftData

/// Démarrer, arrêter, répondre : les mêmes gestes sur l'Accueil et dans le détail d'une session.
/// Chaque action est annulable. `report` reçoit une erreur courte, ou nil quand tout va bien.
@MainActor
enum SessionControls {
    /// Au-delà, annuler un arrêt compterait le temps passé depuis : il vaut mieux corriger l'heure.
    static let resumeWindow: TimeInterval = 3600

    static func find(_ uid: UUID, in context: ModelContext) -> WorkSession? {
        let all: [WorkSession] = (try? context.fetch(FetchDescriptor<WorkSession>(predicate: #Predicate<WorkSession> { $0.uid == uid }))) ?? []
        return all.first
    }

    static func start(activity: ActivityType, place: Place?, at date: Date, context: ModelContext, undo: UndoCenter?,
                      report: @escaping (String?) -> Void) {
        do {
            let session: WorkSession = try SessionService(context: context).start(activity: activity, place: place, now: date)
            LastStartStore().remember(activity: activity, placeUID: place?.uid)
            report(nil)
            let uid: UUID = session.uid
            undo?.register(message: "\(activity.title) démarré") {
                // Une session déjà finie contient de vraies heures : elle se supprime depuis son détail.
                guard let started = find(uid, in: context), started.endDate == nil else { return }
                context.delete(started)
                context.saveOrReport()
                LiveActivityService.sessionDidChange()
            }
        } catch SessionServiceError.alreadyRunning {
            report("Une session tourne déjà. Arrête-la avant d'en démarrer une autre.")
        } catch {
            report("Impossible de démarrer la session. Réessaie.")
        }
    }

    /// Arrête la session, et la pause en cours avec elle.
    static func stop(_ session: WorkSession, context: ModelContext, undo: UndoCenter?, report: @escaping (String?) -> Void) {
        let now: Date = Date()
        do {
            try SessionService(context: context).stop(session, now: now)
        } catch {
            report("Impossible d'arrêter la session. Réessaie.")
            return
        }
        report(nil)
        let uid: UUID = session.uid
        let pause: BreakRecord? = BreakStore.shared.runningBreak(for: uid)
        if pause != nil { _ = try? BreakStore.shared.stop(sessionUID: uid, now: now) }
        undo?.register(message: session.activity == .shopping ? "Courses arrêtées" : "\(session.activity.title) arrêté") {
            guard let stopped = find(uid, in: context), stopped.endDate != nil else { return }
            if Date().timeIntervalSince(now) > resumeWindow {
                report("Arrêté depuis plus d'une heure. Corrige le départ dans la session.")
                return
            }
            if (try? SessionService(context: context).resume(stopped)) == true {
                if let before = pause { BreakStore.shared.restore(before) }
                report(nil)
            } else {
                report("Une autre session tourne, celle-ci reste arrêtée.")
            }
        }
    }

    /// Enregistre la durée choisie et confirme la session.
    /// `isRealChoice` : faux quand une seule réponse existait, elle n'apprend alors rien pour la suite.
    static func answer(_ choice: SessionChoice, isRealChoice: Bool, for session: WorkSession, base: CalculationBase,
                       context: ModelContext, undo: UndoCenter?, report: @escaping (String?) -> Void) {
        // En base exacte rien n'est choisi : ne rien figer, pour que les heures pleines restent possibles plus tard.
        if base == .exact && !session.hasUnresolvedDoubt && !session.isConfirmed {
            confirm(session, context: context, undo: undo, report: report)
            return
        }
        if isRealChoice { SessionAnswerMemory().remember(choice.answer.kind) }
        let wasConfirmed: Bool = session.isConfirmed
        let before: (start: Date?, end: Date?) = (session.chosenStart, session.chosenEnd)
        session.chosenStart = choice.answer.chosenStart
        session.chosenEnd = choice.answer.chosenEnd
        session.isConfirmed = true
        if !wasConfirmed { logConfirmation(of: session, context: context) }
        guard save(context, report: report) else {
            session.chosenStart = before.start
            session.chosenEnd = before.end
            session.isConfirmed = wasConfirmed
            return
        }
        didAnswer(session)
        let uid: UUID = session.uid
        undo?.register(message: "C'est noté : \(choice.durationText)") {
            guard let answered = find(uid, in: context) else { return }
            answered.chosenStart = before.start
            answered.chosenEnd = before.end
            answered.isConfirmed = wasConfirmed
            context.saveOrReport()
        }
    }

    /// Confirme une session sans toucher à ses heures (arrivée détectée, ou heures déjà choisies).
    static func confirm(_ session: WorkSession, context: ModelContext, undo: UndoCenter?, report: @escaping (String?) -> Void) {
        session.isConfirmed = true
        logConfirmation(of: session, context: context)
        guard save(context, report: report) else {
            session.isConfirmed = false
            return
        }
        didAnswer(session)
        let uid: UUID = session.uid
        let clock: String = Formatting.clock(session.startDate, calendar: session.calendar)
        undo?.register(message: session.endDate == nil ? "C'est noté : arrivée à \(clock)" : "C'est noté") {
            find(uid, in: context)?.isConfirmed = false
            context.saveOrReport()
        }
    }

    private static func logConfirmation(of session: WorkSession, context: ModelContext) {
        context.insert(DetectionEvent(kind: .arrivalConfirmed, placeName: session.place?.name, placeUID: session.place?.uid,
                                      detail: "Confirmé dans l'app (session \(session.uid.uuidString))"))
    }

    private static func save(_ context: ModelContext, report: (String?) -> Void) -> Bool {
        do {
            try context.save()
            report(nil)
            return true
        } catch {
            report("Impossible d'enregistrer ta réponse. Réessaie.")
            return false
        }
    }

    /// Section 11 : une réponse apprend à l'app, et la question ne revient plus.
    private static func didAnswer(_ session: WorkSession) {
        HabitLearning.recordFeedback(for: session, store: HabitStore.shared)
        NotificationCoordinator.sessionAnswered(session.uid)
        NowPostponeStore().clear(session.uid)
    }
}

/// Chrono en direct. Lui seul bat la seconde : le reste de l'écran n'est jamais redessiné avec lui.
struct SessionChrono: View {
    @Environment(\.palette) private var palette
    @Environment(\.pltHeroTone) private var heroTone
    @ScaledMetric private var points: CGFloat
    private let label: String
    private let seconds: (Date) -> Int

    /// `size` : taille des heures et minutes au réglage de texte normal.
    init(label: String, size: CGFloat, seconds: @escaping (Date) -> Int) {
        self._points = ScaledMetric(wrappedValue: size, relativeTo: .largeTitle)
        self.label = label
        self.seconds = seconds
    }

    var body: some View {
        TimelineView(.periodic(from: Date(), by: 1)) { timeline in
            figure(max(0, seconds(timeline.date)))
        }
    }

    private func figure(_ total: Int) -> some View {
        let size: CGFloat = min(points, 110)
        let quiet: Color = heroTone.map { PLTHeroColors(tone: $0, palette: palette).secondary } ?? palette.textSecondary
        return HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text(String(format: "%d:%02d", total / 3600, (total % 3600) / 60))
                .font(.system(size: size, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(palette.heroOn)
            Text(String(format: ":%02d", total % 60))
                .font(.system(size: size * 0.4, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(quiet)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(Formatting.duration(seconds: total))
        .accessibilityAddTraits(.updatesFrequently)
    }
}

/// Deux boutons côte à côte, le principal toujours à gauche. L'un sous l'autre en très grand texte.
struct SessionButtonPair<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        let layout: AnyLayout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: Theme.Spacing.s))
            : AnyLayout(HStackLayout(spacing: 12))
        return layout { content }
    }
}

/// Les deux boutons d'une session en cours : Arrêter puis Pause, ou Reprendre puis Arrêter. Même ordre partout.
struct SessionRunningButtons<Correct: View>: View {
    @Environment(ModuleStore.self) private var modules
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    let session: WorkSession
    let onStop: () -> Void
    let report: (String?) -> Void
    /// À la place de Pause quand le module Pauses est coupé.
    @ViewBuilder let correct: () -> Correct

    var body: some View {
        let tone: PLTTone = session.activity.tone
        let hasBreaks: Bool = modules.isActive("breaks")
        let isPaused: Bool = hasBreaks && BreakStore.shared.runningBreak(for: session.uid) != nil
        return SessionButtonPair {
            if isPaused {
                Button {
                    report(SessionBreaks.stop(session, modules: modules, undo: undoCenter))
                } label: {
                    Label("Reprendre", systemImage: "play.fill")
                }
                .buttonStyle(PLTHeroButtonStyle(tone: tone, isPrimary: true))
                Button(action: onStop) {
                    Label("Arrêter", systemImage: "stop.fill")
                }
                .buttonStyle(PLTHeroButtonStyle(tone: tone))
            } else {
                Button(action: onStop) {
                    Label("Arrêter", systemImage: "stop.fill")
                }
                .buttonStyle(PLTHeroButtonStyle(tone: tone, isPrimary: true))
                if hasBreaks {
                    Button {
                        report(SessionBreaks.start(session, modules: modules, undo: undoCenter))
                    } label: {
                        Label("Pause", systemImage: "pause.fill")
                    }
                    .buttonStyle(PLTHeroButtonStyle(tone: tone))
                } else {
                    correct()
                        .buttonStyle(PLTHeroButtonStyle(tone: tone))
                }
            }
        }
    }
}
