import SwiftUI
import SwiftData

/// Écran `pauses` (section 32) : réglages des pauses. Jamais imposées. La session en cours d'abord, les réglages après.
struct PausesView: View {
    @Environment(\.palette) private var palette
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

    private var hoursBinding: Binding<Double> {
        return Binding<Double>(get: { return settings.reminderHours }, set: { (v: Double) in settings.setReminderHours(v) })
    }

    var body: some View {
        PLTScreen(title: "Pauses") {
            if let session = running.first {
                SessionPausesSection(session: session)
            }

            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                PLTSectionHeader(title: "Ce que l'app fait")
                Picker("Pauses", selection: modeBinding) {
                    ForEach(BreakMode.allCases) { (mode: BreakMode) in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(minHeight: 44)
                Text(settings.mode.explanation)
                    .font(.footnote)
                    .foregroundStyle(palette.textSecondary)
            }

            if notificationsRefused && settings.mode == .reminder {
                PLTBanner(kind: .warning,
                          title: "Les notifications sont refusées",
                          message: "Autorise-les dans les réglages de l'iPhone pour recevoir le rappel.")
            }

            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                PLTSectionHeader(title: "Comptage")
                PLTCard {
                    Toggle("Pause payée", isOn: paidBinding)
                        .frame(minHeight: 44)
                    Text(settings.isPaid
                         ? "Rien n'est déduit de ton temps de travail."
                         : "Tes pauses sont déduites du net affiché sur la session. Les stats et la paie ne les déduisent pas encore.")
                        .font(.footnote)
                        .foregroundStyle(palette.textSecondary)
                }
            }

            if settings.mode == .reminder {
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    PLTSectionHeader(title: "Rappel")
                    PLTCard {
                        Stepper(value: hoursBinding, in: BreaksRules.minReminderHours...BreaksRules.maxReminderHours, step: 0.5) {
                            Text("Après \(BreaksRules.hoursLabel(settings.reminderHours)) sans pause")
                                .font(.body.monospacedDigit())
                        }
                        .frame(minHeight: 44)
                        Text("Une seule notification par session, jamais pendant une pause.")
                            .font(.footnote)
                            .foregroundStyle(palette.textSecondary)
                    }
                }
            }

            if settings.mode != .none {
                PLTBanner(kind: .info, title: "À titre d'information", message: BreaksRules.legalReminderText)
            }

            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                PLTSectionHeader(title: "Où enregistrer une pause")
                Text("Ouvre une session (en cours ou passée) : la section Pauses est dans son détail.")
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
                Text("\(store.records.count) pause(s) enregistrée(s) au total.")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(palette.textSecondary)
            }
        }
    }
}
