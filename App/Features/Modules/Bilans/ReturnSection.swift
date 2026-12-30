import SwiftUI
import SwiftData

/// Module return_recap, dans Mode vacances : le point après une absence, jusqu'à « C'est lu ».
struct ReturnSection: View {
    @AppStorage("plt.return_recap.days") private var minimumDays: Int = 7
    @AppStorage("plt.return_recap.read") private var readStamp: Double = 0
    let facts: AppFacts

    var body: some View {
        let calendar: Calendar = Calendar.current
        let now: Date = Date()
        if let absence = BilansStats.absence(facts: facts, minimumDays: minimumDays, now: now, calendar: calendar), readStamp != absence.end.timeIntervalSince1970 {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                PLTSectionHeader(title: "Content de te revoir", actionTitle: "C'est lu", action: { withAnimation(.smooth) { readStamp = absence.end.timeIntervalSince1970 } })
                PLTListGroup {
                    PLTRow(title: "Absent à partir du", value: Formatting.dayTitle(absence.start, calendar: calendar), showsSeparator: false)
                }
                if !NowWaitingList.waiting(facts, now: now).isEmpty { NowWaitingList() }
                pending(facts, since: absence.start)
                upcoming(facts)
            }
        }
    }
}

/// À partir de combien de jours une absence compte.
struct ReturnSettings: View {
    @AppStorage("plt.return_recap.days") private var minimumDays: Int = 7

    var body: some View {
        PLTCard {
            PLTStepperRow("Le point au retour, dès", valueText: "\(minimumDays) jours", value: $minimumDays, in: 2...30)
        }
    }
}

extension ReturnSection {
    @ViewBuilder
    private func upcoming(_ facts: AppFacts) -> some View {
        let calendar: Calendar = Calendar.current
        let next: [ShiftFact] = Array(facts.withoutLeaveShifts(calendar: calendar).shifts.filter { $0.start > Date() }.prefix(5))
        PLTSectionHeader(title: "Prochains créneaux")
        if next.isEmpty {
            CTNote(text: "Aucun créneau à venir.")
            BLImportPlanningLink()
        } else {
            PLTListGroup {
                ForEach(next) { s in
                    PlanningJourLien(day: s.start, symbol: s.activity.symbolName, tone: s.activity.tone,
                                     title: DonneesText.capitalized(DonneesText.nearDay(s.start, calendar: calendar)),
                                     value: Formatting.clock(s.start, calendar: calendar), showsSeparator: s.id != next.last?.id)
                }
            }
        }
    }

    @ViewBuilder
    private func pending(_ facts: AppFacts, since: Date?) -> some View {
        let calendar: Calendar = Calendar.current
        let now: Date = Date()
        let soon: Date = now.addingTimeInterval(30 * 86_400)
        let added: Int = since.map { (from: Date) -> Int in facts.shifts.filter { $0.createdAt >= from && $0.start > now }.count } ?? 0
        if added > 0 { PLTBanner(kind: .info, title: "\(DonneesText.plural(added, "créneau ajouté", "créneaux ajoutés")) pendant ton absence") }
        ForEach(facts.contracts) { c in
            if let end = c.end, end >= now, end <= soon, JobHistory.whole(c, in: facts.contracts, calendar: calendar).end == end {
                PLTBanner(kind: .warning, title: "Fin de contrat \(DonneesText.nearDay(end, now: now, calendar: calendar))")
            }
            if let trial = c.trialEnd, trial >= now, trial <= soon {
                PLTBanner(kind: .warning, title: "Fin de période d'essai \(DonneesText.nearDay(trial, now: now, calendar: calendar))")
            }
        }
    }
}
