import SwiftUI

/// La question du moment : une arrivée à confirmer, ou combien compter pour une session finie. Rien n'est coché d'avance.
struct AccueilQuestionCard: View {
    let session: WorkSession
    let base: CalculationBase
    let now: Date
    let report: (String?) -> Void
    let onPostpone: () -> Void
    let onWhy: () -> Void

    @Environment(\.palette) private var palette

    @ViewBuilder
    var body: some View {
        if !session.isDeleted && session.modelContext != nil { card }
    }

    private var card: some View {
        PLTCard {
            HStack(alignment: .top, spacing: Theme.Spacing.s) {
                NavigationLink {
                    SessionDetailView(session: session)
                } label: {
                    heading
                }
                .buttonStyle(.pltTap)
                .accessibilityHint("Corriger la session")
                menu
            }
            if session.endDate != nil || session.activity == .unknown {
                SessionAnswerButtons(session: session, base: base, report: report)
            } else {
                SessionButtonPair {
                    SessionAnswerButtons(session: session, base: base, report: report)
                    NavigationLink {
                        SessionDetailView(session: session)
                    } label: {
                        Text("Corriger l'heure")
                    }
                    .buttonStyle(.pltSecondary)
                }
            }
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
            if session.endDate == nil {
                Text(NowCardText.detectedTitle(session))
                    .font(.system(.title3, design: .rounded).weight(.bold))
                    .foregroundStyle(palette.textPrimary)
            } else {
                Text("\(AccueilRules.dayName(session.startDate, now: now, calendar: session.calendar)), \(SessionDisplay.rangeText(session))")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(palette.textSecondary)
                Text(SessionDisplay.title(session))
                    .font(.system(.title3, design: .rounded).weight(.bold))
                    .foregroundStyle(palette.textPrimary)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var menu: some View {
        Menu {
            Button("Pas maintenant", action: onPostpone)
            Button("Pourquoi cette carte ?", action: onWhy)
        } label: {
            Image(systemName: "ellipsis")
                .font(.body.weight(.semibold))
                .foregroundStyle(palette.textSecondary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.pltTap)
        .accessibilityLabel("Plus d'options")
    }
}

/// Fait et prévu face au contrat, puis le mois.
struct AccueilWeekCard: View {
    let data: AccueilData
    let hidesMoney: Bool

    @Environment(AppSettings.self) private var settings
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage(WeekGoal.key) private var lastGoal: String = ""

    var body: some View {
        card.task(id: data.week.doneMinutes) {
            // La jauge finit de se remplir, puis les heures tombent.
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, !DemoMode.shared.isOn,
                  let id = WeekGoal.reached(data.week, now: data.now, last: lastGoal, calendar: data.calendar) else { return }
            lastGoal = id
            NotificationCenter.default.post(name: .pltRain, object: nil)
        }
    }

    @ViewBuilder
    private var card: some View {
        let week: AccueilWeek = data.week
        PLTCard {
            Text("Cette semaine")
                .font(.system(.headline, design: .rounded))
                .accessibilityAddTraits(.isHeader)
            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xs) {
                Text(DonneesText.glued(ContractHoursText.hours(week.doneMinutes)))
                    .font(.system(.largeTitle, design: .rounded).weight(.bold).monospacedDigit())
                    .contentTransition(.numericText())
                    .pltAnimation(value: week.doneMinutes)
                if let quota = week.quotaMinutes {
                    Text("/ \(DonneesText.glued(ContractHoursText.hours(quota)))")
                        .font(.system(.title3, design: .rounded).weight(.semibold).monospacedDigit())
                        .foregroundStyle(palette.textSecondary)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .accessibilityElement(children: .combine)
            if let quota = week.quotaMinutes {
                PLTGauge(done: Double(week.doneMinutes), planned: Double(week.plannedMinutes), target: Double(quota),
                         summary: gaugeSummary(week, quota: quota))
                underGauge(week)
            }
            Rectangle()
                .fill(palette.separator)
                .frame(height: 0.5)
                .accessibilityHidden(true)
            if let next = data.nextWeek {
                line("Semaine prochaine", value: Text(hours(next.plannedMinutes)), gap: next.gap)
            }
            line(monthName, value: Text(monthValue), gap: nil)
        }
    }

    /// Le vide de la barre, c'est l'écart : il s'écrit dessous, à droite, en face de ce qui est fait et prévu.
    private func underGauge(_ week: AccueilWeek) -> some View {
        let layout: AnyLayout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.xs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Theme.Spacing.s))
        return layout {
            if week.plannedMinutes + week.waitingMinutes > 0 {
                HoursSplit(done: week.doneMinutes, waiting: week.waitingMinutes, planned: week.plannedMinutes)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityHidden(true)
            } else if !typeSize.isAccessibilitySize {
                Spacer(minLength: 0)
            }
            if let gap = week.gap {
                gapText(gap)
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .fixedSize()
            }
        }
    }

    private func gapText(_ gap: HoursGap) -> Text {
        return Text(gap.text).foregroundStyle(gap.isMore ? palette.warning : palette.textPrimary)
    }

    private func line(_ label: String, value: Text, gap: HoursGap?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
            Text(label)
                .foregroundStyle(palette.textSecondary)
            Spacer(minLength: Theme.Spacing.s)
            (gap.map { value + Text(", ") + gapText($0) } ?? value)
                .fontWeight(.semibold)
                .foregroundStyle(palette.textPrimary)
                .multilineTextAlignment(.trailing)
        }
        .font(.subheadline.monospacedDigit())
        .accessibilityElement(children: .combine)
    }

    private func hours(_ minutes: Int) -> String {
        return DonneesText.glued(ContractHoursText.hours(minutes))
    }

    private func gaugeSummary(_ week: AccueilWeek, quota: Int) -> String {
        return "\(ContractHoursText.hours(week.doneMinutes)) faites, \(ContractHoursText.hours(week.plannedMinutes)) prévues, \(week.waitingMinutes > 0 ? "\(ContractHoursText.hours(week.waitingMinutes)) à confirmer, " : "")contrat de \(ContractHoursText.hours(quota))"
    }

    private var monthName: String {
        return QuoText.sentenceCase(Formatting.formatter("LLLL", calendar: data.calendar).string(from: data.monthDate))
    }

    /// « 42 h 10, ≈ 512 € net »
    private var monthValue: String {
        guard let cents = data.monthNetCents else { return hours(data.monthSeconds / 60) }
        let money: String = hidesMoney ? "••••" : settings.roughMoney(PayMath.units(fromCents: cents))
        return "\(hours(data.monthSeconds / 60)), ≈ \(money) net"
    }
}

/// Le prochain taf et la prochaine journée de cours quand le cadran ne les montre pas déjà, avec le férié et le conflit de cours.
struct AccueilNextSection: View {
    let data: AccueilData
    let isRunning: Bool

    @Environment(ModuleStore.self) private var modules
    @State private var team: [EchMember] = []

    var body: some View {
        content
            .onAppear { team = modules.isActive("team_swaps") ? EchStores.team.load(defaultValue: []) : [] }
    }

    @ViewBuilder
    private var content: some View {
        let work: AccueilSlot? = data.nextWork.flatMap { isUseful($0) ? $0 : nil }
        let school: AccueilSlot? = data.nextSchoolDay.flatMap { data.isOnDial($0, isRunning: isRunning) ? nil : $0 }
        if work != nil || school != nil {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                PLTSectionHeader(title: work == nil ? "Prochains cours" : school == nil ? "Prochain taf" : "Ensuite")
                PLTListGroup {
                    if let day = school, day.start < work?.start ?? .distantFuture { schoolRow(day, showsSeparator: work != nil) }
                    if let slot = work { workRows(slot, showsSeparator: school.map { $0.start >= slot.start } ?? false) }
                    if let day = school, let slot = work, day.start >= slot.start { schoolRow(day, showsSeparator: false) }
                }
            }
        }
    }

    private func schoolRow(_ day: AccueilSlot, showsSeparator: Bool) -> some View {
        NavigationLink {
            PlanningJourView(day: day.start)
        } label: {
            PLTRow(symbol: ActivityType.education.symbolName, tone: .study,
                   title: "\(dayName(day.start)), \(AccueilRules.range(day, calendar: data.calendar))",
                   subtitle: day.label.isEmpty ? data.name(day) : "\(day.label) en premier",
                   showsChevron: true, showsSeparator: showsSeparator)
        }
        .buttonStyle(.pltRow)
    }

    @ViewBuilder
    private func workRows(_ slot: AccueilSlot, showsSeparator: Bool) -> some View {
        NavigationLink {
            PlanningJourView(day: slot.start)
        } label: {
            PLTRow(symbol: ActivityType.work.symbolName, tone: .work,
                   title: "\(dayName(slot.start)), \(AccueilRules.range(slot, calendar: data.calendar))",
                   subtitle: workSubtitle(slot),
                   showsChevron: true, showsSeparator: data.conflict != nil || showsSeparator)
        }
        .buttonStyle(.pltRow)
        if let conflict = data.conflict {
            NavigationLink {
                conflictScreen(conflict)
            } label: {
                PLTRow(symbol: "exclamationmark.triangle", tone: .danger,
                       title: "Conflit \(dayName(conflict.shift.start).lowercased())",
                       subtitle: "\(Formatting.duration(minutes: conflict.missedMinutes)) de cours sur ton taf",
                       showsChevron: true, showsSeparator: showsSeparator)
            }
            .buttonStyle(.pltRow)
        }
    }

    private func workSubtitle(_ slot: AccueilSlot) -> String {
        let place: String = data.isHoliday(slot) ? "\(data.name(slot)), férié" : data.name(slot)
        guard let company = EchTeamRules.company(team, start: slot.start, end: slot.end) else { return place }
        return "\(place)\n\(company)"
    }

    private func isUseful(_ slot: AccueilSlot) -> Bool {
        return data.conflict != nil || data.isHoliday(slot) || !data.isOnDial(slot, isRunning: isRunning)
    }

    private func dayName(_ date: Date) -> String {
        return AccueilRules.dayName(date, now: data.now, calendar: data.calendar)
    }

    @ViewBuilder
    private func conflictScreen(_ conflict: ClassWorkConflict) -> some View {
        if modules.isActive("class_work_tradeoff") {
            ModuleScreenHost(moduleID: "class_work_tradeoff")
        } else {
            PlanningJourView(day: conflict.shift.start)
        }
    }
}

/// Totaux et sessions du jour.
struct AccueilTodaySection: View {
    let data: AccueilData
    /// Sessions qui touchent aujourd'hui, de la plus ancienne à la plus récente.
    let sessions: [WorkSession]
    let onShowAll: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?

