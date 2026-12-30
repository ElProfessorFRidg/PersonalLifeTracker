import SwiftUI
import SwiftData

/// Demande d'ouverture du formulaire de taux (feuille).
struct PaieRateFormRequest: Identifiable {
    let id: UUID = UUID()
    let contractUID: UUID
    let contractStart: Date
    /// Vrai pour "Je suis au SMIC" : valeur et date proposées par l'app, modifiables.
    let isSmic: Bool
    /// Taux à modifier, nil pour un ajout.
    var editing: PaieRateLine? = nil
    /// Date proposée, nil pour celle calculée par le formulaire.
    var date: Date? = nil
}

/// Mise en forme des textes de la paie (vues seulement).
enum PaieFormat {
    static func formatter(_ pattern: String, calendar: Calendar) -> DateFormatter {
        let f: DateFormatter = Formatting.formatter(pattern, calendar: calendar)
        return f
    }

    /// "Novembre 2026", ou "Novembre, du 21 au 20" avec une période de paie réglée.
    static func periodTitle(_ month: Date, period: DateInterval?, calendar: Calendar) -> String {
        guard let span = period.flatMap({ HoursToSend.span($0, calendar: calendar) }) else { return monthTitle(month, calendar: calendar) }
        return DonneesText.capitalized(DonneesText.months[max(0, min(11, calendar.component(.month, from: month) - 1))]) + ", " + span
    }

    static func monthTitle(_ date: Date, calendar: Calendar) -> String {
        let text: String = formatter("LLLL yyyy", calendar: calendar).string(from: date)
        return text.prefix(1).uppercased() + String(text.dropFirst())
    }

    /// « novembre », avec l'année si ce n'est pas celle en cours.
    static func monthName(_ date: Date, calendar: Calendar) -> String {
        let isThisYear: Bool = calendar.component(.year, from: date) == calendar.component(.year, from: Date())
        return formatter(isThisYear ? "LLLL" : "LLLL yyyy", calendar: calendar).string(from: date)
    }

    /// « de novembre », « d'octobre ».
    static func ofMonth(_ date: Date, calendar: Calendar) -> String {
        let name: String = monthName(date, calendar: calendar)
        return name.hasPrefix("a") || name.hasPrefix("o") ? "d'\(name)" : "de \(name)"
    }

    /// "16 novembre 2026"
    static func longDate(_ date: Date, calendar: Calendar) -> String {
        let text: String = formatter("d MMMM yyyy", calendar: calendar).string(from: date)
        return text.hasPrefix("1 ") ? "1er " + text.dropFirst(2) : text
    }

    /// 0,79 donne "0,79".
    static func ratioText(_ value: Double) -> String {
        return String(format: "%.2f", value).replacingOccurrences(of: ".", with: ",")
    }

    /// Taux horaire : "12,02" avec la devise de l'utilisateur.
    static func rateText(_ rate: Decimal, settings: AppSettings) -> String {
        return settings.formatMoney(PayMath.double(rate))
    }

    static func plural(_ n: Int, _ one: String, _ many: String) -> String {
        return n == 1 ? "1 \(one)" : "\(n) \(many)"
    }
}

/// Écran Paie, ouvert depuis Outils, Emploi ou une fonction. Stats montre la même page dans son troisième onglet.
struct PaieView: View {
    var body: some View {
        PaiePage(isRoot: false, tone: .neutral) { EmptyView() }
    }

    static func firstOfMonth(_ date: Date) -> Date {
        let cal: Calendar = Calendar.current
        let comps: DateComponents = cal.dateComponents([.year, .month], from: date)
        return cal.date(from: comps) ?? date
    }
}

/// Page Paie (sections 20 et 69) : le net du mois en grand, sa courbe, le ticket du calcul, puis taux, convention et exports.
/// Tous les montants sont des estimations d'après les sessions de taf et les taux saisis.
struct PaiePage<Top: View>: View {
    @Environment(\.palette) private var palette
    @Environment(AppSettings.self) private var settings
    @Environment(ModuleStore.self) private var modules
    @Environment(\.modelContext) private var context
    @Environment(\.pltOpenedPart) private var openedPart
    @Query(sort: \Contract.startDate, order: .reverse) private var contracts: [Contract]
    @Query(sort: \PayRate.effectiveDate) private var payRates: [PayRate]

    @AppStorage("plt.age_rules.birth") private var birthStamp: Double = 0
    @AppStorage(PayPreferences.Key.netRatio) private var netRatioStored: Double = PayPreferences.defaultNetRatio
    @AppStorage(PayPreferences.Key.hideAmounts) private var hideAmounts: Bool = false
    @AppStorage(PayPreferences.Key.smicOverride) private var smicOverride: Double = 0

