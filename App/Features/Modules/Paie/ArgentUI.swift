import SwiftUI
import SwiftData

/// Ce qu'un écran Argent reçoit : les faits, le contrat suivi et les réglages de paie.
struct ArgentContext {
    let facts: AppFacts
    let job: ArgentJob
    let config: ArgentConfig
    let now: Date
    let calendar: Calendar

    var base: CalculationBase { return facts.base }

    /// Jour de clôture : celui du module pay_period s'il est actif, sinon le mois civil.
    func closingDay(periodActive: Bool) -> Int {
        return periodActive ? ArgentPeriodData.load().closingDay(job.employerKey) : 0
    }

    /// Tes heures faites x ton taux.
    func estimate(_ interval: DateInterval) -> ArgentEstimate {
        return ArgentEstimate.compute(sessions: job.paid, rates: job.rates, config: config, base: base,
                                      interval: interval, now: now, calendar: calendar)
    }

    /// Ce que tu devrais toucher pour cette période : le salaire du mois si tu es mensualisé, tes heures sinon.
    func pay(_ interval: DateInterval) -> ArgentEstimate {
        return ArgentMonthlyPay.estimate(job: job, config: config, base: base, interval: interval, now: now, calendar: calendar)
    }

    /// La même chose avec les fiches en cours de saisie.
    func pay(_ interval: DateInterval, slips: ArgentPayslipData) -> ArgentEstimate {
        var current: ArgentConfig = config
        current.isMonthly = isMonthly(slips)
        return ArgentMonthlyPay.estimate(job: job, config: current, base: base, interval: interval, now: now, calendar: calendar)
    }

    func isMonthly(_ slips: ArgentPayslipData) -> Bool {
        return ArgentPayBasisData.load().isMonthly(employerKey: job.employerKey, weeklyHours: job.contract?.weeklyHours ?? 0, slips: slips)
    }
}

/// Porte d'entrée d'une fonction Argent : mode discret, et état vide qui règle le problème quand il manque un contrat ou un taux.
/// Le contenu construit sa page lui-même (`FonctionPage`).
struct ArgentScreen<Content: View>: View {
    private let title: String
    private let needsRate: Bool
    /// Le contrat suffit, le taux non.
    private let needsContract: Bool
    /// L'œil qui masque les montants, seulement là où il y en a.
    private let hasAmounts: Bool
    /// Fiche de paie reçue : sert aussi à remplir le contrat ou le taux qui manque.
    private let payslip: PayslipReading?
    private let content: (ArgentContext) -> Content

    init(title: String, needsRate: Bool = true, needsContract: Bool = false, hasAmounts: Bool = true, payslip: PayslipReading? = nil, @ViewBuilder content: @escaping (ArgentContext) -> Content) {
        self.title = title
        self.needsRate = needsRate
        self.needsContract = needsContract
        self.hasAmounts = hasAmounts
        self.payslip = payslip
        self.content = content
    }

    var body: some View {
        FactsReader { (facts: AppFacts) in
            inner(facts)
        }
        .modifier(ArgentEyeToolbar(isShown: hasAmounts))
    }

    @ViewBuilder
    private func inner(_ facts: AppFacts) -> some View {
        let context: ArgentContext = makeContext(facts)
        if (needsRate || needsContract) && context.job.contract == nil {
            PLTScreen(title: title) {
                ArgentSetupCard(contract: nil, payslip: payslip)
            }
        } else if needsRate && !context.job.hasRate {
            PLTScreen(title: title) {
                ArgentSetupCard(contract: context.job.contract, payslip: payslip)
            }
        } else {
            content(context)
        }
    }

    private func makeContext(_ facts: AppFacts) -> ArgentContext {
        let now: Date = Date()
        let calendar: Calendar = Calendar.current
        let job: ArgentJob = ArgentJob.from(facts: facts, now: now, calendar: calendar)
        return ArgentContext(facts: facts, job: job, config: ArgentConfig.load(facts: facts, job: job), now: now, calendar: calendar)
    }
}

/// Contrat ou taux manquant, réglé sur place.
private struct ArgentSetupCard: View {
    /// Contrat sans taux, nil s'il n'y a pas encore de contrat.
    let contract: ContractFact?
    let payslip: PayslipReading?

    @Environment(\.modelContext) private var context
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @State private var showContract: Bool = false
    @State private var rateRequest: PaieRateFormRequest? = nil

