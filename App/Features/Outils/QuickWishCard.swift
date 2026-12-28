import SwiftUI
import SwiftData

/// Ce que la recherche peut faire tout de suite, en premier résultat.
struct QuickWishCard: View {
    @Environment(ModuleStore.self) private var modules
    @Environment(AppSettings.self) private var settings
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Environment(\.modelContext) private var context
    @AppStorage(PayPreferences.Key.hideAmounts) private var hidesAmounts: Bool = false
    @AppStorage(FirstName.key) private var firstName: String = ""
    /// Le vœu noté à l'instant : un deuxième toucher n'en note pas un autre.
    @State private var noted: QuickWish? = nil
    /// Un créneau décalé se relit sur le nouveau planning : la phrase déjà faite garde sa carte, sinon elle décalerait encore.
    @State private var notedQuery: String = ""
    /// La feuille du congé, dates déjà remplies.
    @State private var isPosing: Bool = false
    /// Pourquoi la pause n'a pas démarré, ou fini.
    @State private var pauseRefusal: String? = nil
    let wish: QuickWish
    let query: String
    let facts: AppFacts

    var body: some View {
        content
            .transition(.scale(scale: 0.96).combined(with: .opacity))
            .sensoryFeedback(.selection, trigger: settings.themeChoice)
            .sensoryFeedback(.success, trigger: noted) { (_: QuickWish?, new: QuickWish?) in new != nil }
    }

