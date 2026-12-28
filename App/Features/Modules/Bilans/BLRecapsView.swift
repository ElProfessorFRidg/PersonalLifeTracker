import SwiftUI

struct BLRecapsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(ModuleStore.self) private var modules
    @State private var yearly: Bool = false
    @State private var offset: Int = 0
    @State private var hasOpened: Bool = false
    @State private var hideSensitive: Bool = false

    var body: some View {
        FactsReader { (facts: AppFacts) in
            page(facts)
                .onAppear {
                    schedule(facts)
                    if hasOpened { return }
                    hasOpened = true
                    open(facts)
                }
                .onChange(of: yearly) { _, _ in open(facts) }
        }
    }

    @ViewBuilder
    private var periodPicker: some View {
        Picker("Période", selection: $yearly) {
            Text("Mois").tag(false)
            Text("Année").tag(true)
        }
        .pickerStyle(.segmented)
        DOPeriodNav(title: DonneesText.capitalized(title), previousLabel: "Période précédente", nextLabel: "Période suivante",
                    canGoBack: offset > -24, canGoForward: offset < 0) { (delta: Int) in
            offset = min(0, max(-24, offset + delta))
        }
    }

    private func open(_ facts: AppFacts) {
        offset = BilansStats.opening(isYear: yearly, facts: facts.confirmed, now: Date(), calendar: Calendar.current)
    }

    private var interval: DateInterval {
        return yearly ? FactPeriods.year(Date(), calendar: Calendar.current, offset: offset)
                      : FactPeriods.month(Date(), calendar: Calendar.current, offset: offset)
    }

    private var title: String {
        return Formatting.formatter(yearly ? "yyyy" : "LLLL yyyy", calendar: Calendar.current).string(from: interval.start)
    }

    @ViewBuilder
    private func page(_ all: AppFacts) -> some View {
        // Les mêmes sessions que le récap : confirmées et finies.
        let facts: AppFacts = all.confirmed
        let waiting: Int = BilansStats.tracked(all, in: interval).filter { !$0.isConfirmed }.count
        let r: BLRecap = BilansStats.recap(facts: facts, in: interval, now: Date(), calendar: Calendar.current)
        let isReady: Bool = r.sessionCount >= 3
        FonctionPage(title: "Bilans", hero: {
            ReponseHero(label: "Taf", value: isReady ? Formatting.duration(minutes: r.workMinutes) : "Moins de 3 sessions",
                        note: isReady ? DonneesText.plural(r.workedDays, "jour travaillé", "jours travaillés") : nil)
            periodPicker
        }, content: {
            NotificationAccessBanner(title: "Le rappel de fin de mois ne sonnera pas", isOptional: true, onGranted: { schedule(all) })
            if waiting > 0 { toConfirm(waiting) }
            let year: DateInterval = FactPeriods.year(interval.start, calendar: Calendar.current)
            if BilansStats.tracked(facts, in: year).count >= RetroRules.yearMinimum { RetroGallery(year: year, facts: all) }
            if isReady {
                report(lines(r, facts: facts), longestDay: r.longestDay)
            } else if offset == 0 && waiting == 0 {
                BLAddSessionButton()
            }
        })
    }

    private func toConfirm(_ count: Int) -> some View {
        NavigationLink {
            SessionsView(filter: .toConfirm)
        } label: {
            PLTListGroup {
                PLTRow(title: "Pas comptées", value: "\(count) à confirmer", showsChevron: true, showsSeparator: false)
            }
        }
        .buttonStyle(.pltRow)
    }

    @ViewBuilder
    private func report(_ cards: [(String, String)], longestDay: Date?) -> some View {
        let details: [(String, String)] = cards.filter { $0.0 != "Taf" && $0.0 != "Jours travaillés" }
        if !details.isEmpty {
            PLTListGroup {
                ForEach(details, id: \.0) { item in
                    if let day = longestDay, item.0 == BLRecapsLabels.longest {
                        PlanningJourLien(day: day, title: item.0, subtitle: item.1, showsSeparator: item.0 != details.last?.0)
                    } else {
                        PLTRow(title: item.0, subtitle: item.1, showsSeparator: item.0 != details.last?.0)
                    }
                }
            }
        }
        PLTCard {
            Toggle("Masquer montants et lieux au partage", isOn: $hideSensitive)
                .frame(minHeight: 44)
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
            list.append((BLRecapsLabels.longest, "\(Formatting.dayTitle(day, calendar: calendar)), \(Formatting.duration(minutes: r.longestDayMinutes))"))
        }
        if let early = r.earliestArrival { list.append(("Arrivée la plus tôt", Formatting.clock(minutesFromMidnight: early))) }
        if r.streak > 1 { list.append(("Plus longue série", "\(r.streak) jours d'affilée")) }
        if let place = r.topPlace { list.append(("Lieu principal", place)) }
        if modules.isActive("pay"), let gross = facts.grossEstimate(in: interval, now: Date(), calendar: calendar) {
            list.append((BLRecapsLabels.gross, "≈\u{00A0}" + settings.privateMoney(gross)))
        }
        if modules.isActive("tips") {
            let tips: Int = Tips.total(TipsData.load().tips, in: interval)
            if tips > 0 { list.append(("Pourboires", settings.privateMoney(PayMath.units(fromCents: tips)))) }
        }
        return list
    }

    private func shareText(_ cards: [(String, String)]) -> String {
        let hidden: Set<String> = hideSensitive ? ["Lieu principal", BLRecapsLabels.gross, "Pourboires"] : []
        let body: [String] = cards.filter { !hidden.contains($0.0) }.map { "\($0.0) : \($0.1)" }
        return (["Mon bilan, \(title)"] + body).joined(separator: "\n")
    }

    /// Le dimanche et le dernier jour du mois, à 18 h.
    private func schedule(_ facts: AppFacts) {
        Task { await ModuleReminderSync.recaps(facts: facts) }
    }
}

private enum BLRecapsLabels {
    static let gross: String = "Brut estimé, sans les primes"
    static let longest: String = "Journée la plus longue"
}
