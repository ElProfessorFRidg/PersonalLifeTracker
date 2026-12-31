import SwiftUI

// Modules savings et expenses.

struct ArgentSavingsView: View {
    var body: some View {
        ArgentScreen(title: "Épargne", needsRate: false) { (ctx: ArgentContext) in
            ArgentSavingsBody(ctx: ctx)
        }
    }
}

private struct ArgentSavingsBody: View {
    @Environment(AppSettings.self) private var settings
    @AppStorage(PayPreferences.Key.hideAmounts) private var hidden: Bool = false
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    private static let ideas: [String] = ["Vacances", "Permis", "Téléphone", "Ordinateur"]
    let ctx: ArgentContext
    @State private var data: ArgentSavingsData = ArgentSavingsData.load()
    @State private var name: String = ""
    @State private var targetText: String = ""
    @State private var monthlyText: String = ""
    @State private var savedText: String = ""
    @State private var hasDate: Bool = false
    @State private var date: Date = Date()
    @State private var toDelete: ArgentGoal? = nil
    @State private var isAdding: Bool = false
    /// Objectif en cours de correction dans le formulaire, nil pour un nouveau.
    @State private var editing: String? = nil
    /// Objectif dont le champ « mettre de côté » est ouvert.
    @State private var savingTo: String? = nil

    private var money: ArgentMoney { return ArgentMoney(settings: settings, hidden: hidden) }

    private var netHourlyCents: Int {
        guard let rate = ctx.job.rate(on: ctx.now, calendar: ctx.calendar) else { return 0 }
        return PayMath.roundedCents(rate * ctx.config.netRatio)
    }