    @ViewBuilder
    private var content: some View {
        switch current {
        case .plan(let change):
            noting(change.symbol(), title: change.title(calendar: Calendar.current), detail: change.detail(calendar: Calendar.current), done: change.moved == nil ? "Enlevé du planning" : "Planning corrigé") {
                _ = PlanningActions.apply(change, context: context, undo: undoCenter)
            }
        case .slots(let slots):
            NavigationLink { PlanningImportView(message: QuickWish.message(AskJobs.said(query, facts: facts), slots: slots, calendar: Calendar.current)) } label: {
                let isPlanned: Bool = QuickWish.isPlanned(slots, shifts: facts.shifts)
                face(isPlanned ? "checkmark" : "calendar.badge.plus", tone: .work, title: QuickWish.title(slots, calendar: Calendar.current),
                     detail: isPlanned ? "Déjà au planning" : "Ajouter au planning", opens: true)
            }
            .buttonStyle(.pltTap)
        case .expense(let cents, let category?, let day):
            noting("creditcard", title: "\(category), \(amount(cents))", detail: day.map { "Noter ce frais, \(DonneesText.nearDay($0, calendar: Calendar.current))" } ?? "Noter ce frais", done: balanceDone) {
                let back: () -> Void = NotedActions.expense(cents, category: category, now: day ?? Date())
                turnOn("expenses")
                undoCenter?.register(message: "Frais noté") {
                    back()
                    noted = nil
                }
            }
        case .expense(let cents, let category, _):
            NavigationLink {
                ArgentExpensesView(typed: (cents: cents, category: category))
                    // Noter un frais, c'est se servir de la fonction.
                    .onAppear { if !modules.isActive("expenses") { modules.setEnabled("expenses", true) } }
            } label: {
                face("creditcard", tone: .work, title: "\(category ?? "Frais"), \(settings.typedMoney(cents: cents))", detail: "Noter ce frais", opens: true)
            }
            .buttonStyle(.pltTap)
        case .tip(let cents, let day):
            noting("centsign.circle.fill", title: "Pourboires, \(settings.typedMoney(cents: cents))", detail: tipDetail(day), done: "Dans le verre") { tip(cents, day: day) }
        case .price(let cents):
            NavigationLink {
                ArgentPriceView(typed: cents)
                    .onAppear { if !modules.isActive("price_tag") { modules.setEnabled("price_tag", true) } }
            } label: {
                face("tag.fill", tone: .work, title: priceTitle(cents), detail: "Voir quand c'est payé", opens: true)
            }
            .buttonStyle(.pltTap)
        case .homework(let subject, let text, let due):
            noting("book.closed.fill", title: "\(subject), \(text)", detail: homeworkDetail(subject, due: due), done: "Noté dans tes devoirs") {
                note(subject, text: text, due: due)
            }
        case .flashcard(let front, let back):
            noting("rectangle.on.rectangle.angled", title: front, detail: back, done: "Dans tes fiches") { card(front, back: back) }
        case .groceries(let items):
            noting("cart.fill", title: Groceries.summary(items), detail: "Ajouter aux courses", done: "Dans ta liste") { shop(items) }
        case .bigDay(let name, let date):
            noting(BigDays.guess(name), title: name, detail: bigDayDetail(date), done: "Le compte à rebours est lancé") { note(name, date: date) }
        case .moment(let moment):
            noting(PersonalMoment.symbol(moment.name), title: moment.title(calendar: Calendar.current), detail: momentDetail(moment), done: "Au planning") {
                turnOn(Appointments.moduleID)
                PlanningActions.add(moment.shifts, message: "\(moment.name) au planning", context: context, undo: undoCenter)
            }
        case .time(let time):
            TimeWishCard(wish: time, facts: facts).id(query)
        case .todo(let todo):
            noting("checklist.unchecked", title: todo.text, detail: Todos.summary(todo, facts: facts.withClassDays(from: Date(), days: 15, calendar: Calendar.current), now: Date(), calendar: Calendar.current),
                   done: todo.day == nil && todo.cue == nil ? "Dans ta liste" : "Je te le rappelle") { remember(todo) }
        case .grades(let grades):
            noting("chart.xyaxis.line", title: Grades.title(grades), detail: "Ajouter à tes moyennes", done: gradeDone(grades)) { mark(grades) }
        case .noted(let change):
            noting(change.symbol, title: change.title(calendar: Calendar.current), detail: change.detail(calendar: Calendar.current), done: change.doneText) { run(change) }
        case .debt(let debt):
            noting("arrow.left.arrow.right", title: Debts.title(debt) { amount($0) }, detail: Debts.detail(debt, in: DebtsData.load()) { amount($0) }, done: "Noté") { note(debt) }
        case .balance(let cents):
            noting("figure.walk", title: "\(amount(cents)) sur ton compte", detail: "Voir combien par jour jusqu'à la paie", done: balanceDone) { hold(cents) }
        case .subscription(let own):
            noting("repeat", title: Subscriptions.title(own) { amount($0) }, detail: Subscriptions.detail(own, in: SubscriptionsData.load(), now: Date(), calendar: Calendar.current) { amount($0) }, done: "Noté") { note(own) }
        case .driving(let lesson):
            noting("car.fill", title: "Conduite, \(DonneesText.day(lesson.start, calendar: Calendar.current))", detail: drivingDetail(lesson), done: "Sur la route du permis") { drive(lesson) }
        case .leave(let leave):
            Button { isPosing = true } label: {
                let isNoted: Bool = facts.isDayOff(leave.first, calendar: Calendar.current) && facts.isDayOff(leave.last, calendar: Calendar.current)
                face(isNoted ? "checkmark" : (leave.kind.isIllness ? "cross.case.fill" : "sun.max.fill"), tone: .neutral, title: leave.title(calendar: Calendar.current),
                     detail: isNoted ? "Déjà noté" : (leave.kind.isIllness ? "Noter cet arrêt" : "Poser ce congé"), opens: true)
            }
            .buttonStyle(.pltTap)
            .sheet(isPresented: $isPosing) { CongesEditSheet(entry: nil, defaultDay: leave.first, defaultEnd: leave.last, kind: leave.kind) }
        case .saving(let cents, let name):
            saving(cents, goal: QuickWish.goal(name, in: ArgentSavingsData.load()))
        case .paid(let cents):
            let now: Date = Date()
            let employer: String = ArgentJob.from(facts: facts, now: now, calendar: Calendar.current).employerKey
            let month: Date = JobSaying.paidMonth(rule: ArgentPayDateData.load().rules[employer], now: now, calendar: Calendar.current)
            noting("banknote.fill", title: "\(amount(cents)) reçus", detail: "Paie de \(ArgentPeriod.monthTitle(month, calendar: Calendar.current))", done: "Noté") { receive(cents) }
        case .hourly(let cents):
            hourly(cents)
        case .payPeriod(let day):
            let known: Int? = ModuleStore.live?.isActive("pay_period") == true ? ArgentPeriodData.load().closingDays[payer] : nil
            noting(known == day ? "checkmark" : "calendar.badge.clock", title: HoursToSend.closingTitle(day), detail: known == day ? "Déjà réglé" : "Régler ma période", done: "Réglé") {
                if known != day { close(on: day) }
            }
        case .payDay(let day):
            let known: Int? = ModuleStore.live?.isActive("pay_date") == true ? ArgentPayDateData.load().rules[payer]?.day : nil
            noting(known == day ? "checkmark" : "calendar.badge.checkmark", title: day == 0 ? "Paie le dernier jour du mois" : "Paie le \(day == 1 ? "1er" : "\(day)")", detail: known == day ? "Déjà réglé" : "Régler mon jour de paie", done: "Réglé") {
                if known != day { payday(on: day) }
            }
        case .firstName(let name):
            let isSame: Bool = firstName == name
            noting(isSame ? "checkmark" : "hand.wave", title: name, detail: isSame ? "Déjà noté" : "C'est mon prénom", done: "Salut \(name)") {
                if !isSame { call(name) }
            }
        case .goal(let goal):
            goalCard(goal)
        case .person(let person):
            personCard(person)
        case .contractEnd(let end):
            let isSame: Bool = facts.contract(on: Date(), calendar: Calendar.current)?.end.map { Calendar.current.isDate($0, inSameDayAs: end) } ?? false
            noting(isSame ? "checkmark" : "calendar.badge.checkmark", title: "Fin de contrat, \(DonneesText.day(end, calendar: Calendar.current))", detail: isSame ? "Déjà noté" : "Mettre à jour mon contrat", done: "Contrat à jour") {
                if !isSame { finish(on: end) }
            }
        case .trialEnd(let end):
            let isSame: Bool = facts.contract(on: Date(), calendar: Calendar.current)?.trialEnd.map { Calendar.current.isDate($0, inSameDayAs: end) } ?? false
            noting(isSame ? "checkmark" : "hourglass", title: "Fin d'essai, \(DonneesText.day(end, calendar: Calendar.current))", detail: isSame ? "Déjà noté" : "Mettre à jour mon contrat", done: "Contrat à jour") {
                if !isSame { endTrial(on: end) }
            }
        case .contractHours(let change):
            contractHours(change)
        case .memo(let text):
            if let place = JobSaying.memoPlace(facts) {
                noting("note.text", title: text, detail: facts.place(place).map { "Mémo, \($0.name)" } ?? "Mémo", done: "Collé") { keep(text) }
            } else {
                NavigationLink { BLMemosView() } label: { face("note.text", tone: .neutral, title: text, detail: "Choisis le lieu", opens: true) }
                    .buttonStyle(.pltTap)
            }
        case .focus(let minutes):
            NavigationLink {
                FocusTimerView(asked: minutes).onAppear { if !modules.isActive("focus") { modules.setEnabled("focus", true) } }
            } label: { face("leaf.fill", tone: .study, title: "Concentration, \(Formatting.duration(minutes: minutes))", detail: "Planter", opens: true) }
                .buttonStyle(.pltTap)
        case .late(let minutes):
            NavigationLink {
                WorkMessageView(kind: .late, delay: minutes).onAppear { if !modules.isActive("work_messages") { modules.setEnabled("work_messages", true) } }
            } label: { face("figure.run", tone: .work, title: "\(minutes) min de retard", detail: "Prévenir, le message est écrit", opens: true) }
                .buttonStyle(.pltTap)
        case .theme(let choice):
            button("circle.lefthalf.filled", title: "Thème \(choice.title.lowercased())", isDone: settings.themeChoice == choice) { settings.themeChoice = choice }
        case .amounts:
            button(hidesAmounts ? "eye" : "eye.slash", title: hidesAmounts ? "Afficher les montants" : "Masquer les montants", isDone: false) { hidesAmounts.toggle() }
        case .wallpaper:
            NavigationLink { WeekWallpaperView(relief: WeekRelief(poster: WeekPoster.current(facts: facts, now: Date(), calendar: PlanningSupport.calendar))) } label: {
                face("mountain.2.fill", tone: .neutral, title: "Fond d'écran", detail: "Ta semaine en paysage", opens: true)
            }
            .buttonStyle(.pltTap)
        case .animations:
            button("sparkles", title: settings.reduceAnimations ? "Remettre les animations" : "Réduire les animations", isDone: false) { settings.reduceAnimations.toggle() }
        case .start:
            button("play.fill", title: "Démarrer une session", isDone: false) { AppEntry.shared.action = .start }
        case .stop:
            button("stop.fill", title: "Arrêter la session", isDone: false) { AppEntry.shared.action = .stop }
        case .pause(let isOver):
            noting(isOver ? "play.fill" : "cup.and.saucer.fill", title: isOver ? "Fin de pause" : "Pause", detail: isOver ? "Reprendre maintenant" : "Démarrer maintenant", done: pauseRefusal ?? (isOver ? "C'est reparti" : "Bonne pause")) {
                pauseRefusal = NotedActions.pause(isOver: isOver, context: context, undo: undoCenter)
            }
        }
    }

