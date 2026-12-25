import SwiftUI

/// « Bon moment pour poser » : trois dates où peu de jours posés donnent beaucoup de repos. Un toucher ouvre le congé déjà rempli.
struct LeaveIdeasSection: View {
    let remaining: Double
    let unit: LeaveUnit
    let choose: (LeaveIdea) -> Void

    private struct Key: Equatable {
        let facts: AppFacts
        let remaining: Double
        let unit: LeaveUnit
        let followsSchool: Bool
        let day: Date
    }

    @Environment(ModuleStore.self) private var modules
    @State private var memo: Memo<Key, [LeaveIdea]> = Memo()

    var body: some View {
        FactsReader { (facts: AppFacts) in
            let ideas: [LeaveIdea] = found(facts)
            if !ideas.isEmpty {
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    PLTSectionHeader(title: "Bon moment pour poser")
                    ForEach(ideas) { (idea: LeaveIdea) in
                        Button { choose(idea) } label: { LeaveIdeaCard(idea: idea) }
                            .buttonStyle(PLTPressStyle())
                            .pltRise()
                    }
                }
            }
        }
    }

    private func found(_ facts: AppFacts) -> [LeaveIdea] {
        let calendar: Calendar = Calendar.current
        let now: Date = Date()
        let follows: Bool = modules.isActive("school_calendar")
        return memo(Key(facts: facts, remaining: remaining, unit: unit, followsSchool: follows, day: calendar.startOfDay(for: now))) {
            LeaveIdeasSection.ideas(facts: facts, remaining: remaining, unit: unit, followsSchool: follows, now: now, calendar: calendar)
        }
    }

    /// Le planning connu, plus les semaines à venir que le rythme sait déjà remplir.
    private static func ideas(facts: AppFacts, remaining: Double, unit: LeaveUnit, followsSchool: Bool, now: Date, calendar: Calendar) -> [LeaveIdea] {
        var planned: [Date] = facts.shifts.filter { $0.activity == .work && $0.start > now }.map { $0.start }
        let saved: HorRotation = ModuleFlag.isEnabled("schedule_rotation") ? HorStores.rotation.load(defaultValue: HorRotation(anchor: now, weeks: [])) : HorRotation(anchor: now, weeks: [])
        if let cycle = PlanningCycle.of(shifts: facts.shifts, leaves: facts.leaves, saved: saved, now: now, calendar: calendar) {
            let first: Date = PlanningRules.shiftWeek(PlanningRules.weekStart(for: now, calendar: calendar), by: 1, calendar: calendar)
            let weeks: [Date] = (0..<(LeaveIdeas.horizonDays / 7)).map { PlanningRules.shiftWeek(first, by: $0, calendar: calendar) }.filter { (monday: Date) -> Bool in
                let end: Date = PlanningRules.shiftWeek(monday, by: 1, calendar: calendar)
                return !planned.contains { $0 >= monday && $0 < end }
            }
            planned += cycle.items(weeks: weeks, shifts: facts.shifts, leaves: facts.leaves, blocks: [], now: now, calendar: calendar)
                .filter { $0.activity == .work }.map { $0.start }
        }
        let school: EcoleSnapshot? = followsSchool ? EcoleSnapshotLoader.load() : nil
        return LeaveIdeas.best(facts: facts, planned: planned, remaining: remaining, unit: unit,
                               isSchoolBreak: school.map { SchoolCalendarRules.breakTest(in: $0.breaks, zone: $0.zone, calendar: calendar) }, now: now, calendar: calendar)
    }
}

/// Une idée : le repos gagné, ce qu'il coûte, et chaque jour dessiné.
private struct LeaveIdeaCard: View {
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    let idea: LeaveIdea

    var body: some View {
        let calendar: Calendar = Calendar.current
        let layout: AnyLayout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.xs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Theme.Spacing.s))
        PLTCard {
            layout {
                Text("\(DonneesText.plural(idea.restDays, "jour", "jours")) de repos")
                    .font(.system(.title3, design: .rounded).weight(.bold))
                    .foregroundStyle(palette.textPrimary)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                Text(DonneesText.plural(idea.cost, "jour posé", "jours posés"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.work)
            }
            LeaveIdeaStrip(days: idea.days, firstWeekday: weekday(before: idea.restStart, calendar: calendar))
            Text(CongesFormat.range(start: idea.start, end: idea.end, calendar: calendar))
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(DonneesText.plural(idea.restDays, "jour", "jours")) de repos pour \(DonneesText.plural(idea.cost, "jour posé", "jours posés")), \(CongesFormat.range(start: idea.start, end: idea.end, calendar: calendar))")
        .accessibilityAddTraits(.isButton)
    }

    /// 0 = lundi, pour le jour de taf qui précède le repos.
    private func weekday(before day: Date, calendar: Calendar) -> Int {
        return (calendar.component(.weekday, from: day) + 4) % 7
    }
}

/// Le taf, puis les jours posés entre les jours déjà libres, puis le taf. Les jours posés se remplissent l'un après l'autre.
private struct LeaveIdeaStrip: View {
    @Environment(\.palette) private var palette
    let days: [LeaveIdea.Day]
    let firstWeekday: Int

    private static let letters: [String] = ["L", "M", "M", "J", "V", "S", "D"]

    var body: some View {
        let hasLetters: Bool = days.count <= 14
        PLTGrow { (growth: Double) in
            HStack(spacing: hasLetters ? 4 : 2) {
                ForEach(Array(days.enumerated()), id: \.offset) { (index: Int, day: LeaveIdea.Day) in
                    cell(day, letter: hasLetters ? LeaveIdeaStrip.letters[(firstWeekday + index) % 7] : nil)
                        .scaleEffect(y: day == .leave ? 0.35 + 0.65 * growth : 1, anchor: .bottom)
                        .animation(.spring(duration: 0.45, bounce: 0.3).delay(Double(index) * 0.03), value: growth)
                }
            }
        }
        .frame(height: 34)
        .dynamicTypeSize(.large)
    }

    private func cell(_ day: LeaveIdea.Day, letter: String?) -> some View {
        return RoundedRectangle(cornerRadius: letter == nil ? 3 : 7, style: .continuous)
            .fill(color(day))
            .overlay {
                if day == .holiday {
                    Image(systemName: "flag.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(palette.warning)
                } else if let letter = letter {
                    Text(letter)
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(day == .leave ? palette.background : palette.textSecondary)
                        .minimumScaleFactor(0.6)
                }
            }
    }

    private func color(_ day: LeaveIdea.Day) -> Color {
        switch day {
        case .work: return palette.workSoft
        case .off: return palette.fill
        case .leave: return palette.work
        case .holiday: return palette.warningSoft
        }
    }
}
