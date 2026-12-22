import SwiftUI

struct BLRecapsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(ModuleStore.self) private var modules
    @State private var yearly: Bool = false
    @State private var offset: Int = 0
    @State private var hideSensitive: Bool = false

    var body: some View {
        PLTScreen(title: "Bilans") {
            Picker("Période", selection: $yearly) {
                Text("Mois").tag(false)
                Text("Année").tag(true)
            }
            .pickerStyle(.segmented)
            Stepper(title, value: $offset, in: -24...0)
            FactsReader { facts in
                content(facts)
            }
        }
        .onChange(of: yearly) { _, _ in offset = 0 }
        .onAppear { schedule() }
    }

    private var interval: DateInterval {
        return yearly ? FactPeriods.year(Date(), calendar: Calendar.current, offset: offset)
                      : FactPeriods.month(Date(), calendar: Calendar.current, offset: offset)
    }

    private var title: String {
        let f: DateFormatter = DateFormatter()
        f.locale = Locale(identifier: "fr_FR")
        f.dateFormat = yearly ? "yyyy" : "LLLL yyyy"
        return f.string(from: interval.start)
    }

    @ViewBuilder
    private func content(_ facts: AppFacts) -> some View {
        let r: BLRecap = BilansStats.recap(facts: facts, in: interval, now: Date(), calendar: Calendar.current)
        if r.sessionCount < 3 {
            PLTEmptyState(symbol: "sparkles", title: "Pas assez de données",
                          message: "Il me faut au moins 3 sessions sur la période pour un bilan qui veut dire quelque chose.")
        } else {
            let cards: [(String, String)] = lines(r, facts: facts)
            TabView {
                ForEach(Array(cards.enumerated()), id: \.offset) { item in
                    PLTCard {
                        Text(item.element.0).font(.subheadline)
                        Text(item.element.1).font(.title.weight(.bold))
                        Spacer(minLength: Theme.Spacing.l)
                    }
                    .padding(.horizontal, Theme.Spacing.xs)
                }
            }
            .tabViewStyle(.page)
            .indexViewStyle(.page(backgroundDisplayMode: .always))
            .frame(height: 220)
            Toggle("Masquer montants et lieux au partage", isOn: $hideSensitive)
            ShareLink("Partager le bilan", item: shareText(cards)).frame(minHeight: 44)
        }
    }

    private func lines(_ r: BLRecap, facts: AppFacts) -> [(String, String)] {
        let calendar: Calendar = Calendar.current
        let previous: DateInterval = yearly ? FactPeriods.year(Date(), calendar: calendar, offset: offset - 1)
                                            : FactPeriods.month(Date(), calendar: calendar, offset: offset - 1)
        let before: BLRecap = BilansStats.recap(facts: facts, in: previous, now: Date(), calendar: calendar)
        var list: [(String, String)] = [("Taf", Formatting.duration(minutes: r.workMinutes))]
        if r.studyMinutes > 0 { list.append(("Cours", Formatting.duration(minutes: r.studyMinutes))) }
        list.append(("Jours travaillés", "\(r.workedDays)"))
        if before.sessionCount >= 3 && offset < 0 {
            let diff: Int = r.workMinutes - before.workMinutes
            list.append(("Par rapport à la période d'avant", "\(diff >= 0 ? "+" : "-")\(Formatting.duration(minutes: abs(diff))) de taf"))
        }
        if let day = r.longestDay {
            list.append(("Journée la plus longue", "\(Formatting.dayTitle(day, calendar: calendar)), \(Formatting.duration(minutes: r.longestDayMinutes))"))
        }
        if let early = r.earliestArrival { list.append(("Arrivée la plus tôt", Formatting.clock(minutesFromMidnight: early))) }
        if r.streak > 1 { list.append(("Plus longue série", "\(r.streak) jours d'affilée")) }
        if let place = r.topPlace { list.append(("Lieu principal", place)) }
        if modules.isActive("pay"), let gross = facts.grossEstimate(in: interval, now: Date(), calendar: calendar) {
            list.append(("Brut estimé, sans majoration", settings.formatMoney(gross)))
        }
        return list
    }

    private func shareText(_ cards: [(String, String)]) -> String {
        let hidden: Set<String> = hideSensitive ? ["Lieu principal", "Brut estimé, sans majoration"] : []
        let body: [String] = cards.filter { !hidden.contains($0.0) }.map { "\($0.0) : \($0.1)" }
        return (["Mon bilan, \(title)"] + body).joined(separator: "\n")
    }

    /// Un rappel le dernier jour du mois à 18 h.
    private func schedule() {
        let calendar: Calendar = Calendar.current
        var reminders: [ModuleReminder] = []
        for step in 0...1 {
            let month: DateInterval = FactPeriods.month(Date(), calendar: calendar, offset: step)
            if let last = calendar.date(byAdding: .day, value: -1, to: month.end),
               let date = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: last) {
                reminders.append(ModuleReminder(key: "month\(step)", date: date, title: "Ton bilan du mois",
                                                body: "Le mois se termine, viens voir ce que ça donne."))
            }
        }
        Task { await ModuleReminderScheduler.replace(moduleID: "recaps", with: reminders) }
    }
}
