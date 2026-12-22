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
    }

    private func content(facts: AppFacts) -> some View {
        let now: Date = Date()
        let snapshot: EcoleSnapshot = EcoleSnapshotLoader.load()
        let classes: [ClassSlot] = EcoleClasses.slots(facts: facts, snapshot: snapshot, active: ecoleActiveIDs(modules),
                                                      from: now, days: ClassWorkRules.horizonDays, calendar: calendar)
        let conflicts: [ClassWorkConflict] = ClassWorkRules.conflicts(shifts: facts.shifts, classes: classes, now: now)
        return PLTScreen(title: "Cours ou travail") {
            if conflicts.isEmpty {
                PLTEmptyState(symbol: "checkmark.circle", title: "Aucun conflit connu",
                              message: "Sur les 4 prochaines semaines.")
                NavigationLink {
                    SchoolTimetableView()
                } label: {
                    PLTRow(symbol: "book", tone: .study, title: "Vérifier mes cours",
                           showsChevron: true, showsSeparator: false)
                }
                .buttonStyle(.plain)
            } else {
                ForEach(conflicts) { (c: ClassWorkConflict) in
                    conflictCard(c, facts: facts, snapshot: snapshot, now: now)
                }
            }
            PLTCard {
                PLTStepperRow("Mes absences", valueText: "\(absences)", value: $absences, in: 0...500)
            }
        }
    }

    private func gains(_ c: ClassWorkConflict, facts: AppFacts, now: Date) -> String {
        var parts: [String] = [Formatting.duration(minutes: c.shift.minutes)]
        if let contract = facts.contract(on: c.shift.start, calendar: calendar),
           let rate = facts.hourlyGross(on: c.shift.start, contract: contract) {
            let gross: Double = Double(c.shift.minutes) / 60 * rate
            let net: Double = gross * PayPreferences.netRatio(defaults: UserDefaults.standard)
            parts.append("environ \(appSettings.formatMoney(net)) net (estimation, sans majoration)")
        } else {
            parts.append("salaire inconnu")
        }
        if let contract = facts.contract(on: c.shift.start, calendar: calendar), contract.weeklyHours > 0 {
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
            side("Travail", gains(c, facts: facts, now: now))
            side("Cours manqués", losses(c, snapshot: snapshot))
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

    private func side(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
            Text(title)
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(palette.textPrimary)
        }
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
