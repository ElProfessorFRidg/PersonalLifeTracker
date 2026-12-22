import SwiftUI

struct CTMultiEmployerView: View {
    @Environment(AppSettings.self) private var settings
    @State private var memory: [String: UUID] = [:]
    @State private var monthOffset: Int = 0

    private static let store: JSONFileStore<[String: UUID]> = JSONFileStore<[String: UUID]>(fileName: "module_multi_employer.json")

    static func placeMemory() -> [UUID: UUID] {
        var result: [UUID: UUID] = [:]
        for (key, value) in store.load(defaultValue: [:]) {
            if let id = UUID(uuidString: key) { result[id] = value }
        }
        return result
    }

    var body: some View {
        PLTScreen(title: "Plusieurs employeurs") {
            FactsReader { facts in
                content(facts)
            }
        }
        .onAppear { memory = CTMultiEmployerView.store.load(defaultValue: [:]) }
    }

    @ViewBuilder
    private func content(_ facts: AppFacts) -> some View {
        if facts.employers.isEmpty {
            PLTEmptyState(symbol: "building.2", title: "Pas encore d'employeur",
                          message: "Ajoute tes employeurs dans Réglages, Emploi. Le détail par employeur apparaîtra ici.")
        } else {
            VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                alerts(facts)
                totals(facts)
                places(facts)
            }
        }
    }

    private var mapped: [UUID: UUID] {
        var result: [UUID: UUID] = [:]
        for (key, value) in memory {
            if let id = UUID(uuidString: key) { result[id] = value }
        }
        return result
    }

    @ViewBuilder
    private func alerts(_ facts: AppFacts) -> some View {
        let now: Date = Date()
        let overlaps: [CTOverlap] = ContratWork.overlaps(facts: facts, since: now.addingTimeInterval(-14 * 86_400), now: now)
        let week: Int = facts.minutes(in: FactPeriods.week(now, calendar: Calendar.current), activity: .work, now: now, calendar: Calendar.current)
        ForEach(overlaps.prefix(5)) { o in
            PLTBanner(kind: .warning, title: o.planned ? "Deux créneaux se chevauchent" : "Deux sessions se chevauchent",
                      message: "\(Formatting.dayTitle(o.start, calendar: Calendar.current)) à \(Formatting.clock(o.start, calendar: Calendar.current)), pendant \(Formatting.duration(minutes: o.minutes)). Vérifie et corrige.")
        }
        if week >= ContratLaw.adultWeeklyAverageMaxHours * 60 {
            PLTBanner(kind: .warning, title: "Grosse semaine : \(Formatting.duration(minutes: week))",
                      message: "Tous employeurs cumulés. Repères pour un adulte : \(ContratLaw.adultWeeklyMaxHours) h sur une semaine, \(ContratLaw.adultWeeklyAverageMaxHours) h en moyenne sur 12. À vérifier avec ton contrat.")
            CTSourceLink(source: ContratLaw.adultSource)
        }
    }

    private func totals(_ facts: AppFacts) -> some View {
        let now: Date = Date()
        let month: DateInterval = FactPeriods.month(now, calendar: Calendar.current, offset: monthOffset)
        let rows: [CTEmployerTotal] = ContratWork.totals(facts: facts, placeMemory: mapped, in: month, now: now, calendar: Calendar.current)
        let all: Int = rows.reduce(0) { $0 + $1.minutes }
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Picker("Mois", selection: $monthOffset) {
                Text("Ce mois-ci").tag(0)
                Text("Mois dernier").tag(-1)
            }
            .pickerStyle(.segmented)
            StatTile(label: "Tout cumulé", value: Formatting.duration(minutes: all), tone: .work)
            PLTListGroup {
                ForEach(rows) { row in
                    PLTRow(symbol: "building.2.fill", tone: .work, title: row.name, subtitle: grossText(row),
                           value: Formatting.duration(minutes: row.minutes))
                }
            }
        }
    }

    private func grossText(_ row: CTEmployerTotal) -> String {
        guard let gross = row.gross else { return "Brut : je ne sais pas encore (pas de taux)" }
        let suffix: String = row.grossIsPartial ? " (partiel)" : ""
        return "Brut estimé sans majoration : \(settings.formatMoney(gross))\(suffix)"
    }

    @ViewBuilder
    private func places(_ facts: AppFacts) -> some View {
        let workPlaces: [PlaceFact] = facts.places.filter { $0.type == .taf }
        if !workPlaces.isEmpty {
            PLTSectionHeader(title: "Quel lieu pour quel employeur")
            PLTCard {
                ForEach(workPlaces) { place in
                    HStack {
                        Text(place.name)
                        Spacer()
                        CTEmployerPicker(employers: facts.employers, selection: binding(for: place.id))
                            .labelsHidden()
                    }
                }
                CTNote(text: "Sans choix, je déduis avec le contrat du lieu puis le planning.")
            }
        }
    }

    private func binding(for place: UUID) -> Binding<UUID?> {
        return Binding<UUID?>(get: { memory[place.uuidString] }, set: { value in
            memory[place.uuidString] = value
            CTMultiEmployerView.store.save(memory)
        })
    }
}
