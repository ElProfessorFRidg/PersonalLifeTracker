import SwiftUI

/// Rappel mensuel d'envoi des heures, dans Partager mes heures.
struct SendHoursReminderCard: View {
    @Environment(\.palette) private var palette
    @Environment(ModuleStore.self) private var modules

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
            if isOn { NotificationAccessBanner(title: "Le rappel ne sonnera pas", onGranted: { reschedule() }) }
            PLTCard {
                Toggle("Me le rappeler chaque mois", isOn: Binding<Bool>(get: { isOn }, set: { turn($0) }))
                    .frame(minHeight: 44)
                if isOn { choices }
            }
        }
        .task { if isOn { await SendHoursReminderScheduler().reschedule(enabled: true) } }
    }

    private var isOn: Bool { return modules.isActive("send_hours_reminder") }

    private func turn(_ on: Bool) {
        withAnimation(.snappy) { modules.setEnabled("send_hours_reminder", on) }
        guard on else { return }
        Task {
            // Déjà acceptées ou refusées : la fenêtre d'iOS ne s'ouvre plus, le bandeau prend le relais.
            if await NotificationGate.status() == .notDetermined { _ = await NotificationGate.repair() }
            reschedule()
        }
    }

    @ViewBuilder
    private var choices: some View {
        PLTPickerRow("Jour", selection: dayBinding) {
            Text("Dernier jour du mois").tag(0)
            ForEach(dayChoices, id: \.self) { (day: Int) in
                Text(day == 1 ? "Le 1er" : "Le \(day)").tag(day)
            }
        }
        DatePicker("Heure", selection: timeBinding, displayedComponents: [.hourAndMinute])
            .frame(minHeight: 44)
        Text(nextText)
            .font(.subheadline.monospacedDigit())
            .foregroundStyle(palette.textSecondary)
            .frame(minHeight: 44, alignment: .leading)
    }

    private func commit() {
        SendHoursReminderScheduler().save(current)
        reschedule()
    }

    private func reschedule() {
        Task { await SendHoursReminderScheduler().reschedule(enabled: true) }
    }
}
