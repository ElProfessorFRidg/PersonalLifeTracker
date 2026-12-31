import SwiftUI

/// Jours d'affilée, repos courts et durées à ne pas dépasser.
struct CTRestView: View {
    @AppStorage("plt.rest_alert.threshold") private var threshold: Int = 6
    /// Saisie par toi, jamais déduite. 0 : pas saisie.
    @AppStorage("plt.age_rules.birth") private var birthStamp: Double = 0

    var body: some View {
        FactsReader { (facts: AppFacts) in
            page(facts)
        }
    }

    private var options: some View {
        PLTCard {
            PLTStepperRow("Me prévenir à partir de", valueText: "\(threshold) jours d'affilée", value: $threshold, in: 2...14)
            if birthStamp != 0 {
                DatePicker("Date de naissance", selection: Binding<Date>(get: { Date(timeIntervalSince1970: birthStamp) }, set: { birthStamp = $0.timeIntervalSince1970 }),
                           in: ...Date(), displayedComponents: .date)
                Button("Effacer ma date", role: .destructive) { birthStamp = 0 }.frame(minHeight: 44)
            }
        }
    }

    @ViewBuilder
    private var sources: some View {
        CTNote(text: "À vérifier. Repères relevés le \(ContratLaw.checkedOn).")
        CTSourceLink(source: ContratLaw.weeklyRestSource)
        if birthStamp == 0 { CTSourceLink(source: ContratLaw.adultSource) }
    }

    private var band: ContratAgeBand {
        guard let birth = CTPrefs.birthDate() else { return .adult }
        return ContratAgeBand.band(age: ContratAge.age(birth: birth, on: Date(), calendar: Calendar.current))
    }

    @ViewBuilder
    private func page(_ facts: AppFacts) -> some View {
        let now: Date = Date()
        let calendar: Calendar = Calendar.current
        let spans: [CTWorkSpan] = ContratWork.spans(facts: facts, now: now, calendar: calendar)
        let days: Set<Date> = ContratWork.workedDays(spans, calendar: calendar)
        let streak: Int = ContratWork.streak(around: now, days: days, calendar: calendar)
        let week: DateInterval = FactPeriods.week(now, calendar: calendar)
        let inWeek: Int = days.filter { $0 >= week.start && $0 < week.end }.count
        let recent: [CTWorkSpan] = spans.filter { $0.start > now.addingTimeInterval(-14 * 86_400) }
        let short: [(restart: Date, minutes: Int)] = ContratWork.shortRests(recent, minimumMinutes: band.dailyRestMinutes, calendar: calendar)
        FonctionPage(title: "Repos et limites", hero: {
            if spans.isEmpty {
                ToolHeadline("Aucun taf noté")
            } else {
                ReponseHero(label: "D'affilée, prévu compris", value: DonneesText.plural(streak, "jour", "jours"),
                            note: "\(DonneesText.plural(inWeek, "jour travaillé", "jours travaillés")) cette semaine")
            }
        }, content: {
            if !days.isEmpty { PLTCard { RestChainView(weeks: ContratWork.chain(days, now: now, calendar: calendar)) } }
            streakAlert(inWeek: inWeek, streak: streak)
            if let rest = ContratWork.shortRests(recent, minimumMinutes: 24 * 60, calendar: calendar).min(by: { $0.minutes < $1.minutes }), short.isEmpty {
                PLTCard {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Repos le plus court").font(.body.weight(.medium))
                        Spacer(minLength: Theme.Spacing.s)
                        Text(Formatting.duration(minutes: rest.minutes)).font(.system(.title3, design: .rounded).weight(.bold).monospacedDigit())
                    }
                    CTNote(text: DonneesText.capitalized(DonneesText.dayTitle(rest.restart, calendar: calendar)))
                }
            }
            rests(short)
            if spans.isEmpty { HorImportButton() }
            AgeLimitsSection(facts: facts).id("age_rules")
            sources
        }, settings: {
            options
        })
    }

    @ViewBuilder
    private func streakAlert(inWeek: Int, streak: Int) -> some View {
        if inWeek > ContratLaw.maxWorkDaysPerCalendarWeek {
            PLTBanner(kind: .warning, title: "7 jours sur 7 cette semaine",
                      message: "Le Code du travail limite à 6 jours par semaine civile.")
        } else if streak >= threshold {
            PLTBanner(kind: .info, title: "Tu enchaînes \(streak) jours",
                      message: "Peut être permis à cheval sur deux semaines civiles.")
        }
    }

    @ViewBuilder
    private func rests(_ short: [(restart: Date, minutes: Int)]) -> some View {
        ForEach(short, id: \.restart) { item in
            PLTBanner(kind: .warning, title: "Repos court : \(Formatting.duration(minutes: item.minutes))",
                      message: "Reprise \(DonneesText.nearDay(item.restart, calendar: Calendar.current)). Repère : \(band.dailyRestMinutes / 60) h, des dérogations existent.")
        }
    }
}

