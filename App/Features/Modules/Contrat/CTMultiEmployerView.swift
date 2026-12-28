import SwiftUI
import SwiftData

struct CTMultiEmployerView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.modelContext) private var context
    @State private var memory: [String: UUID] = [:]
    @State private var monthOffset: Int = 0
    @State private var isAdding: Bool = false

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
        .sheet(isPresented: $isAdding) { EmployeurEditView(employer: nil) }
        .onAppear { memory = CTMultiEmployerView.store.load(defaultValue: [:]) }
    }

    @ViewBuilder
    private func page(_ facts: AppFacts) -> some View {
        if facts.employers.isEmpty {
            PLTScreen(title: "Plusieurs employeurs") {
                CTEmpty(symbol: "building.2", title: "Pas encore d'employeur")
                Button("Ajouter un employeur") { isAdding = true }
                    .buttonStyle(.pltPrimary)
            }
        } else {
            let now: Date = Date()
            let month: DateInterval = FactPeriods.month(now, calendar: Calendar.current, offset: monthOffset)
            let rows: [CTEmployerTotal] = ContratWork.totals(facts: facts, placeMemory: mapped, in: month, now: now, calendar: Calendar.current)
            FonctionPage(title: "Plusieurs employeurs", hero: {
                if rows.filter({ $0.minutes > 0 }).count > 1 { CTEmployerSplit(rows: rows) }
                ReponseHero(label: "Tout cumulé", value: Formatting.duration(minutes: rows.reduce(0) { $0 + $1.minutes }),
                            note: ContratWork.waitingNote(facts, in: month, now: now, calendar: Calendar.current))
                Picker("Mois", selection: $monthOffset) {
                    Text("Ce mois-ci").tag(0)
                    Text("Mois dernier").tag(-1)
                }
                .pickerStyle(.segmented)
            }, content: {
                alerts(facts)
                totals(rows, facts: facts)
                if facts.employers.count == 1 {
                    Button("Ajouter mon deuxième employeur") { isAdding = true }
                        .buttonStyle(.pltPrimary)
                }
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

    private func session(_ id: UUID?) -> WorkSession? {
        guard let id = id else { return nil }
        let wanted: FetchDescriptor<WorkSession> = FetchDescriptor<WorkSession>(predicate: #Predicate<WorkSession> { $0.uid == id })
        return try? context.fetch(wanted).first
    }

    @ViewBuilder
    private func alerts(_ facts: AppFacts) -> some View {
        let now: Date = Date()
        let overlaps: [CTOverlap] = ContratWork.overlaps(facts: facts, since: now.addingTimeInterval(-14 * 86_400), now: now)
        let week: Int = facts.minutes(in: FactPeriods.week(now, calendar: Calendar.current), activity: .work, now: now, calendar: Calendar.current)
        let shown: [CTOverlap] = Array(overlaps.prefix(5))
        let lastPlanned: String? = shown.last(where: { $0.planned })?.id
        ForEach(shown) { o in
            PLTBanner(kind: .warning, title: o.planned ? "Deux créneaux se chevauchent" : "Deux sessions se chevauchent",
                      message: "\(DonneesText.capitalized(DonneesText.nearDay(o.start, calendar: Calendar.current))) à \(Formatting.clock(o.start, calendar: Calendar.current)), pendant \(Formatting.duration(minutes: o.minutes)).")
            if o.planned {
                if o.id == lastPlanned {
                    NavigationLink { PlanningView() } label: { Text("Voir mon planning") }
                        .buttonStyle(.pltSecondary)
                }
            } else if let session = session(o.sessionID) {
                NavigationLink { SessionDetailView(session: session) } label: { Text("Corriger la session") }
                    .buttonStyle(.pltSecondary)
            }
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

    /// Le contrat le sait aussi : la paie et le planning de chacun suivent, pas seulement cet écran.
    private func claim(_ place: UUID, for employer: UUID) {
        let now: Date = Date()
        for contract in (try? context.fetch(FetchDescriptor<Contract>())) ?? [] where (contract.endDate ?? Date.distantFuture) >= now {
            if contract.employer?.uid == employer {
                if !contract.placeUIDs.contains(place) { contract.placeUIDs.append(place) }
            } else if contract.placeUIDs.contains(place) {
                contract.placeUIDs.removeAll { $0 == place }
            }
        }
        context.saveOrReport()
    }

    private func binding(for place: UUID) -> Binding<UUID?> {
        return Binding<UUID?>(get: { memory[place.uuidString] }, set: { value in
            memory[place.uuidString] = value
            CTMultiEmployerView.store.save(memory)
            if let employer = value { claim(place, for: employer) }
        })
    }
}

/// La part de chacun dans tes heures, une bande par employeur.
private struct CTEmployerSplit: View {
    @Environment(\.palette) private var palette
    let rows: [CTEmployerTotal]

    private static let gap: CGFloat = 4

    var body: some View {
        let shown: [CTEmployerTotal] = rows.filter { $0.minutes > 0 }
        return PLTGrow { (growth: Double) in
            GeometryReader { (proxy: GeometryProxy) in bands(shown, width: proxy.size.width, growth: growth) }
        }
        .frame(height: 44)
        .accessibilityHidden(true)
    }

    private func bands(_ shown: [CTEmployerTotal], width: CGFloat, growth: Double) -> some View {
        let widths: [CGFloat] = CTEmployerSplit.widths(shown.map { $0.minutes }, in: width, growth: growth)
        return HStack(spacing: CTEmployerSplit.gap) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { (index: Int, _: CTEmployerTotal) in
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(shade(index))
                    .frame(width: widths[index])
            }
        }
    }

    private func shade(_ index: Int) -> Color {
        let strength: Double = max(0.35, 1 - Double(index) * 0.3)
        return palette.chartWork.opacity(strength)
    }

    private static func widths(_ minutes: [Int], in width: CGFloat, growth: Double) -> [CGFloat] {
        let total: CGFloat = CGFloat(max(1, minutes.reduce(0, +)))
        let room: CGFloat = width - gap * CGFloat(max(0, minutes.count - 1))
        return minutes.map { (one: Int) -> CGFloat in
            let part: CGFloat = room * CGFloat(one) / total
            return max(12, part * CGFloat(growth))
        }
    }
}
