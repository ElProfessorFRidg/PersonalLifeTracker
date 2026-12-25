import SwiftUI

struct CTExtraTimeView: View {
    @Environment(\.palette) private var palette
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @State private var entries: [CTExtraEntry] = []
    @State private var label: String = "Briefing"
    /// nil : ce qui dépasse l'heure prévue, sinon la durée de la dernière fois.
    @State private var minutes: Int? = nil
    /// nil : le jour de la dernière session, tant qu'il n'est pas changé.
    @State private var day: Date? = nil
    @State private var isCustom: Bool = false

    private static let store: JSONFileStore<[CTExtraEntry]> = JSONFileStore<[CTExtraEntry]>(fileName: "module_extra_time.json")
    private let labels: [String] = ["Briefing", "Habillage", "Formation", "Rangement", "Attente"]

    var body: some View {
        FactsReader { (facts: AppFacts) in
            page(facts)
        }
        .onAppear { entries = CTExtraTimeView.store.load(defaultValue: []) }
    }

    @ViewBuilder
    private func page(_ facts: AppFacts) -> some View {
        let s: CTExtraSummary = CTExtraSummary.of(entries, in: FactPeriods.month(Date(), calendar: Calendar.current))
        FonctionPage(title: "Temps annexes", hero: {
            ReponseHero(label: "Ce mois-ci", value: Formatting.duration(minutes: s.total), note: split(s))
        }, content: {
            addCard(facts)
            list
        })
    }

    private func split(_ s: CTExtraSummary) -> String? {
        var parts: [String] = []
        if s.paid > 0 { parts.append("Payé \(Formatting.duration(minutes: s.paid))") }
        if s.unpaid > 0 { parts.append("Non payé \(Formatting.duration(minutes: s.unpaid))") }
        if s.unknown > 0 { parts.append("À renseigner \(Formatting.duration(minutes: s.unknown))") }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    private func addCard(_ facts: AppFacts) -> some View {
        let sessions: [SessionFact] = ContratWork.workSessions(facts)
        let chosen: Date = day ?? sessions.last?.start ?? Date()
        let session: SessionFact? = sessions.last { Calendar.current.isDate($0.start, inSameDayAs: chosen) }
        let length: Int = minutes ?? proposed(session, facts)
        let steps: [Int] = Array(Set([5, 10, 15, 20, 30, 45, 60] + [length])).sorted()
        return PLTCard {
            DOFlowLayout {
                ForEach(labels, id: \.self) { (one: String) in DOPill(title: one, isOn: label == one) { label = one } }
            }
            DatePicker("Jour", selection: Binding<Date>(get: { chosen }, set: { day = $0 }), in: ...Date(), displayedComponents: .date)
                .frame(minHeight: 44)
            Text("Ajouter").font(.subheadline).foregroundStyle(palette.textSecondary)
            DOFlowLayout {
                ForEach(steps, id: \.self) { (one: Int) in
                    DOPill(title: Formatting.duration(minutes: one)) { add(session, on: chosen, minutes: one) }
                        .accessibilityLabel("Ajouter \(Formatting.duration(minutes: one)), \(label)")
                }
                DOPill(title: "Autre", isOn: isCustom) { withAnimation(.snappy) { isCustom.toggle() } }
            }
            if isCustom {
                PLTStepperRow("Durée", valueText: Formatting.duration(minutes: length),
                              value: Binding<Int>(get: { length }, set: { minutes = $0 }), in: 5...480, step: 5)
                Button("Ajouter \(Formatting.duration(minutes: length))") { add(session, on: chosen, minutes: length) }
                    .buttonStyle(.pltSecondary)
            }
        }
    }

    private func proposed(_ session: SessionFact?, _ facts: AppFacts) -> Int {
        if let session = session, !entries.contains(where: { $0.sessionID == session.id }),
           let extra = ContratWork.overrunMinutes(session, shifts: facts.shifts) { return extra }
        return entries.last(where: { $0.label == label })?.minutes ?? 10
    }

    private var shown: [CTExtraEntry] {
        return Array(entries.sorted { $0.date > $1.date }.prefix(30))
    }

    @ViewBuilder
    private var list: some View {
        if !shown.isEmpty {
            PLTListGroup {
                ForEach(shown) { e in
                    entryRow(e)
                }
            }
        }
    }

    private func entryRow(_ e: CTExtraEntry) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                PLTRow(title: e.label, subtitle: DonneesText.capitalized(DonneesText.dayTitle(e.date, calendar: Calendar.current)),
                       value: Formatting.duration(minutes: e.minutes), showsSeparator: false)
                CTDeleteButton(what: "ce temps") {
                    entries.removeAll { $0.id == e.id }
                    CTExtraTimeView.store.save(entries)
                }
            }
            Picker("Payé ?", selection: paid(e.id)) {
                Text("Payé").tag("yes")
                Text("Non payé").tag("no")
                Text("À renseigner").tag("unknown")
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.bottom, Theme.Spacing.s)
            if e.id != shown.last?.id { Divider() }
        }
    }

    private func add(_ session: SessionFact?, on date: Date, minutes length: Int) {
        // « Payé ou non » se reprend de la dernière fois pour ce type de temps.
        let paid: String = entries.last(where: { $0.label == label })?.paid ?? "unknown"
        let entry: CTExtraEntry = CTExtraEntry(sessionID: session?.id, date: session?.start ?? date, label: label, minutes: length, paid: paid)
        withAnimation(.snappy) {
            entries.append(entry)
            isCustom = false
        }
        minutes = nil
        CTExtraTimeView.store.save(entries)
        undoCenter?.register(message: "\(label), \(Formatting.duration(minutes: length)) de plus") {
            // Relu : l'écran a pu être quitté entre-temps.
            var fresh: [CTExtraEntry] = CTExtraTimeView.store.load(defaultValue: [])
            fresh.removeAll { $0.id == entry.id }
            entries = fresh
            CTExtraTimeView.store.save(fresh)
        }
    }

    private func paid(_ id: UUID) -> Binding<String> {
        return Binding<String>(get: { entries.first(where: { $0.id == id })?.paid ?? "unknown" }, set: { value in
            guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
            entries[i].paid = value
            CTExtraTimeView.store.save(entries)
        })
    }
}
