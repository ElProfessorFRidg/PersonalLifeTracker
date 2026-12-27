import SwiftUI

/// Module debts : « Paul me doit 15 € », et la balance penche. Remboursé, un toucher et c'est rangé.
struct DebtsView: View {
    var body: some View {
        ArgentScreen(title: "Qui doit quoi", needsRate: false) { (ctx: ArgentContext) in DebtsBody(ctx: ctx) }
    }
}

private struct DebtsBody: View {
    @Environment(\.palette) private var palette
    @Environment(AppSettings.self) private var settings
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @AppStorage(PayPreferences.Key.hideAmounts) private var hidden: Bool = false
    let ctx: ArgentContext

    @State private var data: DebtsData = DebtsData.load()
    @State private var line: String = ""
    /// Le sens lu, retourné d'un toucher.
    @State private var isFlipped: Bool = false
    @State private var opened: Debts.Person? = nil
    @State private var settledCount: Int = 0
    @FocusState private var isTyping: Bool

    private var money: ArgentMoney { return ArgentMoney(settings: settings, hidden: hidden) }

    var body: some View {
        let people: [Debts.Person] = Debts.people(data)
        let owed: [Debts.Person] = people.filter { $0.isOwed }
        let owing: [Debts.Person] = people.filter { !$0.isOwed }
        PLTHeroScreen(title: "Qui doit quoi", tone: .errand) {
            hero(people)
        } content: {
            entry
            if !owed.isEmpty { section("On te doit", owed) }
            if !owing.isEmpty { section("Tu dois", owing) }
            past
        }
        .onChange(of: data) { (_: DebtsData, value: DebtsData) in value.save() }
        .sheet(item: $opened) { (person: Debts.Person) in
            DebtSheet(personID: person.id, name: person.name, data: $data, money: money, now: ctx.now, calendar: ctx.calendar) { settle(person, cents: $0) }
        }
        .sensoryFeedback(.success, trigger: settledCount)
        .sensoryFeedback(.impact(weight: .medium), trigger: data.items.count) { (old: Int, new: Int) in new > old }
    }

    // MARK: La balance

    @ViewBuilder
    private func hero(_ people: [Debts.Person]) -> some View {
        let balance: Int = Debts.balance(people)
        if people.isEmpty {
            ToolHeadline(data.items.isEmpty ? "Quelqu'un te doit des sous ?" : "Tout le monde est quitte")
        } else if balance == 0 {
            ToolHeadline("Ça s'équilibre")
        } else {
            PLTHeroFigure(money.text(abs(balance)), suffix: balance > 0 ? "à récupérer" : "à rendre")
        }
        DebtScale(people: people)
    }

    // MARK: Ajouter

    private var wish: DebtWish? {
        guard let read = Debts.read(line, in: data, isHome: true, now: ctx.now) else { return nil }
        guard isFlipped, case .add(let debts) = read else { return read }
        return .add(debts.map { (debt: Debt) -> Debt in
            var next: Debt = debt
            next.cents = -debt.cents
            return next
        })
    }

    private var entry: some View {
        let next: DebtWish? = wish
        let recent: [String] = Array(Debts.names(data).prefix(4))
        return PLTCard {
            HStack(spacing: Theme.Spacing.s) {
                PLTTextField("Paul 15 € resto", text: $line)
                    .textFieldStyle(.plt)
                    .focused($isTyping)
                    .submitLabel(.done)
                    .onSubmit { add(next) }
                    .accessibilityLabel("Qui doit combien")
                Button { add(next) } label: {
                    Image(systemName: "plus")
                        .font(.headline)
                        .foregroundStyle(palette.accentOn)
                        .frame(width: 48, height: 48)
                        .background(palette.accent, in: Circle())
                }
                .buttonStyle(.pltTap)
                .disabled(next == nil)
                .opacity(next == nil ? 0.4 : 1)
                .accessibilityLabel("Ajouter")
            }
            if let next = next {
                preview(next).transition(.opacity)
            } else if line.isEmpty, !recent.isEmpty {
                DOFlowLayout {
                    ForEach(recent, id: \.self) { (name: String) in
                        Button {
                            line = name + " "
                            isTyping = true
                        } label: { pill(name, symbol: nil) }
                            .buttonStyle(.pltTap)
                    }
                }
            }
        }
        .animation(.snappy(duration: 0.2), value: next.map { Debts.title($0) { "\($0)" } })
        .onChange(of: line) { (_: String, text: String) in if text.isEmpty { isFlipped = false } }
    }

