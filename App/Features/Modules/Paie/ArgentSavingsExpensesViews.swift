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
    let ctx: ArgentContext
    @State private var data: ArgentSavingsData = ArgentSavingsData.load()
    @State private var name: String = ""
    @State private var targetText: String = ""
    @State private var monthlyText: String = ""
    @State private var savedText: String = ""
    @State private var hasDate: Bool = false
    @State private var date: Date = Date()
    @State private var toDelete: ArgentGoal? = nil

    private var money: ArgentMoney { return ArgentMoney(settings: settings, hidden: hidden) }

    private var netHourlyCents: Int {
        guard let rate = ctx.job.rate(on: ctx.now, calendar: ctx.calendar) else { return 0 }
        return PayMath.roundedCents(rate * ctx.config.netRatio)
    }

    var body: some View {
        if data.goals.isEmpty {
            ArgentNote("Ajoute un objectif : je te dirai combien d'heures de taf il représente.")
        }
        ForEach(data.goals) { (goal: ArgentGoal) in
            card(goal)
        }
        addCard
        ArgentNote("Tout est saisi à la main, aucune connexion bancaire. Les heures sont calculées avec ton taux net estimé, sans majoration.")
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
            parts.append("Encore \(Int(h.rounded(.up))) h de taf.")
        }
        if let d = ArgentSavings.reachDate(goal: goal, now: ctx.now, calendar: ctx.calendar) {
            parts.append("À ce rythme, c'est bon le " + ArgentFormat.date(d, calendar: ctx.calendar) + ".")
        }
        if let w = ArgentSavings.weeklyHoursNeeded(goal: goal, netHourlyCents: netHourlyCents, now: ctx.now, calendar: ctx.calendar) {
            parts.append("Pour ta date : environ \(Int(w.rounded(.up))) h par semaine rien que pour ça.")
        }
        return parts.isEmpty ? "Je ne sais pas encore quand : ajoute ton taux ou une mise de côté par mois." : parts.joined(separator: " ")
    }

    private func card(_ goal: ArgentGoal) -> some View {
        PLTCard {
            HStack {
                Text(goal.name).font(.headline)
                Spacer()
                Button {
                    toDelete = goal
                } label: {
                    Image(systemName: "trash").frame(width: 44, height: 44)
                }
                .accessibilityLabel("Supprimer \(goal.name)")
            }
            ProgressView(value: min(1, Double(goal.savedCents) / Double(max(1, goal.targetCents))))
            Text(money.text(goal.savedCents) + " sur " + money.text(goal.targetCents))
                .font(.body.monospacedDigit())
            ArgentNote(summary(goal))
            if !goal.isReached {
                ArgentField(label: "Ajouter de côté", text: $savedText)
                Button("Ajouter à \(goal.name)") { add(to: goal) }
                    .buttonStyle(.pltSecondary)
                    .disabled(ArgentParse.cents(savedText) == nil)
            }
        }
    }

    private func add(to goal: ArgentGoal) {
        guard let cents = ArgentParse.cents(savedText), let i = data.goals.firstIndex(where: { $0.id == goal.id }) else { return }
        data.goals[i].savedCents += cents
        savedText = ""
        save()
    }

    private var addCard: some View {
        PLTCard {
            PLTSectionHeader(title: "Nouvel objectif")
            ArgentField(label: "Nom", text: $name, keyboard: .default)
            ArgentField(label: "Montant visé", text: $targetText)
            ArgentField(label: "Mis de côté par mois (facultatif)", text: $monthlyText)
            Toggle("J'ai une date cible", isOn: $hasDate).frame(minHeight: 44)
            if hasDate {
                DatePicker("Date cible", selection: $date, displayedComponents: .date).frame(minHeight: 44)
            }
            Button("Ajouter l'objectif") { create() }
                .buttonStyle(.pltPrimary)
                .disabled(name.isEmpty || (ArgentParse.cents(targetText) ?? 0) <= 0)
        }
    }

    private func create() {
        guard let target = ArgentParse.cents(targetText), target > 0 else { return }
        data.goals.append(ArgentGoal(name: name, targetCents: target, monthlyCents: ArgentParse.cents(monthlyText) ?? 0,
                                     targetDate: hasDate ? date : nil))
        name = ""
        targetText = ""
        monthlyText = ""
        hasDate = false
        save()
    }

    private func save() {
        let store: JSONFileStore<ArgentSavingsData> = ArgentStore.file("savings")
        store.save(data)
    }
}

struct ArgentExpensesView: View {
    var body: some View {
        ArgentScreen(title: "Frais", needsRate: false) { (ctx: ArgentContext) in
            ArgentExpensesBody(ctx: ctx)
        }
    }
}

