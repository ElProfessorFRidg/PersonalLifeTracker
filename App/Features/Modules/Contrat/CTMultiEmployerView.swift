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
        FactsReader { (facts: AppFacts) in
            page(facts)
        }
        .onAppear { memory = CTMultiEmployerView.store.load(defaultValue: [:]) }
    }

    @ViewBuilder
    private func page(_ facts: AppFacts) -> some View {
        if facts.employers.isEmpty {
            PLTScreen(title: "Plusieurs employeurs") {
                CTEmpty(symbol: "building.2", title: "Pas encore d'employeur")
                NavigationLink("Ajouter un employeur") { EmploiView() }
                    .buttonStyle(.pltPrimary)
            }
        } else {
            let now: Date = Date()
            let month: DateInterval = FactPeriods.month(now, calendar: Calendar.current, offset: monthOffset)
            let rows: [CTEmployerTotal] = ContratWork.totals(facts: facts, placeMemory: mapped, in: month, now: now, calendar: Calendar.current)
            FonctionPage(title: "Plusieurs employeurs", hero: {
                ReponseHero(label: "Tout cumulé", value: Formatting.duration(minutes: rows.reduce(0) { $0 + $1.minutes }))
                Picker("Mois", selection: $monthOffset) {
                    Text("Ce mois-ci").tag(0)
                    Text("Mois dernier").tag(-1)
                }
                .pickerStyle(.segmented)
            }, content: {
                alerts(facts)
                totals(rows, facts: facts)
            }, settings: {
                places(facts)
            })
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
                      message: "\(Formatting.dayTitle(o.start, calendar: Calendar.current)) à \(Formatting.clock(o.start, calendar: Calendar.current)), pendant \(Formatting.duration(minutes: o.minutes)).")
        }
        if week >= ContratLaw.adultWeeklyAverageMaxHours * 60 {
            PLTBanner(kind: .warning, title: "Grosse semaine : \(Formatting.duration(minutes: week))",
                      message: "Repères adulte : \(ContratLaw.adultWeeklyMaxHours) h sur une semaine, \(ContratLaw.adultWeeklyAverageMaxHours) h en moyenne sur 12. À vérifier.")
            CTSourceLink(source: ContratLaw.adultSource)
        }
    }

    @ViewBuilder
    private func totals(_ rows: [CTEmployerTotal], facts: AppFacts) -> some View {
        if !rows.isEmpty {
            PLTListGroup {
                ForEach(rows) { row in
                    PLTRow(title: row.name, subtitle: grossText(row, facts: facts),
                           value: Formatting.duration(minutes: row.minutes), showsSeparator: row.id != rows.last?.id)
                }
            }
        }
    }

    private func grossText(_ row: CTEmployerTotal, facts: AppFacts) -> String {
        guard let gross = row.gross else {
            let hasRate: Bool = facts.contracts.contains { (c: ContractFact) -> Bool in
                return c.employerID == row.id && facts.hourlyGross(on: c.end ?? Date(), contract: c) != nil
            }
            return hasRate ? "Hors dates du contrat, brut pas compté" : "Brut inconnu, pas de taux"
        }
        let suffix: String = row.grossIsPartial ? " (partiel)" : ""
        return "≈\u{00A0}\(settings.privateMoney(gross)) brut hors majorations\(suffix)"
    }

    @ViewBuilder
    private func places(_ facts: AppFacts) -> some View {
        let workPlaces: [PlaceFact] = facts.places.filter { $0.type == .taf }
        if workPlaces.isEmpty {
            CTNote(text: "Aucun lieu de taf.")
            NavigationLink("Ajouter un lieu") { LieuxView() }
                .buttonStyle(.pltSecondary)
        } else {
            PLTSectionHeader(title: "Employeur de chaque lieu")
            PLTCard {
                ForEach(workPlaces) { place in
                    CTEmployerPicker(employers: facts.employers, selection: binding(for: place.id),
                                     title: place.name, noneTitle: "Automatique")
                }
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