/// Trois semaines en chaîne : les jours de taf s'accrochent, un repos la casse.
private struct RestChainView: View {
    @Environment(\.palette) private var palette
    let weeks: [[ContratWork.ChainDay]]

    var body: some View {
        PLTGrow { (growth: Double) in
            VStack(spacing: Theme.Spacing.s) {
                HStack(spacing: 0) {
                    ForEach(weeks.first ?? []) { (day: ContratWork.ChainDay) in
                        Text(day.day.formatted(.dateTime.weekday(.narrow).locale(Locale(identifier: "fr_FR"))))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.textSecondary)
                            .frame(maxWidth: .infinity)
                    }
                }
                .accessibilityHidden(true)
                ForEach(Array(weeks.enumerated()), id: \.offset) { (row: Int, week: [ContratWork.ChainDay]) in
                    HStack(spacing: 0) {
                        ForEach(Array(week.enumerated()), id: \.element.id) { (column: Int, day: ContratWork.ChainDay) in
                            link(day, isNextHeld: column < 6 && week[column + 1].holdsPrevious, isFirst: column == 0)
                                .scaleEffect(growth == 1 ? 1 : 0.2)
                                .opacity(growth)
                                .pltAnimation(.spring(duration: 0.35, bounce: 0.3).delay(Double(row * 7 + column) * 0.016), value: growth)
                        }
                    }
                }
            }
        }
    }

    private func color(_ day: ContratWork.ChainDay) -> Color { return day.isLong ? palette.warning : palette.work }

    private func link(_ day: ContratWork.ChainDay, isNextHeld: Bool, isFirst: Bool) -> some View {
        let tint: Color = color(day)
        return ZStack {
            HStack(spacing: 0) {
                Rectangle().fill(day.holdsPrevious && !isFirst ? tint : .clear)
                Rectangle().fill(isNextHeld ? tint : .clear)
            }
            .frame(height: 6)
            .opacity(day.isAhead ? 0.45 : 1)
            Circle()
                .fill(day.isWorked ? (day.isAhead ? palette.surfaceRaised : tint) : palette.surfaceRaised)
                .overlay {
                    Circle().strokeBorder(day.isWorked ? tint : palette.separator, style: StrokeStyle(lineWidth: day.isWorked ? 2.5 : 1.5, dash: day.isAhead && day.isWorked ? [4, 3] : []))
                }
                .frame(width: 36, height: 36)
            Text(day.day.formatted(.dateTime.day()))
                .font(.system(size: 14, weight: day.isToday ? .heavy : .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(day.isWorked && !day.isAhead ? palette.background : palette.textPrimary)
                .opacity(day.isWorked || day.isToday ? 1 : 0.6)
            if day.isToday {
                Circle().strokeBorder(palette.textPrimary, lineWidth: 2.5).frame(width: 44, height: 44)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 46)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(DonneesText.dayTitle(day.day, calendar: Calendar.current))
        .accessibilityValue(day.isWorked ? (day.isAhead ? "Taf prévu" : "Taf") : "Repos")
    }
}
