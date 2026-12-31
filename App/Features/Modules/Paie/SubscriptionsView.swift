import SwiftUI

/// Module subscriptions : « Spotify 5,99 par mois », et tu vois combien d'heures de taf partent chaque mois.
struct SubscriptionsView: View {
    var body: some View {
        ArgentScreen(title: "Mes abonnements", needsRate: false) { (ctx: ArgentContext) in SubscriptionsBody(ctx: ctx) }
    }
}

private struct SubscriptionsBody: View {
    @Environment(\.palette) private var palette
    @Environment(AppSettings.self) private var settings
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @AppStorage(PayPreferences.Key.hideAmounts) private var hidden: Bool = false
    let ctx: ArgentContext

    @State private var data: SubscriptionsData = SubscriptionsData.load()
    @State private var line: String = ""
    @State private var opened: Subscription? = nil
    @State private var stopCount: Int = 0
    @FocusState private var isTyping: Bool

    private var money: ArgentMoney { return ArgentMoney(settings: settings, hidden: hidden) }
    private var hourly: Int { return PriceInHours.netHourlyCents(job: ctx.job, config: ctx.config, now: ctx.now, calendar: ctx.calendar) }

    var body: some View {
        let list: [Subscription] = Subscriptions.open(data)
        let trials: [Subscription] = list.filter { Subscriptions.isFree($0, now: ctx.now, calendar: ctx.calendar) }
        let paying: [Subscription] = list.filter { !Subscriptions.isFree($0, now: ctx.now, calendar: ctx.calendar) }
        PLTHeroScreen(title: "Mes abonnements", tone: .study) {
            hero(paying)
        } content: {
            entry
            if !trials.isEmpty { section("Essais gratuits", trials) }
            if !paying.isEmpty { section("Tu paies", paying) }
            stopped
            if let url = URL(string: "https://apps.apple.com/account/subscriptions") {
                Link("Ceux de l'App Store", destination: url).buttonStyle(.pltSecondary)
            }
        }
        .onChange(of: data) { (_: SubscriptionsData, value: SubscriptionsData) in
            value.save()
            Task { await ModuleReminderSync.subscriptions() }
        }
        .sheet(item: $opened) { (item: Subscription) in
            SubscriptionSheet(item: item, now: ctx.now, calendar: ctx.calendar, save: { change($0) }, stop: { stop(item) }, resume: { resume(item) }, remove: { remove(item) })
        }
        .sensoryFeedback(.success, trigger: stopCount)
        .sensoryFeedback(.impact(weight: .medium), trigger: data.items.count) { (old: Int, new: Int) in new > old }
    }

    // MARK: Le seau

    /// Le net d'un mois au contrat. Zéro sans contrat ou sans taux.
    private var monthlyNet: Double {
        let hours: Double = (ctx.job.contract?.weeklyHours ?? 0) * 52 / 12
        return hours * Double(hourly)
    }

    @ViewBuilder
    private func hero(_ paying: [Subscription]) -> some View {
        let total: Int = Subscriptions.total(data, now: ctx.now, calendar: ctx.calendar)
        let net: Double = monthlyNet
        let level: Double = net > 0 ? 1 - Double(total) / net : 0.7
        if total == 0 {
            ToolHeadline(data.items.isEmpty ? "Tu paies quoi tous les mois ?" : "Plus rien ne fuit")
        } else {
            PLTHeroFigure(money.text(total), suffix: "par mois")
            if let minutes = PriceInHours.minutes(cents: total, netHourlyCents: hourly) { PLTHeroCaption("\(Formatting.duration(minutes: minutes)) de taf") }
        }
        LeakyBucket(items: paying, patches: Subscriptions.stopped(data).count, level: total == 0 ? 0.92 : level)
    }

    // MARK: Ajouter

