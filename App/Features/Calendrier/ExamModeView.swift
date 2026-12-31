import SwiftUI

/// Écran du mode examens (section 31) : définir la période et les épreuves.
/// Rien de destructif : le mode ne fait que se taire pendant la période.
struct ExamModeView: View {
    @Environment(\.palette) private var palette

    @State private var period: ExamPeriod? = nil
    @State private var loaded: Bool = false
    @State private var showEdit: Bool = false
    @State private var skippedDay: String? = nil
    @State private var picks: Int = 0

    private var calendar: Calendar { return Calendar.current }

    var body: some View {
        FactsReader { (facts: AppFacts) in
            let now: Date = Date()
            PLTHeroScreen(title: "Mode examens", tone: isRunning(now) ? .study : .neutral) {
                hero(now: now)
            } content: {
                let days: [ExamPathDay] = path(facts: facts, now: now)
                if !days.isEmpty { PLTCard { ExamPathView(days: days) }.id(picks) }
                ExamBudgetSection(facts: facts, now: now).id("exam_budget-\(picks)").id("exam_budget")
                content(now: now)
            }
        }
        .sensoryFeedback(.success, trigger: picks)
        .onAppear {
            if !loaded {
                loaded = true
                period = ExamModeStore().period()
                skippedDay = ExamModeStore().skippedDay
            }
        }
        .sheet(isPresented: $showEdit) {
            ExamPeriodSheet(initial: period) { (saved: ExamPeriod?) in
                period = saved
                ExamModeStore().save(saved)
            }
        }
    }

    private func path(facts: AppFacts, now: Date) -> [ExamPathDay] {
        guard let period = period else { return [] }
        let school: EcoleSnapshot = EcoleSnapshotLoader.load()
        return ExamPath.days(period, facts: facts, isBreak: SchoolCalendarRules.breakTest(in: school.breaks, zone: school.zone, calendar: calendar),
                             now: now, calendar: calendar)
    }

    private func choose(_ chosen: ExamPeriod) {
        withAnimation(.smooth) { period = chosen }
        picks += 1
        ExamModeStore().save(chosen)
    }

    private func isRunning(_ now: Date) -> Bool {
        guard let period = period else { return false }
        if case .active = ExamModeRules.phase(of: period, now: now, calendar: calendar) { return true }
        return false
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        if let period = period {
            examsSection(period, now: now)
            if OfficialExams.isOfficial(period), let url = URL(string: OfficialExams.sourceURL) {
                VStack(alignment: .leading, spacing: 0) {
                    ArgentNote("À vérifier sur ta convocation")
                    Link("Source : \(OfficialExams.sourceName)", destination: url).buttonStyle(.pltText)
                }
            }
            skipBlock(period, now: now)
        }
        quietMention
    }

    @ViewBuilder
    private func hero(now: Date) -> some View {
        if let period = period {
            periodHero(period, now: now)
        } else {
            ToolHeadline(OfficialExams.upcoming(now: now, calendar: calendar).isEmpty ? "Pas de période d'examens" : "Tu passes quoi ?")
            OfficialExamPicker(now: now, onPick: choose, onOther: { showEdit = true })
        }
    }

    @ViewBuilder
    private func periodHero(_ period: ExamPeriod, now: Date) -> some View {
        let name: String = period.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let range: String = DonneesText.ordinal(SchoolCalendarRules.rangeText(start: period.startDay, end: period.endDay, calendar: calendar))
        Text(name.isEmpty ? "Période d'examens" : name)
            .font(.headline)
            .foregroundStyle(palette.heroOn)
        switch ExamModeRules.phase(of: period, now: now, calendar: calendar) {
        case .active: status("En cours")
        case .upcoming(let days): PLTHeroFigure("\(days)", suffix: days > 1 ? "jours" : "jour")
        case .over: status("Terminée")
        }
        PLTHeroCaption(DonneesText.capitalized(DonneesText.ordinal(range)))
        Button(action: { showEdit = true }) {
            Label("Modifier", systemImage: "pencil")
        }
    }

