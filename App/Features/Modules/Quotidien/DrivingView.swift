import SwiftUI

/// Module driving_licence : les heures de conduite sur une route, la prochaine leçon dans un trou du planning, et le reste en heures de taf.
struct DrivingView: View {
    var body: some View {
        ArgentScreen(title: "Mon permis", needsRate: false) { (ctx: ArgentContext) in
            DrivingBody(ctx: ctx)
        }
    }
}

private struct DrivingBody: View {
    @Environment(AppSettings.self) private var settings
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Environment(\.palette) private var palette
    @AppStorage(PayPreferences.Key.hideAmounts) private var hidden: Bool = false
    let ctx: ArgentContext

    @State private var data: DrivingData = DrivingData.load()
    @State private var length: Int = 60
    @State private var price: String
    @State private var edited: DrivingLesson? = nil

    init(ctx: ArgentContext) {
        self.ctx = ctx
        let known: Int? = DrivingData.load().hourCents
        _price = State(initialValue: known.map { $0 % 100 == 0 ? "\($0 / 100)" : ArgentParse.text(cents: $0) } ?? "")
    }


    var body: some View {
        let facts: AppFacts = ctx.facts.withClassDays(from: ctx.now, days: 21, calendar: ctx.calendar)
        let done: Int = Driving.doneMinutes(data, now: ctx.now)
        let goal: Int = Driving.goalMinutes(data)
        let next: [DrivingLesson] = Driving.upcoming(data, now: ctx.now)
        PLTHeroScreen(title: "Mon permis") {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                PLTHeroFigure(done == 0 ? "0 h" : Formatting.duration(minutes: done), suffix: "sur \(goal / 60) h")
                PLTHeroCaption(caption(done: done, goal: goal))
                DrivingRoad(doneMinutes: done, plannedMinutes: Driving.plannedMinutes(data, now: ctx.now), goalMinutes: goal, isNight: isNight)
            }
        } content: {
            exam
            lessons(next, facts: facts)
            if done < goal { cost }
            counter(done: done)
            papers
            past
            links
        }
        .sensoryFeedback(.success, trigger: done >= goal) { (_: Bool, isDone: Bool) in isDone }
        .onChange(of: price) { (_: String, text: String) in data.hourCents = ArgentParse.cents(text) }
        .onChange(of: data) { (_: DrivingData, value: DrivingData) in
            value.save()
            Task {
                await ModuleReminderSync.driving(facts: ctx.facts)
                await QuotidienReminders.sync("morning_brief", facts: ctx.facts)
            }
        }
        .sheet(item: $edited) { (lesson: DrivingLesson) in
            DrivingLessonSheet(lesson: lesson, isNew: !data.lessons.contains(where: { $0.id == lesson.id }), save: save, remove: remove)
        }
    }

    private var isNight: Bool {
        let hour: Int = ctx.calendar.component(.hour, from: ctx.now)
        return hour >= 18 || hour < 8
    }

    private func caption(done: Int, goal: Int) -> String {
        if done >= goal { return data.examDay == nil ? "Prêt pour l'examen" : "Compte bon pour l'examen" }
        if let day = Driving.finish(data, now: ctx.now, calendar: ctx.calendar) { return "À ce rythme, le \(DonneesText.day(day, calendar: ctx.calendar))" }
        return "Encore \(Formatting.duration(minutes: goal - done))"
    }

    // MARK: Les leçons

    @ViewBuilder
    private var exam: some View {
        let missing: Int = Driving.missingBeforeExam(data, now: ctx.now, calendar: ctx.calendar)
        if missing > 0 { PLTBanner(kind: .warning, title: "\(Formatting.duration(minutes: missing)) à caser avant l'examen") }
    }

    @ViewBuilder
    private func lessons(_ next: [DrivingLesson], facts: AppFacts) -> some View {
        let free: [Date] = Driving.openings(data, minutes: length, facts: facts, now: ctx.now, calendar: ctx.calendar)
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Prochaines leçons")
            if !next.isEmpty {
                PLTListGroup {
                    ForEach(next) { (lesson: DrivingLesson) in row(lesson, facts: facts, isLast: lesson.id == next.last?.id) }
                }
            }
            if !free.isEmpty {
                PLTCard {
                    Text("Libre pour conduire").font(.system(.headline, design: .rounded))
                    Picker("Durée", selection: $length) {
                        ForEach(Driving.durations, id: \.self) { (minutes: Int) in Text(Formatting.duration(minutes: minutes)).tag(minutes) }
                    }
                    .pickerStyle(.segmented)
                    DOFlowLayout {
                        ForEach(free, id: \.self) { (start: Date) in
                            DOPill(title: moment(start)) { save(DrivingLesson(start: start, minutes: length)) }
                        }
                    }
                }
            }
            Button("Ajouter une leçon") { edited = DrivingLesson(start: free.first ?? ctx.now, minutes: length) }
                .buttonStyle(.pltSecondary)
        }
    }

    private func moment(_ start: Date) -> String {
        return "\(DonneesText.capitalized(DonneesText.day(start, calendar: ctx.calendar))), \(Formatting.clock(start, calendar: ctx.calendar))"
    }

    private func row(_ lesson: DrivingLesson, facts: AppFacts, isLast: Bool) -> some View {
        let clash: ShiftFact? = Driving.clash(lesson, facts: facts, calendar: ctx.calendar)
        let hours: String = Driving.lessonText(lesson, calendar: ctx.calendar)
        let warning: String? = clash.map { ($0.activity == .work ? "ton taf tombe dessus" : "t'as cours") }
        return Button { edited = lesson } label: {
            PLTRow(symbol: clash == nil ? "car.fill" : "exclamationmark.triangle.fill", tone: clash == nil ? .accent : .danger,
                   title: DonneesText.capitalized(DonneesText.dayTitle(lesson.start, calendar: ctx.calendar)), subtitle: [hours, warning].compactMap { $0 }.joined(separator: ", "),
                   value: Formatting.duration(minutes: lesson.minutes), showsSeparator: !isLast)
        }
        .buttonStyle(.pltRow)
        .pltSwipeActions([PLTSwipeAction(title: "Supprimer", symbol: "trash", isDestructive: true) { remove(lesson) }])
    }

    @ViewBuilder
    private var past: some View {
        let list: [DrivingLesson] = data.lessons.filter { $0.end <= ctx.now }.sorted { $0.start > $1.start }
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                PLTSectionHeader(title: "Leçons faites")
                PLTListGroup {
                    ForEach(list) { (lesson: DrivingLesson) in row(lesson, facts: AppFacts(), isLast: lesson.id == list.last?.id) }
                }
            }
        }
    }

    // MARK: Ce qu'il reste

    private var cost: some View {
        let hour: Int = PriceInHours.netHourlyCents(job: ctx.job, config: ctx.config, now: ctx.now, calendar: ctx.calendar)
        let cents: Int? = Driving.leftCents(data, now: ctx.now)
        let work: Int? = cents.flatMap { PriceInHours.minutes(cents: $0, netHourlyCents: hour) }
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Reste à payer")
            PLTCard {
                if let cents = cents {
                    HStack(alignment: .top, spacing: Theme.Spacing.m) {
                        figure(hidden ? "••••" : "≈\u{00A0}" + settings.roughMoney(PayMath.units(fromCents: cents)), "pour \(Formatting.duration(minutes: Driving.leftMinutes(data, now: ctx.now)))", palette.textPrimary)
                        if let work = work { figure("≈\u{00A0}\(max(1, Int((Double(work) / 60).rounded())))\u{00A0}h", "de taf", palette.work) }
                    }
                }
                ArgentField(label: "Prix d'une heure de conduite", text: $price)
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

    // MARK: Le compteur

    private func counter(done: Int) -> some View {
        let least: Int = Driving.minimumHours(isAutomatic: data.isAutomatic)
        let goal: Int = Driving.goalMinutes(data) / 60
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Compteur")
            PLTCard {
                Picker("Boîte", selection: $data.isAutomatic) {
                    Text("Manuelle").tag(false)
                    Text("Automatique").tag(true)
                }
                .pickerStyle(.segmented)
                PLTStepperRow("Déjà faites avant l'app", valueText: Formatting.duration(minutes: data.earlierMinutes), value: $data.earlierMinutes, in: 0...6000, step: 60)
                PLTStepperRow("Heures visées", valueText: "\(goal) h", value: Binding(get: { goal }, set: { (hours: Int) in data.goalHours = hours > least ? hours : nil }),
                              in: least...80, isKnown: data.goalHours == nil)
            }
        }
    }

    // MARK: Code, examen, conduite accompagnée

    private var papers: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Code et examen")
            PLTCard {
                dated("Code obtenu", \.codeDay, starts: ctx.now)
                if let end = Driving.codeEnd(data, calendar: ctx.calendar) {
                    known("Valable jusqu'au", dayYear(end))
                }
                dated("Date d'examen", \.examDay, starts: ctx.calendar.date(byAdding: .day, value: 30, to: ctx.now) ?? ctx.now)
                dated("Conduite accompagnée", \.accompaniedFrom, starts: ctx.now)
                if data.accompaniedFrom != nil { accompanied }
            }
        }
    }

    private func known(_ title: String, _ value: String) -> some View {
        PLTPair {
            Text(title)
            Spacer(minLength: 0)
            Text(value).foregroundStyle(palette.textSecondary)
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }

    /// « 1er mars 2031 » : l'année compte, c'est loin.
    private func dayYear(_ date: Date) -> String {
        return "\(ArgentPeriod.dayText(date, calendar: ctx.calendar)) \(ctx.calendar.component(.year, from: date))"
    }

    /// Éteint : la date s'oublie.
    @ViewBuilder
    private func dated(_ title: String, _ path: WritableKeyPath<DrivingData, Date?>, starts: Date) -> some View {
        Toggle(title, isOn: Binding(get: { data[keyPath: path] != nil }, set: { (isOn: Bool) in withAnimation(.snappy) { data[keyPath: path] = isOn ? starts : nil } }))
            .frame(minHeight: 44)
        if data[keyPath: path] != nil {
            PLTDateRow("Le", date: Binding(get: { data[keyPath: path] ?? starts }, set: { (day: Date) in data[keyPath: path] = day }))
                .accessibilityLabel(title)
        }
    }

    @ViewBuilder
    private var accompanied: some View {
        let part: Double = min(1, Double(data.kilometres) / Double(Driving.kilometresNeeded))
        PLTStepperRow("Kilomètres", valueText: "\(data.kilometres) sur \(Driving.kilometresNeeded) km", value: $data.kilometres, in: 0...20_000, step: 50)
        Capsule()
            .fill(palette.fill)
            .frame(height: 10)
            .overlay(alignment: .leading) {
                GeometryReader { (proxy: GeometryProxy) in
                    Capsule().fill(palette.accent).frame(width: max(part > 0 ? 10 : 0, proxy.size.width * CGFloat(part)))
                }
            }
            .pltAnimation(value: data.kilometres)
            .accessibilityHidden(true)
        if let end = Driving.accompaniedEnd(data, calendar: ctx.calendar) {
            known("Un an de volant", dayYear(end))
        }
    }

    @ViewBuilder
    private var links: some View {
        let isAccompanied: Bool = data.accompaniedFrom != nil
        if let url = URL(string: isAccompanied ? Driving.accompaniedURL : Driving.sourceURL) {
            Link(isAccompanied ? "Conduite accompagnée, à vérifier" : "Heures minimum, à vérifier", destination: url)
                .font(.footnote.weight(.semibold))
                .frame(minHeight: 44)
        }
    }

    // MARK: Enregistrer

    private func save(_ lesson: DrivingLesson) {
        ModulePermissions.use(Driving.moduleID)
        let isNew: Bool = !data.lessons.contains(where: { $0.id == lesson.id })
        withAnimation(.snappy) {
            if let index = data.lessons.firstIndex(where: { $0.id == lesson.id }) { data.lessons[index] = lesson } else { data.lessons.append(lesson) }
        }
        if isNew {
            undoCenter?.register(message: "Leçon ajoutée") {
                $data.undo { (all: inout DrivingData) in all.lessons.removeAll { $0.id == lesson.id } }
            }
        }
    }

    private func remove(_ lesson: DrivingLesson) {
        withAnimation(.snappy) { data.lessons.removeAll { $0.id == lesson.id } }
        undoCenter?.register(message: "Leçon supprimée") {
            $data.undo { $0.lessons.append(lesson) }
        }
    }
}

/// Une leçon : son jour, son heure, sa durée. Un jour passé compte tout de suite.
private struct DrivingLessonSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: DrivingLesson
    let isNew: Bool
    let save: (DrivingLesson) -> Void
    let remove: (DrivingLesson) -> Void

    init(lesson: DrivingLesson, isNew: Bool, save: @escaping (DrivingLesson) -> Void, remove: @escaping (DrivingLesson) -> Void) {
        _draft = State(initialValue: lesson)
        self.isNew = isNew
        self.save = save
        self.remove = remove
    }

    var body: some View {
        ToolSheet("Leçon", close: "Annuler") {
            PLTCard {
                DatePicker("Quand", selection: $draft.start)
                    .frame(minHeight: 44)
                PLTStepperRow("Durée", valueText: Formatting.duration(minutes: draft.minutes), value: $draft.minutes, in: 30...240, step: 30)
            }
            Button("Enregistrer") {
                save(draft)
                dismiss()
            }
            .buttonStyle(.pltPrimary)
            if !isNew {
                Button("Supprimer la leçon", role: .destructive) {
                    remove(draft)
                    dismiss()
                }
                .buttonStyle(.pltText)
                .frame(maxWidth: .infinity, minHeight: 44)
            }
        }
    }
}