    private var entry: some View {
        let wish: SubscriptionWish? = Subscriptions.read(line, in: data, isHome: true, now: ctx.now, calendar: ctx.calendar)
        let known: Set<String> = Set(data.items.map { DonneesText.fold($0.name) })
        let ideas: [String] = Array(Subscriptions.suggestions.filter { !known.contains(DonneesText.fold($0)) }.prefix(5))
        return PLTCard {
            HStack(spacing: Theme.Spacing.s) {
                PLTTextField("Spotify 5,99 par mois", text: $line)
                    .textFieldStyle(.plt)
                    .focused($isTyping)
                    .submitLabel(.done)
                    .onSubmit { add(wish) }
                    .accessibilityLabel("Nom et prix")
                Button { add(wish) } label: {
                    Image(systemName: "plus")
                        .font(.headline)
                        .foregroundStyle(palette.accentOn)
                        .frame(width: 48, height: 48)
                        .background(palette.accent, in: Circle())
                }
                .buttonStyle(.pltTap)
                .disabled(wish == nil)
                .opacity(wish == nil ? 0.4 : 1)
                .accessibilityLabel("Ajouter")
            }
            if let wish = wish {
                Text(Subscriptions.title(wish) { money.text($0) })
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.textPrimary)
                    .contentTransition(.interpolate)
                    .transition(.opacity)
            } else if line.isEmpty, data.items.count < 4 {
                DOFlowLayout {
                    ForEach(ideas, id: \.self) { (name: String) in
                        DOPill(title: name) {
                            line = name + " "
                            isTyping = true
                        }
                    }
                }
            }
        }
        .animation(.snappy(duration: 0.2), value: wish)
    }

    private func add(_ wish: SubscriptionWish?) {
        guard let wish = wish else { return }
        ModuleStore.turnOn(Subscriptions.moduleID)
        let before: SubscriptionsData = data
        withAnimation(.spring(duration: 0.5, bounce: 0.3)) { data = Subscriptions.applied(wish, to: data, now: Date()) }
        line = ""
        if case .add(let item) = wish {
            // Seuls un essai et une année sonnent.
            if item.isTrial || item.rhythm == .year { ModulePermissions.ask(for: Subscriptions.moduleID) }
            return
        }
        if case .stop = wish { stopCount += 1 }
        register(Subscriptions.title(wish) { money.text($0) }, before: before)
    }

    // MARK: La liste

    private func section(_ title: String, _ items: [Subscription]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: title)
            PLTListGroup {
                ForEach(items) { (item: Subscription) in
                    PLTRow(title: item.name, subtitle: detail(item), value: price(item), showsChevron: true, showsSeparator: item.id != items.last?.id) { opened = item }
                        .pltSwipeActions([PLTSwipeAction(title: "Résilié", symbol: "scissors", isDestructive: false) { stop(item) }])
                }
            }
        }
    }

    private func price(_ item: Subscription) -> String? {
        if item.cents == 0 { return nil }
        return money.text(item.cents) + (item.rhythm == .month ? "" : " \(item.rhythm.each)")
    }

    /// Quand ça part, et ce que ça te coûte en temps.
    private func detail(_ item: Subscription) -> String? {
        let when: String? = Subscriptions.when(item, now: ctx.now, calendar: ctx.calendar)
        let work: String? = PriceInHours.minutes(cents: Subscriptions.monthly(item), netHourlyCents: hourly).map { "\(Formatting.duration(minutes: $0)) de taf par mois" }
        let parts: [String] = [when, work].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: "\n")
    }

    @ViewBuilder
    private var stopped: some View {
        let list: [Subscription] = Array(Subscriptions.stopped(data).prefix(8))
        let kept: Int = Subscriptions.kept(data, now: ctx.now)
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                PLTSectionHeader(title: "Résiliés", value: kept > 0 ? "\(money.text(kept)) gardés par mois" : nil)
                PLTListGroup {
                    ForEach(list) { (item: Subscription) in
                        PLTRow(title: item.name, value: price(item), showsChevron: true, showsSeparator: item.id != list.last?.id) { opened = item }
                    }
                }
            }
        }
    }

    // MARK: Changer

    private func change(_ item: Subscription) {
        guard let index = data.items.firstIndex(where: { $0.id == item.id }), data.items[index] != item else { return }
        withAnimation(.snappy) { data.items[index] = item }
    }

    private func stop(_ item: Subscription) {
        guard SessionControls.acceptsTap(), let index = data.items.firstIndex(where: { $0.id == item.id }) else { return }
        let before: SubscriptionsData = data
        withAnimation(.spring(duration: 0.6, bounce: 0.35)) { data.items[index].stoppedAt = Date() }
        stopCount += 1
        register("\(item.name), résilié", before: before)
    }

    private func resume(_ item: Subscription) {
        guard let index = data.items.firstIndex(where: { $0.id == item.id }) else { return }
        withAnimation(.snappy) { data.items[index].stoppedAt = nil }
    }

    private func remove(_ item: Subscription) {
        guard let index = data.items.firstIndex(where: { $0.id == item.id }) else { return }
        withAnimation(.snappy) { _ = data.items.remove(at: index) }
        undoCenter?.register(message: "\(item.name) supprimé") { $data.undo { $0.items.insert(item, at: min(index, $0.items.count)) } }
    }

    private func register(_ message: String, before: SubscriptionsData) {
        let after: SubscriptionsData = data
        undoCenter?.register(message: message) {
            $data.undo { $0.items = ItemRevert.items(before: before.items, after: after.items, now: $0.items) }
        }
    }
}

