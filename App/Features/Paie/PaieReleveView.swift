import SwiftUI
import SwiftData

/// Relevé d'heures d'un mois (section 20.2) : une ligne par jour avec les catégories, les totaux, partageable en texte ou en CSV.
/// C'est une estimation d'après tes sessions. Écran poussé depuis PaieView.
struct PaieReleveView: View {
    let contract: Contract
    /// Le jour où la paie se clôture, 0 pour le mois entier.
    var closingDay: Int = 0

    @Environment(\.palette) private var palette
    @Environment(AppSettings.self) private var settings
    @Environment(\.modelContext) private var context

    @State private var monthStart: Date = PaieView.firstOfMonth(Date())
    @State private var hasOpened: Bool = false
    @State private var csvURL: URL? = nil
    @State private var exportFailed: Bool = false
    @State private var reviewWeek: Date? = nil

    private var calendar: Calendar { return Calendar.current }

    private var isCurrentMonth: Bool {
        let current: DateInterval = ArgentPeriod.interval(containing: Date(), closingDay: closingDay, calendar: calendar)
        return calendar.isDate(monthStart, equalTo: ArgentPeriod.closingMonth(of: current, calendar: calendar), toGranularity: .month)
    }

    private var period: DateInterval? {
        return closingDay > 0 ? ArgentPeriod.interval(closingMonth: monthStart, closingDay: closingDay, calendar: calendar) : nil
    }

    /// Le mois et les semaines autour, rien d'autre.
    private var sessions: [WorkSession] { return PaieMois.near(monthStart, period: period, context: context, calendar: calendar).sessions }

    private func buildStatement() -> HoursStatement {
        let ctx: PaieRulesContext = PaieRulesContext.load(contract: contract)
        let comps: DateComponents = calendar.dateComponents([.year, .month], from: monthStart)
        return HoursStatementBuilder.build(year: comps.year ?? 0, month: comps.month ?? 1,
                                           sessions: PaieData.inputs(sessions: sessions, contract: contract),
                                           base: settings.calculationBase,
                                           rules: ctx.rules,
                                           employerName: contract.employer?.name ?? "",
                                           packName: ctx.pack.name,
                                           period: period,
                                           now: Date(), calendar: calendar)
    }

    var body: some View {
        FactsReader { (_: AppFacts) in page }
            .onAppear {
                if hasOpened { return }
                hasOpened = true
                monthStart = PaieMois.opening(closingDay: closingDay, context: context, calendar: calendar)
            }
    }

    private var page: some View {
        let st: HoursStatement = buildStatement()
        let text: String = HoursStatementBuilder.text(st, period: period, calendar: calendar)
        let key: String = "\(st.year)-\(st.month)-\(st.totalSeconds)-\(st.days.count)-\(st.sessionCount)-\(settings.calculationBase.rawValue)"
        return FonctionPage(title: "Relevé d'heures", hero: {
            ReponseHero(label: st.base.title, value: st.days.isEmpty ? "Aucune session" : Formatting.duration(seconds: st.totalSeconds),
                        note: st.days.isEmpty ? nil : DonneesText.plural(st.days.count, "jour de taf", "jours de taf"))
            monthNavigator
        }, content: {
            flags(st)
            if !st.days.isEmpty {
                daysSection(st)
                totalsSection(st)
                shareSection(text)
            }
        })
        .task(id: key) {
            prepareCSV(st)
        }
        .navigationDestination(isPresented: Binding<Bool>(get: { return reviewWeek != nil },
                                                          set: { (shown: Bool) in if !shown { reviewWeek = nil } })) {
            WeeklyReviewView(week: reviewWeek ?? monthStart)
        }
    }

    private var monthNavigator: some View {
        DOPeriodNav(title: PaieFormat.periodTitle(monthStart, period: period, calendar: calendar), previousLabel: "Mois précédent", nextLabel: "Mois suivant",
                    canGoForward: !isCurrentMonth) { (delta: Int) in
            shiftMonth(delta)
        }
    }

    private func shiftMonth(_ delta: Int) {
        if let d = calendar.date(byAdding: .month, value: delta, to: monthStart) { monthStart = d }
    }