    private func status(_ text: String) -> some View {
        Text(text)
            .font(.system(.largeTitle, design: .rounded).weight(.bold))
            .foregroundStyle(palette.heroOn)
    }

    private func examsSection(_ period: ExamPeriod, now: Date) -> some View {
        let sorted: [ExamEntry] = period.exams.sorted { (a: ExamEntry, b: ExamEntry) -> Bool in return a.start < b.start }
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Épreuves", actionTitle: "Ajouter", action: { showEdit = true })
            if sorted.isEmpty {
                DOMention(text: "Aucune épreuve notée.")
            } else {
                PLTListGroup {
                    ForEach(Array(sorted.enumerated()), id: \.element.id) { (index: Int, exam: ExamEntry) in
                        PLTRow(title: exam.title.isEmpty ? "Épreuve" : exam.title,
                               subtitle: paperDay(exam, now: now),
                               value: Formatting.clock(exam.start, calendar: calendar),
                               showsSeparator: index < sorted.count - 1)
                    }
                }
            }
        }
    }

    /// « Lundi 14 juin, dans 171 jours ». Le nom est déjà au-dessus.
    private func paperDay(_ exam: ExamEntry, now: Date) -> String {
        let day: String = DonneesText.capitalized(DonneesText.dayTitle(exam.start, calendar: calendar))
        let days: Int = ExamModeRules.daysUntil(exam, now: now, calendar: calendar)
        if days < 0 { return "\(day), passée" }
        return "\(day), \(days == 0 ? "aujourd'hui" : days == 1 ? "demain" : "dans \(days) jours")"
    }

    @ViewBuilder
    private func skipBlock(_ period: ExamPeriod, now: Date) -> some View {
        if ExamModeRules.periodText(period, now: now, calendar: calendar) != nil {
            if ExamModeRules.isSkipped(skippedDay: skippedDay, now: now, calendar: calendar) {
                PLTBanner(kind: .info, title: "Compte à rebours masqué aujourd'hui", actionTitle: "Remettre", action: {
                    ExamModeStore().clearSkip()
                    skippedDay = nil
                })
            } else {
                Button("Masquer le compte à rebours aujourd'hui") {
                    let store: ExamModeStore = ExamModeStore()
                    store.skipToday(now: now, calendar: calendar)
                    skippedDay = store.skippedDay
                }
                .buttonStyle(.pltSecondary)
            }
        }
    }

    /// Conséquence cachée de la période : des rappels ne partent plus.
    private var quietMention: some View {
        DOMention(text: "Pendant la période, pas de rappel de nuit courte, de pause ni de trajet.")
    }
}

