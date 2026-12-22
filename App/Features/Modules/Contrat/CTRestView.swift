import SwiftUI

struct CTRestView: View {
    @AppStorage("plt.rest_alert.threshold") private var threshold: Int = 6

    var body: some View {
        PLTScreen(title: "Jours d'affilée et repos") {
            FactsReader { facts in
                VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                    content(facts)
                }
            }
            PLTCard {
                PLTStepperRow("Me prévenir à partir de", valueText: "\(threshold) jours d'affilée", value: $threshold, in: 2...14)
                CTNote(text: "Pas un avis juridique. Repères relevés le \(ContratLaw.checkedOn).")
                CTSourceLink(source: ContratLaw.weeklyRestSource)
                CTSourceLink(source: ContratLaw.adultSource)
            }
        }
    }

    private var band: ContratAgeBand {
        guard let birth = CTPrefs.birthDate() else { return .adult }
        return ContratAgeBand.band(age: ContratAge.age(birth: birth, on: Date(), calendar: Calendar.current))
    }

    @ViewBuilder
    private func content(_ facts: AppFacts) -> some View {
        let now: Date = Date()
        let calendar: Calendar = Calendar.current
        let spans: [CTWorkSpan] = ContratWork.spans(facts: facts, now: now)
        let days: Set<Date> = ContratWork.workedDays(spans, calendar: calendar)
        let streak: Int = ContratWork.streak(around: now, days: days, calendar: calendar)
        let week: DateInterval = FactPeriods.week(now, calendar: calendar)
        let inWeek: Int = days.filter { $0 >= week.start && $0 < week.end }.count
        let recent: [CTWorkSpan] = spans.filter { $0.start > now.addingTimeInterval(-14 * 86_400) }
        let short: [(restart: Date, minutes: Int)] = ContratWork.shortRests(recent, minimumMinutes: band.dailyRestMinutes, calendar: calendar)
        StatTile(label: "Jours d'affilée (prévu compris)", value: "\(streak)",
                 note: "\(DonneesText.plural(inWeek, "jour travaillé", "jours travaillés")) cette semaine", tone: .work)
        if inWeek > ContratLaw.maxWorkDaysPerCalendarWeek {
            PLTBanner(kind: .warning, title: "7 jours sur 7 cette semaine",
                      message: "Le Code du travail limite à 6 jours par semaine civile.")
        } else if streak >= threshold {
            PLTBanner(kind: .info, title: "Tu enchaînes \(streak) jours",
                      message: "Peut être permis à cheval sur deux semaines civiles.")
        }
        if short.isEmpty {
            CTNote(text: spans.isEmpty ? "Aucune session ni créneau de taf."
                   : "Toujours au moins \(band.dailyRestMinutes / 60) h de repos depuis 14 jours, planning compris.")
        }
        ForEach(short, id: \.restart) { item in
            PLTBanner(kind: .warning, title: "Repos court : \(Formatting.duration(minutes: item.minutes))",
                      message: "Reprise le \(Formatting.dayTitle(item.restart, calendar: calendar)). Repère : \(band.dailyRestMinutes / 60) h, des dérogations existent.")
        }
    }
}
