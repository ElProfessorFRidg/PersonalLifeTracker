import SwiftUI

/// Ce que la recherche peut faire tout de suite, en premier résultat.
struct QuickWishCard: View {
    @Environment(ModuleStore.self) private var modules
    @Environment(AppSettings.self) private var settings
    @AppStorage(PayPreferences.Key.hideAmounts) private var hidesAmounts: Bool = false
    let wish: QuickWish
    let query: String
    let facts: AppFacts

    var body: some View {
        content
            .transition(.scale(scale: 0.96).combined(with: .opacity))
            .sensoryFeedback(.selection, trigger: settings.themeChoice)
    }

    @ViewBuilder
    private var content: some View {
        switch wish {
        case .slots(let slots):
            NavigationLink { PlanningImportView(message: query) } label: {
                let isPlanned: Bool = QuickWish.isPlanned(slots, shifts: facts.shifts)
                face(isPlanned ? "checkmark" : "calendar.badge.plus", tone: .work, title: QuickWish.title(slots, calendar: Calendar.current),
                     detail: isPlanned ? "Déjà au planning" : "Ajouter au planning", opens: true)
            }
            .buttonStyle(.pltTap)
        case .expense(let cents, let category):
            NavigationLink {
                ArgentExpensesView(typed: (cents: cents, category: category))
                    // Noter un frais, c'est se servir de la fonction.
                    .onAppear { if !modules.isActive("expenses") { modules.setEnabled("expenses", true) } }
            } label: {
                face("creditcard", tone: .work, title: "\(category ?? "Frais"), \(ArgentParse.text(cents: cents)) €", detail: "Noter ce frais", opens: true)
            }
            .buttonStyle(.pltTap)
        case .price(let cents):
            NavigationLink {
                ArgentPriceView(typed: cents)
                    .onAppear { if !modules.isActive("price_tag") { modules.setEnabled("price_tag", true) } }
            } label: {
                face("tag.fill", tone: .work, title: priceTitle(cents), detail: "Voir quand c'est payé", opens: true)
            }
            .buttonStyle(.pltTap)
        case .theme(let choice):
            button("circle.lefthalf.filled", title: "Thème \(choice.title.lowercased())", isDone: settings.themeChoice == choice) { settings.themeChoice = choice }
        case .amounts:
            button(hidesAmounts ? "eye" : "eye.slash", title: hidesAmounts ? "Afficher les montants" : "Masquer les montants", isDone: false) { hidesAmounts.toggle() }
        case .animations:
            button("sparkles", title: settings.reduceAnimations ? "Remettre les animations" : "Réduire les animations", isDone: false) { settings.reduceAnimations.toggle() }
        case .start:
            button("play.fill", title: "Démarrer une session", isDone: false) { AppEntry.shared.action = .start }
        case .stop:
            button("stop.fill", title: "Arrêter la session", isDone: false) { AppEntry.shared.action = .stop }
        }
    }

    /// « 120 €, 11 h 30 de taf », ou le prix seul tant que ton taux manque.
    private func priceTitle(_ cents: Int) -> String {
        let now: Date = Date()
        let job: ArgentJob = ArgentJob.from(facts: facts, now: now, calendar: Calendar.current)
        let hourly: Int = PriceInHours.netHourlyCents(job: job, config: ArgentConfig.load(facts: facts, job: job), now: now, calendar: Calendar.current)
        let price: String = settings.formatMoney(PayMath.units(fromCents: cents))
        guard let minutes = PriceInHours.minutes(cents: cents, netHourlyCents: hourly) else { return "\(price) en heures de taf" }
        return "\(price), \(Formatting.duration(minutes: minutes)) de taf"
    }

    private func button(_ symbol: String, title: String, isDone: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { face(isDone ? "checkmark" : symbol, tone: .neutral, title: title, detail: nil, opens: false) }
            .buttonStyle(.pltTap)
            .accessibilityAddTraits(isDone ? .isSelected : [])
    }

    private func face(_ symbol: String, tone: PLTTone, title: String, detail: String?, opens: Bool) -> some View {
        PLTCard(raised: true) {
            QuickWishFace(symbol: symbol, tone: tone, title: title, detail: detail, opens: opens)
        }
    }
}

private struct QuickWishFace: View {
    @Environment(\.palette) private var palette
    let symbol: String
    let tone: PLTTone
    let title: String
    let detail: String?
    let opens: Bool

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            Image(systemName: symbol)
                .font(.headline)
                .foregroundStyle(tone == .neutral ? palette.accent : tone.color(palette))
                .frame(width: 44, height: 44)
                .background(tone == .neutral ? palette.accentSoft : tone.soft(palette), in: Circle())
                .contentTransition(.symbolEffect(.replace))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(title)
                    .font(.system(.title3, design: .rounded).weight(.bold))
                    .foregroundStyle(palette.textPrimary)
                if let detail = detail {
                    Text(detail).font(.subheadline).foregroundStyle(palette.textSecondary)
                }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if opens {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(palette.textSecondary)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