    var body: some View {
        let saved: Int = data.goals.reduce(0) { $0 + $1.savedCents }
        let target: Int = data.goals.reduce(0) { $0 + $1.targetCents }
        FonctionPage(title: "Épargne", hero: {
            PiggyBank(savedCents: saved)
            ReponseHero(label: "Mis de côté", value: data.goals.isEmpty ? "Aucun objectif" : money.text(saved),
                        note: data.goals.isEmpty ? nil : "Sur " + money.text(target))
        }, content: {
            ForEach(data.goals) { (goal: ArgentGoal) in
                card(goal)
            }
            addCard
            if data.goals.isEmpty && !isAdding {
                DOSuggestions(items: ArgentSavingsBody.ideas) { (idea: String) in
                    name = idea
                    isAdding = true
                }
            }
        })
        .confirmationDialog("Supprimer cet objectif ?",
                            isPresented: Binding<Bool>(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }),
                            titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) {
                data.goals.removeAll { $0.id == toDelete?.id }
                toDelete = nil
                save()
            }
        }
    }

    private func summary(_ goal: ArgentGoal) -> String {
        if goal.isReached { return "Objectif atteint, bravo." }
        var parts: [String] = []
        if let h = ArgentSavings.hoursNeeded(remainingCents: goal.remainingCents, netHourlyCents: netHourlyCents) {
            parts.append("Encore ≈ \(Int(h.rounded(.up))) h de taf.")
        }
        if let d = ArgentSavings.reachDate(goal: goal, now: ctx.now, calendar: ctx.calendar) {
            parts.append("Atteint vers le " + ArgentFormat.date(d, calendar: ctx.calendar) + ".")
        }
        if let w = ArgentSavings.weeklyHoursNeeded(goal: goal, netHourlyCents: netHourlyCents, now: ctx.now, calendar: ctx.calendar) {
            parts.append("Pour ta date : ≈ \(Int(w.rounded(.up))) h par semaine.")
        }
        return parts.isEmpty ? "Date inconnue." : parts.joined(separator: " ")
    }

    private func card(_ goal: ArgentGoal) -> some View {
        PLTCard {
            HStack(alignment: .center, spacing: Theme.Spacing.l) {
                PLTCoinJar(savedCents: goal.savedCents, targetCents: goal.targetCents, symbol: settings.currency.symbol)
                    .frame(width: 96)
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    HStack {
                        Text(goal.name).font(.headline)
                        Spacer(minLength: 0)
                        CTRowMenu(goal.name) {
                            Button("Modifier") { edit(goal) }
                            Button("Supprimer", role: .destructive) { toDelete = goal }
                        }
                    }
                    Text(money.text(goal.savedCents))
                        .font(.system(.title, design: .rounded).weight(.bold).monospacedDigit())
                        .contentTransition(.numericText(value: Double(goal.savedCents)))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text("sur " + money.text(goal.targetCents)).font(.subheadline.monospacedDigit())
                    ArgentNote(summary(goal))
                }
            }
            if !goal.isReached { saving(goal) }
        }
    }

    /// Un montant se met de côté d'un toucher, « Autre » ouvre le champ.
    @ViewBuilder
    private func saving(_ goal: ArgentGoal) -> some View {
        DOFlowLayout {
            ForEach(CoinJar.amounts(targetCents: goal.targetCents, remainingCents: goal.remainingCents), id: \.self) { (cents: Int) in
                DOPill(title: "+ " + (cents % 100 == 0 ? settings.roughMoney(PayMath.units(fromCents: cents)) : settings.formatMoney(PayMath.units(fromCents: cents)))) { add(cents, to: goal) }
                    .accessibilityLabel("Mettre \(settings.formatMoney(PayMath.units(fromCents: cents))) de côté pour \(goal.name)")
            }
            DOPill(title: "Autre", isOn: savingTo == goal.id) {
                savedText = ""
                savingTo = savingTo == goal.id ? nil : goal.id
            }
        }
        if savingTo == goal.id {
            ArgentField(label: "Montant", text: $savedText)
            Button("Ajouter à \(goal.name)") { add(ArgentParse.cents(savedText) ?? 0, to: goal) }
                .buttonStyle(.pltSecondary)
                .disabled((ArgentParse.cents(savedText) ?? 0) <= 0)
        }
    }

    private func add(_ cents: Int, to goal: ArgentGoal) {
        guard cents > 0, let i = data.goals.firstIndex(where: { $0.id == goal.id }) else { return }
        withAnimation(.snappy) { data.goals[i].savedCents += cents }
        savedText = ""
        savingTo = nil
        save()
        undoCenter?.register(message: settings.formatMoney(PayMath.units(fromCents: cents)) + " mis de côté") {
            // Relu : l'écran a pu être quitté entre-temps.
            var fresh: ArgentSavingsData = ArgentSavingsData.load()
            guard let j = fresh.goals.firstIndex(where: { $0.id == goal.id }) else { return }
            fresh.goals[j].savedCents = max(0, fresh.goals[j].savedCents - cents)
            data = fresh
            save(fresh)
        }
    }

    private var addCard: some View {
        CTAddForm(editing == nil ? "Nouvel objectif" : "Modifier l'objectif", isOpen: $isAdding) {
            ArgentField(label: "Nom", text: $name, keyboard: .default, placeholder: GoalWish.plainName)
            if editing == nil { PLTHints(text: $name, known: [], common: ArgentSavingsBody.ideas) }
            ArgentField(label: "Montant visé", text: $targetText)
            ArgentField(label: "Mis de côté par mois", text: $monthlyText)
            Toggle("J'ai une date cible", isOn: $hasDate).frame(minHeight: 44)
            if hasDate {
                DatePicker("Date cible", selection: $date, displayedComponents: .date).frame(minHeight: 44)
            }
            Button(editing == nil ? "Ajouter l'objectif" : "Enregistrer") { create() }
                .buttonStyle(.pltPrimary)
                .disabled((ArgentParse.cents(targetText) ?? 0) <= 0)
        }
        .onChange(of: isAdding) { if !isAdding { clear() } }
    }

    private func edit(_ goal: ArgentGoal) {
        name = goal.name
        targetText = ArgentParse.text(cents: goal.targetCents)
        monthlyText = goal.monthlyCents > 0 ? ArgentParse.text(cents: goal.monthlyCents) : ""
        hasDate = goal.targetDate != nil
        date = goal.targetDate ?? Date()
        editing = goal.id
        isAdding = true
    }

    private func clear() {
        name = ""
        targetText = ""
        monthlyText = ""
        hasDate = false
        editing = nil
    }

    private func create() {
        guard let target = ArgentParse.cents(targetText), target > 0 else { return }
        let typed: String = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let title: String = typed.isEmpty ? GoalWish.plainName : typed
        let monthly: Int = ArgentParse.cents(monthlyText) ?? 0
        if let i = data.goals.firstIndex(where: { $0.id == editing }) {
            data.goals[i].name = title
            data.goals[i].targetCents = target
            data.goals[i].monthlyCents = monthly
            data.goals[i].targetDate = hasDate ? date : nil
        } else {
            data.goals.append(ArgentGoal(name: title, targetCents: target, monthlyCents: monthly, targetDate: hasDate ? date : nil))
        }
        isAdding = false
        save()
    }

    private func save(_ value: ArgentSavingsData? = nil) {
        let store: JSONFileStore<ArgentSavingsData> = ArgentStore.file("savings")
        store.save(value ?? data)
        LiveActivityService.shared?.sync()
    }
}

