import SwiftUI
import SwiftData

/// Écran `pauses` (section 32) : réglages des pauses. Jamais imposées. La session en cours d'abord, les réglages après.
struct PausesView: View {
    @Query(filter: #Predicate<WorkSession> { $0.endDate == nil }) private var running: [WorkSession]

    private let settings: BreakSettingsStore = BreakSettingsStore.shared
    private let store: BreakStore = BreakStore.shared

    @State private var notificationsRefused: Bool = false

    private var modeBinding: Binding<BreakMode> {
        return Binding<BreakMode>(
            get: { return settings.mode },
            set: { (newValue: BreakMode) in
                settings.setMode(newValue)
                if newValue == .reminder {
                    Task { @MainActor in
                        notificationsRefused = !(await EcoleNotifications.requestAuthorization())
                    }
                }
            }
        )
    }

    private var paidBinding: Binding<Bool> {
        return Binding<Bool>(get: { return settings.isPaid }, set: { (v: Bool) in settings.setPaid(v) })
    }

    private var halfHoursBinding: Binding<Int> {
        return Binding<Int>(get: { return PausesView.halfHours(settings.reminderHours) },
                            set: { (v: Int) in settings.setReminderHours(Double(v) / 2) })
    }

    var body: some View {
        PLTHeroScreen(title: "Pauses") {
            hero
        } content: {
            if let session = running.first {
                SessionPausesSection(session: session)
            }

            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                PLTSectionHeader(title: "Sur les pauses, l'app")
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
                          message: "Autorise-les dans les réglages de l'iPhone.")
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
                    PLTRow(title: "Ajouter à une session", value: DonneesText.plural(store.records.count, "pause", "pauses"),
                           showsChevron: true, showsSeparator: false)
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// La pause en cours, sinon le temps de pause de la session, sinon le nombre de pauses notées.
    @ViewBuilder
    private var hero: some View {
        if let session = running.first {
            if let current = store.runningBreak(for: session.uid) {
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
            PLTHeroFigure("\(store.records.count)", suffix: store.records.count > 1 ? "pauses" : "pause")
        }
    }

    /// Le réglage avance par demi-heures entières.
    private static func halfHours(_ hours: Double) -> Int {
        return Int((hours * 2).rounded())
    }
}

/// Repère légal en une ligne, le détail derrière un « i ».
struct BreakLegalMention: View {
    var body: some View {
        DOMention(text: "Repère : \(BreaksRules.legalReminderBreakMinutes) min dès \(BreaksRules.legalReminderThresholdHours) h d'affilée. À vérifier.",
                  detail: BreaksRules.legalReminderText)
    }
}
