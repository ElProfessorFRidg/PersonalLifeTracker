import SwiftUI

/// Arbitrage cours contre travail (section 115). L'app montre les deux côtés et ne décide jamais.
struct ClassWorkView: View {
    @Environment(ModuleStore.self) private var modules
    @Environment(AppSettings.self) private var appSettings
    @Environment(\.palette) private var palette

    @AppStorage("plt.class_work_tradeoff.absences") private var absences: Int = 0
    @State private var decided: Set<String> = Set(UserDefaults.standard.stringArray(forKey: EcoleSnapshotLoader.decidedKey) ?? [])

    private var calendar: Calendar { return Calendar.current }

    var body: some View {
        FactsReader { (facts: AppFacts) in
            content(facts: facts)
        }
        .toolSettings {
            PLTCard {
                PLTStepperRow("Mes absences", valueText: "\(absences)", value: $absences, in: 0...500)
            }
        }
    }

    private func content(facts: AppFacts) -> some View {
        let now: Date = Date()
        let snapshot: EcoleSnapshot = EcoleSnapshotLoader.load()
        let classes: [ClassSlot] = EcoleClasses.slots(facts: facts, snapshot: snapshot, active: ecoleActiveIDs(modules),
                                                      from: now, days: ClassWorkRules.horizonDays, calendar: calendar)
        let shifts: [ShiftFact] = facts.withoutLeaveShifts(calendar: calendar).shifts
        let conflicts: [ClassWorkConflict] = ClassWorkRules.conflicts(shifts: shifts, classes: classes, now: now)
        let grid: [[ClassWorkDay]] = ClassWorkGrid.days(shifts: shifts, classes: classes, clashes: conflicts.filter { !decided.contains($0.id) }, now: now, calendar: calendar)
        let open: Int = conflicts.filter { !decided.contains($0.id) }.count
        return PLTHeroScreen(title: "Cours ou taf") {
            if conflicts.isEmpty {
                ToolHeadline("Aucun conflit connu")
                PLTHeroCaption("Sur les 4 prochaines semaines")
            } else if open == 0 {
                ToolHeadline("Tout est réglé")
            } else {
                PLTHeroFigure("\(open)", suffix: open > 1 ? "conflits à régler" : "conflit à régler")
            }
        } content: {
            if !modules.isActive("school_timetable") {
                Button("Activer l'emploi du temps") { modules.setEnabled("school_timetable", true) }
                    .buttonStyle(.pltPrimary)
            } else if conflicts.isEmpty {
                NavigationLink {
                    SchoolTimetableView()
                } label: {
                    Text("Vérifier mes cours")
                }
                .buttonStyle(.pltPrimary)
            }
            if grid.contains(where: { (week: [ClassWorkDay]) -> Bool in week.contains { !$0.isPast && ($0.hasClass || $0.hasWork) } }) {
                ClassWorkGridView(grid: grid)
            }
            ForEach(conflicts) { (c: ClassWorkConflict) in
                conflictCard(c, facts: facts, snapshot: snapshot, now: now)
            }
        }
    }

    private func gains(_ c: ClassWorkConflict, facts: AppFacts, now: Date) -> String {
        var parts: [String] = [Formatting.duration(minutes: c.shift.minutes)]
        if let contract = facts.contract(on: c.shift.start, placeID: c.shift.placeID, employerID: c.shift.employerID, calendar: calendar),
           let rate = facts.hourlyGross(on: c.shift.start, contract: contract) {
            let gross: Double = Double(c.shift.minutes) / 60 * rate
            let net: Double = gross * PayPreferences.netRatio(defaults: UserDefaults.standard)
            parts.append("≈ \(appSettings.privateMoney(net)) net (estimation, sans majoration)")
        } else {
            parts.append("salaire inconnu")
        }
        if let contract = facts.weekContract(on: c.shift.start, calendar: calendar), contract.weeklyHours > 0 {
            let week: DateInterval = FactPeriods.week(c.shift.start, calendar: calendar)
            let total: Int = ExamBudgetRules.workMinutes(facts: facts, week: week, now: now, calendar: calendar)
            parts.append("semaine à \(Formatting.duration(minutes: total)) pour \(Formatting.duration(minutes: Int(contract.weeklyHours * 60))) au contrat")
        }
        return parts.joined(separator: ", ")
    }

    private func losses(_ c: ClassWorkConflict, snapshot: EcoleSnapshot) -> String {
        let subjects: String = c.classes.map { $0.subject }.joined(separator: ", ")
        var text: String = "\(Formatting.duration(minutes: c.missedMinutes)) de cours (\(subjects)), \(DonneesText.plural(absences, "absence déjà notée", "absences déjà notées"))"
        if let period = snapshot.examPeriod,
           let exam = period.exams.first(where: { calendar.isDate($0.start, inSameDayAs: c.shift.start) }) {
            text += ", épreuve ce jour-là : \(exam.title)"
        }
        return text
    }

    private func conflictCard(_ c: ClassWorkConflict, facts: AppFacts, snapshot: EcoleSnapshot, now: Date) -> some View {
        let day: String = DonneesText.dayTitle(c.shift.start, calendar: calendar)
        let start: String = Formatting.clock(c.shift.start, calendar: calendar)
        let end: String = Formatting.clock(c.shift.end, calendar: calendar)
        return PLTCard {
            Text("\(day), \(start) à \(end)")
                .font(.headline)
                .foregroundStyle(palette.textPrimary)
            side("Travail", tone: .work, gains(c, facts: facts, now: now))
            side("Cours manqués", tone: .study, losses(c, snapshot: snapshot))
            ShareLink(item: ClassWorkRules.draft(dayTitle: day, start: start, end: end)) {
                Label("Préparer un message à l'employeur", systemImage: "square.and.pencil")
                    .frame(minHeight: 44)
            }
            if decided.contains(c.id) {
                Button("Me le rappeler") { setDecided(c.id, false) }
                    .buttonStyle(.pltSecondary)
            } else {
                Button("C'est réglé") { setDecided(c.id, true) }
                    .buttonStyle(.pltSecondary)
            }
        }
    }

    /// Un côté du choix : vert pour le taf, rose pour les cours.
    private func side(_ title: String, tone: PLTTone, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(tone.color(palette))
            Text(text)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(palette.textPrimary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tone.soft(palette), in: RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func setDecided(_ id: String, _ value: Bool) {
        if value {
            decided.insert(id)
        } else {
            decided.remove(id)
        }
        UserDefaults.standard.set(Array(decided), forKey: EcoleSnapshotLoader.decidedKey)
    }
}
