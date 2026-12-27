import SwiftUI
import SwiftData

/// Module appointments : une phrase, et le rendez-vous est au planning. L'horloge montre le prochain.
struct AppointmentsView: View {
    var body: some View {
        ArgentScreen(title: "Mes rendez-vous", needsRate: false, hasAmounts: false) { (ctx: ArgentContext) in
            AppointmentsBody(ctx: ctx)
        }
    }
}

private struct AppointmentsBody: View {
    @Environment(\.modelContext) private var context
    @Environment(\.palette) private var palette
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @AppStorage(AppointmentLead.key) private var lead: Int = AppointmentLead.hour.rawValue
    let ctx: ArgentContext

    @State private var line: String = ""
    @State private var added: Int = 0
    /// Les séries dépliées.
    @State private var opened: Set<String> = []
    @State private var edited: AppointmentDraft? = nil
    @FocusState private var isTyping: Bool

    var body: some View {
        let facts: AppFacts = ctx.facts.withClassDays(from: ctx.now, days: 30, calendar: ctx.calendar)
        let list: [ShiftFact] = Appointments.upcoming(facts.shifts, now: ctx.now)
        PLTHeroScreen(title: "Mes rendez-vous") {
            if let next = list.first {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    PLTHeroCaption(next.note)
                    PLTHeroFigure(Appointments.when(next, now: ctx.now, calendar: ctx.calendar))
                    PLTHeroCaption("\(DonneesText.capitalized(DonneesText.day(next.start, calendar: ctx.calendar))), \(Appointments.hours(next.start, next.end, calendar: ctx.calendar))")
                    AppointmentClock(startMinutes: QuoText.minutesOfDay(next.start, calendar: ctx.calendar), minutes: next.minutes, symbol: PersonalMoment.symbol(next.note))
                        .frame(maxWidth: .infinity)
                        .padding(.top, Theme.Spacing.s)
                }
            } else {
                ToolHeadline("T'as quoi de prévu ?")
            }
        } content: {
            entry(facts: facts, isEmpty: list.isEmpty)
            if !list.isEmpty {
                let lines: [Appointments.Line] = Appointments.lines(list, opened: opened) { Appointments.clash(id: $0.id, start: $0.start, end: $0.end, facts: facts, calendar: ctx.calendar) != nil }
                PLTListGroup {
                    ForEach(lines) { (line: Appointments.Line) in
                        switch line {
                        case .one(let one): row(one, facts: facts, isLast: line.id == lines.last?.id)
                        case .more(let name, let count, let last): more(name, count: count, last: last, isLast: line.id == lines.last?.id)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    PLTSectionHeader(title: "Rappel")
                    DOFlowLayout {
                        ForEach(AppointmentLead.allCases) { (one: AppointmentLead) in DOPill(title: one.title, isOn: lead == one.rawValue) { lead = one.rawValue } }
                    }
                }
            }
        }
        .sensoryFeedback(.success, trigger: added)
        .onChange(of: lead) { (_: Int, _: Int) in Task { await ModuleReminderSync.appointments(facts: ctx.facts) } }
        .sheet(item: $edited) { (draft: AppointmentDraft) in AppointmentSheet(draft: draft, save: save, count: PlanningActions.shift(draft.id, context: context) == nil ? 0 : max(1, series(draft.id).count), remove: { (isAll: Bool) in remove(draft.id, isAll: isAll) }) }
    }

    // MARK: Une phrase

    private func entry(facts: AppFacts, isEmpty: Bool) -> some View {
        let read: PersonalMoment? = PersonalMoment.read(line, now: ctx.now, calendar: ctx.calendar)
        let clash: ShiftFact? = read.flatMap { Appointments.clash(id: nil, start: $0.start, end: $0.end, facts: facts, calendar: ctx.calendar) }
        return PLTCard {
            HStack(spacing: Theme.Spacing.s) {
                PLTTextField("Dentiste jeudi 15h", text: $line)
                    .textFieldStyle(.plt)
                    .focused($isTyping)
                    .submitLabel(.done)
                    .onSubmit { submit(read) }
                    .accessibilityLabel("Nouveau rendez-vous")
                Button { submit(read) } label: {
                    Image(systemName: "plus")
                        .font(.headline)
                        .foregroundStyle(palette.accentOn)
                        .frame(width: 48, height: 48)
                        .background(palette.accent, in: Circle())
                }
                .buttonStyle(.pltTap)
                .disabled(line.trimmingCharacters(in: .whitespaces).isEmpty)
                .opacity(line.trimmingCharacters(in: .whitespaces).isEmpty ? 0.4 : 1)
                .accessibilityLabel("Ajouter le rendez-vous")
            }
            if let moment = read {
                Label("\(moment.title(calendar: ctx.calendar)), \(Appointments.hours(moment.start, moment.end, calendar: ctx.calendar))",
                      systemImage: PersonalMoment.symbol(moment.name))
                    .font(.subheadline)
                    .foregroundStyle(palette.textPrimary)
                if let taken = clash {
                    Label(DonneesText.capitalized(Appointments.clashText(taken)), systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(palette.warning)
                }
            } else if !line.isEmpty, let missing = PersonalMoment.missing(line) {
                Text(missing).font(.footnote).foregroundStyle(palette.textSecondary)
            } else if isEmpty && line.isEmpty {
                DOFlowLayout {
                    ForEach(["Dentiste", "Coiffeur", "Sport", "Resto"], id: \.self) { (name: String) in
                        DOPill(title: name) {
                            line = name + " "
                            isTyping = true
                        }
                    }
                }
            }
        }
        .pltAnimation(.snappy, value: read)
    }

    /// Il manque le jour ou l'heure : la feuille s'ouvre avec le reste déjà rempli.
    private func submit(_ moment: PersonalMoment?) {
        if moment != nil {
            add(moment)
            return
        }
        let name: String = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return }
        let guess: PersonalMoment? = [" 10h", " demain", " demain 10h"].lazy.compactMap { PersonalMoment.read(name + $0, now: ctx.now, calendar: ctx.calendar) }.first
        let tomorrow: Date = ctx.calendar.date(byAdding: .day, value: 1, to: ctx.calendar.startOfDay(for: ctx.now)) ?? ctx.now
        let start: Date = guess?.start ?? ctx.calendar.date(bySettingHour: 10, minute: 0, second: 0, of: tomorrow) ?? tomorrow
        edited = AppointmentDraft(id: UUID(), name: guess?.name ?? DonneesText.capitalized(name), start: start, minutes: guess.map { max(15, Int($0.end.timeIntervalSince($0.start)) / 60) } ?? 60)
    }

    private func add(_ moment: PersonalMoment?) {
        guard let moment = moment else { return }
        ModuleStore.turnOn(Appointments.moduleID)
        PlanningActions.add(moment.shifts, message: "\(moment.name) au planning", context: context, undo: undoCenter)
        line = ""
        added += 1
        ModulePermissions.ask(for: Appointments.moduleID)
    }

    // MARK: La liste

    private func row(_ one: ShiftFact, facts: AppFacts, isLast: Bool) -> some View {
        let clash: ShiftFact? = Appointments.clash(id: one.id, start: one.start, end: one.end, facts: facts, calendar: ctx.calendar)
        let detail: String = "\(DonneesText.capitalized(DonneesText.nearDay(one.start, calendar: ctx.calendar))), \(Appointments.hours(one.start, one.end, calendar: ctx.calendar))"
        return Button { edited = AppointmentDraft(id: one.id, name: one.note, start: one.start, minutes: max(15, one.minutes)) } label: {
            PLTRow(symbol: clash == nil ? PersonalMoment.symbol(one.note) : "exclamationmark.triangle.fill", tone: clash == nil ? .accent : .danger, title: one.note,
                   subtitle: clash.map { "\(detail), \(Appointments.clashText($0))" } ?? detail, showsSeparator: !isLast)
        }
        .buttonStyle(.pltRow)
        .pltSwipeActions([PLTSwipeAction(title: "Supprimer", symbol: "trash", isDestructive: true) { remove(one.id) }])
    }

    private func more(_ name: String, count: Int, last: Date, isLast: Bool) -> some View {
        Button { withAnimation(.snappy) { _ = opened.insert(DonneesText.fold(name)) } } label: {
            PLTRow(symbol: "chevron.down", tone: .neutral, title: "\(name), encore \(count)", subtitle: "Jusqu'au \(DonneesText.day(last, calendar: ctx.calendar))", showsSeparator: !isLast)
        }
        .buttonStyle(.pltRow)
    }

    private func series(_ id: UUID) -> [ShiftFact] {
        guard let one = ctx.facts.shifts.first(where: { $0.id == id }) else { return [] }
        return Appointments.series(of: one, in: ctx.facts.shifts, now: ctx.now)
    }

    private func save(_ draft: AppointmentDraft) {
        guard let shift = PlanningActions.shift(draft.id, context: context) else {
            add(PersonalMoment(name: draft.name.trimmingCharacters(in: .whitespacesAndNewlines), start: draft.start,
                               end: draft.start.addingTimeInterval(Double(draft.minutes) * 60), isGuessedEnd: false))
            return
        }
        shift.note = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        shift.start = draft.start
        shift.end = draft.start.addingTimeInterval(Double(draft.minutes) * 60)
        context.saveOrReport()
    }

    private func remove(_ id: UUID, isAll: Bool = false) {
        guard let shift = PlanningActions.shift(id, context: context) else { return }
        if isAll {
            let all: [PlannedShift] = series(id).compactMap { PlanningActions.shift($0.id, context: context) }
            PlanningActions.delete(all, message: "\(shift.note), \(all.count) fois supprimées", context: context, undo: undoCenter)
            return
        }
        PlanningActions.delete(shift, context: context, undo: undoCenter)
    }
}

struct AppointmentDraft: Identifiable, Equatable {
    let id: UUID
    var name: String
    var start: Date
    var minutes: Int
}

private struct AppointmentSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: AppointmentDraft
    @State private var isRemoving: Bool = false
    let save: (AppointmentDraft) -> Void
    /// Combien de fois ce moment revient, celle-là comprise.
    let count: Int
    let remove: (Bool) -> Void

