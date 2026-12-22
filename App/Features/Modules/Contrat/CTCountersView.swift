import SwiftUI

struct CTCountersView: View {
    @AppStorage("plt.constraint_counters.evening") private var eveningHour: Int = 20
    @AppStorage("plt.constraint_counters.sundayLimit") private var sundayLimit: Int = 0
    @State private var yearOffset: Int = 0

    var body: some View {
        PLTScreen(title: "Compteurs de contraintes") {
            Picker("Année", selection: $yearOffset) {
                Text("Cette année").tag(0)
                Text("L'an dernier").tag(-1)
            }
            .pickerStyle(.segmented)
            FactsReader { facts in
                rows(facts)
            }
            PLTCard {
                PLTStepperRow("Début de soirée", valueText: "\(eveningHour) h", value: $eveningHour, in: 17...23)
                PLTStepperRow("Ma limite de dimanches", valueText: sundayLimit == 0 ? "Aucune" : "\(sundayLimit) par an",
                              value: $sundayLimit, in: 0...52)
            }
        }
    }

    @ViewBuilder
    private func rows(_ facts: AppFacts) -> some View {
        let year: DateInterval = FactPeriods.year(Date(), calendar: Calendar.current, offset: yearOffset)
        let c: ContratWork.Counters = ContratWork.counters(facts: facts, in: year, eveningHour: eveningHour, now: Date(), calendar: Calendar.current)
        if sundayLimit > 0 && c.sundays >= max(1, sundayLimit - 2) {
            PLTBanner(kind: .warning, title: "\(c.sundays) dimanches sur \(sundayLimit)")
        }
        PLTListGroup {
            PLTRow(title: "Dimanches travaillés", value: "\(c.sundays)")
            PLTRow(title: "Jours fériés travaillés", value: "\(c.holidays)")
            PLTRow(title: "Soirées (après \(eveningHour) h)", value: "\(c.evenings)")
            PLTRow(title: "Nuits (22 h à 6 h)", value: "\(c.nights)")
            PLTRow(title: "Week-ends travaillés", value: "\(c.weekends)")
            PLTRow(title: "Plus longue série de jours", value: "\(c.longestStreak)", showsSeparator: false)
        }
    }
}