struct ArgentExpensesView: View {
    /// Montant et catégorie tapés dans la recherche : le formulaire s'ouvre rempli.
    var typed: (cents: Int, category: String?)? = nil

    var body: some View {
        ArgentScreen(title: "Frais", needsRate: false) { (ctx: ArgentContext) in
            ArgentExpensesBody(ctx: ctx, typed: typed)
        }
    }
}

private struct ArgentExpensesBody: View {
    @Environment(AppSettings.self) private var settings
    @Environment(ModuleStore.self) private var modules
    @AppStorage(PayPreferences.Key.hideAmounts) private var hidden: Bool = false
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    let ctx: ArgentContext
    @State private var data: ArgentExpensesData = ArgentExpensesData.load()
    @State private var amountText: String = ""
    @State private var category: String = "Repas"
    @State private var newCategory: String = ""
    @State private var date: Date = Date()
    @State private var reimbursable: Bool = false
    @State private var toDelete: ArgentExpense? = nil
    @State private var isAdding: Bool = false
    /// Frais en cours de correction dans le formulaire, nil pour un nouveau.
    @State private var editing: String? = nil
    @State private var addsCategory: Bool = false

    init(ctx: ArgentContext, typed: (cents: Int, category: String?)?) {
        self.ctx = ctx
        guard let typed = typed else { return }
        _amountText = State(initialValue: ArgentParse.text(cents: typed.cents))
        _category = State(initialValue: typed.category ?? "Repas")
        _isAdding = State(initialValue: true)
    }

    private var money: ArgentMoney { return ArgentMoney(settings: settings, hidden: hidden) }
    private var month: DateInterval { return FactPeriods.month(ctx.now, calendar: ctx.calendar) }

    var body: some View {
        let list: [ArgentExpense] = ArgentExpenses.list(data.expenses, in: month)
        let own: Int = list.reduce(0) { $0 + $1.ownCents }
        FonctionPage(title: "Frais", hero: {
            ReponseHero(label: "À ta charge ce mois-ci", value: list.isEmpty ? "Aucun frais" : money.text(own),
                        note: list.isEmpty ? nil : netNote(own))
            if !list.isEmpty { ExpenseSpike(papers: papers(list)) }
        }, content: {
            addCard
            if data.expenses.isEmpty && !isAdding {
                DOSuggestions(items: Array(data.categories.prefix(6))) { (item: String) in
                    category = item
                    isAdding = true
                }
            }
            owedCard
            categories(list)
            if !data.expenses.isEmpty { entries }
            export
        })
    }