    @State private var monthStart: Date = PaieView.firstOfMonth(Date())
    @State private var hasOpened: Bool = false
    @State private var selectedContractUID: UUID? = nil
    @State private var formRequest: PaieRateFormRequest? = nil
    @State private var monthRate: PaieMonthRateRequest? = nil
    @State private var showCalc: Bool = false
    @State private var showFirstContract: Bool = false
    @State private var showClosing: Bool = false
    /// Semaine de la première session à revoir.
    @State private var reviewWeek: Date? = nil
    @State private var revealed: Bool = false
    @State private var jsonURL: URL? = nil
    @State private var csvURL: URL? = nil
    @State private var exportFailed: Bool = false
    /// Change quand une majoration vient d'être choisie : les règles se relisent.
    @State private var ratesVersion: Int = 0
    /// Relu quand tu changes le choix : l'écran suit tout de suite.
    @State private var basis: ArgentPayBasisData = ArgentPayBasisData.load()
    @State private var closings: ArgentPeriodData = ArgentPeriodData.load()
    /// Les montants vraiment reçus, relus au retour d'une fiche.
    @State private var received: [String: Int] = ArgentPayDateData.load().received
    @State private var payRules: [String: ArgentPayDayRule] = ArgentPayDateData.load().rules

    private let isRoot: Bool
    private let tone: PLTTone
    private let top: Top

    /// `top` : ce que Stats pose au-dessus du montant (titre et sélecteur).
    init(isRoot: Bool, tone: PLTTone, @ViewBuilder top: () -> Top) {
        self.isRoot = isRoot
        self.tone = tone
        self.top = top()
    }

    private var calendar: Calendar { return Calendar.current }

    // MARK: Données

    private var selectedContract: Contract? {
        if let uid = selectedContractUID, let found = contracts.first(where: { $0.uid == uid }) { return found }
        return PaieMois.defaultContract(contracts, today: Date())
    }

    private func hasRate(_ contract: Contract) -> Bool {
        return !PaieData.rateEntries(contract: contract, payRates: payRates).isEmpty
    }

    private func compute(_ contract: Contract) -> PaieMois {
        _ = ratesVersion
        let span: DateInterval? = period(contract)
        let near = PaieMois.near(monthStart, period: span, context: context, calendar: calendar)
        return PaieMois.compute(contract: contract, sessions: near.sessions, payRates: payRates, shifts: near.shifts, monthStart: monthStart, period: span,
                                base: settings.calculationBase, netRatio: netRatioStored, basis: basis, received: received, now: Date(), calendar: calendar)
    }

    private var isCurrentMonth: Bool {
        let current: DateInterval = ArgentPeriod.interval(containing: Date(), closingDay: closing(selectedContract), calendar: calendar)
        return calendar.isDate(monthStart, equalTo: ArgentPeriod.closingMonth(of: current, calendar: calendar), toGranularity: .month)
    }

    private var showsAmountsToggle: Bool {
        guard modules.isActive("pay"), let c = selectedContract else { return false }
        return hasRate(c)
    }

    private var money: PaieMontants { return PaieMontants(settings: settings, isMasked: hideAmounts && !revealed) }

    private func amount(_ cents: Int) -> String { return money.about(cents) }

    private var monthTitle: String { return PaieFormat.monthTitle(monthStart, calendar: calendar) }

    /// « Janvier 2027 », ou « Janvier, du 21 au 20 » avec une période de paie réglée.
    private var periodTitle: String {
        return PaieFormat.periodTitle(monthStart, period: selectedContract.flatMap { period($0) }, calendar: calendar)
    }

    /// Jour de clôture de cet employeur, 0 pour le mois entier.
    private func closing(_ contract: Contract?) -> Int {
        guard modules.isActive("pay_period") else { return 0 }
        return closings.closingDay(PaiePage.employerKey(contract))
    }

    private static func employerKey(_ contract: Contract?) -> String { return contract?.employer?.uid.uuidString ?? "none" }

    /// La clôture vient peut-être d'être réglée : le mois ouvert n'est plus forcément le bon.
    private func reloadClosings() {
        let known: ArgentPeriodData = closings
        closings = ArgentPeriodData.load()
        if !hasOpened || known != closings {
            hasOpened = true
            monthStart = PaieMois.opening(closingDay: closing(selectedContract), context: context, calendar: calendar)
        }
    }

    /// Nil : du 1er au dernier jour.
    private func period(_ contract: Contract) -> DateInterval? {
        let day: Int = closing(contract)
        return day > 0 ? ArgentPeriod.interval(closingMonth: monthStart, closingDay: day, calendar: calendar) : nil
    }

    // MARK: Corps