/// Un abonnement : son prix, sa date, et de quoi l'arrêter.
struct SubscriptionSheet: View {
    @Environment(\.dismiss) private var dismiss
    let item: Subscription
    let now: Date
    let calendar: Calendar
    let save: (Subscription) -> Void
    let stop: () -> Void
    let resume: () -> Void
    let remove: () -> Void

    @State private var name: String = ""
    @State private var price: String = ""
    @State private var rhythm: SubscriptionRhythm
    @State private var isTrial: Bool
    @State private var hasDate: Bool
    @State private var date: Date

    init(item: Subscription, now: Date, calendar: Calendar, save: @escaping (Subscription) -> Void, stop: @escaping () -> Void, resume: @escaping () -> Void, remove: @escaping () -> Void) {
        self.item = item
        self.now = now
        self.calendar = calendar
        self.save = save
        self.stop = stop
        self.resume = resume
        self.remove = remove
        _rhythm = State(initialValue: item.rhythm)
        _isTrial = State(initialValue: Subscriptions.isFree(item, now: now, calendar: calendar))
        _hasDate = State(initialValue: item.anchor != nil)
        _date = State(initialValue: Subscriptions.next(item, now: now, calendar: calendar) ?? calendar.startOfDay(for: now))
    }

    /// Un champ laissé vide garde sa valeur.
    private var next: Subscription {
        var out: Subscription = item
        let typed: String = name.trimmingCharacters(in: .whitespaces)
        if !typed.isEmpty { out.name = typed }
        if let cents = ArgentParse.cents(price), cents > 0 { out.cents = cents }
        out.rhythm = rhythm
        out.isTrial = isTrial
        if !hasDate { out.anchor = nil } else if date != Subscriptions.next(item, now: now, calendar: calendar) || item.anchor == nil { out.anchor = calendar.startOfDay(for: date) }
        return out
    }

    var body: some View {
        NavigationStack {
            PLTScreen(title: item.name) {
                if item.stoppedAt == nil {
                    fields
                    leaving
                } else {
                    Button("Je l'ai repris") {
                        resume()
                        dismiss()
                    }
                    .buttonStyle(.pltPrimary)
                }
                Button("Supprimer", role: .destructive) {
                    remove()
                    dismiss()
                }
                .buttonStyle(.pltText)
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                if item.stoppedAt == nil {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Enregistrer") {
                            save(next)
                            dismiss()
                        }
                    }
                }
            }
        }
    }

    private var fields: some View {
        PLTCard {
            ArgentField(label: "Nom", text: $name, keyboard: .default, placeholder: item.name)
            ArgentField(label: "Prix", text: $price, placeholder: item.cents > 0 ? ArgentParse.text(cents: item.cents) : nil)
            DOFlowLayout {
                ForEach(SubscriptionRhythm.allCases, id: \.self) { (one: SubscriptionRhythm) in
                    DOPill(title: one.title, isOn: rhythm == one) { rhythm = one }
                }
            }
            Toggle("Essai gratuit", isOn: $isTrial)
                .frame(minHeight: 44)
                .onChange(of: isTrial) { (_: Bool, isOn: Bool) in if isOn { hasDate = true } }
            if !isTrial { Toggle("Je connais le jour", isOn: $hasDate).frame(minHeight: 44) }
            if hasDate { PLTDateRow(isTrial ? "Payant le" : "Ça part le", date: $date) }
        }
        .animation(.snappy(duration: 0.25), value: hasDate)
        .animation(.snappy(duration: 0.25), value: isTrial)
    }

    private var leaving: some View {
        VStack(spacing: Theme.Spacing.s) {
            Button(Subscriptions.isRent(item) ? "Je le paie plus" : "C'est résilié") {
                stop()
                dismiss()
            }
            .buttonStyle(.pltPrimary)
            if !Subscriptions.isRent(item) {
                ShareLink(item: Subscriptions.message(item)) { Text("Envoyer la demande") }
                    .buttonStyle(.pltSecondary)
                CTSourceLink(source: Subscriptions.leavingSource)
            }
        }
    }
}
