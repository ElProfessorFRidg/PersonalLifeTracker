import SwiftUI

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

    func estimate(_ interval: DateInterval) -> ArgentEstimate {
        return ArgentEstimate.compute(sessions: job.sessions, rates: job.rates, config: config, base: base,
                                      interval: interval, now: now, calendar: calendar)
    }
}

/// Écran commun : titre, mode discret, et état vide qui règle le problème quand il manque un contrat ou un taux.
struct ArgentScreen<Content: View>: View {
    private let title: String
    private let needsRate: Bool
    private let content: (ArgentContext) -> Content

    init(title: String, needsRate: Bool = true, @ViewBuilder content: @escaping (ArgentContext) -> Content) {
        self.title = title
        self.needsRate = needsRate
        self.content = content
    }

    var body: some View {
        PLTScreen(title: title) {
            FactsReader { (facts: AppFacts) in
                inner(facts)
            }
        }
        .modifier(ArgentEyeToolbar())
    }

    @ViewBuilder
    private func inner(_ facts: AppFacts) -> some View {
        let context: ArgentContext = makeContext(facts)
        if needsRate && context.job.contract == nil {
            ArgentSetupCard(message: "Il me faut ton contrat pour estimer quoi que ce soit.", button: "Ajouter mon contrat", toPay: false)
        } else if needsRate && !context.job.hasRate {
            ArgentSetupCard(message: "Il me faut ton taux horaire pour chiffrer tes heures.", button: "Saisir mon taux", toPay: true)
        } else {
            VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                content(context)
            }
        }
    }

    private func makeContext(_ facts: AppFacts) -> ArgentContext {
        let now: Date = Date()
        let calendar: Calendar = Calendar.current
        let job: ArgentJob = ArgentJob.from(facts: facts, now: now, calendar: calendar)
        return ArgentContext(facts: facts, job: job, config: ArgentConfig.load(facts: facts, job: job), now: now, calendar: calendar)
    }
}

private struct ArgentSetupCard: View {
    let message: String
    let button: String
    let toPay: Bool

    var body: some View {
        PLTCard {
            PLTEmptyState(symbol: "eurosign.circle", title: "Pas encore assez d'infos", message: message)
            NavigationLink {
                if toPay {
                    PaieView()
                } else {
                    EmploiView()
                }
            } label: {
                Text(button)
            }
            .buttonStyle(.pltPrimary)
        }
    }
}

private struct ArgentEyeToolbar: ViewModifier {
    @AppStorage(PayPreferences.Key.hideAmounts) private var hidden: Bool = false

    func body(content: Content) -> some View {
        content.toolbar {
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

/// Gros chiffre en tête d'écran.
struct ArgentHeadline: View {
    let label: String
    let value: String
    var note: String? = nil

    var body: some View {
        PLTCard(isNow: true) {
            Text(label)
                .font(.subheadline)
            Text(value)
                .font(.largeTitle.weight(.bold).monospacedDigit())
            if let note = note {
                Text(note)
                    .font(.footnote)
            }
        }
        .accessibilityElement(children: .combine)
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

    init(label: String, text: Binding<String>, keyboard: UIKeyboardType = .decimalPad) {
        self.label = label
        self._text = text
        self.keyboard = keyboard
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
            TextField(label, text: $text)
                .keyboardType(keyboard)
                .textFieldStyle(.roundedBorder)
                .frame(minHeight: 44)
        }
    }
}

enum ArgentFormat {
    static func hours(_ seconds: Int) -> String {
        return Formatting.duration(seconds: seconds)
    }

    static func date(_ date: Date, calendar: Calendar) -> String {
        return PaieFormat.longDate(date, calendar: calendar)
    }
}
