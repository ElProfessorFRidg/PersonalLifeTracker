import SwiftUI
import SwiftData
import UIKit

/// La réponse avec les réglages de l'app : cours du jour, net, jour de paie. Aussi utilisée par la recherche des Outils.
enum AskSource {
    @MainActor
    static func answer(_ text: String, facts: AppFacts, settings: AppSettings) -> AskAnswer {
        let isHidden: Bool = UserDefaults.standard.bool(forKey: PayPreferences.Key.hideAmounts)
        let amounts: ArgentMoney = ArgentMoney(settings: settings, hidden: isHidden)
        let now: Date = Date()
        let calendar: Calendar = Calendar.current
        let job: ArgentJob = ArgentJob.from(facts: facts, now: now, calendar: calendar)
        let payday: Date? = ArgentPayDateData.load().rules[job.employerKey].map { ArgentPayDay.next(after: now, rule: $0, calendar: calendar).date }
        let driving: DrivingData = ModuleStore.isActive(Driving.moduleID, in: UserDefaults.standard) ? DrivingData.load() : DrivingData()
        var bigDays: [BigDay] = ModuleStore.isActive("big_day", in: UserDefaults.standard) ? BigDaysData.load().days : []
        bigDays += Driving.asBigDays(driving, now: now, calendar: calendar)
        var known: AppFacts = facts.withClassDays(from: now, days: 15, calendar: calendar)
        // « Je suis libre samedi ? » : l'agenda de l'iPhone aussi. Ailleurs, ses événements passeraient pour tes rendez-vous.
        if DonneesText.hasStem(DonneesText.words(text), ["libre", "dispo"]) { known.shifts = (known.shifts + AppFacts.agenda()).sorted { $0.start < $1.start } }
        let read: AskAnswer = AskRules.answer(text, facts: known, now: now, calendar: calendar,
                               netRatio: PayPreferences.netRatio(defaults: UserDefaults.standard) * 100, payday: payday,
                               classes: ClassDayReader.classes(facts: facts, from: now, days: 15, calendar: calendar),
                               team: ModuleStore.isActive("team_swaps", in: UserDefaults.standard) ? EchStores.team.load(defaultValue: []) : nil,
                               wake: WakeAlarmService.store.load(defaultValue: WakeAlarmSettings()), travel: { WakeAlarmService.minutes(to: $0, facts: facts) },
                               marginMinutes: TravelSettingsStore.shared.settings.marginMinutes,
                               grades: BacRules.filled(BacGrades.load(), from: ExamModeStore().period()), exam: ExamModeStore().period(),
                               leave: LeaveIdeasReader.ask(facts: facts, now: now, calendar: calendar),
                               bigDays: bigDays,
                               homework: ModuleStore.isActive("homework", in: UserDefaults.standard) ? Homeworks.open(HomeworkData.load()) : nil, driving: driving, todos: TodosData.load(), marks: GradesData.load(), debts: DebtsData.load(), cards: WalletCardsData.load(), codes: TillCodesData.load(), resolutions: ResolutionsData.load(), letters: ClassDayReader.letters(calendar: calendar), school: DonneesText.hasStem(DonneesText.words(text), ["vacance", "rentree"]) ? SchoolCalendarRules.asked(DonneesText.words(text), from: now, in: SchoolCalendarStore().allBreaks(), zone: SchoolCalendarStore().zone, calendar: calendar) : nil, subscriptions: SubscriptionsData.load(), budget: NotedActions.untilPayday(facts: facts, now: now, calendar: calendar), purse: Purse(travel: ArgentTravelData.load(), goals: ArgentSavingsData.load().goals, expenses: ArgentExpensesData.load().expenses, tips: TipsData.load().tips), birth: CTPrefs.birthDate(),
                               goals: ArgentSavingsData.load().goals, contacts: CTContactsView.store.load(defaultValue: []), blocks: HorStores.activeBlocks(ModuleStore.isActive("blocked_periods", in: UserDefaults.standard)),
                               kept: kept(facts: facts, now: now, calendar: calendar),
                               pay: { (facts: AppFacts, interval: DateInterval, withPlanning: Bool) -> ArgentEstimate? in
                                   let job: ArgentJob = ArgentJob.from(facts: facts, now: now, calendar: calendar)
                                   if !job.hasRate { return nil }
                                   return ArgentMonthlyPay.estimate(job: withPlanning ? job.adding(job.plannedSessions(after: now)) : job,
                                                                    config: ArgentConfig.load(facts: facts, job: job), base: facts.base,
                                                                    interval: PayMonth.paid(interval, employerKey: job.employerKey, closings: PayMonth.closings(isActive: ModuleStore.isActive("pay_period", in: UserDefaults.standard)), calendar: calendar),
                                                                    now: now, calendar: calendar)
                               },
                               money: { amounts.text(Int(($0 * 100).rounded())) })
        let answer: AskAnswer = AskUsual.completed(read, question: text, facts: known, now: now, calendar: calendar)
        let memos: [BLMemo] = answer.understood && answer.moduleID != "place_memos" ? [] : BLMemosView.store.load(defaultValue: [])
        return AskTopics.orClosest(AskMemos.better(than: answer, question: text, memos: memos, now: now, calendar: calendar), question: text)
    }
}