    private func papers(_ list: [ArgentExpense]) -> [ExpenseSpike.Paper] {
        return list.sorted { $0.date < $1.date }.map { (e: ArgentExpense) -> ExpenseSpike.Paper in
            ExpenseSpike.Paper(id: e.id, title: e.category, amount: money.text(e.cents), isOwed: e.reimbursable && e.reimbursedCents < e.cents)
        }
    }

    /// Ce qu'on te doit, avec le plus ancien, soldé d'un toucher.
    @ViewBuilder
    private var owedCard: some View {
        let owed: [ArgentExpense] = ArgentExpenses.owed(data.expenses)
        if let first = owed.first {
            PLTCard {
                PLTPair {
                    VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                        Text("On te doit").font(.subheadline)
                        ToolFigure(money.text(owed.reduce(0) { $0 + $1.ownCents }))
                        ArgentNote(owed.count == 1 ? "\(first.category), \(ArgentFormat.date(first.date, calendar: ctx.calendar))"
                                                   : "\(owed.count) frais depuis le \(ArgentFormat.date(first.date, calendar: ctx.calendar))")
                    }
                    Spacer(minLength: 0)
                    DOPill(title: "Remboursé") { settle(owed) }
                }
            }
            .transition(.opacity.combined(with: .scale(scale: 0.96)))
        }
    }

    private func settle(_ owed: [ArgentExpense]) {
        let ids: Set<String> = Set(owed.map { $0.id })
        withAnimation(.snappy) {
            for i in data.expenses.indices where ids.contains(data.expenses[i].id) { data.expenses[i].reimbursedCents = data.expenses[i].cents }
        }
        save()
        undoCenter?.register(message: owed.count == 1 ? "\(owed[0].category) remboursé" : "\(owed.count) frais remboursés") {
            // Chacun retrouve ce qui était déjà revenu avant.
            var fresh: ArgentExpensesData = ArgentExpensesData.load()
            for old in owed {
                if let i = fresh.expenses.firstIndex(where: { $0.id == old.id }) { fresh.expenses[i].reimbursedCents = old.reimbursedCents }
            }
            data = fresh
            save(fresh)
        }
    }

    private func netNote(_ own: Int) -> String? {
        guard modules.isActive("pay"), ctx.job.hasRate else { return nil }
        let net: Int = ctx.pay(month).netCents
        guard net > 0 else { return nil }
        return "Net moins frais " + money.about(net - own) + ", soit \(own * 100 / net) % de moins."
    }

    private var addCard: some View {
        CTAddForm(editing == nil ? "Noter un frais" : "Modifier le frais", isOpen: $isAdding) {
            ArgentField(label: "Montant", text: $amountText)
            DOFlowLayout {
                ForEach(data.categories, id: \.self) { (c: String) in
                    DOPill(title: c, isOn: category == c) { category = c }
                }
                DOPill(title: "Nouvelle", isOn: addsCategory) { addsCategory.toggle() }
            }
            newCategoryField
            if editing == nil {
                PLTHints(text: $amountText, known: data.expenses.reversed().filter { $0.category == category }.map { ArgentParse.text(cents: $0.cents) },
                         title: { "\($0) €" })
            }
            DatePicker("Date", selection: $date, displayedComponents: .date).frame(minHeight: 44)
            Toggle("Remboursable", isOn: $reimbursable).frame(minHeight: 44)
            Button("Enregistrer") { create() }
                .buttonStyle(.pltPrimary)
                .disabled((ArgentParse.cents(amountText) ?? 0) <= 0)
        }
        .onChange(of: isAdding) {
            if isAdding { return }
            amountText = ""
            reimbursable = false
            date = Date()
            editing = nil
        }
    }

    private func edit(_ e: ArgentExpense) {
        amountText = ArgentParse.text(cents: e.cents)
        category = e.category
        date = e.date
        reimbursable = e.reimbursable
        editing = e.id
        isAdding = true
    }

    @ViewBuilder
    private var newCategoryField: some View {
        if addsCategory {
            ArgentField(label: "Nouvelle catégorie", text: $newCategory, keyboard: .default)
            Button("Ajouter la catégorie") {
                if !data.categories.contains(newCategory) { data.categories.append(newCategory) }
                category = newCategory
                newCategory = ""
                addsCategory = false
                save()
            }
            .disabled(newCategory.isEmpty)
        }
    }

    @ViewBuilder
    private func categories(_ list: [ArgentExpense]) -> some View {
        let totals: [ArgentCategoryTotal] = ArgentExpenses.byCategory(list)
        if totals.count > 1 {
            PLTListGroup {
                ForEach(totals, id: \.category) { row in
                    PLTRow(title: row.category, value: money.text(row.cents), showsSeparator: row.category != totals.last?.category)
                }
            }
        }
    }

    private var entries: some View {
        let recent: [ArgentExpense] = Array(data.expenses.sorted { $0.date > $1.date }.prefix(30))
        return PLTListGroup {
            ForEach(recent) { (e: ArgentExpense) in
                expenseRow(e, isLast: e.id == recent.last?.id)
            }
        }
        .confirmationDialog("Supprimer ce frais ?",
                            isPresented: Binding<Bool>(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }),
                            titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) {
                withAnimation(.snappy) { data.expenses.removeAll { $0.id == toDelete?.id } }
                toDelete = nil
                save()
            }
        }
    }

    private func expenseRow(_ e: ArgentExpense, isLast: Bool) -> some View {
        var status: String = ""
        if e.reimbursable { status = e.reimbursedCents >= e.cents ? ", remboursé" : ", à rembourser" }
        return HStack(spacing: 0) {
            PLTRow(title: e.category, subtitle: ArgentFormat.date(e.date, calendar: ctx.calendar) + status, value: money.text(e.cents),
                   showsSeparator: !isLast)
            CTRowMenu(e.category) {
                if e.reimbursable && e.reimbursedCents < e.cents {
                    Button("Marquer remboursé") { setReimbursed(e, cents: e.cents) }
                }
                if e.reimbursedCents > 0 {
                    Button("Pas encore remboursé") { setReimbursed(e, cents: 0) }
                }
                Button("Modifier") { edit(e) }
                Button("Supprimer", role: .destructive) { toDelete = e }
            }
        }
    }

    @ViewBuilder
    private var export: some View {
        if !data.expenses.isEmpty {
            ShareLink("Partager le relevé (CSV)", item: ArgentExpenses.csv(data.expenses, calendar: ctx.calendar))
                .buttonStyle(.pltText)
        }
    }

    private func setReimbursed(_ e: ArgentExpense, cents: Int) {
        guard let i = data.expenses.firstIndex(where: { $0.id == e.id }) else { return }
        data.expenses[i].reimbursedCents = cents
        save()
    }

    private func create() {
        guard let cents = ArgentParse.cents(amountText), cents > 0 else { return }
        if let i = data.expenses.firstIndex(where: { $0.id == editing }) {
            data.expenses[i].date = date
            data.expenses[i].cents = cents
            data.expenses[i].category = category
            data.expenses[i].reimbursable = reimbursable
            data.expenses[i].reimbursedCents = reimbursable ? min(cents, data.expenses[i].reimbursedCents) : 0
        } else {
            let fresh: ArgentExpense = ArgentExpense(date: date, cents: cents, category: category, reimbursable: reimbursable)
            withAnimation(.snappy) { data.expenses.append(fresh) }
        }
        isAdding = false
        save()
    }

    private func save(_ value: ArgentExpensesData? = nil) {
        let store: JSONFileStore<ArgentExpensesData> = ArgentStore.file("expenses")
        store.save(value ?? data)
    }
}