    private var current: QuickWish { return notedQuery == query ? noted ?? wish : wish }

    // MARK: Noter d'un toucher

    private func noting(_ symbol: String, title: String, detail: String, done: @autoclosure () -> String, action: @escaping () -> Void) -> some View {
        let isDone: Bool = noted == current
        // Ce qu'il reste par jour se calcule une fois noté, pas à chaque lettre tapée.
        let shown: String = isDone ? done() : detail
        return Button {
            if isDone { return }
            withAnimation(.snappy) {
                noted = wish
                notedQuery = query
            }
            action()
        } label: {
            face(isDone ? "checkmark" : symbol, tone: .study, title: title, detail: shown, opens: false)
        }
        .buttonStyle(.pltTap)
        .accessibilityHint(isDone ? "" : "Noter")
    }

    private func due(_ subject: String, _ typed: Date?, now: Date) -> Date {
        let calendar: Calendar = Calendar.current
        if let typed = typed { return typed }
        let classes: [ClassSlot] = ClassDayReader.classes(facts: facts, from: now, days: Homeworks.horizonDays, calendar: calendar)
        return Homeworks.guessedDue(subject, classes: classes, now: now, calendar: calendar)
    }

    private func homeworkDetail(_ subject: String, due typed: Date?) -> String {
        let now: Date = Date()
        return "Devoir à noter : \(Homeworks.dueText(due(subject, typed, now: now), now: now, calendar: Calendar.current).lowercased())"
    }

