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
            ReponseHero(label: "Travaillés", value: DonneesText.plural(c.sundays, "dimanche", "dimanches"),
                        alert: isClose ? "Sur \(sundayLimit) au plus" : nil)
            Picker("Année", selection: $yearOffset) {
                Text("Cette année").tag(0)
                Text("L'an dernier").tag(-1)
            }
            .pickerStyle(.segmented)
        }, content: {
            if ContratWork.workSessions(facts).isEmpty {
                BLAddSessionButton()
            } else {
                CTYearGrid(lines: lines(facts, year: year), current: yearOffset == 0 ? Calendar.current.component(.month, from: Date()) - 1 : nil)
                rows(c)
            }
        }, settings: {
            options
        })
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