extension AskSource {
    /// Les données des autres fonctions, seulement celles des fonctions allumées.
    @MainActor
    static func kept(facts: AppFacts, now: Date, calendar: Calendar) -> AskKeptData {
        func isOn(_ id: String) -> Bool { return ModuleStore.isActive(id, in: UserDefaults.standard) }
        return AskKeptData(swaps: isOn("shift_swaps") ? EchStores.swaps.load(defaultValue: []) : nil,
                           extra: isOn("extra_time") ? CTExtraTimeView.store.load(defaultValue: []) : [],
                           delays: isOn("delay_log") ? QuoStores.delays.load(defaultValue: []) : [],
                           tax: {
                               let year: Int = calendar.component(.year, from: now)
                               let data: ArgentTaxData = ArgentTaxData.load()
                               let threshold: Int = data.thresholdCents[String(year)] ?? ArgentTaxThreshold.known(year: year)?.cents ?? 0
                               let total: ArgentEstimate = ArgentTaxThreshold.everyJob(year: year, facts: facts, closings: PayMonth.closings(isActive: isOn("pay_period")),
                                                                                       payDates: ArgentPayDateData.known(isActive: isOn("pay_date")), now: now, calendar: calendar) {
                                   ArgentConfig.load(facts: facts, job: $0)
                               }
                               return (total.netCents + (data.otherCents[String(year)] ?? 0), threshold)
                           },
                           usualNet: isOn("month_forecast") ? { (facts: AppFacts, interval: DateInterval) -> Int in
                               let job: ArgentJob = ArgentJob.from(facts: facts, now: now, calendar: calendar)
                               let config: ArgentConfig = ArgentConfig.load(facts: facts, job: job)
                               let paid: DateInterval = PayMonth.paid(interval, employerKey: job.employerKey, closings: PayMonth.closings(isActive: isOn("pay_period")), calendar: calendar)
                               // Salaire mensuel : tes jours habituels sont déjà dans la base.
                               if !job.hasRate || ArgentMonthlyPay.statement(job: job, config: config, base: facts.base, interval: paid, now: now, calendar: calendar) != nil { return 0 }
                               return ArgentUsualWeek.netToCome(job: job, config: config, base: facts.base, interval: paid, now: now, calendar: calendar)
                           } : nil,
                           received: { (interval: DateInterval) -> Int? in
                               SlipFeeds.total(ArgentPayDateData.load().received, employerKeys: ArgentJob.every(facts: facts, during: interval, now: now, calendar: calendar).map { $0.employerKey },
                                               month: interval.start, calendar: calendar)
                           })
    }
}

/// L'écran qui va avec une réponse : une fonction, une page de l'app ou le message au taf déjà écrit.
struct AskFollowUp: View {
    let question: String
    let answer: AskAnswer
    @Environment(ModuleStore.self) private var modules

    private var module: ModuleDefinition? {
        if let known = answer.moduleID { return ModuleRegistry.definition(for: known) }
        if !answer.understood { return nil }
        let id: String? = AskLinks.module(question, active: Set(ModuleRegistry.all.map { $0.id }.filter { modules.isActive($0) }))
        return ModuleRegistry.all.first { $0.id == id }
    }

    var body: some View {
        if let page = answer.page {
            PLTListGroup {
                NavigationLink { AppPageScreen(page: page) } label: { row(page.symbol, page.title) }.buttonStyle(.pltRow)
            }
        } else if let module = module {
            PLTListGroup {
                if let phone = answer.phone, let url = URL(string: "tel:\(phone)") {
                    Link(destination: url) { PLTRow(symbol: "phone.fill", title: "Appeler") }.buttonStyle(.pltRow)
                }
                NavigationLink { screen(module) } label: {
                    row(ModuleIcons.symbol(for: module.id), answer.message == nil ? ModuleIcons.shortTitle(for: module) : "Le message")
                }
                .buttonStyle(.pltRow)
            }
        }
    }

    private func row(_ symbol: String, _ title: String) -> some View {
        return PLTRow(symbol: symbol, title: title, showsChevron: true, showsSeparator: false)
    }

    /// Malade, en retard, accident : le message s'ouvre déjà écrit.
    @ViewBuilder
    private func screen(_ module: ModuleDefinition) -> some View {
        if let message = answer.message { WorkMessageView(kind: message, said: question) } else { ModuleScreenHost(moduleID: module.id) }
    }
}

