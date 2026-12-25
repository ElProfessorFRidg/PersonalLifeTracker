import SwiftUI

struct CTRestView: View {
    @AppStorage("plt.rest_alert.threshold") private var threshold: Int = 6

    var body: some View {
        FactsReader { (facts: AppFacts) in
            page(facts)
        }
    }

    private var options: some View {
        PLTCard {
            PLTStepperRow("Me prévenir à partir de", valueText: "\(threshold) jours d'affilée", value: $threshold, in: 2...14)
        }
    }

    @ViewBuilder
    private var sources: some View {
        CTNote(text: "Pas un avis juridique. Repères relevés le \(ContratLaw.checkedOn).")
        CTSourceLink(source: ContratLaw.weeklyRestSource)
        CTSourceLink(source: ContratLaw.adultSource)
    }

    private var band: ContratAgeBand {
        guard let birth = CTPrefs.birthDate() else { return .adult }
        return ContratAgeBand.band(age: ContratAge.age(birth: birth, on: Date(), calendar: Calendar.current))
    }

    @ViewBuilder
    private func page(_ facts: AppFacts) -> some View {
        let now: Date = Date()
        let calendar: Calendar = Calendar.current
        let spans: [CTWorkSpan] = ContratWork.spans(facts: facts, now: now, calendar: calendar)
        let days: Set<Date> = ContratWork.workedDays(spans, calendar: calendar)
        let streak: Int = ContratWork.streak(around: now, days: days, calendar: calendar)
        let week: DateInterval = FactPeriods.week(now, calendar: calendar)
        let inWeek: Int = days.filter { $0 >= week.start && $0 < week.end }.count
        let recent: [CTWorkSpan] = spans.filter { $0.start > now.addingTimeInterval(-14 * 86_400) }
        let short: [(restart: Date, minutes: Int)] = ContratWork.shortRests(recent, minimumMinutes: band.dailyRestMinutes, calendar: calendar)
        FonctionPage(title: "Jours d'affilée et repos", hero: {
            ReponseHero(label: "D'affilée, prévu compris", value: DonneesText.plural(streak, "jour", "jours"),
                        note: "\(DonneesText.plural(inWeek, "jour travaillé", "jours travaillés")) cette semaine")
            PLTSegmentBar(done: min(7, inWeek), total: 7)
        }, content: {
            streakAlert(inWeek: inWeek, streak: streak)
            rests(short, isEmpty: spans.isEmpty)
            if spans.isEmpty { HorImportButton() }
            sources
        }, settings: {
            options
        })
    }

    @ViewBuilder
    private func streakAlert(inWeek: Int, streak: Int) -> some View {
        if inWeek > ContratLaw.maxWorkDaysPerCalendarWeek {
            PLTBanner(kind: .warning, title: "7 jours sur 7 cette semaine",
                      message: "Le Code du travail limite à 6 jours par semaine civile.")
        } else if streak >= threshold {
            PLTBanner(kind: .info, title: "Tu enchaînes \(streak) jours",
                      message: "Peut être permis à cheval sur deux semaines civiles.")
        }
    }

    @ViewBuilder
    private func rests(_ short: [(restart: Date, minutes: Int)], isEmpty: Bool) -> some View {
        if short.isEmpty {
            CTNote(text: isEmpty ? "Aucune session ni créneau de taf."
                   : "Toujours au moins \(band.dailyRestMinutes / 60) h de repos depuis 14 jours, planning compris.")
        }
        ForEach(short, id: \.restart) { item in
            PLTBanner(kind: .warning, title: "Repos court : \(Formatting.duration(minutes: item.minutes))",
                      message: "Reprise le \(Formatting.dayTitle(item.restart, calendar: Calendar.current)). Repère : \(band.dailyRestMinutes / 60) h, des dérogations existent.")
        }
    }
}
