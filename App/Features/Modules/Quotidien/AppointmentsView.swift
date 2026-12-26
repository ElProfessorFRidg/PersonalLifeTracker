import SwiftUI
import SwiftData

/// Module appointments : une phrase, et le rendez-vous est au planning. L'horloge montre le prochain.
struct AppointmentsView: View {
    var body: some View {
        ArgentScreen(title: "Mes rendez-vous", needsRate: false) { (ctx: ArgentContext) in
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
                PLTListGroup {
                    ForEach(list) { (one: ShiftFact) in row(one, facts: facts, isLast: one.id == list.last?.id) }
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
        .sheet(item: $edited) { (draft: AppointmentDraft) in AppointmentSheet(draft: draft, save: save, remove: { remove(draft.id) }) }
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
                    .onSubmit { add(read) }
                    .accessibilityLabel("Nouveau rendez-vous")
                Button { add(read) } label: {
                    Image(systemName: "plus")
                        .font(.headline)
                        .foregroundStyle(palette.accentOn)
                        .frame(width: 48, height: 48)
                        .background(palette.accent, in: Circle())
                }
                .buttonStyle(.pltTap)
                .disabled(read == nil)
                .opacity(read == nil ? 0.4 : 1)
                .accessibilityLabel("Ajouter le rendez-vous")
            }
            if let moment = read {
                Label("\(moment.name), \(DonneesText.day(moment.start, calendar: ctx.calendar)), \(Appointments.hours(moment.start, moment.end, calendar: ctx.calendar))",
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
        .animation(.snappy, value: read)
    }

    private func add(_ moment: PersonalMoment?) {
        guard let moment = moment else { return }
        ModuleStore.turnOn(Appointments.moduleID)
        PlanningActions.add([moment.shift], message: "\(moment.name) au planning", context: context, undo: undoCenter)
        line = ""
        added += 1
        ModulePermissions.ask(for: Appointments.moduleID)
    }

    // MARK: La liste

    private func row(_ one: ShiftFact, facts: AppFacts, isLast: Bool) -> some View {
        let clash: ShiftFact? = Appointments.clash(id: one.id, start: one.start, end: one.end, facts: facts, calendar: ctx.calendar)
        let detail: String = "\(DonneesText.capitalized(DonneesText.day(one.start, calendar: ctx.calendar))), \(Appointments.hours(one.start, one.end, calendar: ctx.calendar))"
        return Button { edited = AppointmentDraft(id: one.id, name: one.note, start: one.start, minutes: max(15, one.minutes)) } label: {
            PLTRow(symbol: clash == nil ? PersonalMoment.symbol(one.note) : "exclamationmark.triangle.fill", tone: clash == nil ? .accent : .danger, title: one.note,
                   subtitle: clash.map { "\(detail), \(Appointments.clashText($0))" } ?? detail, showsSeparator: !isLast)
        }
        .buttonStyle(.pltRow)
        .pltSwipeActions([PLTSwipeAction(title: "Supprimer", symbol: "trash", isDestructive: true) { remove(one.id) }])
    }

    private func save(_ draft: AppointmentDraft) {
        guard let shift = PlanningActions.shift(draft.id, context: context) else { return }
        shift.note = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        shift.start = draft.start
        shift.end = draft.start.addingTimeInterval(Double(draft.minutes) * 60)
        context.saveOrReport()
    }

    private func remove(_ id: UUID) {
        guard let shift = PlanningActions.shift(id, context: context) else { return }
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
    let remove: () -> Void

    init(draft: AppointmentDraft, save: @escaping (AppointmentDraft) -> Void, remove: @escaping () -> Void) {
        _draft = State(initialValue: draft)
        self.save = save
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
                Button("Supprimer", role: .destructive) { isRemoving = true }
                    .buttonStyle(.pltText)
                    .confirmationDialog("Supprimer ce rendez-vous ?", isPresented: $isRemoving, titleVisibility: .visible) {
                        Button("Supprimer", role: .destructive) {
                            remove()
                            dismiss()
                        }
                    }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } } }
        }
    }
}
