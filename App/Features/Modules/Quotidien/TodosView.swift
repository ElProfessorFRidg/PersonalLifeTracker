import SwiftUI
import SwiftData

/// Module todos : une phrase, et l'app y pense à ta place, à un moment où t'es libre.
struct TodosView: View {
    var body: some View {
        FactsReader { (facts: AppFacts) in TodosBody(facts: facts.withClassDays(from: Date(), days: 15, calendar: Calendar.current)) }
    }
}

private struct TodosBody: View {
    @Environment(\.palette) private var palette
    @Environment(\.scenePhase) private var scenePhase
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    let facts: AppFacts

    @State private var data: TodosData = TodosData.load()
    @State private var line: String = ""
    @State private var throwCount: Int = 0
    /// Cochées à l'instant : la coche se voit avant que la ligne parte.
    @State private var checked: Set<String> = []
    @State private var edited: Todo? = nil
    /// Accès à Rappels refusé.
    @State private var isRefused: Bool = false
    @FocusState private var isTyping: Bool

    private var calendar: Calendar { return Calendar.current }

    var body: some View {
        let now: Date = Date()
        let groups: [Todos.Group] = Todos.groups(data, now: now, calendar: calendar)
        let first: Todo? = groups.first?.items.first
        PLTHeroScreen(title: "À faire") {
            if let first = first {
                TodoBasket(next: first, detail: Todos.summary(first, facts: facts, now: now, calendar: calendar), balls: Todos.tossed(data, now: now, calendar: calendar), throwCount: throwCount)
                Button("C'est fait") { finish(first) }
                    .buttonStyle(.pltPrimary)
                    .accessibilityLabel("C'est fait, \(first.text)")
            } else {
                ToolHeadline(data.items.isEmpty && data.tosses.isEmpty ? "Faut penser à quoi ?" : "Plus rien à faire")
                TodoBasket(next: nil, detail: nil, balls: Todos.tossed(data, now: now, calendar: calendar), throwCount: throwCount)
            }
        } content: {
            entry(now: now, isEmpty: groups.isEmpty)
            ForEach(groups) { (group: Todos.Group) in
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    PLTSectionHeader(title: group.title)
                    PLTListGroup {
                        ForEach(group.items) { (item: Todo) in row(item, now: now, isLast: item.id == group.items.last?.id) }
                    }
                }
            }
            finished(now: now)
            phoneList
        }
        // Un rappel ajouté ou coché dans Rappels arrive pendant que l'écran est ouvert.
        .onReceive(NotificationCenter.default.publisher(for: .pltTodosSynced)) { _ in
            let saved: TodosData = TodosData.load()
            if saved != data { withAnimation(.snappy) { data = saved } }
        }
        .onAppear { data = Todos.trimmed(TodosData.load(), now: now) }
        // Cochée depuis la notification pendant que l'écran était ouvert.
        .onChange(of: scenePhase) { (_: ScenePhase, phase: ScenePhase) in
            if phase != .active { return }
            let saved: TodosData = TodosData.load()
            if saved != data { withAnimation(.snappy) { data = saved } }
        }
        .onChange(of: data) { (_: TodosData, value: TodosData) in
            if value != TodosData.load() { value.save() }
            Task { await TodoReminder.changed(facts: facts) }
        }
        .sheet(item: $edited) { (item: Todo) in
            TodoEditSheet(item: item, save: { (next: Todo) in
                guard let index = data.items.firstIndex(where: { $0.id == next.id }) else { return }
                withAnimation(.snappy) { data.items[index] = next }
            }, remove: { remove(item) })
        }
        .sensoryFeedback(.success, trigger: throwCount)
    }

    // MARK: Une phrase

    private static let moments: [String] = ["Aujourd'hui", "Demain", "Samedi", "En arrivant au taf", "En sortant du taf"]

    private func entry(now: Date, isEmpty: Bool) -> some View {
        let read: Todo? = Todos.read(SpokenNumbers.digits(line), now: now, calendar: calendar)
        let isDated: Bool = read.map { $0.day != nil || $0.cue != nil } ?? false
        return PLTCard {
            HStack(spacing: Theme.Spacing.s) {
                PLTTextField("Rendre les clés vendredi", text: $line)
                    .textFieldStyle(.plt)
                    .focused($isTyping)
                    .submitLabel(.done)
                    .onSubmit { add(read) }
                    .accessibilityLabel("Nouvelle chose à faire")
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
                .accessibilityLabel("Ajouter")
            }
            if let item = read {
                if isDated {
                    Label(Todos.summary(item, facts: facts, now: now, calendar: calendar), systemImage: "bell.fill")
                        .font(.subheadline)
                        .foregroundStyle(palette.textPrimary)
                        .contentTransition(.interpolate)
                } else {
                    DOFlowLayout {
                        ForEach(TodosBody.moments, id: \.self) { (moment: String) in
                            DOPill(title: moment) { line = line.trimmingCharacters(in: .whitespaces) + " " + moment.lowercased() }
                        }
                    }
                }
            }
        }
        .pltAnimation(.snappy, value: read == nil)
        .pltAnimation(.snappy, value: isDated)
    }

    private func add(_ item: Todo?) {
        guard let item = item else { return }
        ModuleStore.turnOn(Todos.moduleID)
        withAnimation(.spring(duration: 0.45, bounce: 0.25)) { data.items.append(item) }
        line = ""
        if item.day != nil || item.cue != nil { ModulePermissions.ask(for: Todos.moduleID) }
    }

    // MARK: La liste

    private func row(_ item: Todo, now: Date, isLast: Bool) -> some View {
        let isDone: Bool = item.doneAt != nil || checked.contains(item.id)
        return HStack(spacing: Theme.Spacing.xs) {
            Button { item.doneAt == nil ? check(item) : reopen(item) } label: {
                Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(isDone ? palette.accent : palette.textSecondary)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.pltTap)
            .accessibilityLabel(isDone ? "Remettre à faire, \(item.text)" : "Fait, \(item.text)")
            Button { edited = item } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.text)
                        .font(.body.weight(.semibold))
                        .strikethrough(isDone, color: palette.textSecondary)
                        .foregroundStyle(isDone ? palette.textSecondary : palette.textPrimary)
                    if !isDone, let detail = Todos.detail(item, facts: facts, now: now, calendar: calendar) {
                        Text(detail).font(.subheadline.monospacedDigit()).foregroundStyle(palette.textSecondary)
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pltTap)
            .accessibilityHint("Modifier")
        }
        .padding(.leading, Theme.Spacing.s)
        .padding(.trailing, Theme.Spacing.m)
        .padding(.vertical, Theme.Spacing.xs)
        .overlay(alignment: .bottom) { if !isLast { DODivider() } }
        .pltSwipeActions(actions(item, now: now))
    }

    private func actions(_ item: Todo, now: Date) -> [PLTSwipeAction] {
        let trash: PLTSwipeAction = PLTSwipeAction(title: "Supprimer", symbol: "trash", isDestructive: true) { remove(item) }
        if item.doneAt != nil || item.cue != nil { return [trash] }
        return [PLTSwipeAction(title: "Demain", symbol: "arrow.turn.up.right") { replace(item, with: Todos.postponed(item, now: now, calendar: calendar), message: "Repoussé à demain") }, trash]
    }

    @ViewBuilder
    private func finished(now: Date) -> some View {
        let done: [Todo] = Array(Todos.done(data).prefix(5))
        if !done.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                PLTSectionHeader(title: "Fait")
                PLTListGroup {
                    ForEach(done) { (item: Todo) in row(item, now: now, isLast: item.id == done.last?.id) }
                }
            }
        }
    }

    // MARK: Rappels de l'iPhone

    private var phoneList: some View {
        PLTCard {
            Toggle("Liste « \(PhoneReminders.listName) » de Rappels", isOn: Binding<Bool>(get: { data.phone != nil }, set: { (isOn: Bool) in follow(isOn) }))
                .frame(minHeight: 44)
            if isRefused {
                Button("Autoriser dans les Réglages") { PermissionRequester().openSystemSettings() }
                    .buttonStyle(.pltText)
            }
        }
    }

    private func follow(_ isOn: Bool) {
        guard isOn else {
            data.phone = nil
            isRefused = false
            return
        }
        Task { @MainActor in
            isRefused = await PhoneRemindersSync.connect() == false
            if isRefused { return }
            ModuleStore.turnOn(Todos.moduleID)
            var saved: TodosData = TodosData.load()
            saved.phone = saved.phone ?? [:]
            saved.save()
            data = saved
            await PhoneRemindersSync.run()
        }
    }

    // MARK: Gestes

    private func finish(_ item: Todo) {
        guard SessionControls.acceptsTap() else { return }
        let before: TodosData = data
        throwCount += 1
        withAnimation(.spring(duration: 0.45, bounce: 0.2)) { data = Todos.finish(item.id, in: data, now: Date(), calendar: calendar) }
        restore(before, message: "C'est fait")
    }

    /// La chose revient, et la boulette de papier repart de la corbeille.
    private func restore(_ before: TodosData, message: String) {
        let after: TodosData = data
        undoCenter?.register(message: message) {
            $data.undo { (all: inout TodosData) in
                all.items = ItemRevert.items(before: before.items, after: after.items, now: all.items)
                if after.tosses.count > before.tosses.count, !all.tosses.isEmpty { all.tosses.removeLast() }
            }
        }
    }

    /// La coche d'abord, puis la feuille s'envole.
    private func check(_ item: Todo) {
        guard checked.insert(item.id).inserted else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(320))
            checked.remove(item.id)
            let before: TodosData = data
            throwCount += 1
            withAnimation(.snappy) { data = Todos.finish(item.id, in: data, now: Date(), calendar: calendar) }
            restore(before, message: "C'est fait")
        }
    }

    private func reopen(_ item: Todo) {
        guard let index = data.items.firstIndex(where: { $0.id == item.id }) else { return }
        withAnimation(.snappy) {
            data.items[index].doneAt = nil
            if !data.tosses.isEmpty { data.tosses.removeLast() }
        }
    }

    private func replace(_ item: Todo, with next: Todo, message: String) {
        guard let index = data.items.firstIndex(where: { $0.id == item.id }) else { return }
        withAnimation(.snappy) { data.items[index] = next }
        undoCenter?.register(message: message) {
            $data.undo { (all: inout TodosData) in
                guard let index = all.items.firstIndex(where: { $0.id == item.id }) else { return }
                all.items[index] = item
            }
        }
    }

    private func remove(_ item: Todo) {
        guard let index = data.items.firstIndex(where: { $0.id == item.id }) else { return }
        withAnimation(.snappy) { _ = data.items.remove(at: index) }
        undoCenter?.register(message: "Supprimé") {
            $data.undo { $0.items.insert(item, at: min(index, $0.items.count)) }
        }
    }
}

