import SwiftUI

struct CTExtraTimeView: View {
    @Environment(\.palette) private var palette
    @Environment(AppSettings.self) private var settings
    @AppStorage(PayPreferences.Key.hideAmounts) private var hidesMoney: Bool = false
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @State private var entries: [CTExtraEntry] = []
    @State private var label: String = "Briefing"
    /// nil : ce qui dépasse l'heure prévue, sinon la durée de la dernière fois.
    @State private var minutes: Int? = nil
    /// nil : le jour de la dernière session, tant qu'il n'est pas changé.
    @State private var day: Date? = nil
    @State private var isCustom: Bool = false
    @State private var isAdding: Bool = false

    static let store: JSONFileStore<[CTExtraEntry]> = JSONFileStore<[CTExtraEntry]>(fileName: "module_extra_time.json")
    private let labels: [String] = ["Briefing", "Habillage", "Formation", "Rangement", "Attente"]

    var body: some View {
        FactsReader { (facts: AppFacts) in
            page(facts)
        }
        .onAppear { entries = CTExtraTimeView.store.load(defaultValue: []) }
    }

    private func page(_ facts: AppFacts) -> some View {
        let s: CTExtraSummary = CTExtraSummary.of(entries, in: FactPeriods.month(Date(), calendar: Calendar.current))
        let late: [CTOverrun] = CTOverrun.find(facts: facts, entries: entries, now: Date(), calendar: Calendar.current)
        return PLTHeroScreen(title: "Temps annexes") {
            ReponseHero(label: "Ce mois-ci", value: Formatting.duration(minutes: s.total), note: split(s), alert: owed(s, facts))
        } content: {
            ForEach(late) { (one: CTOverrun) in overrun(one, facts) }
            list
            if shown.isEmpty && late.isEmpty {
                DOSuggestions(items: labels) { (one: String) in
                    label = one
                    isAdding = true
                }
            }
        } bar: {
            DOAddButton(title: "Noter du temps") { isAdding = true }
        }
        .animation(.snappy, value: late)
        .sheet(isPresented: $isAdding) {
            ToolSheet("Temps annexe") { addCard(facts) }
        }
    }

    /// Ce que vaut le temps non payé, au taux du contrat du jour.
    private func owed(_ s: CTExtraSummary, _ facts: AppFacts) -> String? {
        guard s.unpaid > 0, let contract = facts.contract(on: Date(), calendar: Calendar.current),
              let hourly = facts.hourlyGross(on: Date(), contract: contract), hourly > 0 else { return nil }
        let cents: Int = Int((hourly * 100 * Double(s.unpaid) / 60).rounded())
        return "\(ArgentMoney(settings: settings, hidden: hidesMoney).about(cents)) brut pas payé, estimation"
    }

    /// Fini plus tard que prévu : un toucher dit pourquoi, et c'est noté.
    private func overrun(_ one: CTOverrun, _ facts: AppFacts) -> some View {
        let shift: ShiftFact? = facts.shifts.last { $0.activity == .work && $0.start < (one.session.end ?? one.session.start) && $0.end > one.session.start }
        let planned: Int = shift.map { Int($0.end.timeIntervalSince($0.start)) / 60 } ?? 60
        return PLTCard {
            HStack(alignment: .firstTextBaseline) {
                Text(DonneesText.capitalized(DonneesText.nearDay(one.session.start, calendar: Calendar.current))).font(.headline)
                Spacer(minLength: Theme.Spacing.s)
                Text("+\(Formatting.duration(minutes: one.minutes))").font(.headline.monospacedDigit()).foregroundStyle(palette.work)
            }
            OverrunBar(planned: planned, extra: one.minutes)
            HStack {
                Text("Prévu \(clock(shift?.end))")
                Spacer(minLength: Theme.Spacing.s)
                Text("Fini \(clock(one.session.end))")
            }
            .font(.footnote.monospacedDigit())
            .foregroundStyle(palette.textSecondary)
            DOFlowLayout {
                ForEach(labels, id: \.self) { (reason: String) in
                    DOPill(title: reason) { add(one.session, on: one.session.start, minutes: one.minutes, label: reason) }
                }
                DOPill(title: "Autre") { add(one.session, on: one.session.start, minutes: one.minutes, label: "Temps en plus") }
                DOPill(title: "Rien à noter") { ignore(one) }
            }
        }
        .transition(.opacity.combined(with: .scale(scale: 0.96)))
    }

