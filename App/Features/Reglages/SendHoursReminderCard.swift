import SwiftUI

/// Réglage du rappel mensuel d'envoi des heures (affiché dans Réglages quand le module send_hours_reminder est actif).
struct SendHoursReminderCard: View {
    @Environment(\.palette) private var palette

    /// Dans l'écran de la fonction, le titre et la prochaine date sont déjà en tête.
    var isCompact: Bool = false
    var onChange: () -> Void = {}

    @State private var current: SendHoursReminderSettings = SendHoursReminderScheduler().settings

    private var dayBinding: Binding<Int> {
        return Binding<Int>(get: { current.dayOfMonth },
                            set: { (newValue: Int) in
                                current.dayOfMonth = newValue
                                commit()
                            })
    }

    private var timeBinding: Binding<Date> {
        return Binding<Date>(get: {
            let cal: Calendar = Calendar.current
            var c: DateComponents = cal.dateComponents([.year, .month, .day], from: Date())
            c.hour = current.hour
            c.minute = current.minute
            return cal.date(from: c) ?? Date()
        }, set: { (newValue: Date) in
            let c: DateComponents = Calendar.current.dateComponents([.hour, .minute], from: newValue)
            current.hour = c.hour ?? 18
            current.minute = c.minute ?? 0
            commit()
        })
    }

    private var dayChoices: [Int] {
        return Array(1...28)
    }

    private var nextText: String {
        let cal: Calendar = Calendar.current
        guard let next = SendHoursReminderRules.nextFireDate(after: Date(), settings: current, calendar: cal) else {
            return "Aucun rappel prévu."
        }
        return "Prochain : \(DonneesText.ordinal(HoursSummaryText.dayLabel(next, calendar: cal))) à \(Formatting.clock(next, calendar: cal))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            if !isCompact { PLTSectionHeader(title: "Rappel d'envoi des heures") }
            NotificationAccessBanner(title: "Le rappel ne sonnera pas", onGranted: { reschedule() })
            PLTCard {
                PLTPickerRow("Jour", selection: dayBinding) {
                    Text("Dernier jour du mois").tag(0)
                    ForEach(dayChoices, id: \.self) { (day: Int) in
                        Text(day == 1 ? "Le 1er" : "Le \(day)").tag(day)
                    }
                }
                DatePicker("Heure", selection: timeBinding, displayedComponents: [.hourAndMinute])
                    .frame(minHeight: 44)
                if !isCompact {
                    Text(nextText)
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(palette.textSecondary)
                        .frame(minHeight: 44, alignment: .leading)
                }
            }
        }
        .task { await SendHoursReminderScheduler().reschedule(enabled: true) }
    }

    private func commit() {
        SendHoursReminderScheduler().save(current)
        onChange()
        reschedule()
    }

    private func reschedule() {
        Task { await SendHoursReminderScheduler().reschedule(enabled: true) }
    }
}

/// Écran du rappel : la prochaine date en grand, le jour et l'heure dessous.
struct SendHoursReminderScreen: View {
    @State private var next: Date? = SendHoursReminderScreen.nextDate()

    private static func nextDate() -> Date? {
        return SendHoursReminderRules.nextFireDate(after: Date(), settings: SendHoursReminderScheduler().settings, calendar: Calendar.current)
    }

    var body: some View {
        FonctionPage(title: "Rappel d'envoi des heures", hero: {
            ReponseHero(label: "Prochain rappel",
                        value: next.map { DonneesText.ordinal(HoursSummaryText.dayLabel($0, calendar: Calendar.current)) } ?? "Aucun",
                        note: next.map { "à " + Formatting.clock($0, calendar: Calendar.current) })
        }, content: {
            SendHoursReminderCard(isCompact: true, onChange: { next = SendHoursReminderScreen.nextDate() })
        })
    }
}
