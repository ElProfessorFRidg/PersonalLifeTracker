import SwiftUI
import SwiftData

struct BLReturnView: View {
    @AppStorage("plt.return_recap.days") private var minimumDays: Int = 7
    @AppStorage("plt.return_recap.read") private var readStamp: Double = 0

    var body: some View {
        FactsReader { (facts: AppFacts) in
            page(facts)
        }
    }

    @ViewBuilder
    private func page(_ facts: AppFacts) -> some View {
        let calendar: Calendar = Calendar.current
        let now: Date = Date()
        let absence: DateInterval? = BilansStats.absence(facts: facts, minimumDays: minimumDays, now: now, calendar: calendar)
        let toConfirm: Int = NowWaitingList.waiting(facts, now: now).count
        FonctionPage(title: "Retour de congé", hero: {
            ReponseHero(label: absence == nil ? "À confirmer" : "Content de te revoir. À confirmer",
                        value: toConfirm == 0 ? "Rien" : DonneesText.plural(toConfirm, "session", "sessions"),
                        note: absence.map { "Absent à partir du \(Formatting.dayTitle($0.start, calendar: calendar))" })
            if let a = absence, readStamp != a.end.timeIntervalSince1970 {
                Button("C'est lu") { readStamp = a.end.timeIntervalSince1970 }
                    .buttonStyle(.pltSecondary)
            }
        }, content: {
            if toConfirm > 0 { NowWaitingList() }
            pending(facts, since: absence?.start)
            upcoming(facts)
        }, settings: {
            PLTCard {
                PLTStepperRow("Absence d'au moins", valueText: "\(minimumDays) jours", value: $minimumDays, in: 2...30)
            }
        })
    }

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
