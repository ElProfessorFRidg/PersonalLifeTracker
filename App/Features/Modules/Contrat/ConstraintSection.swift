import SwiftUI

/// Dimanches, fériés, soirées et nuits de l'année affichée.
struct ConstraintSection: View {
    @Environment(\.palette) private var palette
    @AppStorage("plt.constraint_counters.evening") private var eveningHour: Int = 20
    @AppStorage("plt.constraint_counters.sundayLimit") private var sundayLimit: Int = 0
    @State private var showsOptions: Bool = false
    let facts: AppFacts
    let year: DateInterval
    let isCurrent: Bool

    var body: some View {
        if ContratWork.workSessions(facts).contains(where: { $0.start >= year.start && $0.start < year.end }) {
            let c: ContratWork.Counters = ContratWork.counters(facts: facts, in: year, eveningHour: eveningHour, now: Date(), calendar: Calendar.current)
            VStack(alignment: .leading, spacing: 12) {
                PLTSectionHeader(title: "Dimanches, fériés, nuits", actionTitle: "Régler", action: { showsOptions = true })
                if sundayLimit > 0 && c.sundays >= max(1, sundayLimit - 2) {
                    Text("\(DonneesText.plural(c.sundays, "dimanche", "dimanches")) sur \(sundayLimit) au plus")
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(palette.warning)
                }
                CTYearGrid(lines: lines, current: isCurrent ? Calendar.current.component(.month, from: Date()) - 1 : nil)
                PLTListGroup {
                    PLTRow(title: "Week-ends travaillés", value: "\(c.weekends)", showsSeparator: false)
                }
            }
            .sheet(isPresented: $showsOptions) {
                ToolSheet("Dimanches, fériés, nuits") {
                    PLTCard {
                        PLTStepperRow("Début de soirée", valueText: "\(eveningHour) h", value: $eveningHour, in: 17...23)
                        PLTStepperRow("Ma limite de dimanches", valueText: sundayLimit == 0 ? "Aucune" : "\(sundayLimit) par an",
                                      value: $sundayLimit, in: 0...52)
                    }
                }
            }
        }
    }

    private var lines: [CTYearGrid.Line] {
        let months: [ContratWork.Counters] = ContratWork.monthly(facts: facts, year: year, eveningHour: eveningHour, now: Date(), calendar: Calendar.current)
        return [
            CTYearGrid.Line(title: "Dimanches", months: months.map { $0.sundays }),
            CTYearGrid.Line(title: "Jours fériés", months: months.map { $0.holidays }),
            CTYearGrid.Line(title: "Soirées (après \(eveningHour) h)", months: months.map { $0.evenings }),
            CTYearGrid.Line(title: "Nuits (22 h à 6 h)", months: months.map { $0.nights })
        ]
    }
}
