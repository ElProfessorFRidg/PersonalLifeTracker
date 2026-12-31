import SwiftUI

/// L'année entière : le total, les récaps, ta ville, la carte des jours, puis les dimanches et les nuits.
struct YearPage<Top: View>: View {
    @Environment(ModuleStore.self) private var modules
    @State private var offset: Int = 0
    @State private var hasOpened: Bool = false
    private let isRoot: Bool
    private let tone: PLTTone
    private let top: Top

    /// `top` : ce que Stats pose au-dessus du chiffre (titre et sélecteur).
    init(isRoot: Bool, tone: PLTTone, @ViewBuilder top: () -> Top) {
        self.isRoot = isRoot
        self.tone = tone
        self.top = top()
    }

    var body: some View {
        FactsReader { (facts: AppFacts) in
            page(facts).onAppear {
                if hasOpened { return }
                hasOpened = true
                // Début janvier : l'année qui vient de finir.
                offset = BilansStats.opening(isYear: true, facts: facts.confirmed, now: Date(), calendar: Calendar.current)
            }
        }
    }

    private func page(_ all: AppFacts) -> some View {
        let calendar: Calendar = Calendar.current
        let year: DateInterval = FactPeriods.year(Date(), calendar: calendar, offset: offset)
        let facts: AppFacts = all.confirmed
        let r: BLRecap = BilansStats.recap(facts: facts, in: year, now: Date(), calendar: calendar)
        let waiting: Int = BilansStats.tracked(all, in: year).filter { !$0.isConfirmed }.count
        let hasPast: Bool = BilansStats.tracked(all, in: DateInterval(start: .distantPast, end: year.start)).isEmpty == false
        return PLTHeroScreen(title: "Statistiques", isRoot: isRoot, tone: tone, hero: {
            top
            DOPeriodNav(title: String(calendar.component(.year, from: year.start)), previousLabel: "Année précédente", nextLabel: "Année suivante",
                        canGoBack: hasPast, canGoForward: offset < 0, move: step)
            ReponseHero(label: "Taf", value: r.workMinutes == 0 ? "0 h" : Formatting.duration(minutes: r.workMinutes), note: note(r))
                .frame(maxWidth: .infinity, alignment: .leading)
                .pltPeriodSwipe(canGoBack: hasPast, canGoForward: offset < 0, move: step)
        }, content: {
            if waiting > 0 { toConfirm(waiting) }
            if r.sessionCount == 0 && waiting == 0 { BLAddSessionButton() }
            if BilansStats.tracked(facts, in: year).count >= RetroRules.yearMinimum { RetroGallery(year: year, facts: all) }
            BilanSection(interval: year, previous: FactPeriods.year(Date(), calendar: calendar, offset: offset - 1), title: String(calendar.component(.year, from: year.start)),
                         isFinished: offset < 0, facts: facts)
            YearMapSection(facts: all, year: offset).id("heatmap")
            if modules.isActive("constraint_counters") {
                ConstraintSection(facts: all, year: year, isCurrent: offset == 0).id("constraint_counters")
            }
            ToolGroup(spot: .monthStats)
        })
    }

    private func note(_ r: BLRecap) -> String? {
        var parts: [String] = r.workedDays > 0 ? [DonneesText.plural(r.workedDays, "jour travaillé", "jours travaillés")] : []
        if r.studyMinutes > 0 { parts.append(DonneesText.glued("Cours \(Formatting.duration(minutes: r.studyMinutes))")) }
        return parts.isEmpty ? nil : parts.joined(separator: ". ")
    }

    private func step(_ delta: Int) { offset = min(0, offset + delta) }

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
}
