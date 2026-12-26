import SwiftUI
import SwiftData
import UIKit
import UserNotifications

/// Écran `pauses` (section 32) : réglages des pauses. Jamais imposées. La session en cours d'abord, les réglages après.
struct PausesView: View {
    @Query(filter: #Predicate<WorkSession> { $0.endDate == nil }) private var running: [WorkSession]
    @Query(PausesView.latestSession) private var latest: [WorkSession]

    private let settings: BreakSettingsStore = BreakSettingsStore.shared
    private let store: BreakStore = BreakStore.shared

    @State private var notificationsRefused: Bool = false
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?

    private static var latestSession: FetchDescriptor<WorkSession> {
        var descriptor: FetchDescriptor<WorkSession> = FetchDescriptor<WorkSession>(sortBy: [SortDescriptor(\WorkSession.startDate, order: .reverse)])
        descriptor.fetchLimit = 1
        return descriptor
    }

    /// La session en cours, sinon la dernière : c'est d'elle qu'on veut noter la pause.
    private var shown: WorkSession? {
        return running.first ?? latest.first
    }

    private var modeBinding: Binding<BreakMode> {
        return Binding<BreakMode>(
            get: { return settings.mode },
            set: { (newValue: BreakMode) in
                settings.setMode(newValue)
                SessionBreaks.reschedule()
                if newValue == .reminder {
                    Task { @MainActor in
                        notificationsRefused = !(await EcoleNotifications.requestAuthorization())
                        SessionBreaks.reschedule()
                    }
                }
            }
        )
    }

    private var paidBinding: Binding<Bool> {
        return Binding<Bool>(get: { return settings.isPaid }, set: { (v: Bool) in
            settings.setPaid(v)
            SessionBreaks.didChange()
        })
    }

    private var halfHoursBinding: Binding<Int> {
        return Binding<Int>(get: { return PausesView.halfHours(settings.reminderHours) },
                            set: { (v: Int) in
                                settings.setReminderHours(Double(v) / 2)
                                SessionBreaks.reschedule()
                            })
    }

    var body: some View {
        PLTHeroScreen(title: "Pauses") {
            hero
        } content: {
            if let session = shown {
                SessionPausesSection(session: session, title: sectionTitle(session))
            }

            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                PLTSectionHeader(title: "Sur les pauses, je veux")
                Picker("Pauses", selection: modeBinding) {
                    ForEach(BreakMode.allCases) { (mode: BreakMode) in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(minHeight: 44)
            }

            if notificationsRefused && settings.mode == .reminder {
                PLTBanner(kind: .warning,
                          title: "Les notifications sont refusées",
                          actionTitle: "Réglages de l'iPhone",
                          action: { SystemSettings.open() })
            }

            PLTCard {
                if settings.mode == .reminder {
                    PLTStepperRow("Rappel, une fois par session", valueText: "Après \(BreaksRules.hoursLabel(settings.reminderHours)) sans pause",
                                  value: halfHoursBinding, in: PausesView.halfHours(BreaksRules.minReminderHours)...PausesView.halfHours(BreaksRules.maxReminderHours))
                }
                Toggle("Pause payée", isOn: paidBinding)
                    .frame(minHeight: 44)
            }

            if settings.mode != .none {
                BreakLegalMention()
            }

            PLTListGroup {
                NavigationLink {
                    SessionsView()
                } label: {
                    PLTRow(title: shown == nil ? "Sessions" : "Une autre session", showsChevron: true, showsSeparator: false)
                }
                .buttonStyle(.pltRow)
            }
        }
        .modifier(NotificationRefusal(isRefused: $notificationsRefused))
    }

    private func sectionTitle(_ session: WorkSession) -> String {
        if session.endDate == nil { return "Session en cours" }
        let day: String = AccueilRules.dayName(session.startDate, now: Date(), calendar: session.calendar)
        return "\(SessionDisplay.title(session)), \(day.lowercased())"
    }

    /// La pause en cours, sinon le temps de pause de la session affichée.
    @ViewBuilder
    private var hero: some View {
        if let session = shown {
            if session.endDate == nil {
                BreakCup(start: store.runningBreak(for: session.uid)?.start, action: { toggleBreak(session) })
            }
            if session.endDate == nil, let current = store.runningBreak(for: session.uid) {
                PLTHeroCaption("En pause, \(SessionDisplay.title(session))")
                SessionChrono(label: "Durée de la pause", size: 72) { (date: Date) -> Int in
                    return Int(date.timeIntervalSince(current.start))
                }
            } else {
                PLTHeroCaption("Pause, \(SessionDisplay.title(session))")
                PLTHeroFigure(Formatting.duration(seconds: BreaksRules.breakSeconds(
                    breaks: store.breaks(for: session.uid).map { $0.interval },
                    sessionStart: session.startDate, sessionEnd: session.endDate, now: Date())))
            }
        } else {
            PLTHeroFigure("0", suffix: "pause")
        }
    }

    private func toggleBreak(_ session: WorkSession) {
        guard SessionControls.acceptsTap() else { return }
        if store.runningBreak(for: session.uid) == nil {
            _ = SessionBreaks.start(session, undo: undoCenter)
        } else {
            _ = SessionBreaks.stop(session, undo: undoCenter)
        }
    }

    /// Le réglage avance par demi-heures entières.
    private static func halfHours(_ hours: Double) -> Int {
        return Int((hours * 2).rounded())
    }
}

/// Réglages iOS de l'app.
@MainActor
enum SystemSettings {
    static func open() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }
}

/// Lit si les notifications sont refusées, à l'ouverture et au retour des réglages iOS.
struct NotificationRefusal: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    @Binding var isRefused: Bool

    func body(content: Content) -> some View {
        content
            .task { await refresh() }
            .onChange(of: scenePhase) { (_: ScenePhase, phase: ScenePhase) in
                if phase == .active { Task { @MainActor in await refresh() } }
            }
    }

    @MainActor
    private func refresh() async {
        let current: UNNotificationSettings = await UNUserNotificationCenter.current().notificationSettings()
        isRefused = current.authorizationStatus == .denied
    }
}

/// Repère légal en une ligne, le détail derrière un « i ».
struct BreakLegalMention: View {
    var body: some View {
        DOMention(text: "Repère : \(BreaksRules.legalReminderBreakMinutes) min dès \(BreaksRules.legalReminderThresholdHours) h d'affilée. À vérifier.",
                  detail: BreaksRules.legalReminderText)
    }
}