    /// Ce que l'app a compris. Dans l'autre sens d'un toucher.
    @ViewBuilder
    private func preview(_ wish: DebtWish) -> some View {
        let title: String = Debts.title(wish) { money.text($0) }
        if case .add = wish {
            Button { isFlipped.toggle() } label: { pill(title, symbol: "arrow.left.arrow.right") }
                .buttonStyle(.pltTap)
                .accessibilityHint("Dans l'autre sens")
        } else {
            pill(title, symbol: "checkmark")
        }
    }

    private func pill(_ title: String, symbol: String?) -> some View {
        HStack(spacing: Theme.Spacing.xs) {
            if let symbol = symbol { Image(systemName: symbol).font(.caption.weight(.bold)).accessibilityHidden(true) }
            Text(title).font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading).contentTransition(.interpolate)
        }
        .foregroundStyle(palette.textPrimary)
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.vertical, Theme.Spacing.xs)
        .frame(minHeight: 44)
        .background(palette.fill, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .contentShape(Rectangle())
    }

    private func add(_ wish: DebtWish?) {
        guard let wish = wish else { return }
        let before: DebtsData = data
        withAnimation(.spring(duration: 0.5, bounce: 0.3)) { data = Debts.applied(wish, to: data, now: Date()) }
        line = ""
        if case .settle = wish {
            settledCount += 1
            let after: DebtsData = data
            undoCenter?.register(message: "C'est noté") { $data.undo { $0.items = ItemRevert.items(before: before.items, after: after.items, now: $0.items) } }
        }
    }

    // MARK: Les gens

    private func section(_ title: String, _ people: [Debts.Person]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: title)
            PLTListGroup {
                ForEach(people) { (person: Debts.Person) in row(person, isLast: person.id == people.last?.id) }
            }
        }
    }

    private func detail(_ person: Debts.Person) -> String {
        let why: String = Debts.reasons(person)
        let since: String? = Debts.sinceText(person, now: ctx.now, calendar: ctx.calendar)
        if why.isEmpty { return since.map { DonneesText.capitalized($0) } ?? DonneesText.capitalized(DonneesText.nearDay(person.since, calendar: ctx.calendar)) }
        return since.map { "\(why), \($0)" } ?? why
    }

    private func row(_ person: Debts.Person, isLast: Bool) -> some View {
        HStack(spacing: Theme.Spacing.xs) {
            Button { settle(person, cents: nil) } label: {
                Image(systemName: "circle")
                    .font(.title2)
                    .foregroundStyle(palette.textSecondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.pltTap)
            .accessibilityLabel(person.isOwed ? "\(person.name) t'a remboursé" : "T'as remboursé \(Debts.inside(person.name))")
            Button { opened = person } label: {
                HStack(spacing: Theme.Spacing.s) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(person.name).font(.body.weight(.semibold)).foregroundStyle(palette.textPrimary)
                        Text(detail(person)).font(.subheadline).foregroundStyle(palette.textSecondary)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Text(money.text(person.amount))
                        .font(.system(.body, design: .rounded).weight(.semibold).monospacedDigit())
                        .foregroundStyle(palette.textPrimary)
                        .contentTransition(.numericText())
                }
                .frame(maxWidth: .infinity, minHeight: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pltTap)
            .accessibilityHint("Voir le détail")
            if person.isOwed {
                ShareLink(item: message(person)) {
                    Image(systemName: "paperplane.fill")
                        .foregroundStyle(palette.textPrimary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.pltTap)
                .accessibilityLabel("Relancer \(Debts.inside(person.name))")
            }
        }
        .padding(.leading, Theme.Spacing.s)
        .padding(.trailing, person.isOwed ? Theme.Spacing.xs : Theme.Spacing.m)
        .padding(.vertical, Theme.Spacing.xs)
        .overlay(alignment: .bottom) { if !isLast { DODivider() } }
    }

    /// Montants masqués à l'écran, mais le message les dit : c'est toi qui l'envoies.
    private func message(_ person: Debts.Person) -> String {
        return Debts.message(person) { ArgentMoney(settings: settings, hidden: false).text($0) }
    }

    private func settle(_ person: Debts.Person, cents: Int?) {
        guard SessionControls.acceptsTap() else { return }
        let before: DebtsData = data
        withAnimation(.spring(duration: 0.5, bounce: 0.3)) { data = Debts.applied(.settle(name: person.name, cents: cents, isMine: !person.isOwed), to: data, now: Date()) }
        let after: DebtsData = data
        settledCount += 1
        // La dernière dette part : ça se fête.
        if Debts.people(data).isEmpty { NotificationCenter.default.post(name: .pltRain, object: nil) }
        undoCenter?.register(message: person.isOwed ? "\(person.name) t'a remboursé" : "T'as remboursé \(Debts.inside(person.name))") {
            $data.undo { $0.items = ItemRevert.items(before: before.items, after: after.items, now: $0.items) }
        }
    }

    // MARK: Réglé

    @ViewBuilder
    private var past: some View {
        let done: [Debt] = Array(data.items.filter { $0.paidAt != nil && $0.why != "Remboursement" }.sorted { ($0.paidAt ?? $0.date) > ($1.paidAt ?? $1.date) }.prefix(5))
        if !done.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                PLTSectionHeader(title: "Réglé")
                PLTListGroup {
                    ForEach(done) { (debt: Debt) in
                        PLTRow(symbol: "checkmark", title: debt.why.isEmpty ? debt.who : "\(debt.who), \(debt.why.prefix(1).lowercased() + debt.why.dropFirst())", value: money.text(abs(debt.cents)), showsSeparator: debt.id != done.last?.id)
                    }
                }
            }
        }
    }
}

