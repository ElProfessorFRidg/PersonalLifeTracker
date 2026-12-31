import SwiftUI
import SwiftData

/// Module homework : une ligne tapée suffit, la matière et le jour viennent de l'emploi du temps.
struct HomeworkView: View {
    var body: some View {
        FactsReader { (facts: AppFacts) in HomeworkBody(facts: facts) }
    }
}

private struct HomeworkBody: View {
    @Environment(\.palette) private var palette
    @Environment(\.modelContext) private var context
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    let facts: AppFacts

    @State private var data: HomeworkData = HomeworkData.load()
    @State private var classes: [ClassSlot] = []
    /// Les leçons de conduite, déjà prises.
    @State private var lessons: [ShiftFact] = []
    @State private var line: String = ""
    @State private var subject: String? = nil
    @State private var due: Date? = nil
    /// Nil : la durée devinée, une heure pour un contrôle.
    @State private var minutes: Int? = nil
    @State private var grades: GradesData = GradesData.load()
    @State private var picksDay: Bool = false
    /// Cochés à l'instant : le trait se tire avant que la ligne parte.
    @State private var struck: Set<String> = []
    @State private var flights: Int = 0
    @State private var edited: Homework? = nil
    @FocusState private var isTyping: Bool

    private var calendar: Calendar { return Calendar.current }

