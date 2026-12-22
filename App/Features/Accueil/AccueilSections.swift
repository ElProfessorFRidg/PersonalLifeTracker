import SwiftUI

/// La question du moment : une arrivée à confirmer, ou combien compter pour une session finie. Rien n'est coché d'avance.
struct AccueilQuestionCard: View {
    let session: WorkSession
    let base: CalculationBase
    let now: Date
    let onConfirm: () -> Void
    /// La réponse, et vrai s'il y en avait plusieurs.
    let onAnswer: (SessionChoice, Bool) -> Void
    let onPostpone: () -> Void
    let onWhy: () -> Void

    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        PLTCard {
            HStack(alignment: .top, spacing: Theme.Spacing.s) {
                NavigationLink {
                    SessionDetailView(session: session)
                } label: {
                    heading
                }
                .buttonStyle(.plain)
                .accessibilityHint("Corriger la session")
                menu
            }
            if let end = session.endDate {
                answers(end: end)
            } else {
                SessionButtonPair {
                    Button("Oui, c'est bon", action: onConfirm)
                        .buttonStyle(.pltPrimary)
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
        .buttonStyle(.plain)
        .accessibilityLabel("Plus d'options")
    }

    private func answers(end: Date) -> some View {
        let choices: [SessionChoice] = SessionChoiceRules.choices(start: session.startDate, end: end, base: base,
                                                                  unpaid: UnpaidBreaks.intervals(for: session.uid), calendar: session.calendar)
        return SessionButtonPair {
            ForEach(choices) { (choice: SessionChoice) in
                PLTChoiceButton(title: choices.count == 1 ? "Confirmer \(choice.durationText)" : choice.durationText,
                                detail: choice.answer.title, isProminent: false) {
                    onAnswer(choice, choices.count > 1)
                }
            }
        }
    }
}

/// Fait et prévu face au contrat, puis le mois.
struct AccueilWeekCard: View {
    let data: AccueilData
    let hidesMoney: Bool

    @Environment(AppSettings.self) private var settings
    @Environment(\.palette) private var palette

    var body: some View {
        let week: AccueilWeek = data.week
        PLTCard {
            HStack(alignment: .firstTextBaseline) {
                Text("Cette semaine")
                    .font(.system(.headline, design: .rounded))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: Theme.Spacing.s)
                if let gap = week.gapText {
                    Text(gap)
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(week.overMinutes > 0 ? palette.warning : palette.textSecondary)
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xs) {
                Text(DonneesText.glued(ContractHoursText.hours(week.doneMinutes)))
                    .font(.system(.largeTitle, design: .rounded).weight(.bold).monospacedDigit())
                    .contentTransition(.numericText())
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
            }
            Text(monthText)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(palette.textSecondary)
        }
    }

    private func gaugeSummary(_ week: AccueilWeek, quota: Int) -> String {
        return "\(ContractHoursText.hours(week.doneMinutes)) faites, \(ContractHoursText.hours(week.plannedMinutes)) prévues, contrat de \(ContractHoursText.hours(quota))"
    }

    /// « Décembre : 42 h 10, ≈ 512,30 € net »
    private var monthText: String {
        let month: String = QuoText.sentenceCase(Formatting.formatter("LLLL", calendar: data.calendar).string(from: data.now))
        let total: String = DonneesText.glued(ContractHoursText.hours(data.monthSeconds / 60))
        guard let cents = data.monthNetCents else { return "\(month) : \(total)" }
        let money: String = hidesMoney ? "••••" : settings.formatMoney(PayMath.units(fromCents: cents))
        return "\(month) : \(total), ≈ \(money) net"
    }
}

/// Le prochain taf quand le cadran ne le montre pas déjà, avec le férié et le conflit de cours.
struct AccueilNextSection: View {
    let data: AccueilData
    let isRunning: Bool

    @Environment(ModuleStore.self) private var modules

    var body: some View {
        if let slot = data.nextWork, isUseful(slot) {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                PLTSectionHeader(title: "Prochain taf")
                PLTListGroup {
                    NavigationLink {
                        PlanningJourView(day: slot.start)
                    } label: {
                        PLTRow(symbol: ActivityType.work.symbolName, tone: .work,
                               title: "\(dayName(slot.start)), \(AccueilRules.range(slot, calendar: data.calendar))",
                               subtitle: data.isHoliday(slot) ? "\(data.name(slot)), férié" : data.name(slot),
                               showsChevron: true, showsSeparator: data.conflict != nil)
                    }
                    .buttonStyle(.plain)
                    if let conflict = data.conflict {
                        NavigationLink {
                            conflictScreen(conflict)
                        } label: {
                            PLTRow(symbol: "exclamationmark.triangle", tone: .danger,
                                   title: "Conflit \(dayName(conflict.shift.start).lowercased())",
                                   subtitle: "\(Formatting.duration(minutes: conflict.missedMinutes)) de cours sur ton taf",
                                   showsChevron: true, showsSeparator: false)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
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

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Aujourd'hui", actionTitle: "Tout voir", action: onShowAll)
            if sessions.isEmpty {
                PLTListGroup {
                    PLTRow(title: "Rien de noté aujourd'hui.", showsSeparator: false)
                }
            } else {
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
                                   value: Formatting.duration(seconds: session.worked(base: data.facts.base, now: data.now).seconds),
                                   showsChevron: true,
                                   showsSeparator: session.uid != sessions.last?.uid)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func subtitle(_ session: WorkSession) -> String {
        let range: String = SessionDisplay.rangeText(session)
        return SessionRules.needsConfirmation(session.listItem) ? "\(range), à confirmer" : range
    }
}