    private func clock(_ date: Date?) -> String {
        return date.map { Formatting.clock($0, calendar: Calendar.current) } ?? ""
    }

    /// Zéro minute : la session n'est plus proposée, et rien ne s'ajoute.
    private func ignore(_ one: CTOverrun) {
        let entry: CTExtraEntry = CTExtraEntry(sessionID: one.session.id, date: one.session.start, label: "", minutes: 0)
        entries.append(entry)
        CTExtraTimeView.store.save(entries)
        undoCenter?.register(message: "C'est noté") {
            entries.removeAll { $0.id == entry.id }
            CTExtraTimeView.store.save(entries)
        }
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
                    DOPill(title: Formatting.duration(minutes: one)) { add(session, on: chosen, minutes: one, label: label) }
                        .accessibilityLabel("Ajouter \(Formatting.duration(minutes: one)), \(label)")
                }
                DOPill(title: "Autre", isOn: isCustom) { withAnimation(.snappy) { isCustom.toggle() } }
            }
            if isCustom {
                PLTStepperRow("Durée", valueText: Formatting.duration(minutes: length),
                              value: Binding<Int>(get: { length }, set: { minutes = $0 }), in: 5...480, step: 5)
                Button("Ajouter \(Formatting.duration(minutes: length))") { add(session, on: chosen, minutes: length, label: label) }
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
        return Array(entries.filter { $0.minutes > 0 }.sorted { $0.date > $1.date }.prefix(30))
    }

    @ViewBuilder
    private var list: some View {
        if !shown.isEmpty {
            PLTListGroup {
                ForEach(shown) { (e: CTExtraEntry) in entryRow(e, isLast: e.id == shown.last?.id) }
            }
        }
    }

    private func entryRow(_ e: CTExtraEntry, isLast: Bool) -> some View {
        HStack(spacing: 0) {
            PLTRow(title: e.label, subtitle: DonneesText.capitalized(DonneesText.nearDay(e.date, calendar: Calendar.current)),
                   value: Formatting.duration(minutes: e.minutes), showsSeparator: !isLast)
            Menu {
                Picker("Payé ?", selection: paid(e.id)) {
                    Text("Payé").tag("yes")
                    Text("Non payé").tag("no")
                    Text("À renseigner").tag("unknown")
                }
                Button("Supprimer", systemImage: "trash", role: .destructive) { remove(e) }
            } label: {
                PLTChip(CTExtraTimeView.paidTitle(e.paid), kind: e.paid == "yes" ? .work : (e.paid == "no" ? .errand : .doubt))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.pltTap)
            .padding(.trailing, Theme.Spacing.m)
        }
    }

    static func paidTitle(_ paid: String) -> String {
        switch paid {
        case "yes": return "Payé"
        case "no": return "Non payé"
        default: return "Payé ?"
        }
    }

    private func remove(_ e: CTExtraEntry) {
        withAnimation(.snappy) { entries.removeAll { $0.id == e.id } }
        CTExtraTimeView.store.save(entries)
        undoCenter?.register(message: "Temps supprimé") {
            var fresh: [CTExtraEntry] = CTExtraTimeView.store.load(defaultValue: [])
            fresh.append(e)
            entries = fresh
            CTExtraTimeView.store.save(fresh)
        }
    }

    private func add(_ session: SessionFact?, on date: Date, minutes length: Int, label: String) {
        // « Payé ou non » se reprend de la dernière fois pour ce type de temps.
        let paid: String = entries.last(where: { $0.label == label })?.paid ?? "unknown"
        let entry: CTExtraEntry = CTExtraEntry(sessionID: session?.id, date: session?.start ?? date, label: label, minutes: length, paid: paid)
        withAnimation(.snappy) {
            entries.append(entry)
            isCustom = false
        }
        minutes = nil
        isAdding = false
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