    init(draft: AppointmentDraft, save: @escaping (AppointmentDraft) -> Void, count: Int, remove: @escaping (Bool) -> Void) {
        _draft = State(initialValue: draft)
        self.save = save
        self.count = count
        self.remove = remove
    }

    var body: some View {
        let lengths: [Int] = Array(Set(Appointments.durations + [draft.minutes])).sorted()
        NavigationStack {
            PLTScreen(title: "Rendez-vous") {
                PLTCard {
                    PLTTextField("Dentiste", text: $draft.name).textFieldStyle(.plt).accessibilityLabel("Nom")
                    DatePicker("Quand", selection: $draft.start).frame(minHeight: 44)
                    PLTPickerRow("Durée", selection: $draft.minutes) {
                        ForEach(lengths, id: \.self) { (length: Int) in Text(Formatting.duration(minutes: length)).tag(length) }
                    }
                }
                Button("Enregistrer") {
                    save(draft)
                    dismiss()
                }
                .buttonStyle(.pltPrimary)
                .disabled(draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if count > 0 {
                Button("Supprimer", role: .destructive) { isRemoving = true }
                    .buttonStyle(.pltText)
                    .confirmationDialog("Supprimer ce rendez-vous ?", isPresented: $isRemoving, titleVisibility: .visible) {
                        Button(count > 1 ? "Seulement celui-là" : "Supprimer", role: .destructive) {
                            remove(false)
                            dismiss()
                        }
                        if count > 1 {
                            Button("Les \(count) à venir", role: .destructive) {
                                remove(true)
                                dismiss()
                            }
                        }
                    }
                }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } } }
        }
    }
}