    private func momentDetail(_ moment: PersonalMoment) -> String {
        let calendar: Calendar = Calendar.current
        let hours: String = Appointments.hours(moment.start, moment.end, calendar: calendar)
        if let times = moment.repeatText(calendar: calendar) { return "\(hours), \(times)" }
        // Deux jours cités : chacun est comparé à ton planning.
        let clash: ShiftFact? = moment.all.lazy.compactMap { (one: DateInterval) -> ShiftFact? in
            Appointments.clash(id: nil, start: one.start, end: one.end, facts: facts.withClassDays(from: one.start, days: 1, calendar: calendar), calendar: calendar)
        }.first
        return clash.map { "\(hours), \(Appointments.clashText($0))" } ?? "Noter au planning, \(hours)"
    }

    private func drivingDetail(_ lesson: DrivingLesson) -> String {
        let hours: String = Driving.lessonText(lesson, calendar: Calendar.current)
        guard let clash = Driving.clash(lesson, facts: facts, calendar: Calendar.current) else { return "Noter la leçon, \(hours)" }
        return clash.activity == .work ? "\(hours), ton taf tombe dessus" : "\(hours), t'as cours"
    }

    private func remember(_ todo: Todo) {
        var data: TodosData = TodosData.load()
        data.items.append(todo)
        data.save()
        turnOn(Todos.moduleID)
        Task { await TodoReminder.changed(facts: facts) }
        undoCenter?.register(message: "Noté dans À faire") {
            var current: TodosData = TodosData.load()
            current.items.removeAll { $0.id == todo.id }
            current.save()
            noted = nil
            Task { await TodoReminder.changed(facts: facts) }
        }
    }

    @ViewBuilder
    private func saving(_ cents: Int, goal: ArgentGoal?) -> some View {
        if let goal = goal {
            let after: Int = goal.remainingCents - cents
            noting("banknote.fill", title: "\(amount(cents)) de côté", detail: after > 0 ? "Pour \(goal.name), il restera \(amount(after))" : "Pour \(goal.name), et c'est bon", done: "Dans le bocal") {
                NotedActions.save(cents, in: goal)
                turnOn("savings")
                undoCenter?.register(message: "\(amount(cents)) mis de côté") {
                    NotedActions.save(-cents, in: goal)
                    noted = nil
                }
            }
        } else {
            NavigationLink { ArgentSavingsView().onAppear { if !modules.isActive("savings") { modules.setEnabled("savings", true) } } } label: {
                face("banknote.fill", tone: .work, title: "\(amount(cents)) de côté", detail: "Choisis pour quoi", opens: true)
            }
            .buttonStyle(.pltTap)
        }
    }