/// Feuille de saisie de la période et des épreuves. Enregistre ou retire la période (rien d'autre n'est touché).
struct ExamPeriodSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    private let onSave: (ExamPeriod?) -> Void
    private let hasInitial: Bool

    @State private var title: String
    @State private var startDay: Date
    @State private var endDay: Date
    @State private var exams: [ExamEntry]
    @State private var newTitle: String = ""
    @State private var newStart: Date
    @State private var confirmRemove: Bool = false

    init(initial: ExamPeriod?, onSave: @escaping (ExamPeriod?) -> Void) {
        self.onSave = onSave
        self.hasInitial = initial != nil
        let cal: Calendar = Calendar.current
        let today: Date = cal.startOfDay(for: Date())
        let weekLater: Date = cal.date(byAdding: .day, value: 7, to: today) ?? today
        _title = State(initialValue: initial?.title ?? "")
        _startDay = State(initialValue: initial?.startDay ?? today)
        _endDay = State(initialValue: initial?.endDay ?? weekLater)
        _exams = State(initialValue: initial?.exams ?? [])
        _newStart = State(initialValue: ExamPeriodSheet.morning(of: initial?.startDay ?? today))
    }

    /// Une épreuve commence plutôt à 8 h qu'à minuit.
    private static func morning(of day: Date) -> Date {
        return Calendar.current.date(bySettingHour: 8, minute: 0, second: 0, of: day) ?? day
    }

    private var isValid: Bool {
        return ExamModeRules.validate(startDay: startDay, endDay: endDay, calendar: Calendar.current)
    }

    var body: some View {
        PlanningFormSheet(title: "Période d'examens", isEnabled: isValid, action: { save() }) {
            PLTCard {
                PLTTextField("Nom", text: $title)
                    .textFieldStyle(.plt)
                PLTHints(text: $title, known: [], common: ["Révisions", "Bac blanc", "Bac", "Partiels"])
                DatePicker("Premier jour", selection: $startDay, displayedComponents: [.date])
                    .frame(minHeight: 44)
                DatePicker("Dernier jour", selection: $endDay, in: startDay..., displayedComponents: [.date])
                    .frame(minHeight: 44)
            }
            if !isValid {
                PLTBanner(kind: .error, title: "Le dernier jour doit être après le premier")
            }
            PLTSectionHeader(title: "Épreuves (facultatif)")
            if !exams.isEmpty {
                PLTListGroup {
                    ForEach(exams) { (exam: ExamEntry) in examRow(exam) }
                }
            }
            newExamCard
            if hasInitial {
                Button("Retirer la période", role: .destructive) { confirmRemove = true }
                    .buttonStyle(.pltText)
                    .frame(maxWidth: .infinity)
            }
        }
        .onChange(of: startDay) {
            if endDay < startDay { endDay = startDay }
            if newTitle.isEmpty && exams.isEmpty { newStart = ExamPeriodSheet.morning(of: startDay) }
        }
        .confirmationDialog("Retirer la période ?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Retirer", role: .destructive) {
                onSave(nil)
                dismiss()
            }
            Button("Annuler", role: .cancel) { }
        } message: {
            Text("Tes sessions et tes heures ne bougent pas.")
        }
    }

    private func examRow(_ exam: ExamEntry) -> some View {
        HStack(spacing: Theme.Spacing.s) {
            PLTRow(title: exam.title.isEmpty ? "Épreuve" : exam.title, subtitle: describe(exam), showsSeparator: false,
                   action: { edit(exam) })
            Button {
                exams.removeAll(where: { $0.id == exam.id })
            } label: {
                Image(systemName: "trash")
                    .foregroundStyle(palette.danger)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.pltTap)
            .padding(.trailing, Theme.Spacing.s)
            .accessibilityLabel("Retirer l'épreuve \(exam.title)")
        }
        .overlay(alignment: .bottom) {
            if exam.id != exams.last?.id { DODivider() }
        }
    }

    private var newExamCard: some View {
        PLTCard {
            PLTTextField("Nom de l'épreuve", text: $newTitle)
                .textFieldStyle(.plt)
            PLTHints(text: $newTitle, known: SchoolTimetableStore.shared.timetable.courses.map { $0.subject }
                .filter { (s: String) -> Bool in !exams.contains { FieldHints.isSame($0.title, s) } })
            DatePicker("Date et heure", selection: $newStart, displayedComponents: [.date, .hourAndMinute])
                .frame(minHeight: 44)
            Button("Ajouter l'épreuve") { addExam() }
                .buttonStyle(.pltText)
                .disabled(newTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private func describe(_ exam: ExamEntry) -> String {
        let cal: Calendar = Calendar.current
        return "\(CalendrierFormat.shortDay(exam.start, calendar: cal)) à \(Formatting.clock(exam.start, calendar: cal))"
    }

    /// Reprend l'épreuve dans la saisie du dessous. Celle qui y était déjà tapée est gardée.
    private func edit(_ exam: ExamEntry) {
        addExam()
        exams.removeAll(where: { $0.id == exam.id })
        newTitle = exam.title.isEmpty ? "Épreuve" : exam.title
        newStart = exam.start
    }

    private func addExam() {
        let name: String = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return }
        exams.append(ExamEntry(title: name, start: newStart))
        newTitle = ""
    }

    private func save() {
        let cal: Calendar = Calendar.current
        addExam()
        let period = ExamPeriod(title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                                startDay: cal.startOfDay(for: startDay),
                                endDay: cal.startOfDay(for: endDay),
                                exams: exams)
        onSave(period)
        dismiss()
    }
}
