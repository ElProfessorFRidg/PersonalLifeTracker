import SwiftUI

/// Module big_day : ce que t'attends, un éphéméride qui perd ses pages, et ce que le planning met avant.
struct BigDayView: View {
    var body: some View {
        ArgentScreen(title: "Le jour J", needsRate: false) { (ctx: ArgentContext) in
            BigDayBody(ctx: ctx)
        }
    }
}

private struct BigDayBody: View {
    @Environment(AppSettings.self) private var settings
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Environment(\.palette) private var palette
    @AppStorage(PayPreferences.Key.hideAmounts) private var hidden: Bool = false
    let ctx: ArgentContext

    @State private var data: BigDaysData = BigDaysData.load()
    @State private var chosen: String? = nil
    @State private var edited: BigDay? = nil

    var body: some View {
        let list: [BigDay] = BigDays.ordered(data, now: ctx.now, calendar: ctx.calendar)
        let shown: BigDay? = list.first(where: { $0.id == chosen }) ?? BigDays.next(data, now: ctx.now, calendar: ctx.calendar) ?? list.first
        PLTHeroScreen(title: "Le jour J") {
            if let day = shown {
                let left: Int = BigDays.daysLeft(day, now: ctx.now, calendar: ctx.calendar)
                BigDayBlock(name: day.name, symbol: BigDays.symbol(day), left: left, pages: BigDays.pages(seen: day.seenDays, left: left))
                    .id("\(day.id)-\(left)")
                    .frame(maxWidth: .infinity)
                    .onAppear { remember(day, left) }
            } else {
                ToolHeadline("T'attends quoi ?")
            }
        } content: {
            if let day = shown {
                before(day)
            } else {
                DOFlowLayout {
                    if let leave = nextLeave { DOPill(title: "Congés, \(BigDays.when(leave.left).lowercased())") { save(leave.day) } }
                    ForEach(["Concert", "Permis", "Vacances", "Anniversaire"], id: \.self) { (name: String) in
                        DOPill(title: name) { edited = fresh(name) }
                    }
                }
            }
            Button("Ajouter un jour J") { edited = fresh("") }
                .buttonStyle(.pltSecondary)
            if !list.isEmpty {
                PLTListGroup {
                    ForEach(list) { (day: BigDay) in row(day, isShown: day.id == shown?.id, isLast: day.id == list.last?.id) }
                }
            }
        }
        .onChange(of: data) { (_: BigDaysData, value: BigDaysData) in
            value.save()
            LiveActivityService.shared?.sync()
            Task {
                await ModuleReminderSync.bigDay(facts: ctx.facts)
                await QuotidienReminders.sync("morning_brief", facts: ctx.facts)
            }
        }
        .sheet(item: $edited) { (day: BigDay) in
            BigDaySheet(day: day, remove: data.days.contains(where: { $0.id == day.id }) ? { remove(day) } : nil, save: save)
        }
    }

    // MARK: D'ici là

    @ViewBuilder
    private func before(_ day: BigDay) -> some View {
        let info: BigDays.Before = BigDays.before(day, facts: ctx.facts, now: ctx.now, calendar: ctx.calendar)
        let grid: [Date] = BigDays.grid(day, now: ctx.now, calendar: ctx.calendar)
        let left: Int = BigDays.daysLeft(day, now: ctx.now, calendar: ctx.calendar)
        if let clash = info.clash {
            NavigationLink {
                PlanningJourView(day: day.date)
            } label: {
                PLTBanner(kind: .warning, title: BigDays.clashText(clash), message: BigDays.hours(clash, calendar: ctx.calendar))
            }
            .buttonStyle(.pltTap)
        }
        if left > 1 {
            PLTCard {
                Text("D'ici là").font(.system(.headline, design: .rounded))
                HStack(alignment: .top, spacing: Theme.Spacing.m) {
                    figure("\(info.freeDays)", info.freeDays > 1 ? "jours sans taf" : "jour sans taf", palette.textPrimary)
                    figure(Formatting.duration(minutes: info.minutes), "de taf", palette.work)
                    if let money = money(info.minutes) { figure(money, "au net", palette.textPrimary) }
                }
                if !grid.isEmpty { BigDayGrid(days: grid, target: day, facts: ctx.facts, now: ctx.now, calendar: ctx.calendar) }
            }
        }
    }