    private func receive(_ cents: Int) {
        let back: () -> Void = NotedActions.paid(cents, facts: facts)
        turnOn("pay_date")
        undoCenter?.register(message: "Paie notée") {
            back()
            noted = nil
        }
    }

    private func keep(_ text: String) {
        guard let back = NotedActions.keep(text, facts: facts) else { return }
        turnOn("place_memos")
        undoCenter?.register(message: "Mémo collé") {
            back()
            noted = nil
        }
    }

    private var payer: String { return ArgentJob.from(facts: facts, now: Date(), calendar: Calendar.current).employerKey }

    private func close(on day: Int) {
        let store: JSONFileStore<ArgentPeriodData> = ArgentStore.file("pay_period")
        var data: ArgentPeriodData = store.load(defaultValue: ArgentPeriodData())
        data.closingDays[payer] = day
        store.save(data)
        ModuleStore.turnOn("pay_period")
    }

    private func call(_ name: String) {
        let before: String = firstName
        firstName = name
        undoCenter?.register(message: "Prénom noté") {
            firstName = before
            noted = nil
        }
    }

    private func goalCard(_ wish: GoalWish) -> some View {
        let now: Date = Date()
        let calendar: Calendar = Calendar.current
        let isSame: Bool = noted != current && ArgentSavingsData.load().goals.contains { FieldHints.isSame($0.name, wish.name) && $0.targetCents == wish.cents }
        let monthly: Int? = GoalWish.perMonth(wish.cents, by: wish.by, now: now, calendar: calendar)
        let detail: String = monthly.map { "\(amount($0)) par mois et t'y es" } ?? "Un nouvel objectif d'épargne"
        return noting(isSame ? "checkmark" : "target", title: "\(wish.name), \(amount(wish.cents))", detail: isSame ? "Déjà noté" : detail, done: "Objectif posé") {
            if isSame { return }
            let goal: ArgentGoal = wish.goal
            let store: JSONFileStore<ArgentSavingsData> = ArgentStore.file("savings")
            store.save(ArgentSavingsData(goals: ArgentSavingsData.load().goals + [goal]))
            turnOn("savings")
            undoCenter?.register(message: "Objectif posé") {
                store.save(ArgentSavingsData(goals: ArgentSavingsData.load().goals.filter { $0.id != goal.id }))
                noted = nil
            }
        }
    }

    @ViewBuilder
    private func personCard(_ person: PersonWish) -> some View {
        let isDone: Bool = noted == current
        switch person {
        case .contact(let name, let phone, let role):
            let known: [CTContact] = CTContactsView.store.load(defaultValue: [])
            let isSame: Bool = !isDone && known == PersonWish.adding(known, name: name, phone: phone, role: role, employerID: nil)
            noting(isSame ? "checkmark" : "person.crop.circle.badge.plus", title: name.isEmpty ? role : name, detail: isSame ? "Déjà noté" : (phone.isEmpty ? role : phone), done: "Dans tes contacts du taf") {
                if !isSame { keepContact(name: name, phone: phone, role: role) }
            }
        case .teammate(let name):
            let isSame: Bool = !isDone && EchStores.team.load(defaultValue: []).contains { FieldHints.isSame($0.name, name) }
            noting(isSame ? "checkmark" : "person.2.fill", title: name, detail: isSame ? "Déjà dans ton équipe" : "Ajouter à ton équipe", done: "Dans ton équipe") {
                if !isSame { welcome(name) }
            }
        case .applied(let name, let daysAgo):
            let isSame: Bool = !isDone && JobHuntData.load().applications.contains { FieldHints.isSame($0.name, name) && JobHunt.isWaiting($0) }
            noting(isSame ? "checkmark" : "paperplane.fill", title: "Candidature, \(name)", detail: isSame ? "Déjà notée" : "Relance dans une semaine", done: "Bonne chance") {
                if !isSame { follow(name, daysAgo: daysAgo) }
            }
        }
    }

    private func keepContact(name: String, phone: String, role: String) {
        let before: [CTContact] = CTContactsView.store.load(defaultValue: [])
        let after: [CTContact] = PersonWish.adding(before, name: name, phone: phone, role: role, employerID: facts.employers.count == 1 ? facts.employers.first?.id : nil)
        CTContactsView.store.save(after)
        turnOn("work_contacts")
        undoCenter?.register(message: "Contact noté") {
            // Seul ce contact revient comme avant : un autre ajouté depuis reste.
            let changed: [CTContact] = after.filter { !before.contains($0) }
            CTContactsView.store.save(CTContactsView.store.load(defaultValue: []).compactMap { (one: CTContact) -> CTContact? in
                changed.contains { $0.id == one.id } ? before.first { $0.id == one.id } : one
            })
            noted = nil
        }
    }