    var body: some View {
        let now: Date = Date()
        let open: [Homework] = Homeworks.open(data)
        PLTHeroScreen(title: "Devoirs", tone: .study) {
            if let first = open.first {
                HomeworkPile(items: open, now: now, calendar: calendar, flights: flights)
                Button("C'est fait") { finish(first) }
                    .buttonStyle(.pltPrimary)
                    .accessibilityLabel("C'est fait, \(first.title)")
            } else {
                ToolHeadline(Homeworks.done(data).isEmpty ? "T'as quoi à rendre ?" : "Tout est fait")
                    .overlay { if flights > 0 { HomeworkPile(items: [], now: now, calendar: calendar, flights: flights) } }
            }
        } content: {
            if let first = open.first { moment(first, now: now) }
            entry(now: now)
            ForEach(groups(Array(open.dropFirst()))) { (group: DayGroup) in
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    PLTSectionHeader(title: Homeworks.dueText(group.day, now: now, calendar: calendar))
                    PLTListGroup {
                        ForEach(group.items) { (item: Homework) in row(item, isLast: item.id == group.items.last?.id) }
                    }
                }
            }
            finished
        }
        .onAppear {
            classes = ClassDayReader.classes(facts: facts, from: now, days: Homeworks.horizonDays, calendar: calendar)
            lessons = AppFacts().withOwnTimes().shifts + LivedShifts.likely(facts, from: now, days: Homeworks.horizonDays, now: now, calendar: calendar)
            grades = GradesData.load()
            // Un devoir a pu être coché depuis la concentration.
            data = Homeworks.trimmed(HomeworkData.load(), now: now)
        }
        .onChange(of: data) { (_: HomeworkData, value: HomeworkData) in
            value.save()
            Task {
                await ModuleReminderSync.homework(facts: facts)
                await QuotidienReminders.sync("morning_brief", facts: facts)
            }
        }
        .sheet(item: $edited) { (item: Homework) in
            HomeworkEditSheet(item: item, subjects: Homeworks.subjects(classes: classes, items: data.items), remove: { remove(item) }) { (next: Homework) in
                guard let index = data.items.firstIndex(where: { $0.id == next.id }) else { return }
                withAnimation(.snappy) { data.items[index] = next }
            }
        }
        .sensoryFeedback(.success, trigger: flights)
        .sensoryFeedback(.selection, trigger: struck) { (old: Set<String>, new: Set<String>) in new.count > old.count }
    }

    // MARK: Le bon moment

    @ViewBuilder
    private func moment(_ item: Homework, now: Date) -> some View {
        if let booked = facts.shifts.first(where: { $0.activity == .personal && $0.note == item.title && $0.end > now }) {
            PLTListGroup {
                focus(item)
                PLTRow(symbol: "checkmark.circle.fill", title: Homeworks.momentText(DateInterval(start: booked.start, end: booked.end), now: now, calendar: calendar),
                       value: "Réservé", showsSeparator: false)
            }
        } else if let free = Homeworks.moments([item], shifts: facts.shifts + lessons, classes: classes, now: now, calendar: calendar)[item.id] {
            PLTListGroup {
                focus(item)
                Button { reserve(item, free) } label: {
                    PLTRow(symbol: "clock", title: Homeworks.momentText(free, now: now, calendar: calendar), value: "Réserver", showsSeparator: false)
                }
                .buttonStyle(.pltRow)
            }
        } else if Homeworks.daysLeft(item, now: now, calendar: calendar) > 0 {
            PLTListGroup { focus(item) }
            PLTBanner(kind: .warning, title: "Aucun trou de \(Formatting.duration(minutes: item.minutes)) d'ici là")
        }
    }

    @ViewBuilder
    private func focus(_ item: Homework) -> some View {
        // Un contrôle dans une matière déjà notée : la note à viser.
        if let goal = Grades.goalText(item, data: grades) { ToolRow(Grades.moduleID, title: goal) { GradesView() } }
        ToolRow("focus", title: "S'y mettre maintenant", value: Formatting.duration(minutes: item.minutes)) { FocusTimerView(homework: item) }
    }

    private func reserve(_ item: Homework, _ free: DateInterval) {
        guard SessionControls.acceptsTap() else { return }
        let shift: PlannedShift = PlannedShift(start: free.start, end: free.end, activity: .personal, source: StudySlotsRules.reservedSource, note: item.title)
        context.insert(shift)
        context.saveOrReport()
        let uid: UUID = shift.uid
        let ctx: ModelContext = context
        undoCenter?.register(message: "Créneau réservé") {
            let all: [PlannedShift] = (try? ctx.fetch(FetchDescriptor<PlannedShift>(predicate: #Predicate<PlannedShift> { $0.uid == uid }))) ?? []
            for one in all { ctx.delete(one) }
            ctx.saveOrReport()
        }
    }

    // MARK: Ajouter

    private struct Draft {
        let subject: String?
        let due: Date
        let text: String
        var isEmpty: Bool { return text.isEmpty }
    }

    /// Ce que tu choisis passe devant ce que la ligne dit, qui passe devant ce que l'emploi du temps devine.
    private func draft(_ subjects: [String], now: Date) -> Draft {
        let reading: Homeworks.Reading = Homeworks.read(line, subjects: subjects, now: now, calendar: calendar)
        let name: String? = subject.map { $0.isEmpty ? nil : $0 } ?? reading.subject ?? Homeworks.currentSubject(classes: classes, now: now)
        return Draft(subject: name, due: due ?? reading.due ?? Homeworks.guessedDue(name, classes: classes, now: now, calendar: calendar),
                     text: reading.text.isEmpty ? line.trimmingCharacters(in: .whitespacesAndNewlines) : reading.text)
    }

    private func entry(now: Date) -> some View {
        let subjects: [String] = Homeworks.subjects(classes: classes, items: data.items)
        let next: Draft = draft(subjects, now: now)
        return PLTCard {
            HStack(spacing: Theme.Spacing.s) {
                PLTTextField("Maths ex 12 pour jeudi", text: $line)
                    .textFieldStyle(.plt)
                    .focused($isTyping)
                    .submitLabel(.done)
                    .onSubmit { add(next) }
                    .accessibilityLabel("Nouveau devoir")
                Button { add(next) } label: {
                    Image(systemName: "plus")
                        .font(.headline)
                        .foregroundStyle(palette.accentOn)
                        .frame(width: 48, height: 48)
                        .background(palette.accent, in: Circle())
                }
                .buttonStyle(.pltTap)
                .disabled(next.isEmpty)
                .opacity(next.isEmpty ? 0.4 : 1)
                .accessibilityLabel("Ajouter le devoir")
            }
            DOFlowLayout {
                if !subjects.isEmpty {
                    Menu {
                        ForEach(subjects.prefix(20), id: \.self) { (name: String) in Button(name) { subject = name } }
                        Button("Aucune matière") { subject = "" }
                    } label: { choice(next.subject ?? "Matière", "book.closed.fill", isKnown: next.subject != nil) }
                }
                Menu {
                    ForEach(next.subject.map { Homeworks.nextClasses($0, classes: classes, now: now, calendar: calendar) } ?? [], id: \.self) { (day: Date) in
                        Button("Cours \(Homeworks.dueText(day, now: now, calendar: calendar).lowercased())") { due = day }
                    }
                    Button("Demain") { due = Homeworks.guessedDue(nil, classes: [], now: now, calendar: calendar) }
                    Button("Un autre jour") { withAnimation(.snappy) { picksDay = true } }
                } label: { choice(Homeworks.dueText(next.due, now: now, calendar: calendar), "calendar", isKnown: true) }
                Menu {
                    ForEach(Homeworks.lengths, id: \.self) { (length: Int) in Button(Formatting.duration(minutes: length)) { minutes = length } }
                } label: { choice(Formatting.duration(minutes: minutes ?? Homeworks.guessedMinutes(line)), "timer", isKnown: true) }
            }
            .buttonStyle(.pltTap)
            .animation(.snappy(duration: 0.2), value: line)
            if picksDay {
                DatePicker("Jour", selection: Binding<Date>(get: { next.due }, set: { due = calendar.startOfDay(for: $0) }), in: now..., displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .transition(.opacity)
            }
        }
    }

    private func choice(_ title: String, _ symbol: String, isKnown: Bool) -> some View {
        HStack(spacing: Theme.Spacing.xs) {
            Image(systemName: symbol).font(.caption.weight(.bold)).accessibilityHidden(true)
            Text(title).font(.subheadline.weight(.semibold)).lineLimit(1).contentTransition(.interpolate)
        }
        .foregroundStyle(isKnown ? palette.textPrimary : palette.textSecondary)
        .padding(.horizontal, Theme.Spacing.m)
        .frame(minHeight: 44)
        .background(palette.fill, in: Capsule())
        .contentShape(Capsule())
    }

    private func add(_ next: Draft) {
        if next.isEmpty { return }
        ModulePermissions.use("homework")
        withAnimation(.spring(duration: 0.45, bounce: 0.25)) {
            data.items.append(Homework(subject: next.subject ?? "", text: next.text, due: calendar.startOfDay(for: next.due), minutes: minutes ?? Homeworks.guessedMinutes(line)))
            picksDay = false
        }
        line = ""
        subject = nil
        due = nil
        minutes = nil
    }

    // MARK: La suite de la pile

    private struct DayGroup: Identifiable {
        let day: Date
        let items: [Homework]
        var id: Date { return day }
    }

    private func groups(_ items: [Homework]) -> [DayGroup] {
        return Dictionary(grouping: items, by: { calendar.startOfDay(for: $0.due) }).map { DayGroup(day: $0.key, items: $0.value) }.sorted { $0.day < $1.day }
    }

    private func row(_ item: Homework, isLast: Bool) -> some View {
        let isDone: Bool = item.doneAt != nil || struck.contains(item.id)
        return HStack(spacing: Theme.Spacing.xs) {
            Button { item.doneAt == nil ? strike(item) : reopen(item) } label: {
                Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(isDone ? palette.study : palette.textSecondary)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.pltTap)
            .accessibilityLabel(isDone ? "Remettre à faire, \(item.title)" : "Fait, \(item.title)")
            Button { edited = item } label: {
                VStack(alignment: .leading, spacing: 2) {
                    if !item.subject.isEmpty { Text(item.subject).font(.body.weight(.semibold)).foregroundStyle(isDone ? palette.textSecondary : palette.textPrimary).modifier(PenStrike(isDone: isDone)) }
                    if !item.text.isEmpty {
                        Text(item.text).font(item.subject.isEmpty ? .body.weight(.semibold) : .subheadline)
                            .foregroundStyle(item.subject.isEmpty && !isDone ? palette.textPrimary : palette.textSecondary)
                            .modifier(PenStrike(isDone: isDone, delay: item.subject.isEmpty ? 0 : 0.14))
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pltTap)
            .accessibilityHint("Modifier")
            if !isDone { Text(Formatting.duration(minutes: item.minutes)).font(.subheadline.monospacedDigit()).foregroundStyle(palette.textSecondary) }
        }
        .padding(.leading, Theme.Spacing.s)
        .padding(.trailing, Theme.Spacing.m)
        .padding(.vertical, Theme.Spacing.xs)
        .overlay(alignment: .bottom) { if !isLast { DODivider() } }
        .pltSwipeActions([PLTSwipeAction(title: "Supprimer", symbol: "trash", isDestructive: true) { remove(item) }])
    }

    @ViewBuilder
    private var finished: some View {
        let done: [Homework] = Array(Homeworks.done(data).prefix(5))
        if !done.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                PLTSectionHeader(title: "Faits")
                PLTListGroup {
                    ForEach(done) { (item: Homework) in row(item, isLast: item.id == done.last?.id) }
                }
            }
        }
    }

    // MARK: Gestes

    private func finish(_ item: Homework) {
        guard SessionControls.acceptsTap(), let index = data.items.firstIndex(where: { $0.id == item.id }) else { return }
        flights += 1
        withAnimation(.spring(duration: 0.45, bounce: 0.2)) { data.items[index].doneAt = Date() }
        undoCenter?.register(message: "Devoir fait") {
            $data.undo { (all: inout HomeworkData) in
                guard let index = all.items.firstIndex(where: { $0.id == item.id }) else { return }
                all.items[index].doneAt = nil
            }
        }
    }

    /// Le trait d'abord, puis la ligne rejoint « Faits ».
    private func strike(_ item: Homework) {
        guard struck.insert(item.id).inserted else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(420))
            struck.remove(item.id)
            guard let index = data.items.firstIndex(where: { $0.id == item.id }) else { return }
            withAnimation(.snappy) { data.items[index].doneAt = Date() }
        }
    }

    private func reopen(_ item: Homework) {
        guard let index = data.items.firstIndex(where: { $0.id == item.id }) else { return }
        withAnimation(.snappy) { data.items[index].doneAt = nil }
    }

    private func remove(_ item: Homework) {
        guard let index = data.items.firstIndex(where: { $0.id == item.id }) else { return }
        withAnimation(.snappy) { _ = data.items.remove(at: index) }
        undoCenter?.register(message: "Devoir supprimé") {
            $data.undo { $0.items.insert(item, at: min(index, $0.items.count)) }
        }
    }
}

private struct HomeworkEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Homework
    let subjects: [String]
    let save: (Homework) -> Void
    let remove: () -> Void

    init(item: Homework, subjects: [String], remove: @escaping () -> Void, save: @escaping (Homework) -> Void) {
        self.remove = remove
        _draft = State(initialValue: item)
        self.subjects = subjects
        self.save = save
    }

    var body: some View {
        NavigationStack {
            PLTScreen(title: "Devoir") {
                PLTCard {
                    PLTTextField("Matière", text: $draft.subject).textFieldStyle(.plt).accessibilityLabel("Matière")
                    if !subjects.isEmpty {
                        DOFlowLayout {
                            ForEach(subjects.prefix(6), id: \.self) { (name: String) in DOPill(title: name, isOn: draft.subject == name) { draft.subject = name } }
                        }
                    }
                    PLTTextField("À faire", text: $draft.text, axis: .vertical).textFieldStyle(.plt).accessibilityLabel("À faire")
                    DatePicker("Pour le", selection: $draft.due, displayedComponents: .date).frame(minHeight: 44)
                    PLTPickerRow("Durée", selection: $draft.minutes) {
                        ForEach(Homeworks.lengths, id: \.self) { (length: Int) in Text(Formatting.duration(minutes: length)).tag(length) }
                    }
                }
                Button("Enregistrer") {
                    draft.due = Calendar.current.startOfDay(for: draft.due)
                    save(draft)
                    dismiss()
                }
                .buttonStyle(.pltPrimary)
                .disabled((draft.subject + draft.text).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("Supprimer", role: .destructive) {
                    remove()
                    dismiss()
                }
                .buttonStyle(.pltText)
                .frame(maxWidth: .infinity)
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } } }
        }
    }
}

/// Un trait de stylo, de gauche à droite. En très grand texte, le barré du système, qui suit les lignes.
private struct PenStrike: ViewModifier {
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    let isDone: Bool
    var delay: Double = 0

    func body(content: Content) -> some View {
        content
            // Fait, une ligne suffit, et le trait tombe toujours sur les mots.
            .lineLimit(isDone && !typeSize.isAccessibilitySize ? 1 : nil)
            .strikethrough(isDone && typeSize.isAccessibilitySize, color: palette.study)
            .overlay {
                if !typeSize.isAccessibilitySize {
                    Capsule().fill(palette.study).frame(height: 2)
                        .scaleEffect(x: isDone ? 1 : 0, anchor: .leading)
                        .pltAnimation(.easeOut(duration: 0.2).delay(isDone ? delay : 0), value: isDone)
                }
            }
    }
}