    @ViewBuilder
    private func flags(_ st: HoursStatement) -> some View {
        if st.doubtSessionCount > 0 {
            PLTBanner(kind: .warning,
                      title: PaieFormat.plural(st.doubtSessionCount, "heure à choisir", "heures à choisir"),
                      message: "Heure exacte comptée en attendant ton choix.",
                      actionTitle: "Choisir", action: { openReview() })
        }
        if st.liveSessionCount > 0 {
            DOMention(text: "Session en cours comprise.")
        }
        if st.unconfirmedSessionCount > 0 {
            PLTBanner(kind: .info,
                      title: PaieFormat.plural(st.unconfirmedSessionCount, "session à confirmer n'est pas comptée", "sessions à confirmer ne sont pas comptées"),
                      actionTitle: "Confirmer", action: { openReview() })
        }
    }

    private func openReview() {
        reviewWeek = PaieData.firstToReview(sessions, monthStart: period?.start ?? monthStart, calendar: calendar) ?? monthStart
    }

    private func daysSection(_ st: HoursStatement) -> some View {
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Jour par jour")
            PLTListGroup {
                ForEach(0..<st.days.count, id: \.self) { i in
                    dayRow(st.days[i], showsSeparator: i < st.days.count - 1)
                }
            }
        }
    }

    private func dayRow(_ d: StatementDay, showsSeparator: Bool) -> some View {
        var lines: [String] = []
        for s in d.sessions {
            var text: String = Formatting.clock(s.exactStart, calendar: calendar) + " à "
            if let e = s.exactEnd { text += Formatting.clock(e, calendar: calendar) } else { text += "en cours" }
            if s.hasDoubt { text += ", borne à confirmer" }
            lines.append(text)
        }
        if lines.isEmpty { lines.append("Suite de la veille") }
        var cats: [String] = []
        for c in PayCategory.allCases where d.seconds(c) > 0 {
            cats.append(c.title + " " + Formatting.duration(seconds: d.seconds(c)))
        }
        if d.overtimeSeconds > 0 { cats.append("Au-delà du seuil " + Formatting.duration(seconds: d.overtimeSeconds)) }
        let subtitle: String = lines.joined(separator: " ; ") + ". " + cats.joined(separator: ", ")
        return NavigationLink {
            PlanningJourView(day: d.day)
        } label: {
            PLTRow(title: DonneesText.capitalized(DonneesText.dayTitle(d.day, calendar: calendar)),
                   subtitle: subtitle,
                   value: Formatting.duration(seconds: d.totalSeconds),
                   showsChevron: true,
                   showsSeparator: showsSeparator)
        }
        .buttonStyle(.pltRow)
    }

    private func totalsSection(_ st: HoursStatement) -> some View {
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: period == nil ? "Totaux du mois" : "Totaux de la période")
            PLTListGroup {
                ForEach(0..<PayCategory.allCases.count, id: \.self) { i in
                    let c: PayCategory = PayCategory.allCases[i]
                    PLTRow(title: c.title, value: Formatting.duration(seconds: st.total(c)))
                }
                PLTRow(title: "Dont au-delà du seuil hebdomadaire",
                       value: Formatting.duration(seconds: st.overtimeSeconds),
                       showsSeparator: false)
            }
            Text("Estimation selon " + ConventionPackName.spoken(st.packName) + ". Ta fiche de paie fait foi.")
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
        }
    }

    private func shareSection(_ text: String) -> some View {
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Partager")
            if exportFailed {
                PLTBanner(kind: .error, title: "Fichier CSV pas préparé")
            }
            PLTListGroup {
                ShareLink(item: text) {
                    PLTRow(title: "Partager en texte")
                }
                .buttonStyle(.pltRow)
                if let url = csvURL {
                    ShareLink(item: url) {
                        PLTRow(title: "Partager en CSV", showsSeparator: false)
                    }
                    .buttonStyle(.pltRow)
                } else {
                    PLTRow(title: "Partager en CSV", subtitle: "Pas encore prêt", showsSeparator: false)
                }
            }
        }
    }

    private func prepareCSV(_ st: HoursStatement) {
        if st.days.isEmpty {
            csvURL = nil
            return
        }
        let csv: String = "\u{FEFF}" + HoursStatementBuilder.csv(st, calendar: calendar)
        let month: String = PayExport.monthKey(year: st.year, month: st.month)
        let url: URL = FileManager.default.temporaryDirectory.appendingPathComponent("PersonalLifeTracker-releve-\(month).csv")
        do {
            try Data(csv.utf8).write(to: url, options: [.atomic])
            csvURL = url
            exportFailed = false
        } catch {
            csvURL = nil
            exportFailed = true
        }
    }
}