    var body: some View {
        if sessions.isEmpty {
            // Rien à montrer : pas de titre ni de carte vide, juste l'accès aux autres jours. Ajouter est en haut de l'écran.
            PLTListGroup {
                PLTRow(symbol: "clock.arrow.circlepath", tone: .neutral, title: "Toutes tes sessions", showsChevron: true, showsSeparator: false,
                       action: onShowAll)
            }
        } else {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                PLTSectionHeader(title: "Aujourd'hui", actionTitle: "Tout voir", action: onShowAll)
                PLTCard {
                    PLTTwinFigures(left: (label: "Taf", value: DaySummary.tileValue(data.work)),
                                   right: (label: "Cours", value: DaySummary.tileValue(data.study)))
                }
                PLTListGroup {
                    ForEach(sessions, id: \.uid) { (session: WorkSession) in
                        NavigationLink {
                            SessionDetailView(session: session)
                        } label: {
                            PLTRow(symbol: session.activity.symbolName,
                                   tone: session.activity.tone,
                                   title: SessionDisplay.title(session),
                                   subtitle: subtitle(session),
                                   value: Formatting.duration(seconds: SessionDurations.shown(session.worked(base: data.facts.base, now: data.now).seconds, exact: session.exactSeconds(now: data.now), activity: session.activity)),
                                   showsChevron: true,
                                   showsSeparator: session.uid != sessions.last?.uid)
                        }
                        .buttonStyle(.pltRow)
                        .pltSwipeActions(actions(session))
                    }
                }
            }
        }
    }

    /// Supprimer d'ici seulement si « Annuler » peut tout remettre.
    private func actions(_ session: WorkSession) -> [PLTSwipeAction] {
        guard let undo = undoCenter, undo.isEnabled, session.endDate != nil else { return [] }
        return [PLTSwipeAction(title: "Supprimer", symbol: "trash", isDestructive: true) {
            SessionControls.delete(session, context: context, undo: undo)
        }]
    }

    private func subtitle(_ session: WorkSession) -> String {
        let range: String = SessionDisplay.rangeText(session)
        return SessionRules.needsConfirmation(session.listItem) ? "\(range), à confirmer" : range
    }
}