    private func figure(_ value: String, _ label: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(.title2, design: .rounded).weight(.bold).monospacedDigit())
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label).font(.footnote).foregroundStyle(palette.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// Estimation, donc à l'unité et avec son « ≈ ».
    private func money(_ minutes: Int) -> String? {
        let hour: Int = PriceInHours.netHourlyCents(job: ctx.job, config: ctx.config, now: ctx.now, calendar: ctx.calendar)
        if hour <= 0 || minutes <= 0 || hidden { return nil }
        return "≈\u{00A0}" + settings.roughMoney(PayMath.units(fromCents: hour * minutes / 60))
    }

    // MARK: La liste

    private func row(_ day: BigDay, isShown: Bool, isLast: Bool) -> some View {
        let left: Int = BigDays.daysLeft(day, now: ctx.now, calendar: ctx.calendar)
        return Button {
            if isShown { edited = day } else { withAnimation(.snappy) { chosen = day.id } }
        } label: {
            PLTRow(symbol: BigDays.symbol(day), title: day.name, value: BigDays.when(left), showsSeparator: !isLast)
        }
        .buttonStyle(.pltRow)
        .accessibilityAddTraits(isShown ? .isSelected : [])
        .contextMenu {
            Button("Modifier", systemImage: "pencil") { edited = day }
            Button("Supprimer", systemImage: "trash", role: .destructive) { remove(day) }
        }
        .pltSwipeActions([PLTSwipeAction(title: "Supprimer", symbol: "trash", isDestructive: true) { remove(day) }])
    }

    /// Un congé déjà posé se compte d'un toucher, sans rien retaper.
    private var nextLeave: (day: BigDay, left: Int)? {
        let today: Date = ctx.calendar.startOfDay(for: ctx.now)
        guard let start = ctx.facts.leaves.filter({ $0.isVacation && $0.startDay > today }).map({ $0.startDay }).min() else { return nil }
        let day: BigDay = BigDay(name: "Congés", date: start, symbol: "airplane")
        return (day, BigDays.daysLeft(day, now: ctx.now, calendar: ctx.calendar))
    }

    private func fresh(_ name: String) -> BigDay {
        let start: Date = ctx.calendar.startOfDay(for: ctx.now)
        return BigDay(name: name, date: ctx.calendar.date(byAdding: .day, value: 14, to: start) ?? start)
    }

    private func save(_ day: BigDay) {
        ModulePermissions.use("big_day")
        var next: BigDay = day
        next.date = ctx.calendar.startOfDay(for: day.date)
        next.seenDays = nil
        withAnimation(.snappy) {
            if let index = data.days.firstIndex(where: { $0.id == day.id }) { data.days[index] = next } else { data.days.append(next) }
            chosen = next.id
        }
    }

    private func remove(_ day: BigDay) {
        guard let index = data.days.firstIndex(where: { $0.id == day.id }) else { return }
        withAnimation(.snappy) { _ = data.days.remove(at: index) }
        undoCenter?.register(message: "\(day.name) supprimé") {
            $data.undo { $0.days.insert(day, at: min(index, $0.days.count)) }
        }
    }

    /// La prochaine ouverture détachera les pages passées depuis.
    private func remember(_ day: BigDay, _ left: Int) {
        guard let index = data.days.firstIndex(where: { $0.id == day.id }), data.days[index].seenDays != left else { return }
        data.days[index].seenDays = left
    }
}

/// Un jour J : son nom, sa date, son dessin.
private struct BigDaySheet: View {
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var draft: BigDay
    let save: (BigDay) -> Void
    /// Nil : pas encore ajouté.
    let remove: (() -> Void)?

    init(day: BigDay, remove: (() -> Void)?, save: @escaping (BigDay) -> Void) {
        self.remove = remove
        _draft = State(initialValue: day)
        self.save = save
    }

    var body: some View {
        NavigationStack {
            PLTScreen(title: "Jour J") {
                PLTCard {
                    PLTTextField("Concert, permis, voyage", text: $draft.name).textFieldStyle(.plt).accessibilityLabel("Nom")
                    DOFlowLayout {
                        ForEach(BigDays.symbols, id: \.self) { (symbol: String) in pick(symbol) }
                    }
                    DatePicker("Date", selection: $draft.date, displayedComponents: .date)
                        .datePickerStyle(.graphical)
                }
                Button("Enregistrer") {
                    save(draft)
                    dismiss()
                }
                .buttonStyle(.pltPrimary)
                .disabled(draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if let remove = remove {
                    Button("Supprimer", role: .destructive) {
                        remove()
                        dismiss()
                    }
                    .buttonStyle(.pltText)
                    .frame(maxWidth: .infinity)
                }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } } }
        }
    }

    /// Le dessin suit le nom tant que tu n'en choisis pas un.
    private func pick(_ symbol: String) -> some View {
        let isOn: Bool = BigDays.symbol(draft) == symbol
        return Button {
            withAnimation(.snappy) { draft.symbol = symbol }
        } label: {
            Image(systemName: symbol)
                .font(.headline)
                .foregroundStyle(isOn ? palette.accentOn : palette.textPrimary)
                .frame(width: 44, height: 44)
                .background(isOn ? palette.accent : palette.fill, in: Circle())
        }
        .buttonStyle(.pltTap)
        .accessibilityLabel("Dessin \((BigDays.symbols.firstIndex(of: symbol) ?? 0) + 1)")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