    var body: some View {
        page
            .onAppear {
                if openedPart == "pay_period" && !hasOpened && selectedContract != nil { showClosing = true }
                reloadClosings()
                let payDates: ArgentPayDateData = ArgentPayDateData.load()
                received = payDates.received
                payRules = payDates.rules
                basis = ArgentPayBasisData.load()
                PaieTauxActions.followInternship(context: context)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    // Dans Stats, l'œil est à côté du titre.
                    if showsAmountsToggle && !isRoot {
                        Button {
                            hideAmounts.toggle()
                            revealed = false
                        } label: {
                            Image(systemName: hideAmounts ? "eye.slash.fill" : "eye.fill")
                                .frame(width: 44, height: 44)
                        }
                        .accessibilityLabel(hideAmounts ? "Afficher les montants" : "Masquer les montants")
                    }
                }
            }
            .sheet(item: $monthRate) { (request: PaieMonthRateRequest) in
                PaieMonthRateSheet(request: request)
            }
            .sheet(item: $formRequest) { (request: PaieRateFormRequest) in
                PaieTauxFormView(request: request)
            }
            .sheet(isPresented: $showCalc) {
                calcSheet
            }
            .sheet(isPresented: $showClosing, onDismiss: { reloadClosings() }) {
                PayClosingSheet(employerKey: PaiePage.employerKey(selectedContract))
            }
            .sheet(isPresented: $showFirstContract) {
                PremierContratSheet(employer: nil)
            }
            .navigationDestination(isPresented: Binding<Bool>(get: { return reviewWeek != nil },
                                                              set: { (shown: Bool) in if !shown { reviewWeek = nil } })) {
                SessionsView(week: reviewWeek ?? monthStart)
            }
    }

    @ViewBuilder
    private var page: some View {
        if modules.isActive("pay"), let contract = selectedContract, hasRate(contract) {
            // Une session, un créneau ou un congé qui change refait le mois.
            FactsReader { (facts: AppFacts) in estimate(compute(contract), jobs: jobs(facts), facts: facts) }
        } else {
            PLTHeroScreen(title: "Paie", isRoot: isRoot, tone: tone, hero: { top }, content: { missing })
        }
    }

    /// Ce qui manque pour estimer la paie, avec le bouton qui le règle.
    @ViewBuilder
    private var missing: some View {
        if !modules.isActive("pay") {
            disabledSection
        } else if let contract = selectedContract {
            noRateSection(contract)
        } else {
            noContractSection
        }
    }

    // MARK: Module désactivé

    private var disabledSection: some View {
        CTEmpty(symbol: "eurosign.circle", title: "La paie est éteinte",
                actionTitle: "Activer la paie", action: { modules.setEnabled("pay", true) })
    }

    // MARK: Pas de contrat, pas de taux

    private var noContractSection: some View {
        CTEmpty(symbol: "briefcase", title: "Il me faut ton contrat",
                actionTitle: "Ajouter mon contrat", action: { showFirstContract = true })
    }

    private func noRateSection(_ contract: Contract) -> some View {
        VStack(spacing: Theme.Spacing.s) {
            CTEmpty(symbol: "eurosign.circle", title: "Il me faut ton taux horaire",
                    actionTitle: "Saisir mon taux", action: { openForm(contract, isSmic: false) })
            Button("Je suis au SMIC") { openForm(contract, isSmic: true) }
                .buttonStyle(.pltSecondary)
            if contracts.count > 1 { contractPicker }
        }
    }

    private func openForm(_ contract: Contract, isSmic: Bool) {
        formRequest = PaieRateFormRequest(contractUID: contract.uid, contractStart: contract.startDate, isSmic: isSmic)
    }

    // MARK: Estimation

    private func estimate(_ mois: PaieMois, jobs: [PaieMois], facts: AppFacts) -> some View {
        let r: PayMonthResult = mois.detail.month
        let key: String = "\(r.year)-\(r.month)-\(r.grossCents)-\(r.netCents)-\(r.retainedSeconds)-\(r.exactSeconds)-\(r.sessionCount)-\(r.doubtSessionCount)-\(mois.grossCents)-\(mois.netCents)-\(settings.currencyCode)-\(settings.calculationBase.rawValue)"
        return PLTHeroScreen(title: "Paie", isRoot: isRoot, tone: tone, hero: {
            top
            monthNavigator
            if mois.hasPay {
                PaieNetHero(revealed: $revealed, mois: mois, settings: settings, monthTitle: monthTitle)
            } else {
                ReponseHero(label: "Net estimé", value: "Aucune session")
            }
        }, content: {
            if jobs.count > 1 { jobsCard(jobs, shown: mois) }
            if contracts.count > max(1, jobs.count) { contractPicker }
            if mois.hasPay {
                breakdownSection(mois)
            }
            flagsSection(r, contract: mois.contract)
            PaieOpenRates(days: r.days.filter { $0.retainedSeconds > 0 }.map { $0.day }, pack: mois.context.pack, rules: mois.context.rules, onChange: { ratesVersion += 1 })
            minimumRateSection(r, mois.context)
            if isCurrentMonth { LeftToSpendSection(facts: facts).id("month_forecast") }
            if isCurrentMonth { OwedMoneyCard(isMasked: hideAmounts && !revealed) }
            SmartStrip(spot: .pay, saidModules: isCurrentMonth ? saidByOwed : [])
            conventionSection(mois.contract, mois.context)
            ToolGroup(spot: .pay, title: "Vérifier et prévoir")
            if r.hasAnySession { exportSection(isMonthly: mois.monthly != nil) }
            sourcesSection
        })
        .task(id: key) {
            prepareExports(mois)
        }
    }

    /// La carte « On te doit » dit déjà les frais, et l'abonnement s'il est saisi.
    private var saidByOwed: Set<String> {
        return ArgentTravelData.load().passCents > 0 ? ["expenses", "travel_cost"] : ["expenses"]
    }

    /// Les jobs payés ce mois-là. Vide avec un seul.
    private func jobs(_ facts: AppFacts) -> [PaieMois] {
        if contracts.count < 2 { return [] }
        let monthEnd: Date = calendar.date(byAdding: .month, value: 1, to: monthStart) ?? monthStart
        let live: Set<UUID> = Set(facts.liveJobs(on: min(Date(), monthEnd.addingTimeInterval(-86_400)), calendar: calendar).map { $0.id })
        if live.count < 2 { return [] }
        let found: [PaieMois] = contracts.filter { live.contains($0.uid) && hasRate($0) }.map { compute($0) }.filter { $0.hasPay }
        return found.count > 1 ? found : []
    }

    /// Chaque job et le total. Un toucher montre le détail de celui-là.
    private func jobsCard(_ jobs: [PaieMois], shown: PaieMois) -> some View {
        PLTListGroup {
            ForEach(jobs, id: \.contract.uid) { (one: PaieMois) in
                let isShown: Bool = one.contract.uid == shown.contract.uid
                Button { selectedContractUID = one.contract.uid } label: {
                    PLTRow(symbol: isShown ? "checkmark.circle.fill" : "circle", title: one.contract.employer?.name ?? "Sans employeur", value: amount(one.netCents))
                }
                .buttonStyle(.pltRow)
                .accessibilityAddTraits(isShown ? .isSelected : [])
            }
            PLTRow(symbol: "sum", title: "Tous tes jobs", value: amount(jobs.reduce(0) { $0 + $1.netCents }), showsSeparator: false)
        }
    }

    private var contractPicker: some View {
        let binding = Binding<UUID>(get: { selectedContract?.uid ?? UUID() },
                                    set: { selectedContractUID = $0 })
        return PLTCard {
            PLTPickerRow("Contrat", selection: binding) {
                ForEach(contracts) { (c: Contract) in
                    Text((c.employer?.name ?? "Sans employeur") + ", " + c.kind.title).tag(c.uid)
                }
            }
        }
    }

    private var monthNavigator: some View {
        DOPeriodNav(title: periodTitle, previousLabel: "Mois précédent", nextLabel: "Mois suivant",
                    canGoForward: !isCurrentMonth) { (delta: Int) in
            shiftMonth(delta)
        }
    }

    private func shiftMonth(_ delta: Int) {
        if let d = calendar.date(byAdding: .month, value: delta, to: monthStart) {
            monthStart = d
            revealed = false
        }
    }

    @ViewBuilder
    private func flagsSection(_ r: PayMonthResult, contract: Contract) -> some View {
        if r.doubtSessionCount > 0 {
            PLTBanner(kind: .warning,
                      title: PaieFormat.plural(r.doubtSessionCount, "heure à choisir", "heures à choisir"),
                      message: "Heure exacte comptée en attendant ton choix.",
                      actionTitle: "Choisir", action: { openReview() })
        }
        if r.liveSessionCount > 0 {
            DOMention(text: "Session en cours comprise.")
        }
        if r.unconfirmedSessionCount > 0 {
            PLTBanner(kind: .info,
                      title: PaieFormat.plural(r.unconfirmedSessionCount, "session à confirmer n'est pas comptée", "sessions à confirmer ne sont pas comptées"),
                      actionTitle: "Confirmer", action: { openReview() })
        }
        if r.unratedSeconds > 0 {
            PLTBanner(kind: .warning,
                      title: "\(Formatting.duration(seconds: r.unratedSeconds)) sans taux",
                      message: "Avant ton premier taux : pas comptées en euros.",
                      actionTitle: "Ajouter le taux d'avant", action: { openEarlierRate(contract) })
        }
    }

    private func openReview() {
        let reviewed: DateInterval? = selectedContract.flatMap { period($0) }
        reviewWeek = PaieData.firstToReview(PaieMois.near(monthStart, period: reviewed, context: context, calendar: calendar).sessions, monthStart: reviewed?.start ?? monthStart, calendar: calendar) ?? monthStart
    }

    /// Le taux manquant part du début du contrat, ou de la première session si elle est d'avant.
    private func openEarlierRate(_ contract: Contract) {
        formRequest = PaieRateFormRequest(contractUID: contract.uid, contractStart: contract.startDate, isSmic: false,
                                          date: min(contract.startDate, firstUnratedDay(contract)))
    }

    private func firstUnratedDay(_ contract: Contract) -> Date {
        let entries: [PayRateEntry] = PaieData.rateEntries(contract: contract, payRates: payRates)
        let all: [WorkSession] = (try? context.fetch(FetchDescriptor<WorkSession>(sortBy: [SortDescriptor(\.startDate)]))) ?? []
        let inputs: [PaySessionInput] = PaieData.inputs(sessions: all, contract: contract)
        let first: PaySessionInput? = inputs.first(where: { (s: PaySessionInput) -> Bool in
            s.isConfirmed && PayCalculator.rate(on: s.start, rates: entries, calendar: calendar) == nil
        })
        return calendar.startOfDay(for: first?.start ?? contract.startDate)
    }

    /// SMIC du mois affiché, ou celui saisi par toi.
    private var monthSmic: Decimal? {
        if !SmicGap.applies(to: selectedContract?.kind) { return nil }
        return SmicGap.floor(on: monthStart, birth: birthStamp == 0 ? nil : Date(timeIntervalSince1970: birthStamp), override: smicOverride, calendar: calendar)
    }

    private func smicWarning(_ rate: Decimal) -> String? {
        guard let smic = monthSmic, rate < smic else { return nil }
        return "Sous le SMIC (\(PaieFormat.rateText(smic, settings: settings))), à vérifier"
    }

    private func breakdownSection(_ mois: PaieMois) -> some View {
        let d: PayDetailResult = mois.detail
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTTicket(resultLabel: "Net estimé", result: amount(mois.netCents)) {
                hoursAndRates(mois)
                rulesAndPremiums(d, mois.context)
                PLTTicketLine(label: "Brut estimé", value: amount(mois.grossCents), isStrong: true)
                Button { showCalc = true } label: {
                    PaieTicketLien(label: "Net sur brut", value: "× " + PaieFormat.ratioText(PayPreferences.clampedRatio(netRatioStored)))
                }
                .buttonStyle(.pltTap)
                .accessibilityHint("Modifier")
            }
            ticketNotes(d, mois.context)
        }
    }

    /// Heures et taux : toucher une ligne ouvre sa valeur.
    @ViewBuilder
    private func hoursAndRates(_ mois: PaieMois) -> some View {
        let r: PayMonthResult = mois.detail.month
        Button { showCalc = true } label: {
            PaieTicketLien(label: "Salaire", value: basisText(mois))
        }
        .buttonStyle(.pltTap)
        .accessibilityHint("Modifier")
        if mois.monthly == nil {
            Button { showCalc = true } label: {
                PaieTicketLien(label: r.base == .fullHours ? "Heures comptées" : "Heures exactes", value: Formatting.duration(seconds: r.retainedSeconds))
            }
            .buttonStyle(.pltTap)
            .accessibilityHint("Changer pour heures pleines ou exactes")
        } else {
            PaieMoisLignes(mois: mois)
        }
        if mois.paidLeaveSeconds > 0 {
            PLTTicketLine(label: "Dont congé ou férié payé", value: Formatting.duration(seconds: mois.paidLeaveSeconds))
        }
        if mois.monthly != nil {
            if let rate = monthlyRate(mois.contract) { rateLink("Taux horaire brut", rate, contract: mois.contract) }
        } else {
            ForEach(0..<r.rateLines.count, id: \.self) { i in
                let line: PayRateLine = r.rateLines[i]
                rateLink(r.rateLines.count > 1 ? "Taux brut, \(Formatting.duration(seconds: line.seconds))" : "Taux horaire brut",
                         line.hourlyGross, contract: mois.contract)
            }
        }
    }

    private func rateLink(_ label: String, _ rate: Decimal, contract: Contract) -> some View {
        Button {
            monthRate = PaieMonthRateRequest(contractUID: contract.uid, contractStart: contract.startDate, month: monthStart)
        } label: {
            PaieTicketLien(label: label, value: "× " + PaieFormat.rateText(rate, settings: settings), warning: smicWarning(rate))
        }
        .buttonStyle(.pltTap)
        .accessibilityHint("Modifier le taux de ce mois")
    }

    /// Au mois, c'est le taux du dernier jour qui fait le salaire.
    private func monthlyRate(_ contract: Contract) -> Decimal? {
        let last: Date = calendar.date(byAdding: DateComponents(month: 1, day: -1), to: monthStart) ?? monthStart
        return PayCalculator.rate(on: last, rates: PaieData.rateEntries(contract: contract, payRates: payRates), calendar: calendar)
    }

    private func basisText(_ mois: PaieMois) -> String {
        if mois.monthly != nil { return "Le même chaque mois" }
        return PaieMois.isMonthly(mois.contract, basis: basis) ? "Selon tes heures, mois incomplet" : "Selon tes heures"
    }

    @ViewBuilder
    private func rulesAndPremiums(_ d: PayDetailResult, _ ctx: PaieRulesContext) -> some View {
        ForEach(0..<d.rules.lines.count, id: \.self) { i in
            let line: PayRuleLine = d.rules.lines[i]
            PLTTicketLine(label: PaieRuleText.lineTitle(line, rules: ctx.rules) + ", " + Formatting.duration(seconds: line.seconds),
                          value: amount(line.majorationCents))
        }
        ForEach(0..<d.premiums.lines.count, id: \.self) { i in
            let line: PremiumLine = d.premiums.lines[i]
            PLTTicketLine(label: "\(line.name), \(line.quantityText) (\(line.basis.title.lowercased()))", value: amount(line.cents))
        }
    }

    /// Sources des majorations, primes laissées de côté et règles inconnues.
    @ViewBuilder
    private func ticketNotes(_ d: PayDetailResult, _ ctx: PaieRulesContext) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text("Ta fiche de paie fait foi.")
            ForEach(ruleSources(d, ctx), id: \.self) { (source: String) in
                Text(DonneesText.kept("Source : \(source)"))
            }
            ForEach(0..<d.premiums.notCounted.count, id: \.self) { i in
                Text("Prime non comptée, \(d.premiums.notCounted[i].name) : \(d.premiums.notCounted[i].reason)")
            }
            Text(rulesFootnote(ctx))
        }
        .font(.footnote)
        .foregroundStyle(palette.textSecondary)
        if ctx.premiumsLoadFailed {
            PLTBanner(kind: .warning, title: "Primes illisibles",
                      message: "Elles ne sont pas comptées ici.")
        }
    }

    /// Chaque source une seule fois.
    private func ruleSources(_ d: PayDetailResult, _ ctx: PaieRulesContext) -> [String] {
        var list: [String] = []
        for line in d.rules.lines {
            let source: String = PaieRuleText.source(for: line, rules: ctx.rules)
            if !list.contains(source) { list.append(source) }
        }
        return list
    }

    private func rulesFootnote(_ ctx: PaieRulesContext) -> String {
        var text: String = ""
        var missing: [String] = []
        if ctx.rules.night == nil { missing.append("nuit") }
        if ctx.rules.sunday == nil { missing.append("dimanche") }
        if ctx.rules.publicHoliday == nil { missing.append("jours fériés") }
        if ctx.rules.overtime == nil { missing.append("heures sup") }
        // Le taux existe, il ne manque que ton choix : ce n'est pas « inconnu ».
        var open: [String] = []
        for (rule, name) in [(PackChoice.Rule.night, "nuit"), (.sunday, "dimanche"), (.publicHoliday, "jours fériés")] where missing.contains(name) && !ctx.pack.choices(for: rule).isEmpty {
            open.append(name)
            missing.removeAll { $0 == name }
        }
        if !open.isEmpty { text = "À choisir dans Ta convention : " + open.joined(separator: ", ") + ". " }
        if !missing.isEmpty {
            text += "Majorations inconnues, pas comptées : " + missing.joined(separator: ", ") + ". "
        }
        return text + PaieRuleText.verifyHint
    }

    @ViewBuilder
    private func minimumRateSection(_ r: PayMonthResult, _ ctx: PaieRulesContext) -> some View {
        if let m = ctx.rules.minimumRate {
            let below: Bool = r.rateLines.contains(where: { (l: PayRateLine) -> Bool in
                PayRules.isBelowMinimum(hourlyGross: l.hourlyGross, rules: ctx.rules)
            })
            if below {
                PLTBanner(kind: .warning,
                          title: "Ton taux est sous le minimum de la convention",
                          message: "\(m.label) : \(PayExport.centsText(m.hourlyCents)) € brut par heure. Source : \(m.source) \(PaieRuleText.verifyHint)")
            }
        }
    }

    // MARK: Convention, primes, relevé

    private func conventionSection(_ contract: Contract, _ ctx: PaieRulesContext) -> some View {
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Règles et relevé")
            PLTListGroup {
                if let employer = contract.employer {
                    NavigationLink {
                        PaieConventionView(employer: employer)
                    } label: {
                        PLTRow(symbol: "doc.text.magnifyingglass", tone: .accent, title: "Ta convention",
                               subtitle: ctx.pack.name + (ctx.pack.isUnverified ? ", à vérifier" : ""),
                               showsChevron: true)
                    }
                    .buttonStyle(.pltRow)
                    NavigationLink {
                        PaiePrimesView(employer: employer)
                    } label: {
                        PLTRow(symbol: "gift", tone: .accent, title: "Primes et indemnités",
                               value: premiumsValue(ctx),
                               showsChevron: true)
                    }
                    .buttonStyle(.pltRow)
                }
                NavigationLink {
                    PaieTauxView(contractUID: contract.uid, contractStart: contract.startDate)
                } label: {
                    PLTRow(symbol: "chart.line.uptrend.xyaxis", tone: .accent, title: "Historique des taux", showsChevron: true)
                }
                .buttonStyle(.pltRow)
                PLTRow(symbol: "calendar.badge.plus", tone: .accent, title: "Clôture", value: closing(contract) == 0 ? "Fin du mois" : "Le \(closing(contract))",
                       showsChevron: true, action: { showClosing = true })
                // Le virement se règle pour ton job du moment.
                if contract.uid == PaieMois.defaultContract(contracts, today: Date())?.uid {
                    NavigationLink {
                        ModuleScreenHost(moduleID: "until_payday").modifier(ToolOpening(id: "until_payday"))
                    } label: {
                        PLTRow(symbol: "calendar.badge.clock", tone: .accent, title: "Virement", value: payDayText(contract), showsChevron: true)
                    }
                    .buttonStyle(.pltRow)
                }
                NavigationLink {
                    PaieReleveView(contract: contract, closingDay: closing(contract))
                } label: {
                    PLTRow(symbol: "doc.text", tone: .accent, title: "Relevé d'heures",
                           showsChevron: true, showsSeparator: false)
                }
                .buttonStyle(.pltRow)
            }
        }
    }

    private func payDayText(_ contract: Contract) -> String {
        guard let rule = payRules[PaiePage.employerKey(contract)] else { return "À régler" }
        return rule.day == 0 ? "Dernier du mois" : "Le \(rule.day)"
    }

    private func premiumsValue(_ ctx: PaieRulesContext) -> String {
        let missing: Int = PackPremium.missing(ctx.pack.premiums, in: ctx.premiums).count
        if missing > 0 { return "\(missing) à ajouter" }
        return ctx.premiums.isEmpty ? "Aucune" : "\(ctx.premiums.count)"
    }

    // MARK: Export

    private func exportSection(isMonthly: Bool) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Exports")
            if exportFailed {
                PLTBanner(kind: .error, title: "Fichier pas préparé")
            }
            PLTListGroup {
                if let url = csvURL {
                    ShareLink(item: url) {
                        PLTRow(symbol: "tablecells", tone: .accent, title: "Exporter pour Excel")
                    }
                    .buttonStyle(.pltRow)
                } else {
                    PLTRow(symbol: "tablecells", tone: .neutral, title: "Exporter pour Excel", subtitle: "Pas encore prêt")
                }
                if let url = jsonURL {
                    ShareLink(item: url) {
                        PLTRow(symbol: "curlybraces", tone: .accent, title: "Exporter en JSON", showsSeparator: false)
                    }
                    .buttonStyle(.pltRow)
                } else {
                    PLTRow(symbol: "curlybraces", tone: .neutral, title: "Exporter en JSON", subtitle: "Pas encore prêt", showsSeparator: false)
                }
            }
            if isMonthly {
                Text("Tes heures faites, pas le salaire du mois.")
                    .font(.footnote)
                    .foregroundStyle(palette.textSecondary)
            }
        }
    }

    /// Les mêmes lignes que le ticket. Au mois, le fichier ne donne que les heures.
    private func exportTotal(_ mois: PaieMois) -> PayExportTotal? {
        if mois.monthly != nil { return nil }
        let majorations: [PayExportExtra] = mois.detail.rules.lines.map { (line: PayRuleLine) -> PayExportExtra in
            PayExportExtra(label: "Majoration, " + PaieRuleText.lineTitle(line, rules: mois.context.rules), seconds: line.seconds, cents: line.majorationCents)
        }
        let premiums: [PayExportExtra] = mois.detail.premiums.lines.map { (line: PremiumLine) -> PayExportExtra in
            PayExportExtra(label: "Prime, \(line.name) (\(line.basis.title.lowercased()))", seconds: nil, cents: line.cents)
        }
        return PayExportTotal(extras: majorations + premiums, grossCents: mois.grossCents, netCents: mois.netCents)
    }

    private func prepareExports(_ mois: PaieMois) {
        let r: PayMonthResult = mois.detail.month
        if !r.hasAnySession {
            jsonURL = nil
            csvURL = nil
            return
        }
        let doc: PayExportDocument = PayExport.makeDocument(result: r, total: exportTotal(mois), currencyCode: settings.currencyCode,
                                                            exportedAt: Date(), calendar: calendar)
        do {
            jsonURL = try PayExport.writeJSONFile(doc)
            csvURL = try PayExport.writeCSVFile(doc)
            exportFailed = false
        } catch {
            jsonURL = nil
            csvURL = nil
            exportFailed = true
        }
    }

    // MARK: Sources

    private var smicValue: (hourlyGross: Decimal, isOverride: Bool) {
        return SmicReference.resolved(overrideValue: smicOverride > 0 ? smicOverride : nil)
    }

    private var sourcesSection: some View {
        let smic = smicValue
        let date: String = PaieFormat.longDate(SmicReference.effectiveDate(calendar: calendar), calendar: calendar)
        let isStale: Bool = SmicReference.isOlderThanSixMonths(now: Date(), calendar: calendar)
        let origin: String = smic.isOverride ? "Modifié par toi" : "Au \(date)"
        return VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            PLTListGroup {
                PLTRow(title: "SMIC horaire brut",
                       subtitle: origin + (isStale ? ". Plus de 6 mois, à vérifier" : ". À vérifier"),
                       value: PaieFormat.rateText(smic.hourlyGross, settings: settings),
                       showsSeparator: false)
            }
            if let url = URL(string: SmicReference.sourceURL) {
                Link("Source : \(SmicReference.sourceName)", destination: url)
                    .buttonStyle(.pltText)
            }
        }
    }

    // MARK: Feuille "Comment c'est calculé"

    private var ratioPercent: Binding<Int> {
        return Binding<Int>(get: { Int((PayPreferences.clampedRatio(netRatioStored) * 100).rounded()) },
                            set: { (percent: Int) in netRatioStored = Double(percent) / 100 })
    }

    private var ratioRange: ClosedRange<Int> {
        return Int((PayPreferences.minNetRatio * 100).rounded())...Int((PayPreferences.maxNetRatio * 100).rounded())
    }

    private var monthlyBinding: Binding<Bool> {
        return Binding<Bool>(get: { selectedContract.map { PaieMois.isMonthly($0, basis: basis) } ?? false }, set: { (isMonthly: Bool) in
            basis.monthly[selectedContract?.employer?.uid.uuidString ?? "none"] = isMonthly
            basis.save()
        })
    }

    private var calcSheet: some View {
        let result: PayMonthResult? = selectedContract.map { compute($0).detail.month }
        return NavigationStack {
            PLTScreen(title: "Calcul de la paie") {
                PLTCard {
                    PLTPickerRow("Salaire", selection: monthlyBinding) {
                        Text("Selon tes heures").tag(false)
                        Text("Le même chaque mois").tag(true)
                    }
                }
                if let r = result {
                    PLTListGroup {
                        PLTRow(title: "Heures pleines",
                               value: Formatting.duration(seconds: r.fullHoursSeconds))
                        PLTRow(title: "Exact",
                               value: Formatting.duration(seconds: r.exactSeconds),
                               showsSeparator: false)
                    }
                }
                PLTCard {
                    PLTPickerRow("Compter en", selection: Binding<CalculationBase>(get: { settings.calculationBase },
                                                                                      set: { settings.calculationBase = $0 })) {
                        ForEach(CalculationBase.allCases) { (b: CalculationBase) in
                            Text(b.title).tag(b)
                        }
                    }
                    PLTStepperRow("Ratio net sur brut, indicatif",
                                  valueText: PaieFormat.ratioText(PayPreferences.clampedRatio(netRatioStored)),
                                  value: ratioPercent, in: ratioRange)
                }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") { showCalc = false }
                }
            }
        }
    }
}

/// Ligne de ticket qui s'ouvre d'un toucher : même mise en page que `PLTTicketLine`, avec un crayon.
private struct PaieTicketLien: View {
    @Environment(\.palette) private var palette
    let label: String
    let value: String
    var warning: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            PLTTicketLine(label: label, value: value.count <= 10 ? DonneesText.glued(value) : value, warning: warning)
            Image(systemName: "pencil")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(palette.textSecondary)
                .padding(.trailing, Theme.Spacing.m)
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
    }
}
