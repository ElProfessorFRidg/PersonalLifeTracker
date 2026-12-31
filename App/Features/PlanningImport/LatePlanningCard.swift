import SwiftUI

/// Proposé juste après un import, quand le jour où tu reçois ton planning est connu. Reste réglable sur l'écran d'import.
struct LatePlanningCard: View {
    @AppStorage(LatePlanningReminderStore.onKey) private var isOn: Bool = false
    @State private var weekday: Int
    @State private var minutes: Int
    let facts: AppFacts

    init(facts: AppFacts) {
        self.facts = facts
        let slot: LatePlanningSlot = LatePlanningReminderStore.slot()
        _weekday = State(initialValue: slot.weekday)
        _minutes = State(initialValue: slot.minutes)
    }

    private var calendar: Calendar { return Calendar.current }

    /// Lundi d'abord.
    private var weekdays: [Int] { return [2, 3, 4, 5, 6, 7, 1] }

    var body: some View {
        PLTCard {
            ReminderToggle("Me prévenir si le prochain planning manque", isOn: $isOn, onGranted: { sync() })
            if isOn {
                HStack(spacing: Theme.Spacing.s) {
                    Picker("Jour", selection: $weekday) {
                        ForEach(weekdays, id: \.self) { (day: Int) in
                            Text(DonneesText.capitalized(calendar.weekdaySymbols[day - 1])).tag(day)
                        }
                    }
                    .labelsHidden()
                    Spacer(minLength: 0)
                    DatePicker("Heure", selection: time, displayedComponents: .hourAndMinute)
                        .labelsHidden()
                }
                .frame(minHeight: 44)
            }
        }
        .onChange(of: isOn) { save() }
        .onChange(of: weekday) { save() }
        .onChange(of: minutes) { save() }
    }

    private var time: Binding<Date> {
        return Binding<Date>(get: {
            calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
        }, set: { (date: Date) in
            minutes = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        })
    }

    private func save() {
        if isOn {
            UserDefaults.standard.set(weekday, forKey: LatePlanningReminderStore.weekdayKey)
            UserDefaults.standard.set(minutes, forKey: LatePlanningReminderStore.minutesKey)
        }
        sync()
    }

    private func sync() {
        Task { await LatePlanningReminderStore.sync(facts: facts) }
    }
}