private struct TodoEditSheet: View {
    private enum Moment: String, CaseIterable, Identifiable {
        case someday = "Un jour"
        case day = "Une date"
        case arriving = "En arrivant au taf"
        case leaving = "En sortant du taf"
        var id: String { return rawValue }
    }

    @Environment(\.dismiss) private var dismiss
    @State private var draft: Todo
    @State private var moment: Moment
    @State private var date: Date
    @State private var hasHour: Bool
    @State private var isRemoving: Bool = false
    let save: (Todo) -> Void
    let remove: () -> Void

    init(item: Todo, save: @escaping (Todo) -> Void, remove: @escaping () -> Void) {
        let calendar: Calendar = Calendar.current
        _draft = State(initialValue: item)
        _moment = State(initialValue: item.cue == .arriving ? .arriving : (item.cue == .leaving ? .leaving : (item.day == nil ? .someday : .day)))
        let minutes: Int = item.minutes ?? 10 * 60
        let day: Date = item.day ?? calendar.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        _date = State(initialValue: calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day) ?? day)
        _hasHour = State(initialValue: item.minutes != nil)
        self.save = save
        self.remove = remove
    }

    var body: some View {
        NavigationStack {
            PLTScreen(title: "À faire") {
                PLTCard {
                    PLTTextField("Rendre les clés", text: $draft.text, axis: .vertical).textFieldStyle(.plt).accessibilityLabel("Chose à faire")
                    PLTPickerRow("Quand", selection: $moment) {
                        ForEach(Moment.allCases) { (one: Moment) in Text(one.rawValue).tag(one) }
                    }
                    if moment == .day {
                        DatePicker("Jour", selection: $date, displayedComponents: .date).frame(minHeight: 44)
                        Toggle("À une heure précise", isOn: $hasHour).frame(minHeight: 44)
                        if hasHour { DatePicker("Heure", selection: $date, displayedComponents: .hourAndMinute).frame(minHeight: 44) }
                        PLTPickerRow("Répéter", selection: $draft.repeats) {
                            ForEach(TodoRepeat.allCases) { (one: TodoRepeat) in Text(one.title).tag(one) }
                        }
                    }
                }
                .pltAnimation(.snappy, value: moment)
                .pltAnimation(.snappy, value: hasHour)
                Button("Enregistrer") {
                    save(result)
                    dismiss()
                }
                .buttonStyle(.pltPrimary)
                .disabled(draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("Supprimer", role: .destructive) { isRemoving = true }
                    .buttonStyle(.pltText)
                    .confirmationDialog("Supprimer « \(draft.text) » ?", isPresented: $isRemoving, titleVisibility: .visible) {
                        Button("Supprimer", role: .destructive) {
                            remove()
                            dismiss()
                        }
                    }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } } }
        }
    }

    private var result: Todo {
        let calendar: Calendar = Calendar.current
        var next: Todo = draft
        next.text = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
        next.cue = moment == .arriving ? .arriving : (moment == .leaving ? .leaving : nil)
        if moment == .day {
            next.day = calendar.startOfDay(for: date)
            next.minutes = hasHour ? calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date) : nil
        } else {
            // « Vendredi en sortant du taf » garde son vendredi.
            if moment == .someday { next.day = nil }
            next.minutes = nil
            next.repeats = .never
        }
        return next
    }
}
