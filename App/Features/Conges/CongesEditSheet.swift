import SwiftUI
import SwiftData

/// Poser ou modifier un congé, depuis Congés ou depuis le Planning : les mêmes règles partout.
struct CongesEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @Environment(\.modelContext) private var context
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Query(sort: \Employer.createdAt) private var employers: [Employer]
    @Query(sort: \LeaveEntry.startDay) private var entries: [LeaveEntry]

    private let entryID: UUID?
    @State private var params: LeaveParameters
    @State private var startDay: Date
    @State private var endDay: Date
    @State private var kind: LeaveKindChoice
    @State private var note: String
    @State private var employerUID: UUID?
    @State private var showDelete: Bool = false
    @State private var isClosed: Bool = false
    @State private var event: FamilyEvent?

    init(entry: LeaveEntry?, defaultDay: Date, defaultEnd: Date? = nil, employerUID: UUID? = nil, kind: LeaveKindChoice = .paid) {
        self.entryID = entry?.uid
        _params = State(initialValue: LeaveParameters.load(from: UserDefaults.standard))
        let day: Date = Calendar.current.startOfDay(for: defaultDay)
        _startDay = State(initialValue: entry?.startDay ?? day)
        _endDay = State(initialValue: entry?.endDay ?? defaultEnd.map { Calendar.current.startOfDay(for: $0) } ?? day)
        _kind = State(initialValue: entry.map { LeaveKindChoice.from(raw: $0.kindRaw) } ?? kind)
        _note = State(initialValue: entry?.note ?? "")
        _event = State(initialValue: entry.flatMap { FamilyEvent.noted($0.note) })
        _employerUID = State(initialValue: entry?.employerUID ?? employerUID)
    }

    private var calendar: Calendar { return Calendar.current }

    /// L'employeur choisi, sinon celui dont le contrat couvre le premier jour.
    private var employer: Employer? {
        if let found = employers.first(where: { $0.uid == employerUID }) { return found }
        return CongesFormat.employer(on: startDay, in: employers, calendar: calendar)
    }

    private var others: [LeaveRange] {
        let own: UUID? = employer?.uid
        return entries
            .filter { (e: LeaveEntry) -> Bool in e.uid != entryID && (e.employerUID == nil || own == nil || e.employerUID == own) }
            .map { LeaveRange(start: $0.startDay, end: $0.endDay, kind: LeaveKindChoice.from(raw: $0.kindRaw)) }
    }

    private var issues: [LeaveIssue] {
        let spans: [LeaveSpan] = (employer?.contracts ?? []).map { LeaveSpan(start: $0.startDate, end: $0.endDate) }
        return LeaveRules.validate(start: startDay, end: endDay, others: others, spans: spans, calendar: calendar)
            .filter { $0 != .noContract }
    }

    private var countedDays: Int {
        return LeaveRules.countedDays(from: startDay, to: endDay, unit: params.unit, skipsHolidays: params.skipsHolidays, calendar: calendar)
    }

    var body: some View {
        let found: [LeaveIssue] = issues
        let isBlocked: Bool = found.contains(where: { LeaveRules.blocks($0, kind: kind) })
        return PlanningFormSheet(title: entryID == nil ? "Poser un congé" : "Ton congé",
                                 actionTitle: entryID == nil ? "Poser \(DonneesText.plural(dayCount, "jour", "jours"))" : "Enregistrer",
                                 isEnabled: !isBlocked && !isClosed, action: { save() }) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                PLTHeroFigure("\(countedDays)", suffix: countedDays > 1 ? "jours" : "jour")
                    .foregroundStyle(palette.textPrimary)
                Text(countText)
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
            }
            mainSection
            ForEach(Array(found.enumerated()), id: \.offset) { item in
                PLTBanner(kind: LeaveRules.blocks(item.element, kind: kind) ? .error : .warning, title: item.element.message)
            }
            if (kind == .paid || kind == .unpaid) && dayCount > 0 && startDay > Date() {
                NavigationLink {
                    WorkMessageView(kind: .leave, leave: DateInterval(start: startDay, end: max(startDay, endDay)))
                } label: {
                    Label("Le demander à mon taf", systemImage: "paperplane.fill")
                }
                .buttonStyle(.pltSecondary)
            }
            if kind == .family { FamilyLeaveSection(event: eventBinding, start: startDay, end: max(startDay, endDay)) }
            if kind.isIllness && dayCount > 0 {
                // Le calcul suit les dates choisies, avant même d'enregistrer.
                SickPaySection(from: startDay, to: endDay, isAccident: kind == .accident)
            }
            if entryID != nil {
                Button("Supprimer ce congé", role: .destructive) { showDelete = true }
                    .buttonStyle(.pltText)
                    .frame(maxWidth: .infinity)
            }
        }
        .onAppear {
            if let facts = try? FactsBuilder.load(context: context, base: AppSettings().calculationBase) {
                params = params.following(facts, now: Date(), calendar: calendar)
            }
        }
        .onChange(of: kind) { (_: LeaveKindChoice, picked: LeaveKindChoice) in
            // Finalement pas un événement de famille : sa note part avec lui.
            if picked == .family || event == nil { return }
            if FamilyEvent.noted(note) != nil { note = "" }
            event = nil
        }
        .confirmationDialog("Supprimer ce congé ?", isPresented: $showDelete, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) { delete() }
            Button("Annuler", role: .cancel) { }
        }
    }

    /// Jours de calendrier posés, 0 si la fin est avant le début.
    private var dayCount: Int {
        let gap: Int = calendar.dateComponents([.day], from: calendar.startOfDay(for: startDay), to: calendar.startOfDay(for: endDay)).day ?? 0
        return max(0, gap + 1)
    }

    private var countText: String {
        let unit: String = params.unit == .ouvrable ? "ouvrables" : "ouvrés"
        if !kind.consumesBalance { return "Hors solde de congés payés" }
        // Un férié dans ces dates : compté ou pas, c'est dit.
        let holidays: [Bool] = (0..<min(dayCount, 60)).compactMap { calendar.date(byAdding: .day, value: $0, to: startDay) }
            .filter { SchoolCalendarRules.isPublicHoliday($0, calendar: calendar) && LeaveRules.isCounted($0, unit: params.unit, calendar: calendar) }
            .map { LeaveRules.isSpared($0, skipsHolidays: params.skipsHolidays, calendar: calendar) }
        let spared: Int = holidays.filter { $0 }.count
        if spared > 0 { return "En jours \(unit), \(spared == 1 ? "le férié ne compte pas" : "\(spared) fériés ne comptent pas")" }
        return "En jours \(unit)" + (holidays.isEmpty ? "" : ", férié compris")
    }

    private var employerBinding: Binding<UUID?> {
        return Binding<UUID?>(get: { return employer?.uid }, set: { (picked: UUID?) in employerUID = picked })
    }

    /// Changer le premier jour garde la durée.
    private var startBinding: Binding<Date> {
        return Binding<Date>(get: { return startDay }, set: { (picked: Date) in
            let shift: Int = calendar.dateComponents([.day], from: calendar.startOfDay(for: startDay), to: calendar.startOfDay(for: picked)).day ?? 0
            let known: Date? = kind == .family ? event?.lastDay(from: picked, calendar: calendar) : nil
            endDay = known ?? calendar.date(byAdding: .day, value: shift, to: endDay) ?? picked
            startDay = picked
        })
    }

    /// Choisir l'événement pose ses jours et sa note.
    private var eventBinding: Binding<FamilyEvent?> {
        return Binding<FamilyEvent?>(get: { return event }, set: { (picked: FamilyEvent?) in
            if note.isEmpty || FamilyEvent.noted(note) != nil { note = picked?.title ?? "" }
            withAnimation(.snappy) {
                event = picked
                if let picked = picked { endDay = picked.lastDay(from: startDay, calendar: calendar) }
            }
        })
    }

    private var mainSection: some View {
        PLTCard {
            PLTPickerRow("Type", selection: $kind) {
                ForEach(LeaveKindChoice.allCases, id: \.self) { (k: LeaveKindChoice) in
                    Text(k.title).tag(k)
                }
            }
            DatePicker("Premier jour", selection: startBinding, displayedComponents: .date)
                .frame(minHeight: 44)
            DatePicker("Dernier jour", selection: $endDay, displayedComponents: .date)
                .frame(minHeight: 44)
            if employers.count > 1 {
                PLTPickerRow("Employeur", selection: employerBinding) {
                    ForEach(employers) { (e: Employer) in
                        Text(e.name).tag(Optional<UUID>(e.uid))
                    }
                }
            }
            PLTTextField("Note, facultatif", text: $note)
                .textFieldStyle(.plt)
                .submitLabel(.done)
                .accessibilityLabel("Note du congé")
        }
    }

    // MARK: Actions

    private func save() {
        if isClosed { return }
        isClosed = true
        let from: Date = calendar.startOfDay(for: startDay)
        let to: Date = calendar.startOfDay(for: endDay)
        if let id = entryID {
            PlanningActions.updateLeave(id, from: from, to: to, kind: kind.rawValue, note: note, employerUID: employer?.uid,
                                        context: context, undo: undoCenter)
        } else {
            PlanningActions.addLeave(from: from, to: to, kind: kind.rawValue, note: note, employerUID: employer?.uid, message: "Congé posé",
                                     context: context, undo: undoCenter)
        }
        dismiss()
    }

    private func delete() {
        isClosed = true
        if let id = entryID { PlanningActions.deleteLeave(id, context: context, undo: undoCenter) }
        dismiss()
    }
}
