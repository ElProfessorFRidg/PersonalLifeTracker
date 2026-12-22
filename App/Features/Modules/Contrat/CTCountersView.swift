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
                Stepper("Soirée : après \(eveningHour) h", value: $eveningHour, in: 17...23)
                Stepper(sundayLimit == 0 ? "Dimanches : pas de limite renseignée" : "Dimanches : ma limite est \(sundayLimit)",
                        value: $sundayLimit, in: 0...52)
                CTNote(text: "Nuit : entre 22 h et 6 h, calculé sur tes heures exactes. Ce sont des compteurs, pas des droits : vérifie ta convention.")
            }
        }
    }

    @ViewBuilder
    private func rows(_ facts: AppFacts) -> some View {
        let year: DateInterval = FactPeriods.year(Date(), calendar: Calendar.current, offset: yearOffset)
        let c: ContratWork.Counters = ContratWork.counters(facts: facts, in: year, eveningHour: eveningHour, now: Date(), calendar: Calendar.current)
        if sundayLimit > 0 && c.sundays >= max(1, sundayLimit - 2) {
            PLTBanner(kind: .warning, title: "\(c.sundays) dimanches sur \(sundayLimit)", message: "Tu approches de la limite que tu as saisie.")
        }
        PLTListGroup {
            PLTRow(symbol: "sun.max", title: "Dimanches travaillés", value: "\(c.sundays)")
            PLTRow(symbol: "flag", title: "Jours fériés travaillés", value: "\(c.holidays)")
            PLTRow(symbol: "sunset", title: "Soirées", value: "\(c.evenings)")
            PLTRow(symbol: "moon", title: "Nuits", value: "\(c.nights)")
            PLTRow(symbol: "calendar", title: "Week-ends travaillés", value: "\(c.weekends)")
            PLTRow(symbol: "repeat", title: "Plus longue série de jours", value: "\(c.longestStreak)", showsSeparator: false)
        }
    }
}