    private func welcome(_ name: String) {
        let member: EchMember = EchMember(name: name)
        EchStores.team.save(EchStores.team.load(defaultValue: []) + [member])
        turnOn("team_swaps")
        undoCenter?.register(message: "\(name) dans l'équipe") {
            EchStores.team.save(EchStores.team.load(defaultValue: []).filter { $0.id != member.id })
            noted = nil
        }
    }

    private func follow(_ name: String, daysAgo: Int) {
        let sent: Date = Calendar.current.date(byAdding: .day, value: -daysAgo, to: Date()) ?? Date()
        let one: JobHuntData.Application = JobHuntData.Application(name: name, sent: sent)
        var data: JobHuntData = JobHuntData.load()
        data.applications.append(one)
        data.save()
        turnOn("job_hunt")
        Task { await ModuleReminderSync.jobHunt() }
        undoCenter?.register(message: "Candidature notée") {
            var back: JobHuntData = JobHuntData.load()
            back.applications.removeAll { $0.id == one.id }
            back.save()
            noted = nil
            Task { await ModuleReminderSync.jobHunt() }
        }
    }

    private func payday(on day: Int) {
        let store: JSONFileStore<ArgentPayDateData> = ArgentStore.file("pay_date")
        let key: String = payer
        var data: ArgentPayDateData = store.load(defaultValue: ArgentPayDateData())
        let before: ArgentPayDayRule? = data.rules[key]
        var rule: ArgentPayDayRule = before ?? ArgentPayDayRule()
        rule.day = day
        // Le 5, c'est le mois d'avant qui est payé. Le 28, le mois en cours.
        rule.monthOffset = (1...15).contains(day) ? 1 : 0
        data.rules[key] = rule
        store.save(data)
        turnOn("pay_date")
        undoCenter?.register(message: "Jour de paie réglé") {
            var back: ArgentPayDateData = store.load(defaultValue: ArgentPayDateData())
            back.rules[key] = before
            store.save(back)
            noted = nil
        }
    }

    private func finish(on end: Date) {
        guard let uid = facts.contract(on: Date(), calendar: Calendar.current)?.id else { return }
        let store: ModelContext = context
        func apply(_ date: Date?) {
            let all: [Contract] = (try? store.fetch(FetchDescriptor<Contract>())) ?? []
            all.first { $0.uid == uid }?.endDate = date
            store.saveOrReport()
        }
        let before: Date? = facts.contract(on: Date(), calendar: Calendar.current)?.end
        apply(end)
        undoCenter?.register(message: "Contrat à jour") {
            apply(before)
            noted = nil
        }
    }

    private func endTrial(on end: Date) {
        guard let known = facts.contract(on: Date(), calendar: Calendar.current) else { return }
        let store: ModelContext = context
        func apply(_ date: Date?) {
            let all: [Contract] = (try? store.fetch(FetchDescriptor<Contract>())) ?? []
            all.first { $0.uid == known.id }?.trialEndDate = date
            store.saveOrReport()
        }
        apply(end)
        undoCenter?.register(message: "Contrat à jour") {
            apply(known.trialEnd)
            noted = nil
        }
    }

    @ViewBuilder
    private func contractHours(_ change: HoursChange) -> some View {
        let calendar: Calendar = Calendar.current
        if let contract = facts.contract(on: Date(), calendar: calendar) {
            let isSame: Bool = contract.weeklyHours == change.weeklyHours
            let since: String = change.isWhole(contract, calendar: calendar) ? "Depuis le début du contrat" : "À partir du \(DonneesText.dayTitle(change.from, calendar: calendar))"
            noting(isSame ? "checkmark" : "doc.badge.clock", title: "\(HoursChange.text(change.weeklyHours)) par semaine", detail: isSame ? "Déjà dans ton contrat" : since, done: "Contrat à jour") {
                if isSame { return }
                let all: [Contract] = (try? context.fetch(FetchDescriptor<Contract>())) ?? []
                guard let mine = all.first(where: { $0.uid == contract.id }) else { return }
                EmploiActions.change(mine, to: change, context: context, undo: undoCenter)
            }
        }
    }

