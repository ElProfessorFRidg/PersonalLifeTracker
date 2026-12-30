import SwiftUI

/// Module pay_period, dans Paie : le jour où ton patron arrête le compte, et le rappel d'avant.
struct PayClosingSheet: View {
    let employerKey: String
    @State private var data: ArgentPeriodData = ArgentPeriodData.load()

    var body: some View {
        ToolSheet("Clôture de la paie") {
            PLTCard {
                PLTMonthDayGrid("Jour de clôture", day: Binding<Int>(get: { data.closingDay(employerKey) }, set: { (day: Int) in
                    data.closingDays[employerKey] = day
                    save()
                }))
                ReminderToggle("Me rappeler 3 jours avant", isOn: Binding<Bool>(get: { data.reminder }, set: { (on: Bool) in
                    data.reminder = on
                    save()
                }), onGranted: { save() })
            }
        }
    }

    private func save() {
        let store: JSONFileStore<ArgentPeriodData> = ArgentStore.file("pay_period")
        store.save(data)
        let calendar: Calendar = Calendar.current
        var reminders: [ModuleReminder] = []
        if data.reminder {
            for offset in 0..<3 {
                let period: DateInterval = ArgentPeriod.interval(containing: Date(), closingDay: data.closingDay(employerKey), offset: offset, calendar: calendar)
                let day: Date = ArgentPeriod.addDays(-4, to: period.end, calendar: calendar)
                let at: Date = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: day) ?? day
                reminders.append(ModuleReminder(key: "close\(offset)", date: at, title: "Clôture de paie dans 3 jours",
                                                body: "Vérifie tes heures avant que la fiche soit faite."))
            }
        }
        Task { await ModuleReminderScheduler.replace(moduleID: "pay_period", with: reminders) }
    }
}