private struct ArgentExpensesBody: View {
    @Environment(AppSettings.self) private var settings
    @Environment(ModuleStore.self) private var modules
    @AppStorage(PayPreferences.Key.hideAmounts) private var hidden: Bool = false
    let ctx: ArgentContext
    @State private var data: ArgentExpensesData = ArgentExpensesData.load()
    @State private var amountText: String = ""
    @State private var category: String = "Repas"
    @State private var newCategory: String = ""
    @State private var date: Date = Date()
    @State private var reimbursable: Bool = false
    @State private var toDelete: ArgentExpense? = nil

    private var money: ArgentMoney { return ArgentMoney(settings: settings, hidden: hidden) }
    private var month: DateInterval { return FactPeriods.month(ctx.now, calendar: ctx.calendar) }

    var body: some View {
        let list: [ArgentExpense] = ArgentExpenses.list(data.expenses, in: month)
        let own: Int = list.reduce(0) { $0 + $1.ownCents }
        ArgentHeadline(label: "À ta charge ce mois-ci", value: money.text(own), note: netNote(own))
        addCard
        categories(list)
        entries
        export
    }

    private func netNote(_ own: Int) -> String? {
        guard modules.isActive("pay"), ctx.job.hasRate else { return nil }
        let net: Int = ctx.estimate(month).netCents
        guard net > 0 else { return nil }
        return "Net estimé moins frais : " + money.text(net - own) + " (frais : \(own * 100 / net) % du net)."
    }

    private var addCard: some View {
        PLTCard {
            ArgentField(label: "Montant", text: $amountText)
            Picker("Catégorie", selection: $category) {
                ForEach(data.categories, id: \.self) { (c: String) in
                    Text(c).tag(c)
                }
            }
            .frame(minHeight: 44)
            DatePicker("Date", selection: $date, displayedComponents: .date).frame(minHeight: 44)
            Toggle("Remboursable", isOn: $reimbursable).frame(minHeight: 44)
            Button("Noter ce frais") { create() }
                .buttonStyle(.pltPrimary)
                .disabled((ArgentParse.cents(amountText) ?? 0) <= 0)
            ArgentField(label: "Nouvelle catégorie", text: $newCategory, keyboard: .default)
            Button("Ajouter la catégorie") {
                if !data.categories.contains(newCategory) { data.categories.append(newCategory) }
                category = newCategory
                newCategory = ""
                save()
            }
            .buttonStyle(.pltSecondary)
            .disabled(newCategory.isEmpty)
        }
    }

    @ViewBuilder
    private func categories(_ list: [ArgentExpense]) -> some View {
        if !list.isEmpty {
            PLTListGroup {
                ForEach(ArgentExpenses.byCategory(list), id: \.category) { row in
                    PLTRow(title: row.category, value: money.text(row.cents))
                }
            }
        }
    }

    private var entries: some View {
        let recent: [ArgentExpense] = Array(data.expenses.sorted { $0.date > $1.date }.prefix(30))
        return PLTListGroup {
            ForEach(recent) { (e: ArgentExpense) in
                expenseRow(e)
            }
        }
        .confirmationDialog("Supprimer ce frais ?",
                            isPresented: Binding<Bool>(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }),
                            titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) {
                data.expenses.removeAll { $0.id == toDelete?.id }
                toDelete = nil
                save()
            }
        }
    }

    private func expenseRow(_ e: ArgentExpense) -> some View {
        var status: String = ""
        if e.reimbursable { status = e.reimbursedCents >= e.cents ? ", remboursé" : ", à rembourser" }
        return HStack(spacing: 0) {
            PLTRow(title: e.category, subtitle: ArgentFormat.date(e.date, calendar: ctx.calendar) + status, value: money.text(e.cents))
            Menu {
                if e.reimbursable && e.reimbursedCents < e.cents {
                    Button("Marquer remboursé") { markReimbursed(e) }
                }
                Button("Supprimer", role: .destructive) { toDelete = e }
            } label: {
                Image(systemName: "ellipsis").frame(width: 44, height: 44)
            }
            .accessibilityLabel("Actions pour \(e.category)")
        }
    }

    @ViewBuilder
    private var export: some View {
        if !data.expenses.isEmpty {
            ShareLink("Partager le relevé (CSV)", item: ArgentExpenses.csv(data.expenses, calendar: ctx.calendar))
                .frame(minHeight: 44)
        }
    }

    private func markReimbursed(_ e: ArgentExpense) {
        guard let i = data.expenses.firstIndex(where: { $0.id == e.id }) else { return }
        data.expenses[i].reimbursedCents = e.cents
        save()
    }

    private func create() {
        guard let cents = ArgentParse.cents(amountText), cents > 0 else { return }
        data.expenses.append(ArgentExpense(date: date, cents: cents, category: category, reimbursable: reimbursable))
        amountText = ""
        save()
    }

    private func save() {
        let store: JSONFileStore<ArgentExpensesData> = ArgentStore.file("expenses")
        store.save(data)
    }
}
