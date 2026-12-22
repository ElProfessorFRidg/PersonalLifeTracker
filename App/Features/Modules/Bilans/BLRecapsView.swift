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
            periodRow
            FactsReader { facts in
                content(facts)
            }
        }
        .onChange(of: yearly) { _, _ in offset = 0 }
        .onAppear { schedule() }
    }

    /// Valeurs trop longues pour une demi-largeur : en liste sous la grille.
    private static let wide: Set<String> = ["Journée la plus longue", "Lieu principal", "Par rapport à la période d'avant"]
    private let columns: [GridItem] = [GridItem(.flexible(), spacing: Theme.Spacing.s), GridItem(.flexible())]

    private func tone(_ label: String) -> PLTTone {
        if label == "Cours" { return .study }
        return label == "Taf" || label == "Jours travaillés" ? .work : .neutral
    }

    private var periodRow: some View {
        HStack {
            PLTIconButton(systemName: "chevron.left", label: "Période précédente") { offset -= 1 }
                .disabled(offset <= -24)
            Spacer()
            Text(title.capitalized).font(.headline)
            Spacer()
            PLTIconButton(systemName: "chevron.right", label: "Période suivante") { offset += 1 }
                .disabled(offset >= 0)
        }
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
            CTEmpty(symbol: "sparkles", title: "Il faut au moins 3 sessions sur la période")
        } else {
            let cards: [(String, String)] = lines(r, facts: facts)
            LazyVGrid(columns: columns, spacing: Theme.Spacing.s) {
                ForEach(cards.filter { !BLRecapsView.wide.contains($0.0) }, id: \.0) { item in
                    StatTile(label: item.0, value: item.1, tone: tone(item.0))
                }
            }
            PLTListGroup {
                ForEach(cards.filter { BLRecapsView.wide.contains($0.0) }, id: \.0) { item in
                    PLTRow(title: item.0, subtitle: item.1)
                }
            }
            Toggle("Masquer montants et lieux au partage", isOn: $hideSensitive)
            ShareLink("Partager le bilan", item: shareText(cards)).buttonStyle(.pltSecondary)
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
        Task { await ModuleReminderSync.recaps() }
    }
}