    /// Le taux du contrat suivi : depuis son début s'il n'en avait pas, sinon à partir d'aujourd'hui.
    @ViewBuilder
    private func hourly(_ cents: Int) -> some View {
        let calendar: Calendar = Calendar.current
        let title: String = "\(settings.formatMoney(PayMath.units(fromCents: cents))) brut de l'heure"
        if let contract = facts.contract(on: Date(), calendar: calendar) {
            let known: Double? = facts.hourlyGross(on: Date(), contract: contract)
            let isSame: Bool = known.map { Int(($0 * 100).rounded()) == cents } ?? false
            noting(isSame ? "checkmark" : "eurosign.circle.fill", title: title, detail: isSame ? "Déjà ton taux" : (known == nil ? "Depuis le début de ton contrat" : "À partir d'aujourd'hui"), done: "Taux enregistré") {
                if isSame { return }
                let start: Date = known == nil ? contract.start : calendar.startOfDay(for: Date())
                _ = PaieTauxActions.save([PayRateEntry(effectiveDate: start, hourlyGross: Decimal(cents) / 100)], note: "", editing: nil, contractUID: contract.id, context: context, undo: undoCenter)
            }
        } else {
            Button { isPosing = true } label: { face("eurosign.circle.fill", tone: .work, title: title, detail: "Ajoute d'abord ton contrat", opens: true) }
                .buttonStyle(.pltTap)
                .sheet(isPresented: $isPosing) { PremierContratSheet(employer: nil, payslip: nil) }
        }
    }

    private func amount(_ cents: Int) -> String { return hidesAmounts ? ArgentMoney(settings: settings, hidden: true).text(cents) : settings.typedMoney(cents: cents) }

    private var balanceDone: String {
        return NotedActions.untilPayday(facts: facts).map { (plan: UntilPayday.Plan) -> String in UntilPayday.title(plan) { amount($0) } } ?? "Noté"
    }

    private func hold(_ cents: Int) {
        let back: () -> Void = NotedActions.balance(cents)
        turnOn(UntilPayday.moduleID)
        undoCenter?.register(message: "Solde noté") {
            back()
            noted = nil
        }
    }

    private func note(_ own: SubscriptionWish) {
        let back: () -> Void = NotedActions.run(own)
        turnOn(Subscriptions.moduleID)
        Task { await ModuleReminderSync.subscriptions() }
        undoCenter?.register(message: Subscriptions.title(own) { amount($0) }) {
            back()
            noted = nil
            Task { await ModuleReminderSync.subscriptions() }
        }
    }

    private func note(_ debt: DebtWish) {
        let back: () -> Void = NotedActions.run(debt)
        turnOn(Debts.moduleID)
        undoCenter?.register(message: Debts.title(debt) { amount($0) }) {
            back()
            noted = nil
        }
    }

    private func gradeDone(_ grades: [Grade]) -> String {
        guard grades.count == 1, let grade = grades.first else { return "Dans tes moyennes" }
        let own: [Grade] = Grades.current(GradesData.load()).filter { $0.subject == grade.subject }
        return Grades.average(own).map { "\(Grades.text($0)) de moyenne en \(grade.subject)" } ?? "Dans tes moyennes"
    }

    private func mark(_ grades: [Grade]) {
        NotedActions.add(grades)
        turnOn(Grades.moduleID)
        undoCenter?.register(message: grades.count == 1 ? "Note ajoutée" : "Notes ajoutées") {
            var current: GradesData = GradesData.load()
            current.items.removeAll { (item: Grade) in grades.contains { $0.id == item.id } }
            current.save()
            noted = nil
        }
    }

    private func run(_ change: NotedChange) {
        Task { @MainActor in
            let back: () -> Void = await NotedActions.run(change, facts: facts, context: context)
            undoCenter?.register(message: change.doneText) {
                back()
                noted = nil
            }
        }
    }

    private func drive(_ lesson: DrivingLesson) {
        var data: DrivingData = DrivingData.load()
        data.lessons.append(lesson)
        data.save()
        turnOn(Driving.moduleID)
        Task { await ModuleReminderSync.driving(facts: facts) }
        undoCenter?.register(message: "Leçon notée") {
            var current: DrivingData = DrivingData.load()
            current.lessons.removeAll { $0.id == lesson.id }
            current.save()
            noted = nil
            Task { await ModuleReminderSync.driving(facts: facts) }
        }
    }

