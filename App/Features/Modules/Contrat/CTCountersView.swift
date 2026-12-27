import SwiftUI

struct CTCountersView: View {
    @AppStorage("plt.constraint_counters.evening") private var eveningHour: Int = 20
    @AppStorage("plt.constraint_counters.sundayLimit") private var sundayLimit: Int = 0
    @State private var yearOffset: Int = 0

    var body: some View {
        FactsReader { (facts: AppFacts) in
            page(facts)
        }
    }

    private var options: some View {
        PLTCard {
            PLTStepperRow("Début de soirée", valueText: "\(eveningHour) h", value: $eveningHour, in: 17...23)
            PLTStepperRow("Ma limite de dimanches", valueText: sundayLimit == 0 ? "Aucune" : "\(sundayLimit) par an",
                          value: $sundayLimit, in: 0...52)
        }
    }

    @ViewBuilder
    private func page(_ facts: AppFacts) -> some View {
        let year: DateInterval = FactPeriods.year(Date(), calendar: Calendar.current, offset: yearOffset)
        let c: ContratWork.Counters = ContratWork.counters(facts: facts, in: year, eveningHour: eveningHour, now: Date(), calendar: Calendar.current)
        let isClose: Bool = sundayLimit > 0 && c.sundays >= max(1, sundayLimit - 2)
        FonctionPage(title: "Compteurs de contraintes", hero: {
            ReponseHero(label: "Travaillés", value: top(c),
                        alert: isClose ? "Sur \(sundayLimit) au plus" : nil)
            Picker("Année", selection: $yearOffset) {
                Text("Cette année").tag(0)
                Text("L'an dernier").tag(-1)
            }
            .pickerStyle(.segmented)
        }, content: {
            if ContratWork.workSessions(facts).isEmpty {
                BLAddSessionButton(activity: .work)
            } else {
                CTYearGrid(lines: lines(facts, year: year), current: yearOffset == 0 ? Calendar.current.component(.month, from: Date()) - 1 : nil)
                rows(c)
            }
        }, settings: {
            options
        })
    }

    /// Les dimanches d'abord. À zéro et sans limite posée, ce qui a vraiment compté.
    private func top(_ c: ContratWork.Counters) -> String {
        let others: [(count: Int, text: String)] = [
            (c.nights, DonneesText.plural(c.nights, "nuit", "nuits")), (c.holidays, DonneesText.plural(c.holidays, "jour férié", "jours fériés")),
            (c.evenings, DonneesText.plural(c.evenings, "soirée", "soirées"))
        ]
        let best: (count: Int, text: String)? = others.max { $0.count < $1.count }
        if c.sundays == 0, sundayLimit == 0, let best = best, best.count > 0 { return best.text }
        return DonneesText.plural(c.sundays, "dimanche", "dimanches")
    }

    private func lines(_ facts: AppFacts, year: DateInterval) -> [CTYearGrid.Line] {
        let months: [ContratWork.Counters] = ContratWork.monthly(facts: facts, year: year, eveningHour: eveningHour, now: Date(), calendar: Calendar.current)
        return [
            CTYearGrid.Line(title: "Dimanches", months: months.map { $0.sundays }),
            CTYearGrid.Line(title: "Jours fériés", months: months.map { $0.holidays }),
            CTYearGrid.Line(title: "Soirées (après \(eveningHour) h)", months: months.map { $0.evenings }),
            CTYearGrid.Line(title: "Nuits (22 h à 6 h)", months: months.map { $0.nights })
        ]
    }

    private func rows(_ c: ContratWork.Counters) -> some View {
        PLTListGroup {
            PLTRow(title: "Week-ends travaillés", value: "\(c.weekends)")
            PLTRow(title: "Plus longue série de jours", value: "\(c.longestStreak)", showsSeparator: false)
        }
    }
}