/// Une personne : ce qui fait la somme, et une partie qui revient.
private struct DebtSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    let personID: String
    let name: String
    @Binding var data: DebtsData
    let money: ArgentMoney
    let now: Date
    let calendar: Calendar
    let settle: (Int?) -> Void
    @State private var part: String = ""
    @State private var edited: Debt? = nil
    @State private var typed: String = ""

    var body: some View {
        let person: Debts.Person? = Debts.people(data).first { $0.id == personID }
        NavigationStack {
            PLTScreen(title: name) {
                if let person = person { content(person) }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } } }
        }
        .alert(edited.map { $0.why.isEmpty ? name : $0.why } ?? name, isPresented: Binding<Bool>(get: { edited != nil }, set: { (isOn: Bool) in if !isOn { edited = nil } })) {
            TextField("Montant", text: $typed).keyboardType(.decimalPad)
            Button("Enregistrer") { save() }
            Button("Supprimer", role: .destructive) { if let debt = edited { remove(debt) } }
            Button("Annuler", role: .cancel) {}
        }
        .onChange(of: person == nil) { (_: Bool, isGone: Bool) in if isGone { dismiss() } }
    }

    @ViewBuilder
    private func content(_ person: Debts.Person) -> some View {
        let cents: Int? = ArgentParse.cents(part).flatMap { $0 > 0 && $0 <= person.amount ? $0 : nil }
        PLTListGroup {
            ForEach(person.items) { (debt: Debt) in
                PLTRow(title: debt.why.isEmpty ? (debt.cents > 0 ? "Prêté" : "Emprunté") : debt.why, subtitle: DonneesText.capitalized(DonneesText.nearDay(debt.date, calendar: calendar)),
                       value: ((debt.cents > 0) == person.isOwed ? "" : "-") + money.text(abs(debt.cents)), showsSeparator: debt.id != person.items.last?.id, action: { edit(debt) })
                    .pltSwipeActions([PLTSwipeAction(title: "Supprimer", symbol: "trash", isDestructive: true) { remove(debt) }])
            }
        }
        PLTCard {
            PLTTextField(ArgentParse.text(cents: person.amount), text: $part)
                .textFieldStyle(.plt)
                .keyboardType(.decimalPad)
                .accessibilityLabel("Montant rendu")
            Button(person.isOwed ? "Remboursé" : "J'ai remboursé") {
                settle(cents == person.amount ? nil : cents)
                dismiss()
            }
            .buttonStyle(.pltPrimary)
            .disabled(!part.isEmpty && cents == nil)
        }
        if person.isOwed {
            ShareLink(item: Debts.message(person) { ArgentMoney(settings: money.settings, hidden: false).text($0) }) { Text("Relancer") }
                .buttonStyle(.pltSecondary)
        }
    }

    private func edit(_ debt: Debt) {
        typed = ArgentParse.text(cents: abs(debt.cents))
        edited = debt
    }

    private func save() {
        guard let debt = edited, let cents = ArgentParse.cents(typed), cents > 0, let index = data.items.firstIndex(where: { $0.id == debt.id }) else { return }
        withAnimation(.snappy) { data.items[index].cents = debt.cents < 0 ? -cents : cents }
    }

    private func remove(_ debt: Debt) {
        guard let index = data.items.firstIndex(where: { $0.id == debt.id }) else { return }
        withAnimation(.snappy) { _ = data.items.remove(at: index) }
        undoCenter?.register(message: "Supprimé") { $data.undo { $0.items.insert(debt, at: min(index, $0.items.count)) } }
    }
}