    private func bigDayDetail(_ date: Date) -> String {
        let left: Int = BigDays.daysLeft(BigDay(name: "", date: date), now: Date(), calendar: Calendar.current)
        return left == 0 ? "C'est aujourd'hui" : (left == 1 ? "Compter le jour qui reste" : "Compter les \(left) jours")
    }

    private func note(_ subject: String, text: String, due typed: Date?) {
        let item: Homework = Homework(subject: subject, text: text, due: due(subject, typed, now: Date()), minutes: Homeworks.guessedMinutes(text))
        var data: HomeworkData = HomeworkData.load()
        data.items.append(item)
        data.save()
        turnOn("homework")
        Task { await ModuleReminderSync.homework(facts: facts) }
        undoCenter?.register(message: "Devoir noté") {
            var current: HomeworkData = HomeworkData.load()
            current.items.removeAll { $0.id == item.id }
            current.save()
            noted = nil
            Task { await ModuleReminderSync.homework(facts: facts) }
        }
    }

    private func note(_ name: String, date: Date) {
        let day: BigDay = BigDay(name: name, date: date)
        var data: BigDaysData = BigDaysData.load()
        data.days.append(day)
        data.save()
        turnOn("big_day")
        Task { await ModuleReminderSync.bigDay(facts: facts) }
        undoCenter?.register(message: "Jour J noté") {
            var current: BigDaysData = BigDaysData.load()
            current.days.removeAll { $0.id == day.id }
            current.save()
            noted = nil
            Task { await ModuleReminderSync.bigDay(facts: facts) }
        }
    }

    /// Dans la matière de la dernière fiche : on en ajoute rarement une seule.
    private func card(_ front: String, back: String) {
        let calendar: Calendar = Calendar.current
        var data: FlashcardData = FlashcardData.load()
        let fresh: [Flashcard] = Flashcards.added([Flashcards.Pair(front: front, back: back)], subject: data.cards.last?.subject ?? "", to: data.cards, now: Date(), calendar: calendar)
        data.cards += fresh
        data.save()
        turnOn("flashcards")
        let ids: Set<String> = Set(fresh.map { $0.id })
        undoCenter?.register(message: "Fiche ajoutée") {
            var current: FlashcardData = FlashcardData.load()
            current.cards.removeAll { ids.contains($0.id) }
            current.save()
            noted = nil
        }
    }

    private func shop(_ items: [GroceryItem]) {
        let before: GroceryData = GroceryData.load()
        var data: GroceryData = before
        data.items = Groceries.added(items, to: before.items)
        data.save()
        turnOn("shopping_list")
        undoCenter?.register(message: "Dans ta liste") {
            before.save()
            noted = nil
        }
    }

    private func tipDetail(_ day: Date?) -> String {
        let now: Date = Date()
        guard let session = Tips.session(for: Tips.spot(day, now: now, calendar: Calendar.current), facts: facts, now: now, calendar: Calendar.current) else {
            return "À noter \(DonneesText.nearDay(day ?? now, calendar: Calendar.current))"
        }
        return "À noter pour \(DonneesText.dayTitle(session.start, calendar: Calendar.current))"
    }

    private func tip(_ cents: Int, day: Date?) {
        let now: Date = Date()
        let spot: Date = Tips.spot(day, now: now, calendar: Calendar.current)
        let session: SessionFact? = Tips.session(for: spot, facts: facts, now: now, calendar: Calendar.current)
        let tip: Tip = Tip(date: session?.end ?? spot, cents: cents, sessionID: session?.id)
        var data: TipsData = TipsData.load()
        data.tips.append(tip)
        data.save()
        turnOn("tips")
        undoCenter?.register(message: "Pourboires notés") {
            var current: TipsData = TipsData.load()
            current.tips.removeAll { $0.id == tip.id }
            current.save()
            noted = nil
        }
    }

    private func turnOn(_ id: String) {
        if modules.isActive(id) { return }
        modules.setEnabled(id, true)
        ModulePermissions.ask(for: id)
    }

    /// « 120 €, 11 h 30 de taf », ou le prix seul tant que ton taux manque.
    private func priceTitle(_ cents: Int) -> String {
        let now: Date = Date()
        let job: ArgentJob = ArgentJob.from(facts: facts, now: now, calendar: Calendar.current)
        let hourly: Int = PriceInHours.netHourlyCents(job: job, config: ArgentConfig.load(facts: facts, job: job), now: now, calendar: Calendar.current)
        let price: String = settings.typedMoney(cents: cents)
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