/// Écran `ask_assistant` : une question, une réponse calculée sur tes données. Une correction ou un ajout se fait aussi d'ici.
struct AskView: View {
    private struct Exchange: Identifiable {
        let id: UUID = UUID()
        let question: String
        let reading: AskReading
        /// Seulement pour une question.
        let answer: AskAnswer?
    }

    /// Posée dès l'ouverture.
    private let asked: String?

    @Environment(AppSettings.self) private var settings
    @Environment(\.palette) private var palette
    @State private var question: String = ""
    @FocusState private var isTyping: Bool
    @State private var exchanges: [Exchange] = []
    @State private var history: AskHistory = AskHistory()

    private static let store: JSONFileStore<AskHistory> = JSONFileStore<AskHistory>(fileName: "module_ask_history.json")

    init(asked: String? = nil) {
        self.asked = asked
    }

    var body: some View {
        FactsReader { facts in
            content(facts)
                .onAppear {
                    history = AskView.store.load(defaultValue: AskHistory())
                    if let asked = asked, exchanges.isEmpty { ask(asked, facts: facts) }
                }
        }
    }

    private func content(_ facts: AppFacts) -> some View {
        PLTHeroScreen(title: "Demande-moi") {
            if let last = exchanges.first {
                reply(last, facts: facts).id(last.id)
            } else {
                AskBubble(isPuzzled: false)
                ToolHeadline("Quelle question ?")
            }
        } content: {
            if let last = exchanges.first, let answer = last.answer {
                AskFollowUp(question: last.question, answer: answer)
                    .id(last.id)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            suggestions(facts)
            ForEach(exchanges.dropFirst().filter { $0.answer != nil }) { (item: Exchange) in
                if let answer = item.answer { card(item, answer: answer) }
            }
        } bar: {
            PLTTextField("Combien j'ai bossé en octobre ?", text: $question)
                .textFieldStyle(.plt)
                .submitLabel(.send)
                .focused($isTyping)
                .onSubmit { ask(question, facts: facts) }
            Button("Demander") { ask(question, facts: facts) }
                .buttonStyle(.pltPrimary)
                .disabled(question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    /// La dernière réponse, en grand. Une question pas comprise reste en taille normale.
    @ViewBuilder
    private func reply(_ item: Exchange, facts: AppFacts) -> some View {
        PLTHeroCaption(item.question)
        switch item.reading {
        case .correction(let result):
            VoiceChangeCard(result: result)
        case .wish(let wish):
            QuickWishCard(wish: wish, query: item.question, facts: facts)
        case .question:
            if let answer = item.answer {
                if answer.understood {
                    if let feast = answer.feast { FeastObject(kind: feast) }
                    if let scene = answer.scene { LifeObject(scene: scene) }
                    ToolHeadline(answer.text)
                    if !answer.bars.isEmpty { AskBarsView(bars: answer.bars) }
                } else {
                    AskBubble(isPuzzled: true)
                    Text(answer.text).font(.body)
                }
                if let basis = answer.basis { PLTHeroCaption(basis) }
                if let example = answer.phrase {
                    Button("L'écrire", systemImage: "pencil") {
                        question = example
                        isTyping = true
                    }
                    .buttonStyle(.pltSecondary)
                }
                if let source = answer.source { CTSourceLink(source: source) }
            }
        }
    }

    private func card(_ item: Exchange, answer: AskAnswer) -> some View {
        PLTCard {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                Text(item.question)
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
                Text(answer.text)
                    .font(answer.understood ? .title3.weight(.semibold) : .body)
                    .foregroundStyle(palette.textPrimary)
                if let basis = answer.basis {
                    Text(basis)
                        .font(.footnote)
                        .foregroundStyle(palette.textSecondary)
                }
            }
            .accessibilityElement(children: .combine)
            if let source = answer.source { CTSourceLink(source: source) }
        }
    }

    private func suggestions(_ facts: AppFacts) -> some View {
        // Pas comprise : ce qui y ressemble, avant tout le reste.
        let isLost: Bool = exchanges.first?.answer.map { !$0.understood } ?? false
        let follow: String? = isLost ? nil : exchanges.first.flatMap { AskChain.next($0.question) }
        let chained: [String] = follow.map { [$0] } ?? []
        let near: [String] = exchanges.first.map { isLost ? AskMoment.closest(to: $0.question) : AskMoment.next(after: $0.question) } ?? []
        let ready: [String] = AskMoment.suggestions(isWorking: HoursWaiting.asClocked(facts, now: Date(), calendar: Calendar.current).running?.activity == .work, now: Date(), calendar: Calendar.current)
        // Tes habituelles d'abord : elles se reposent d'un toucher.
        let mine: [String] = isLost ? [] : history.usual(now: Date())
        let known: Set<String> = Set(mine.map { AskHistory.key($0) })
        let others: [String] = (near + ready.filter { !near.contains($0) }).filter { !known.contains(AskHistory.key($0)) }
        let items: [String] = Array((chained + mine + others).prefix(7))
        let asked: Set<String> = Set(exchanges.map { $0.question })
        return DOSuggestions(items: items.filter { !asked.contains($0) }) { ask($0, facts: facts) }
    }

    private func ask(_ text: String, facts: AppFacts) {
        let typed: String = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if typed.isEmpty { return }
        // « Et dimanche ? » reprend la question d'avant.
        let clean: String = AskChain.whole(typed, after: exchanges.first?.question)
        let reading: AskReading = AskReading.read(clean, facts: facts, categories: ArgentExpensesData.load().categories,
                                                  subjects: SchoolTimetableStore.shared.timetable.courses.map { $0.subject }.filter { !$0.isEmpty } + NotedActions.gradeSubjects(), noted: NotedActions.things(for: clean), now: Date(), calendar: Calendar.current)
        let answer: AskAnswer? = reading == .question ? AskSource.answer(clean, facts: facts, settings: settings) : nil
        withAnimation(.snappy) { exchanges.insert(Exchange(question: clean, reading: reading, answer: answer), at: 0) }
        question = ""
        if let answer = answer, answer.understood {
            history = history.adding(clean, now: Date())
            AskView.store.save(history)
        }
        if let answer = answer { UIAccessibility.post(notification: .announcement, argument: answer.text) }
    }
}

/// Écran `voice_corrections` : dicter une correction au clavier, la relire, l'accepter.
struct VoiceCorrectionsView: View {
    @Environment(\.modelContext) private var context
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @State private var phrase: String = ""
    @State private var result: VoiceResult? = nil
    @State private var message: String? = nil
    @State private var failed: Bool = false
    @FocusState private var isFocused: Bool

    var body: some View {
        FactsReader { facts in
            content(facts)
        }
        .onAppear { isFocused = true }
    }

    private func content(_ facts: AppFacts) -> some View {
        PLTHeroScreen(title: "Corriger à la voix") {
            heroContent
        } content: {
            if let message = message {
                if failed { PLTBanner(kind: .error, title: message) } else { ToolNote(message) }
            }
            choices
            if !isWaitingForChoice { examples(facts) }
        } bar: {
            actions(facts)
        }
    }

    /// Une proposition attend un oui ou un non : elle remplace la saisie en haut et le bouton en bas.
    private var isWaitingForChoice: Bool {
        switch result {
        case .some(.change), .some(.choose): return true
        case .some(.failure), .none: return false
        }
    }

    @ViewBuilder
    private var heroContent: some View {
        switch result {
        case .some(.change(let change)):
            ToolHeadline(change.summary)
        case .some(.choose(let title, _)):
            ToolHeadline(title)
        case .some(.failure), .none:
            PLTTextField("J'ai fini à 21 h 30 hier", text: $phrase, axis: .vertical)
                .lineLimit(1...4)
                .textFieldStyle(.plt)
                .focused($isFocused)
        }
    }

    @ViewBuilder
    private var choices: some View {
        switch result {
        case .some(.failure(let text)):
            PLTBanner(kind: .warning, title: "Pas encore", message: text)
        case .some(.choose(_, let changes)):
            ForEach(changes) { (change: VoiceChange) in
                Button(change.summary) { apply(change) }
                    .buttonStyle(.pltSecondary)
            }
        case .some(.change), .none:
            EmptyView()
        }
    }

    @ViewBuilder
    private func actions(_ facts: AppFacts) -> some View {
        switch result {
        case .some(.change(let change)):
            Button("Oui, c'est ça") { apply(change) }
                .buttonStyle(.pltPrimary)
            Button("Non") { result = nil }
                .buttonStyle(.pltSecondary)
        case .some(.choose):
            Button("Aucun des deux") { result = nil }
                .buttonStyle(.pltSecondary)
        case .some(.failure), .none:
            Button("Vérifier") { read(facts) }
                .buttonStyle(.pltPrimary)
                .disabled(phrase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private func examples(_ facts: AppFacts) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            PLTSectionHeader(title: "Exemples")
            DOSuggestions(items: VoiceRules.examples) { (text: String) in
                phrase = text
                read(facts)
            }
        }
    }

    private func read(_ facts: AppFacts) {
        message = nil
        isFocused = false
        result = VoiceRules.parse(SpokenNumbers.digits(phrase), facts: facts, now: Date(), calendar: Calendar.current)
    }

    private func apply(_ change: VoiceChange) {
        result = nil
        let outcome: VoiceApply.Outcome = VoiceApply.run(change, context: context, undo: undoCenter)
        failed = outcome.failed
        message = outcome.text
        if !outcome.failed { phrase = "" }
    }
}