    var body: some View {
        VStack(spacing: Theme.Spacing.s) {
            if let known = contract {
                if let rate = payslip?.hourlyRate {
                    Button("Prendre le taux de la fiche, \(EmploiFormat.plain(rate))") {
                        _ = PaieTauxActions.save([PayRateEntry(effectiveDate: known.start, hourlyGross: PayMath.decimal(rate))],
                                                 note: "Fiche de paie", editing: nil, contractUID: known.id, context: context, undo: undoCenter)
                    }
                    .buttonStyle(.pltSecondary)
                }
                CTEmpty(symbol: "eurosign", title: "Il me faut ton taux horaire",
                        actionTitle: "Saisir mon taux", action: { ask(known, isSmic: false) })
                Button("Je suis au SMIC") { ask(known, isSmic: true) }
                    .buttonStyle(.pltSecondary)
            } else {
                CTEmpty(symbol: "doc.text", title: "Il me faut ton contrat",
                        actionTitle: "Ajouter mon contrat", action: { showContract = true })
            }
        }
        .sheet(isPresented: $showContract) {
            PremierContratSheet(employer: nil, payslip: payslip)
        }
        .sheet(item: $rateRequest) { (request: PaieRateFormRequest) in
            PaieTauxFormView(request: request)
        }
    }

    private func ask(_ known: ContractFact, isSmic: Bool) {
        rateRequest = PaieRateFormRequest(contractUID: known.id, contractStart: known.start, isSmic: isSmic)
    }
}

private struct ArgentEyeToolbar: ViewModifier {
    let isShown: Bool
    @AppStorage(PayPreferences.Key.hideAmounts) private var hidden: Bool = false

    func body(content: Content) -> some View {
        content.toolbar {
            if isShown {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        hidden.toggle()
                    } label: {
                        Image(systemName: hidden ? "eye.slash.fill" : "eye.fill")
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(hidden ? "Afficher les montants" : "Masquer les montants")
                }
            }
        }
    }
}

/// Montants avec le mode discret.
struct ArgentMoney {
    let settings: AppSettings
    let hidden: Bool

    func text(_ cents: Int) -> String {
        if hidden { return "••••" }
        return settings.formatMoney(PayMath.units(fromCents: cents))
    }

    func about(_ cents: Int) -> String {
        if hidden { return "••••" }
        return "≈\u{00A0}" + text(cents)
    }
}

struct ArgentNote: View {
    @Environment(\.palette) private var palette
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(palette.textSecondary)
    }
}

struct ArgentField: View {
    @Environment(\.palette) private var palette
    let label: String
    @Binding var text: String
    var keyboard: UIKeyboardType
    /// Valeur déjà connue, en grisé : estimation, taux du contrat...
    var placeholder: String?

    init(label: String, text: Binding<String>, keyboard: UIKeyboardType = .decimalPad, placeholder: String? = nil) {
        self.label = label
        self._text = text
        self.keyboard = keyboard
        self.placeholder = placeholder
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
            PLTTextField(placeholder ?? (keyboard == .decimalPad || keyboard == .numberPad ? "0" : ""), text: $text)
                .accessibilityLabel(label)
                .keyboardType(keyboard)
                .textFieldStyle(.plt)
        }
    }
}

/// Ouvre la convention de l'employeur suivi, ou Emploi s'il n'y en a pas.
struct ArgentConventionLink: View {
    @Query private var employers: [Employer]
    let employerKey: String

    var body: some View {
        NavigationLink("Voir ma convention") {
            if let employer = employers.first(where: { $0.uid.uuidString == employerKey }) {
                PaieConventionView(employer: employer)
            } else {
                EmploiView()
            }
        }
        .buttonStyle(.pltPrimary)
    }
}

enum ArgentFormat {
    /// Heures décimales pour un champ : 65 h 30 donne "65,50".
    static func decimalHours(minutes: Int) -> String {
        return String(format: "%.2f", Double(minutes) / 60).replacingOccurrences(of: ".", with: ",")
    }

    static func rate(_ rate: Decimal?) -> String? {
        return rate.map { ArgentParse.text(cents: PayMath.roundedCents($0)) }
    }

    static func hours(_ seconds: Int) -> String {
        return Formatting.duration(seconds: seconds)
    }

    static func date(_ date: Date, calendar: Calendar) -> String {
        return PaieFormat.longDate(date, calendar: calendar)
    }
}
