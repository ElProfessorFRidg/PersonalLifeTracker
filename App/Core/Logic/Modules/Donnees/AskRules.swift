import Foundation

struct AskAnswer: Equatable {
    var text: String
    /// Sur quoi le calcul s'appuie.
    var basis: String?
    let understood: Bool
    /// L'écran qui va avec. Nil : celui que la question laisse deviner. Vide : aucun.
    var moduleID: String? = nil
    /// Le message au taf déjà choisi.
    var message: WorkMessageKind? = nil
    /// Un écran qui n'est pas une fonction : Réglages, Emploi, import.
    var page: AppPage? = nil
    /// Les mêmes chiffres en dessin. Vide : la phrase suffit.
    var bars: [AskBar] = []
    /// La page officielle d'une règle de droit.
    var source: ContratSource? = nil
    /// La fête dont on parle, dessinée à côté de la réponse.
    var feast: FeastKind? = nil
    /// Ce qui arrive, dessiné au-dessus de la réponse.
    var scene: LifeScene? = nil
    /// Un numéro à appeler, chiffres seuls.
    var phone: String? = nil
    /// Une phrase à écrire telle quelle : d'un toucher, elle remplit le champ.
    var example: String? = nil

    /// L'exemple, ou celui que la réponse cite déjà : « Dis « pourboire 12 » ».
    var phrase: String? {
        if let example = example { return example }
        for line in [text, basis ?? ""] {
            guard let said = DonneesText.matches("(?:[Dd]is|[ÉEée]cris)(?:-moi)? « ([^»]+) »", in: line).first, said.count > 1 else { continue }
            return said[1].trimmingCharacters(in: CharacterSet(charactersIn: " \u{00A0}…"))
        }
        return nil
    }
}

struct AskPeriod: Equatable {
    let interval: DateInterval
    /// "en octobre 2026", "cette semaine"...
    let label: String
}

/// Questions en français sur les données, par règles. Aucun modèle, aucun calcul inventé (section 137, repli sans modèle).
enum AskRules {
    static let suggestions: [String] = [
        "Combien j'ai bossé cette semaine ?",
        "J'ai quoi la semaine prochaine ?",
        "Combien je vais gagner ce mois-ci ?",
        "J'ai quoi demain ?",
        "Je finis à quelle heure ?",
        "Je me lève à quelle heure demain ?", "Je me couche à quelle heure ?",
        "C'est quand la paie ?",
        "Je suis libre samedi ?",
        "Je pose mes congés quand ?",
        "Je suis malade, je fais quoi ?",
        "J'ai droit au chômage ?",
        "J'ai droit à une pause ?"
    ]

    static let unknown: AskAnswer = AskAnswer(
        text: "J'ai pas compris. Je sais répondre sur tes heures, ton argent, tes prochains créneaux, tes congés notés et ton contrat.",
        basis: nil, understood: false)

    /// `netRatio` : part du brut gardée en net, en pour cent. `payday` : prochain jour de paie réglé dans l'app.
    /// `classes` : cours des prochains jours, matière et salle. `pay` : la paie d'une période, avec ou sans le planning à venir.
    static func answer(_ typed: String, facts: AppFacts, now: Date, calendar: Calendar, netRatio: Double? = nil, payday: Date? = nil,
                       classes: [ClassSlot] = [], team: [EchMember]? = nil, wake: WakeAlarmSettings = WakeAlarmSettings(),
                       travel: @escaping (ShiftFact) -> Int = { _ in 0 }, marginMinutes: Int = 0, grades: BacGrades? = nil, exam: ExamPeriod? = nil,
                       leave: AskLeave? = nil, bigDays: [BigDay] = [], homework: [Homework]? = nil, driving: DrivingData = DrivingData(), todos: TodosData = TodosData(), marks: GradesData = GradesData(), debts: DebtsData = DebtsData(), cards: WalletCardsData = WalletCardsData(), codes: TillCodesData = TillCodesData(), resolutions: ResolutionsData = ResolutionsData(), letters: WeekLetters = WeekLetters(), school: SchoolBreak? = nil, subscriptions: SubscriptionsData = SubscriptionsData(), budget: UntilPayday.Plan? = nil, purse: Purse = Purse(), birth: Date? = nil, goals: [ArgentGoal] = [], contacts: [CTContact] = [], blocks: [HorBlock] = [], kept: AskKeptData = AskKeptData(),
                       pay: ((AppFacts, DateInterval, Bool) -> ArgentEstimate?)? = nil, money: @escaping (Double) -> String) -> AskAnswer {
        let question: String = DuringShift.said(QuickTyping.fixed(typed), facts: facts, now: now, calendar: calendar)
        // « Il me reste combien de CP ? »
        let asked: [String] = DonneesText.words(question).map { $0 == "cp" ? "conges" : $0 }
        if asked.isEmpty { return unknown }
        let words: [String] = AskStudent.said(AskReading.turned(AskShort.full(asked, now: now, calendar: calendar).map { DonneesText.words($0) } ?? asked), facts: facts, classes: classes)
        let folded: String = words.joined(separator: " ")
        if let help = AskRights.grave(folded) { return help }
        if let how = AskHow.answer(words, folded: folded) { return how }
        var facts: AppFacts = facts
        let given: AppFacts = facts
        facts.shifts = (facts.shifts + Driving.shifts(driving)).sorted { $0.start < $1.start }
        let whole: AppFacts = facts
        let jobs: [AskJob] = AskJobs.split(given, now: now, calendar: calendar)
        if jobs.count > 1 {
            func again(_ text: String, _ one: AskJob) -> AskAnswer {
                return answer(text, facts: one.facts, now: now, calendar: calendar, netRatio: netRatio, payday: payday, classes: classes, team: team, wake: wake, travel: travel,
                              marginMinutes: marginMinutes, grades: grades, exam: exam, leave: leave, bigDays: bigDays, homework: homework, driving: driving, todos: todos, marks: marks,
                              debts: debts, cards: cards, codes: codes, resolutions: resolutions, letters: letters, school: school, subscriptions: subscriptions, budget: budget,
                              purse: purse, birth: birth, goals: goals, contacts: contacts, blocks: blocks, kept: kept, pay: pay, money: money)
            }
            if let one = AskJobs.named(words, in: jobs) {
                // « Je veux arrêter la supérette ».
                let leaves: Bool = ["je veux arreter", "je veux quitter", "je veux lacher", "j arrete", "je quitte", "je lache"].contains { folded.hasPrefix($0 + " ") } && words.count <= 7
                var found: AskAnswer = again(leaves ? "je démissionne" : typed, one)
                if found.understood { found.basis = found.basis.map { "\(one.name). \($0)" } ?? "\(one.name)." }
                return found
            }
            if let each = AskJobs.perJob(words, folded: folded), let all = AskJobs.joined(jobs.map { ($0.name, again(each, $0)) }) { return all }
        }
        facts = facts.withoutLeaveShifts(calendar: calendar)
        // « Je suis au taf », et la session tourne déjà.
        if let running = facts.running, ["je suis au taf", "je suis au boulot", "je suis au travail", "je suis arrive au taf", "je suis arrive", "je commence"].contains(folded) {
            return AskAnswer(text: "C'est noté depuis \(Formatting.clock(running.start, calendar: calendar)).", basis: nil, understood: true)
        }
        // `seen` : tout ce qui est vu, pour dire quand et où. `facts` : ce qui compte, comme Statistiques et Paie.
        let seen: AppFacts = facts
        facts.sessions = facts.sessions.filter { $0.isConfirmed || $0.isRunning }
        let ask: AskContext = AskContext(words: words, folded: folded, facts: facts, whole: whole, now: now, calendar: calendar)
        if let salaried = AskSalaried(words: words, folded: folded, facts: seen, now: now, calendar: calendar, birth: birth).answer() { return salaried }
        if let nights = AskNights(words: words, folded: folded, facts: facts, now: now, calendar: calendar).answer() { return nights }
        if let said = AskSaid(words: words, folded: folded, facts: seen, blocks: blocks, hasMarks: !Grades.current(marks).isEmpty, now: now, calendar: calendar).answer() { return said }
        if let known = withoutActuallyEscaping(money, do: { (money: @escaping (Double) -> String) -> AskAnswer? in
            AskKept(words: words, folded: folded, facts: seen, blocks: blocks, kept: kept, now: now, calendar: calendar, money: money).answer()
        }) { return known }

        if let evening = AskEvening(words: words, folded: folded, facts: seen, now: now, calendar: calendar).answer() { return evening }
        if let current = withoutActuallyEscaping(money, do: { (money: @escaping (Double) -> String) -> AskAnswer? in
            AskNow(words: words, folded: folded, facts: seen, now: now, calendar: calendar, money: money).answer()
        }) { return current }
        if let mission = AskMission(words: words, folded: folded, facts: facts, now: now, calendar: calendar, birth: birth).answer() { return mission }
        if let status = AskApprentice(words: words, folded: folded, facts: facts, classes: classes, birth: birth, now: now, calendar: calendar).answer() { return status }
        if let trouble = AskTrouble(words: words, folded: folded, facts: facts, now: now, calendar: calendar, money: money).answer() { return trouble }
        if let season = AskSeason(words: words, folded: folded, facts: facts, now: now, calendar: calendar, money: money).answer() { return season }
        // « C'est quoi mon solde de congés ? »
        if words.contains("solde"), DonneesText.hasStem(words, ["conge"]), !folded.contains("sans solde"), !folded.contains("tout compte") {
            return leave?.answer(words, calendar: calendar) ?? AskAnswer(text: "Ton solde est dans Congés.", basis: nil, understood: true, moduleID: "leave")
        }
        if let own = withoutActuallyEscaping(money, do: { (money: @escaping (Double) -> String) -> AskAnswer? in
            AskOwn(words: words, folded: folded, question: question, goals: goals, contacts: contacts, now: now, calendar: calendar, money: { money(Double($0) / 100) }).answer()
        }) { return own }
        if let outside = AskOutside(words: words, folded: folded, facts: facts, now: now, calendar: calendar, birth: birth).answer() { return outside }
        if let straight = AskStraight(words: words, folded: folded, facts: facts, classes: classes, now: now, calendar: calendar).answer() { return straight }
        if let plain = withoutActuallyEscaping(money, do: { (money: @escaping (Double) -> String) -> AskAnswer? in
            AskPlain(words: words, folded: folded, facts: seen, now: now, calendar: calendar, money: money).answer()
        }) { return plain }
        if let maybe = withoutActuallyEscaping(money, do: { (money: @escaping (Double) -> String) -> AskAnswer? in
            AskIf(words: words, folded: folded, question: question, facts: facts, school: school, now: now, calendar: calendar, netRatio: netRatio, money: money).answer()
        }) { return maybe }
        if let service = AskService(words: words, folded: folded, facts: facts, now: now, calendar: calendar).answer() { return service }
        if let night = AskNight(words: words, folded: folded, facts: seen, now: now, calendar: calendar).answer(money: money) { return night }
        if let sum = AskSums(words: words, folded: folded, question: question, facts: facts, now: now, calendar: calendar, netRatio: netRatio, money: money).answer() { return sum }
        let isLeftover: Bool = DonneesText.hasStem(words, ["rest"]) && DonneesText.hasStem(words, ["loyer", "apres"])
        // « J'ai reçu ma paie, il manque 50 € » : à réclamer, pas à gagner.
        let isUnderpaid: Bool = folded.contains("il manque") && DonneesText.hasStem(words, ["paie", "paye", "fiche", "salaire", "bulletin"])
        if !isLeftover, !isUnderpaid, !words.contains("caisse"), let price = AskPrice.cents(in: question) ?? AskPrice.bare(folded), DonneesText.hasStem(words, ["combien", "quand", "faut", "dois", "faudra"]) || !Set(words).isDisjoint(with: ["payer", "acheter", "offrir"]) || folded.contains("assez pour") || AskPrice.isGoal(words) {
            let asksCan: Bool = (words.contains("peux") || folded.contains("assez pour")) && !DonneesText.hasStem(words, ["combien", "quand", "faut", "dois", "faudra"])
            if asksCan, let text = UntilPayday.afford(price, plan: budget, money: { money(Double($0) / 100) }) { return AskAnswer(text: text, basis: "Estimation, d'après ton solde noté.", understood: true, moduleID: UntilPayday.moduleID) }
            return AskPrice.answer(cents: price, isExtra: folded.contains("de plus") || folded.contains("en plus"), isMonthly: folded.contains("par mois") && AskPrice.isGoal(words), facts: facts, now: now, calendar: calendar, netRatio: netRatio, money: money)
        }
        if let text = WalletCards.answer(words, data: cards) { return AskAnswer(text: text, basis: nil, understood: true, moduleID: WalletCards.moduleID) }
        if let text = TillCodes.answer(words, data: codes) { return AskAnswer(text: text, basis: nil, understood: true, moduleID: TillCodes.moduleID) }
        if let text = Resolutions.answer(words, data: resolutions, facts: facts, now: now, calendar: calendar) { return AskAnswer(text: text, basis: nil, understood: true, moduleID: Resolutions.moduleID) }
        if let week = letters.answer(words, now: now, calendar: calendar) { return week }
        if let feast = AskFeasts(words: words, folded: folded, facts: facts, now: now, calendar: calendar).answer() { return feast }
        // « Combien il me reste après le loyer ? » : le loyer déjà noté.
        if words.contains("loyer"), words.contains("combien"), DonneesText.hasStem(words, ["rest"]), !words.contains(where: { Double($0) != nil }) {
            guard let rent = Subscriptions.open(subscriptions).first(where: { Subscriptions.isRent($0) }) else { return AskAnswer(text: "Dis-moi « loyer 400 par mois », et je compte.", basis: nil, understood: true, moduleID: Subscriptions.moduleID) }
            let monthly: Int = Subscriptions.monthly(rent) / 100
            if let left = AskNumbers(words: words + ["\(monthly)"], folded: folded, facts: facts, now: now, calendar: calendar, netRatio: netRatio, money: money).answer() { return left }
        }
        // « Combien d'heures pour payer mon loyer ? »
        if words.contains("loyer"), words.contains("combien"), folded.contains("pour"), DonneesText.hasStem(words, ["heure", "shift", "jour", "creneau", "service", "taf"]) {
            guard let rent = Subscriptions.open(subscriptions).first(where: { Subscriptions.isRent($0) }) else { return AskAnswer(text: "Dis-moi « loyer 400 par mois », et je compte.", basis: nil, understood: true, moduleID: Subscriptions.moduleID) }
            return AskPrice.answer(cents: Subscriptions.monthly(rent), isExtra: false, isMonthly: true, facts: facts, now: now, calendar: calendar, netRatio: netRatio, money: money)
        }
        if let aside = AskAsides(words: words, folded: folded, facts: facts, now: now, calendar: calendar).answer() { return aside }
        if let life = AskLife(words: words, folded: folded).answer() { return life }
        if let text = Debts.answer(words, data: debts, money: { money(Double($0) / 100) }) { return AskAnswer(text: text, basis: nil, understood: true, moduleID: Debts.moduleID) }
        if let text = UntilPayday.answer(words, plan: budget, calendar: calendar, money: { money(Double($0) / 100) }) { return AskAnswer(text: text, basis: nil, understood: true, moduleID: UntilPayday.moduleID) }
        if let text = Subscriptions.answer(words, data: subscriptions, now: now, calendar: calendar, money: { money(Double($0) / 100) }) { return AskAnswer(text: text, basis: nil, understood: true, moduleID: Subscriptions.moduleID) }
        if let text = AskPurse(words: words, folded: folded, purse: purse, facts: facts, now: now, calendar: calendar, money: money).answer() { return text }
        if let young = AskYoung(words: words, folded: folded, birth: birth, now: now, calendar: calendar).answer() { return young }
        if let stated = AskStated(words: words, folded: folded, facts: facts, isQuestion: typed.contains("?"), now: now, calendar: calendar).answer() { return stated }
        if let right = AskRights(words: words, folded: folded, facts: facts, birth: birth, netRatio: netRatio, now: now, calendar: calendar).answer() { return right }
        if let day = AskWorkday(words: words, folded: folded, facts: facts, now: now, calendar: calendar).answer() { return day }
        if let days = AskDays(words: words, folded: folded, facts: seen, classes: classes, school: school, knowsHomework: homework != nil, now: now, calendar: calendar).answer() { return days }
        if let near = AskNear(words: words, folded: folded, facts: seen, knowsTeam: team != nil, hasGrades: !Grades.current(marks).isEmpty, now: now, calendar: calendar).answer() { return near }
        if let common = AskEveryday(words: words, folded: folded, facts: seen, now: now, calendar: calendar).answer() { return common }
        let number: AskAnswer? = withoutActuallyEscaping(money) { (money: @escaping (Double) -> String) -> AskAnswer? in
            AskNumbers(words: words, folded: folded, facts: facts, now: now, calendar: calendar, netRatio: netRatio, money: money).answer()
        }
        if let number = number { return number }
        if let told = AskMiss.telling(words, question: question) { return told }
        if let why = AskReading.refusal(question, facts: facts, now: now, calendar: calendar) { return AskAnswer(text: why, basis: nil, understood: true, moduleID: "voice_corrections") }
        if let topic = AskTopics(words: words, folded: folded, facts: facts, whole: whole, birth: birth, knowsTeam: team != nil, now: now, calendar: calendar).answer() { return topic }
        if let big = AskBigDay(words: words, days: bigDays + Appointments.asBigDays(facts.shifts, now: now, calendar: calendar), facts: facts, now: now, calendar: calendar).answer() { return big }
        // « Dans combien de jours l'anniv de Léa ? », jamais noté : le dire, pas compter tes jours de taf.
        if let missing = AskBigDay.missing(words) { return missing }
        if words.contains("rdv") || DonneesText.hasStem(words, ["rendez"]), !words.contains("combien") {
            return AskAnswer(text: Appointments.answer(facts.shifts, now: now, calendar: calendar), basis: nil, understood: true, moduleID: Appointments.moduleID)
        }
        if words.contains("code"), DonneesText.hasStem(words, ["exam", "passe"]), DonneesText.hasStem(words, ["quand", "date", "heure"]) {
            return AskAnswer(text: "Je l'ai pas. Écris « code mardi 14h », c'est noté.", basis: nil, understood: true, moduleID: Driving.moduleID)
        }
        if let homework = homework, let test = Homeworks.test(words, items: homework, now: now, calendar: calendar) { return test }
        if let student = AskStudent(words: words, folded: folded, facts: facts, now: now, calendar: calendar).answer() { return student }
        if DonneesText.hasStem(words, ["permis", "conduite", "conduire"]) || folded.contains("auto ecole") {
            return AskAnswer(text: Driving.answer(driving, now: now, calendar: calendar), basis: nil, understood: true, moduleID: Driving.moduleID)
        }
        if [" a faire ", " ma liste ", " dois faire ", " ma todo ", " mes todos ", " to do ", " mes taches "].contains(where: { (" " + folded + " ").contains($0) }), !DonneesText.hasStem(words, ["devoir", "maths"]), !words.contains("si"), !words.contains("combien") {
            return AskAnswer(text: Todos.answer(todos, now: now, calendar: calendar), basis: nil, understood: true, moduleID: Todos.moduleID)
        }
        if let homework = homework, DonneesText.hasStem(words, ["devoir"]) || (words.contains("rendre") && !words.contains("me")) {
            return Homeworks.answer(question, items: homework, now: now, calendar: calendar)
        }
        if let text = Grades.answer(words, data: marks) { return AskAnswer(text: text, basis: nil, understood: true, moduleID: Grades.moduleID) }
        if let school = AskSchool(words: words, grades: grades, exam: exam, now: now, calendar: calendar).answer() { return school }
        // nil : le module Équipe est coupé.
        if let team = team, let mates = AskTeam(words: words, team: team, facts: facts, now: now, calendar: calendar).answer() { return mates }
        if let trip = AskDeparture(words: words, settings: wake, facts: facts, now: now, calendar: calendar, travel: travel,
                                   marginMinutes: marginMinutes).answer() { return trip }
        if let course = AskClasses(words: words, classes: classes, facts: facts, bigDays: bigDays.filter { (one: BigDay) -> Bool in !driving.lessons.contains { $0.id == one.id } }, now: now, calendar: calendar).answer() { return course }
        if (words.contains("quoi") && words.contains("fait")) || DonneesText.hasStem(words, ["raconte"]) {
            let asked: AskPeriod = period(words, now: now, calendar: calendar) ?? AskPeriod(interval: FactPeriods.day(now, calendar: calendar), label: "aujourd'hui")
            // Un seul jour se raconte. Une semaine se compte : la suite répond.
            if asked.interval.duration < 26 * 3600 {
                let story: String? = QuoDayStory.story(day: asked.interval.start, facts: seen, calendar: calendar)
                return AskAnswer(text: story ?? "Rien de noté \(asked.label).", basis: nil, understood: true)
            }
        }
        // « C'est quoi mon salaire de janvier ? » demande un montant, pas une définition.
        let namesSum: Bool = DonneesText.hasStem(words, ["salaire", "paie", "paye"]) && (words.contains("mois") || ["mon salaire", "ma paie", "ma paye"].contains(where: { folded.contains($0) }) || DonneesText.months.contains { words.contains(DonneesText.fold($0)) })
        if (folded.contains("c est quoi") && !namesSum && !words.contains("taux") && !AskContext.namesPlanning(words) && !DonneesText.hasStem(words, ["meilleur"])) || folded.contains("ca veut dire") || DonneesText.hasStem(words, ["definition"]) {
            guard let term = Glossary.find(in: question) else { return unknown }
            var answer: AskAnswer = AskAnswer(text: term.text, basis: "Lexique : \(term.title)", understood: true)
            answer.source = term.sourceURL.map { ContratSource(title: $0.contains("legifrance") ? "Légifrance" : "service-public", url: $0) }
            return answer
        }
        let asksWhen: Bool = words.contains("quand") || words.contains("prochain") || words.contains("prochaine") || folded.contains("quelle heure")
        let isMoney: Bool = words.contains("combien") && (folded.contains("vais avoir") || folded.contains("j aurai")) && folded.contains("fin du mois") && !words.contains("heures") || DonneesText.hasStem(words, ["gagn", "salaire", "brut", "argent", "thune", "paye", "paie", "touch"]) || words.contains("net")
        let hoursNamed: Bool = words.contains("heures") || words.contains("heure") || words.contains("h")
        if words.contains("taux") || (isMoney && (folded.contains("par heure") || folded.contains("l heure"))) { return ask.rate(money: money) }
        // « C'est quand mon dernier jour ? » : la fin du contrat.
        if DonneesText.hasStem(words, ["contrat"]) || folded.contains("mon dernier jour") {
            if (words.contains("reste") || words.contains("manque")) && hoursNamed || folded.contains("finir mon contrat") && hoursNamed || folded.contains("plus que mon contrat") || folded.contains("moins que mon contrat") { return ask.contractLeft() }
            return hoursNamed && !asksWhen && !DonneesText.hasStem(words, ["fini", "fin", "termin"]) ? ask.contractHours() : contract(facts: facts, now: now, calendar: calendar)
        }
        if DonneesText.hasStem(words, ["ferie"]) && (asksWhen || words.contains("arrive") || folded.contains("quel jour")) { return ask.nextHoliday() }
        if DonneesText.hasStem(words, ["conge", "vacance"]) {
            // « Combien de congés j'ai gagné » : le solde, pas ceux notés.
            if leave?.remaining == nil, words.contains("combien"), DonneesText.hasStem(words, ["gagn", "cumul", "acqui"]) { return AskAnswer(text: "Ton solde est dans Congés.", basis: nil, understood: true, moduleID: "leave") }
            // « Combien de jours avant mes congés » parle des congés notés.
            if let answer = leave?.answer(words, calendar: calendar) { return answer }
            return leaves(words, facts: facts, now: now, calendar: calendar, remaining: leave?.remaining)
        }
        if isMoney {
            // « Je suis payé le 25 ? » demande la date, pas un montant.
            let namesPeriod: Bool = words.contains("combien") && !words.contains("quand") && (words.contains("semaine") || words.contains("mois"))
            if asksWhen && !namesPeriod || words.contains("bientot") && !words.contains("combien") || folded.contains("combien de jours avant") || folded.contains("combien de jours jusqu") || folded.contains("combien de temps avant") || folded.contains("dans combien de") || folded.hasPrefix("je suis paye le ") || folded.hasPrefix("on est paye le ") { return ask.payday(payday) }
            var found: AskAnswer = earned(words, facts: facts, now: now, calendar: calendar, netRatio: netRatio, pay: pay, usualNet: kept.usualNet, received: kept.received, jobs: jobs, whole: whole, money: money)
            if !purse.tips.isEmpty, AskPurse.isPayWithTips(folded) {
                let tips: Int = Tips.total(purse.tips, in: defaultPeriod(words, now: now, calendar: calendar).interval)
                found.text += tips == 0 ? " Aucun pourboire noté." : " Plus \(money(Double(tips) / 100)) de pourboires."
            }
            return found
        }
        if words.contains("combien"), let index = DonneesText.weekdays.firstIndex(where: { words.contains($0) || words.contains($0 + "s") }),
           folded.contains("combien de \(DonneesText.weekdays[index])") || folded.contains("combien de fois") && words.contains("ai") && folded.contains("le \(DonneesText.weekdays[index])") && !words.contains("dernier") {
            return weekdayCount(index, words, facts: facts, now: now, calendar: calendar)
        }
        // « Combien de jours avant mon contrôle », pas noté : jamais un compte de tes jours de taf.
        if words.contains("combien"), words.contains("avant"), words.contains("jours") || words.contains("semaines"), !DonneesText.hasStem(words, ["taf", "boss", "travail", "boulot", "service", "cours", "repos", "libre", "fin"]), period(words, now: now, calendar: calendar) == nil {
            return AskAnswer(text: "Pas noté. Écris sa date, je compte les jours.", basis: nil, understood: true, moduleID: "big_day")
        }
        if let special = ask.special() { return special }
        // « J'ai cours vendredi ? » parle du vendredi qui vient.
        let isPlan: Bool = ["j ai cours", "j ai classe", "j ai taf", "j ai boulot"].contains(where: { folded.contains($0) }) && !words.contains("dernier") && !words.contains("combien") && !words.contains("hier")
        let past: Bool = (words.contains("ai") || words.contains("etais")) && !words.contains("demain") && !isPlan
        let topic: Bool = words.contains("cours") || words.contains("fac") || DonneesText.hasStem(words, ["boss", "travail", "taf", "boulot", "etudi", "revis", "fini", "termin", "commenc"])
        let isFollowUp: Bool = ask.onlyNamesAPeriod
        if words.contains("combien") || (hoursNamed && !asksWhen) || (past && (topic || words.contains("fait"))) || isFollowUp {
            // « Combien j'ai mangé » : aucun mot connu, donc pas de réponse à côté.
            // « Combien du 28 au 3 février » : deux dates suffisent, on parle d'heures.
            if !topic && !hoursNamed && !isFollowUp && !words.contains("fait") && !(words.count <= 9 && AskSpan.read(words, now: now, calendar: calendar) != nil) { return AskMiss.answer(words, question: question, now: now, calendar: calendar) ?? unknown }
            return hours(words, facts: seen, now: now, calendar: calendar)
        }
        if topic || (asksWhen && words.contains("creneau")) {
            let answer: AskAnswer = planning(words, facts: facts, now: now, calendar: calendar)
            // « Demain je finis à 21h », rien au planning : la phrase qui le note.
            if answer.text.hasPrefix("Rien de prévu en taf"), !AskReading.asks(question), !question.contains("?"),
               let said = words.first(where: { DonneesText.weekdays.contains($0) || $0 == "demain" }) {
                return AskAnswer(text: answer.text + " Si tu bosses, dis « \(said) 14h 18h ».", basis: answer.basis, understood: true)
            }
            return answer
        }
        return AskMiss.answer(words, question: question, now: now, calendar: calendar) ?? unknown
    }

    /// Le brut suit le net, à la même proportion.
    private static func completed(_ found: ArgentEstimate, usual: Int) -> (netCents: Int, grossCents: Int, usual: Int) {
        if usual <= 0 || found.netCents <= 0 { return (found.netCents, found.grossCents, 0) }
        let gross: Double = Double(found.grossCents) * Double(found.netCents + usual) / Double(found.netCents)
        return (found.netCents + usual, Int(gross.rounded()), usual)
    }

    /// Rien de prévu, et pour cause : ton contrat est fini à cette date.
    private static func nothing(from date: Date, facts: AppFacts, now: Date, calendar: Calendar) -> String {
        if date > now, !facts.isHired(on: date, now: now, calendar: calendar), let end = facts.job(on: now, calendar: calendar)?.end {
            return "Ton contrat finit le \(DonneesText.day(end, calendar: calendar))."
        }
        return "D'après ton planning dans l'app."
    }

    /// Un jour d'une autre année que celle-ci : elle se dit, « samedi 1er janvier 2028 ».
    static func farYear(_ date: Date, now: Date, calendar: Calendar) -> String {
        guard date.timeIntervalSince(now) > 200 * 86_400 else { return "" }
        let year: Int = calendar.component(.year, from: date)
        return year == calendar.component(.year, from: now) ? "" : " \(year)"
    }

    static func activity(_ words: [String]) -> ActivityType {
        return words.contains("cours") || words.contains("fac") || words.contains("cfa") || DonneesText.hasStem(words, ["etudi", "revis", "ecole", "lycee"]) ? .education : .work
    }

    // MARK: Périodes

    /// Nil si la question ne nomme aucune période.
    /// L'année ou le mois nommé dans « mon meilleur mois de 2026 », « mon premier jour en janvier ». Nil sans rien de nommé.
    static func namedSpan(_ words: [String], now: Date, calendar: Calendar) -> AskPeriod? {
        let hasYear: Bool = words.contains("annee") || words.contains { Int($0).map { $0 >= 2000 && $0 < 2100 } ?? false }
        guard hasYear || DonneesText.months.contains(where: { words.contains(DonneesText.fold($0)) }) else { return nil }
        let vague: Set<String> = ["mois", "semaine", "semaines", "jour", "jours", "journee", "premier"]
        return period(words.filter { !vague.contains($0) }, now: now, calendar: calendar)
    }

    /// « La semaine du 4 janvier », « la semaine du 18 » : celle-là, la plus proche d'aujourd'hui.
    private static func weekOf(_ words: [String], now: Date, calendar: Calendar) -> AskPeriod? {
        guard let index = words.firstIndex(of: "semaine"), index + 2 < words.count, words[index + 1] == "du" else { return nil }
        let day: [String] = ["le"] + words[(index + 2)...].prefix(2)
        let found: [Date] = [false, true].compactMap { AskContext.namedDay(day, now: now, calendar: calendar, future: $0) }
        guard let date = found.min(by: { abs($0.timeIntervalSince(now)) < abs($1.timeIntervalSince(now)) }) else { return nil }
        let week: DateInterval = FactPeriods.week(date, calendar: calendar)
        return AskPeriod(interval: week, label: "la semaine du \(DonneesText.day(week.start, calendar: calendar))")
    }

    static func period(_ words: [String], now: Date, calendar: Calendar) -> AskPeriod? {
        let text: String = " " + words.joined(separator: " ") + " "
        let isLast: Bool = text.contains(" dernier") || text.contains(" passe")
        let isNext: Bool = text.contains(" prochain") || text.contains(" suivant") || text.contains(" pro ")
        if let since = AskContext.since(words, now: now, calendar: calendar) { return since }
        if let span = AskSpan.read(words, now: now, calendar: calendar) { return span }
        if text.contains(" avant hier ") {
            let day: Date = calendar.date(byAdding: .day, value: -2, to: now) ?? now
            return AskPeriod(interval: FactPeriods.day(day, calendar: calendar), label: "avant-hier")
        }
        if text.contains(" hier ") {
            let day: Date = calendar.date(byAdding: .day, value: -1, to: now) ?? now
            return AskPeriod(interval: FactPeriods.day(day, calendar: calendar), label: "hier")
        }
        if text.contains(" aujourd hui ") { return AskPeriod(interval: FactPeriods.day(now, calendar: calendar), label: "aujourd'hui") }
        if text.contains(" week end ") || text.contains(" weekend ") {
            let current: DateInterval = FactPeriods.week(now, calendar: calendar)
            // « J'ai bossé combien ce week-end ? » un mercredi : celui qui vient de passer.
            let isGone: Bool = isLast || !isNext && words.contains("ai") && (words.contains("bosse") || words.contains("fait") || words.contains("travaille") || words.contains("gagne")) && (calendar.date(byAdding: .day, value: 5, to: current.start) ?? now) > now
            let week: DateInterval = FactPeriods.week(now, calendar: calendar, offset: isGone ? -1 : (isNext ? 1 : 0))
            let saturday: Date = calendar.date(byAdding: .day, value: 5, to: week.start) ?? week.start
            return AskPeriod(interval: DateInterval(start: saturday, end: week.end), label: isGone ? "le week-end dernier" : (isNext ? "le week-end prochain" : "ce week-end"))
        }
        if let week = weekOf(words, now: now, calendar: calendar) { return week }
        if text.contains(" semaine") {
            if isNext { return AskPeriod(interval: FactPeriods.week(now, calendar: calendar, offset: 1), label: "la semaine prochaine") }
            return isLast ? AskPeriod(interval: FactPeriods.week(now, calendar: calendar, offset: -1), label: "la semaine dernière")
                          : AskPeriod(interval: FactPeriods.week(now, calendar: calendar), label: "cette semaine")
        }
        if let day = AskContext.namedDay(words, now: now, calendar: calendar, future: !words.contains("ai") && AskContext.isAhead(words)) {
            return AskPeriod(interval: FactPeriods.day(day, calendar: calendar), label: "le \(DonneesText.day(day, calendar: calendar))")
        }
        let year: Int? = words.compactMap { Int($0) }.first(where: { $0 >= 2000 && $0 < 2100 })
        if let index = DonneesText.months.firstIndex(where: { words.contains(DonneesText.fold($0)) }) {
            let current: DateComponents = calendar.dateComponents([.year, .month], from: now)
            var c: DateComponents = DateComponents()
            // « J'ai gagné en février » : le dernier passé. « Je vais gagner » : le prochain. « Je gagne » : le plus proche.
            let isPast: Bool = !isNext && (isLast || !Set(words).isDisjoint(with: ["ai", "etais", "avais", "gagnais", "bossais"]))
            let gap: Int = index + 1 - (current.month ?? 1)
            let shift: Int = gap > 0 ? (isPast || !AskContext.isAhead(words) && !isNext && gap > 6 ? -1 : 0) : (gap < 0 && !isPast && (isNext || AskContext.isAhead(words) || gap < -6) ? 1 : 0)
            c.year = year ?? (current.year ?? 2026) + shift
            c.month = index + 1
            c.day = 1
            let first: Date = calendar.date(from: c) ?? now
            return AskPeriod(interval: FactPeriods.month(first, calendar: calendar), label: "en \(DonneesText.months[index]) \(c.year ?? 0)")
        }
        if text.contains(" mois ") {
            if isNext { return AskPeriod(interval: FactPeriods.month(now, calendar: calendar, offset: 1), label: "le mois prochain") }
            return isLast ? AskPeriod(interval: FactPeriods.month(now, calendar: calendar, offset: -1), label: "le mois dernier")
                          : AskPeriod(interval: FactPeriods.month(now, calendar: calendar), label: "ce mois-ci")
        }
        if let year = year {
            let first: Date = calendar.date(from: DateComponents(year: year, month: 1, day: 1)) ?? now
            return AskPeriod(interval: FactPeriods.year(first, calendar: calendar), label: "en \(year)")
        }
        if text.contains(" annee ") || text.contains(" an ") {
            return isLast ? AskPeriod(interval: FactPeriods.year(now, calendar: calendar, offset: -1), label: "l'année dernière")
                          : AskPeriod(interval: FactPeriods.year(now, calendar: calendar), label: "cette année")
        }
        if let day = DonneesText.weekdayDate(words, now: now, calendar: calendar, future: false) {
            return AskPeriod(interval: FactPeriods.day(day, calendar: calendar), label: DonneesText.day(day, calendar: calendar))
        }
        return nil
    }

    private static func defaultPeriod(_ words: [String], now: Date, calendar: Calendar) -> AskPeriod {
        if words.contains("demain"), let day = AskContext.nextDay(words, now: now, calendar: calendar) {
            return AskPeriod(interval: FactPeriods.day(day, calendar: calendar), label: words.contains("apres") ? "après-demain" : "demain")
        }
        return period(words, now: now, calendar: calendar)
            ?? AskPeriod(interval: FactPeriods.month(now, calendar: calendar), label: "ce mois-ci")
    }

    // MARK: Réponses

    private static func hours(_ words: [String], facts all: AppFacts, now: Date, calendar: Calendar) -> AskAnswer {
        // Comme dans Stats : une détection pas confirmée ne compte pas encore, mais on dit qu'elle attend.
        var facts: AppFacts = all
        facts.sessions = all.sessions.filter { $0.isConfirmed }
        let kind: ActivityType = activity(words)
        let p: AskPeriod = defaultPeriod(words, now: now, calendar: calendar)
        if p.interval.start > now || AskContext.isAhead(words) { return planned(p, kind: kind, facts: facts, now: now, calendar: calendar) }
        // « Combien de temps je bosse samedi » parle du samedi qui vient.
        if !words.contains("ai"), !words.contains("fait"), words.contains("bosse") || words.contains("travaille") || words.contains("fais"),
           let day = DonneesText.weekdayDate(words, now: now, calendar: calendar, future: true) {
            return planned(AskPeriod(interval: FactPeriods.day(day, calendar: calendar), label: DonneesText.day(day, calendar: calendar)), kind: kind, facts: facts, now: now, calendar: calendar)
        }
        let count: Int = facts.sessions(in: p.interval, activity: kind, now: now).count
        let what: String = kind == .work ? "taf" : "cours"
        if words.contains("cours"), DonneesText.hasStem(words, ["taf", "boulot", "travail", "tout", "total"]) { return both(p, facts: facts, now: now, calendar: calendar) }
        let waiting: Int = all.minutes(in: p.interval, activity: kind, waiting: true, now: now, calendar: calendar)
        let aside: String? = waiting > 0 ? "\(Formatting.duration(minutes: waiting)) à confirmer, pas comptées." : nil
        if count == 0 { return AskAnswer(text: "J'ai aucune heure de \(what) notée \(p.label).", basis: aside, understood: true) }
        let minutes: Int = facts.minutes(in: p.interval, activity: kind, now: now, calendar: calendar)
        return AskAnswer(text: "\(Formatting.duration(minutes: minutes)) de \(what) \(p.label).",
                         basis: ["Calculé sur \(DonneesText.plural(count, "session", "sessions")), en \(facts.base.title.lowercased()).", aside].compactMap { $0 }.joined(separator: " "), understood: true,
                         bars: AskBars.hours(p.interval, kind: kind, facts: facts, now: now, calendar: calendar))
    }

    /// « Taf et cours », « en tout avec les cours ».
    private static func both(_ p: AskPeriod, facts: AppFacts, now: Date, calendar: Calendar) -> AskAnswer {
        let work: Int = facts.minutes(in: p.interval, activity: .work, now: now, calendar: calendar)
        let study: Int = facts.minutes(in: p.interval, activity: .education, now: now, calendar: calendar)
        if work + study == 0 { return AskAnswer(text: "J'ai aucune heure notée \(p.label).", basis: nil, understood: true) }
        return AskAnswer(text: "\(Formatting.duration(minutes: work + study)) en tout \(p.label).",
                         basis: "\(Formatting.duration(minutes: work)) de taf, \(Formatting.duration(minutes: study)) de cours.", understood: true)
    }

    /// Heures encore à venir dans la période.
    private static func planned(_ p: AskPeriod, kind: ActivityType, facts: AppFacts, now: Date, calendar: Calendar) -> AskAnswer {
        let what: String = kind == .work ? "taf" : "cours"
        let next: [ShiftFact] = facts.shifts.filter { $0.activity == kind && $0.start >= max(now, p.interval.start) && $0.start < p.interval.end }
        if next.isEmpty { return AskAnswer(text: "Rien de prévu en \(what) \(p.label).", basis: kind == .work ? nothing(from: p.interval.start, facts: facts, now: now, calendar: calendar) : "D'après ton planning dans l'app.", understood: true) }
        let minutes: Int = next.reduce(0) { $0 + $1.minutes }
        return AskAnswer(text: "\(Formatting.duration(minutes: minutes)) de \(what) prévues \(p.label).",
                         basis: "\(DonneesText.plural(next.count, "créneau", "créneaux")) de ton planning.", understood: true)
    }

    private static func earned(_ words: [String], facts: AppFacts, now: Date, calendar: Calendar, netRatio: Double?,
                               pay: ((AppFacts, DateInterval, Bool) -> ArgentEstimate?)?, usualNet: ((AppFacts, DateInterval) -> Int)?, received: ((DateInterval) -> Int?)?, jobs: [AskJob], whole: AppFacts, money: (Double) -> String) -> AskAnswer {
        var p: AskPeriod = defaultPeriod(words, now: now, calendar: calendar)
        // « Combien je gagne samedi » parle du samedi qui vient, « j'ai gagné samedi » du dernier.
        if !words.contains("ai"), !words.contains("dernier"), let day = DonneesText.weekdayDate(words, now: now, calendar: calendar, future: true) {
            p = AskPeriod(interval: FactPeriods.day(day, calendar: calendar), label: DonneesText.day(day, calendar: calendar))
        }
        // Le même montant que l'écran Paie, majorations et primes comprises.
        let isAhead: Bool = p.interval.end > now && (AskContext.isAhead(words) || AskContext.namesWholeMonth(words, now: now, calendar: calendar) || p.interval.start > now)
        // Un mois dont le planning s'arrête en route : la suite d'après tes jours habituels, comme Fin de mois.
        let isWholeMonth: Bool = (27...32).contains(p.interval.duration / 86_400)
        // Ce mois-là est payé : le vrai montant, plus une estimation.
        if isWholeMonth, p.interval.end <= now, let got = received?(p.interval) {
            return AskAnswer(text: "\(money(Double(got) / 100)) net \(p.label).", basis: "Le montant reçu que t'as noté.", understood: true, moduleID: "pay_date")
        }
        func usual(_ facts: AppFacts) -> Int { return isAhead && isWholeMonth ? max(0, usualNet?(facts, p.interval) ?? 0) : 0 }
        let source: (Int) -> String = { $0 > 0 ? ", avec ton planning et tes jours habituels." : ", avec ton planning." }
        // Deux jobs : la paie de chacun, puis le total.
        let parts: [(name: String, found: (netCents: Int, grossCents: Int, usual: Int))] = jobs.compactMap { (one: AskJob) in
            pay?(one.facts, p.interval, isAhead).map { (one.name, completed($0, usual: usual(one.facts))) }
        }.filter { $0.1.netCents > 0 }
        if parts.count > 1 {
            let net: Int = parts.reduce(0) { $0 + $1.found.netCents }
            let gross: Int = parts.reduce(0) { $0 + $1.found.grossCents }
            let text: String = "Environ \(money(Double(net) / 100)) net (\(money(Double(gross) / 100)) brut) \(p.label)"
            return AskAnswer(text: text + (isAhead ? source(parts.reduce(0) { $0 + $1.found.usual }) : "."),
                             basis: parts.map { "\($0.name) : \(money(Double($0.found.netCents) / 100))" }.joined(separator: ", ") + ". Ta fiche de paie fait foi.", understood: true)
        }
        if let found = parts.first?.found ?? pay?(whole, p.interval, isAhead).map({ completed($0, usual: usual(whole)) }), found.netCents > 0 {
            let text: String = "Environ \(money(Double(found.netCents) / 100)) net (\(money(Double(found.grossCents) / 100)) brut) \(p.label)"
            if found.usual > 0 {
                return AskAnswer(text: text + source(found.usual), basis: "Déjà au planning ou fait : \(money(Double(found.netCents - found.usual) / 100)) net. Ta fiche de paie fait foi.", understood: true, moduleID: "month_forecast")
            }
            return AskAnswer(text: text + (isAhead ? source(0) : "."), basis: "Même calcul que Paie. Ta fiche de paie fait foi.", understood: true)
        }
        func amount(_ gross: Double) -> String {
            guard let ratio = netRatio else { return "\(money(gross)) brut" }
            return "\(money(gross * ratio / 100)) net (\(money(gross)) brut)"
        }
        let basis: String = "Estimation sur tes heures notées, sans majoration ni prime. Ta fiche de paie fait foi."
        if p.interval.end > now, AskContext.isAhead(words) || AskContext.namesWholeMonth(words, now: now, calendar: calendar) || p.interval.start > now {
            let next: [ShiftFact] = facts.shifts.filter { $0.activity == .work && $0.start >= max(now, p.interval.start) && $0.start < p.interval.end }
            var ahead: Double = 0
            for shift in next {
                guard let c = facts.contract(on: shift.start, placeID: shift.placeID, employerID: shift.employerID, calendar: calendar), let rate = facts.hourlyGross(on: shift.start, contract: c) else { continue }
                ahead += Double(shift.minutes) / 60 * rate
            }
            let done: Double = facts.grossEstimate(in: p.interval, now: now, calendar: calendar) ?? 0
            // Un mois entier sans planning : les heures du contrat donnent l'ordre de grandeur.
            let days: Double = p.interval.duration / 86_400
            if next.isEmpty, p.interval.start > now, (27...32).contains(days), let c = facts.contract(on: p.interval.start, calendar: calendar), c.weeklyHours > 0, let rate = facts.hourlyGross(on: p.interval.start, contract: c) {
                // Le contrat finit dans le mois : seulement les jours d'avant.
                let after: Date = c.end.flatMap { calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: $0)) } ?? p.interval.end
                let part: Double = min(p.interval.end, after).timeIntervalSince(p.interval.start) / p.interval.duration
                return AskAnswer(text: "Environ \(amount(c.weeklyHours * rate * 52 / 12 * part)) \(p.label), avec les \(Formatting.duration(minutes: Int((c.weeklyHours * 60).rounded()))) de ton contrat.",
                                 basis: part < 1 ? "Ton contrat finit le \(DonneesText.day(c.end ?? after, calendar: calendar)). Estimation, sans majoration." : "Rien au planning pour l'instant. Estimation, sans majoration.", understood: true, moduleID: "month_forecast")
            }
            if next.isEmpty, p.interval.start > now { return AskAnswer(text: "Rien de prévu en taf \(p.label)\(farYear(p.interval.start, now: now, calendar: calendar)).", basis: nothing(from: p.interval.start, facts: facts, now: now, calendar: calendar), understood: true) }
            if ahead + done > 0 {
                return AskAnswer(text: "Environ \(amount(ahead + done)) \(p.label), avec ton planning.",
                                 basis: "Tes heures notées plus \(DonneesText.plural(next.count, "créneau prévu", "créneaux prévus")), sans majoration ni prime.", understood: true)
            }
        }
        let count: Int = facts.sessions(in: p.interval, activity: .work, now: now).count
        if count == 0 { return AskAnswer(text: "J'ai aucune heure de taf notée \(p.label), donc rien à estimer.", basis: nil, understood: true) }
        guard let gross = facts.grossEstimate(in: p.interval, now: now, calendar: calendar) else {
            return AskAnswer(text: "Je connais pas ton taux horaire. Ajoute-le dans ton contrat et je te réponds.", basis: nil, understood: true)
        }
        return AskAnswer(text: "Environ \(amount(gross)) \(p.label).",
                         basis: basis, understood: true)
    }

    private static func weekdayCount(_ index: Int, _ words: [String], facts: AppFacts, now: Date, calendar: Calendar) -> AskAnswer {
        let others: [String] = words.filter { $0 != DonneesText.weekdays[index] && $0 != DonneesText.weekdays[index] + "s" }
        let p: AskPeriod = period(others, now: now, calendar: calendar)
            ?? AskPeriod(interval: FactPeriods.year(now, calendar: calendar), label: "cette année")
        let days: Set<Date> = Set(facts.sessions
            .filter { $0.activity == .work && $0.start >= p.interval.start && $0.start < p.interval.end }
            .map { calendar.startOfDay(for: $0.start) }
            .filter { calendar.component(.weekday, from: $0) == index + 1 })
        let name: String = DonneesText.weekdays[index]
        // « Je bosse combien de samedis ce mois-ci » : ceux qui restent comptent aussi.
        let coming: Int = words.contains("ai") ? 0 : Set(facts.shifts.filter { $0.activity == .work && $0.start > now && $0.start < p.interval.end }
            .map { calendar.startOfDay(for: $0.start) }.filter { calendar.component(.weekday, from: $0) == index + 1 && !days.contains($0) }).count
        if coming > 0 {
            return AskAnswer(text: "\(DonneesText.plural(days.count + coming, name, "\(name)s")) au taf \(p.label).", basis: "\(days.isEmpty ? "Aucun fait" : DonneesText.plural(days.count, "fait", "faits")), \(coming) à venir dans ton planning.", understood: true)
        }
        return AskAnswer(text: days.isEmpty ? "Aucun \(name) travaillé \(p.label)." : "\(DonneesText.plural(days.count, "\(name) travaillé", "\(name)s travaillés")) \(p.label).",
                         basis: "Jours où au moins une session de taf a commencé.", understood: true)
    }

    static func planning(_ words: [String], facts: AppFacts, now: Date, calendar: Calendar) -> AskAnswer {
        let isStudy: Bool = activity(words) == .education
        let kind: ActivityType = isStudy ? .education : .work
        let what: String = isStudy ? "cours" : "taf"
        let between: AskPeriod? = AskSpan.read(words, now: now, calendar: calendar)
        if let gone = between, gone.interval.end <= now { return hours(words, facts: facts, now: now, calendar: calendar) }
        var day: Date? = between == nil ? AskContext.nextDay(words, now: now, calendar: calendar) : nil
        // Le 4 janvier, « le 1er janvier » est celui de la semaine d'avant, pas celui dans un an.
        if let far = day, far.timeIntervalSince(now) > 300 * 86_400, let near = AskContext.namedDay(words, now: now, calendar: calendar, future: false), now.timeIntervalSince(near) < 45 * 86_400 { day = near }
        let asksWhere: Bool = words.contains("ou") || Set(facts.places.filter { $0.type.defaultActivity == .work }.map { $0.id }).count > 1
        func place(_ s: ShiftFact) -> String { return asksWhere ? (facts.place(s.placeID).map { ", \($0.name)" } ?? "") : "" }
        if let day = day {
            let interval: DateInterval = FactPeriods.day(day, calendar: calendar)
            let list: [ShiftFact] = facts.shifts.filter { $0.activity == kind && $0.start >= interval.start && $0.start < interval.end }
            let name: String = DonneesText.day(day, calendar: calendar) + farYear(day, now: now, calendar: calendar)
            // À 0 h 30, « je bosse aujourd'hui ? » pendant un service commencé hier soir.
            if list.isEmpty, calendar.isDate(day, inSameDayAs: now), let current = facts.shifts.first(where: { $0.activity == kind && $0.start <= now && $0.end > now }) {
                return AskAnswer(text: "T'es dessus : \(Formatting.clock(current.start, calendar: calendar)) à \(Formatting.clock(current.end, calendar: calendar)).", basis: "D'après ton planning dans l'app.", understood: true)
            }
            if list.isEmpty, kind == .work, facts.isDayOff(day, calendar: calendar) { return AskAnswer(text: "T'es en congé \(name).", basis: nil, understood: true) }
            if list.isEmpty { return AskAnswer(text: "Rien de \(interval.end <= now ? "noté" : "prévu") en \(what) \(name).", basis: "D'après ton planning dans l'app.", understood: true) }
            // « Je finis à quelle heure demain ? » : l'heure demandée, le reste en dessous.
            let asksEnd: Bool = DonneesText.hasStem(words, ["fini", "termin"])
            if words.contains("heure"), asksEnd != DonneesText.hasStem(words, ["commenc", "debut", "embauch"]) {
                let time: String = asksEnd ? "Tu finis à \(Formatting.clock(list[list.count - 1].end, calendar: calendar))" : "Tu commences à \(Formatting.clock(list[0].start, calendar: calendar))"
                return AskAnswer(text: "\(time) \(name).", basis: DonneesText.capitalized(list.map { span($0, calendar: calendar) + place($0) }.joined(separator: ", puis ")) + ".", understood: true)
            }
            let spans: String = list.map { span($0, calendar: calendar) + place($0) }.joined(separator: ", puis ")
            return AskAnswer(text: "\(String(name.prefix(1)).uppercased())\(String(name.dropFirst())) : \(spans).", basis: "D'après ton planning dans l'app.", understood: true)
        }
        let week: String = " " + words.joined(separator: " ") + " "
        if between != nil || week.contains(" semaine") || week.contains(" week end ") || week.contains(" weekend ") || words.contains("planning"),
           let p = period(words, now: now, calendar: calendar) ?? period(["semaine"], now: now, calendar: calendar) {
            let list: [ShiftFact] = facts.shifts.filter { $0.activity == kind && $0.end > now && $0.start >= p.interval.start && $0.start < p.interval.end }
            if list.isEmpty { return AskAnswer(text: "Rien de prévu en \(what) \(p.label).", basis: "D'après ton planning dans l'app.", understood: true) }
            // Trois semaines de créneaux ne se lisent pas dans une bulle.
            if between != nil, list.count > 10 {
                return AskAnswer(text: "\(DonneesText.plural(list.count, "créneau", "créneaux")) de \(what) \(p.label), \(Formatting.duration(minutes: list.reduce(0) { $0 + $1.minutes })).", basis: "D'après ton planning dans l'app.", understood: true)
            }
            let lines: [String] = list.map { "\(DonneesText.capitalized(DonneesText.day($0.start, calendar: calendar))) : \(span($0, calendar: calendar))\(place($0))" }
            return AskAnswer(text: lines.joined(separator: "\n"), basis: "D'après ton planning dans l'app.", understood: true)
        }
        // « Je bosse en janvier ? » : le mois entier, pas le prochain créneau.
        let namesMonth: Bool = DonneesText.months.contains { words.contains(DonneesText.fold($0)) }
        if namesMonth, let p = period(words, now: now, calendar: calendar), p.interval.end > now {
            let list: [ShiftFact] = facts.shifts.filter { $0.activity == kind && $0.start > now && $0.start >= p.interval.start && $0.start < p.interval.end }
            guard let first = list.first else { return AskAnswer(text: "Rien de prévu en \(what) \(p.label).", basis: kind == .work ? nothing(from: p.interval.start, facts: facts, now: now, calendar: calendar) : "D'après ton planning dans l'app.", understood: true) }
            let days: Int = Set(list.map { calendar.startOfDay(for: $0.start) }).count
            return AskAnswer(text: "\(DonneesText.plural(days, "jour", "jours")) de \(what) \(p.label), \(Formatting.duration(minutes: list.reduce(0) { $0 + $1.minutes })).",
                             basis: "Le premier : \(DonneesText.day(first.start, calendar: calendar)), \(span(first, calendar: calendar)).", understood: true)
        }
        let chained: [ShiftFact] = ShiftChain.merged(facts.shifts)
        if DonneesText.hasStem(words, ["fini", "termin"]), let next = chained.first(where: { $0.start > now && $0.activity == kind }), calendar.isDate(next.start, inSameDayAs: now),
           !facts.shifts.contains(where: { $0.activity == kind && $0.start <= now && $0.end > now }) {
            return AskAnswer(text: "Tu finis à \(Formatting.clock(next.end, calendar: calendar)).", basis: "D'après ton planning dans l'app.", understood: true)
        }
        if let current = chained.first(where: { $0.activity == kind && $0.start <= now && $0.end > now }), DonneesText.hasStem(words, ["fini", "termin"]) {
            return AskAnswer(text: "Tu finis à \(Formatting.clock(current.end, calendar: calendar)).", basis: "D'après ton planning dans l'app.", understood: true)
        }
        guard let next = facts.nextShift(after: now, activity: kind) else {
            return AskAnswer(text: "J'ai aucun créneau de \(what) à venir.", basis: "Ajoute ton planning pour que je puisse répondre.", understood: true)
        }
        return AskAnswer(text: "Ton prochain créneau de \(what) : \(DonneesText.day(next.start, calendar: calendar)), \(span(next, calendar: calendar))\(place(next)).",
                         basis: "D'après ton planning dans l'app.", understood: true)
    }

    static func span(_ s: ShiftFact, calendar: Calendar) -> String {
        return "de \(Formatting.clock(s.start, calendar: calendar)) à \(Formatting.clock(s.end, calendar: calendar))"
    }

    private static func leaves(_ words: [String], facts: AppFacts, now: Date, calendar: Calendar, remaining: String?) -> AskAnswer {
        let basis: String = remaining.map { "Il te reste \($0) à poser." } ?? "Pour ton solde, ouvre l'outil Congés."
        let today: Date = calendar.startOfDay(for: now)
        // « J'ai pris combien de jours de congé ? » : ceux de l'année, jusqu'à aujourd'hui.
        if words.contains("pris"), words.contains("combien") {
            let year: DateInterval = FactPeriods.year(now, calendar: calendar)
            let taken: Int = facts.leaves.filter { $0.isVacation && $0.startDay <= now && $0.endDay >= year.start }.reduce(0) { (sum: Int, one: LeaveFact) -> Int in
                let first: Date = calendar.startOfDay(for: max(one.startDay, year.start))
                let last: Date = calendar.startOfDay(for: min(one.endDay, now))
                return sum + (calendar.dateComponents([.day], from: first, to: last).day ?? 0) + 1
            }
            return AskAnswer(text: taken == 0 ? "Aucun jour de congé noté cette année." : "\(DonneesText.plural(taken, "jour", "jours")) de congé cette année.", basis: remaining.map { "Il te reste \($0) à poser." }, understood: true, moduleID: "leave")
        }
        if let next = facts.leaves.filter({ $0.endDay >= today }).min(by: { $0.startDay < $1.startDay }) {
            let span: String = "du \(DonneesText.day(next.startDay, calendar: calendar)) au \(DonneesText.day(next.endDay, calendar: calendar))"
            let wait: Int = calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: next.startDay)).day ?? 0
            if words.contains("combien"), words.contains("jours") || words.contains("temps"), words.contains("avant"), wait > 0 {
                return AskAnswer(text: "Dans \(DonneesText.plural(wait, "jour", "jours")) : \(span).", basis: nil, understood: true)
            }
            if wait <= 0 {
                let back: ShiftFact? = facts.nextShift(after: calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: next.endDay)) ?? now, activity: .work)
                let resumed: String = back.map { " Tu reprends \(DonneesText.day($0.start, calendar: calendar)) à \(Formatting.clock($0.start, calendar: calendar))." } ?? ""
                return AskAnswer(text: "Jusqu'au \(DonneesText.day(next.endDay, calendar: calendar)).\(resumed)", basis: basis, understood: true)
            }
            return AskAnswer(text: "Ton prochain congé noté : \(span).", basis: basis, understood: true)
        }
        // « Combien de jours à poser ? » sans contrat : le solde, pas les congés notés.
        if remaining == nil, words.contains("combien"), !words.contains("avant"), words.contains("poser") || words.contains("reste") || words.contains("solde") {
            return AskAnswer(text: "Ton solde est dans Congés.", basis: "Il me faut ton contrat pour le compter.", understood: true, moduleID: "leave")
        }
        return AskAnswer(text: "T'as aucun congé à venir noté.", basis: basis, understood: true)
    }

    private static func contract(facts: AppFacts, now: Date, calendar: Calendar) -> AskAnswer {
        guard let c = facts.job(on: now, calendar: calendar) else {
            return AskAnswer(text: "J'ai aucun contrat en cours noté.", basis: nil, understood: true)
        }
        guard let end = c.end else {
            return AskAnswer(text: "Ton contrat (\(c.kind.title)) n'a pas de date de fin notée.", basis: nil, understood: true)
        }
        let days: Int = SnapshotPlan.ageInDays(of: now, now: end, calendar: calendar)
        let year: Int = calendar.component(.year, from: end)
        let left: String = days <= 0 ? "c'est aujourd'hui" : "dans \(DonneesText.plural(days, "jour", "jours"))"
        let weeks: Int = days / 7
        return AskAnswer(text: "Ton contrat (\(c.kind.title)) finit le \(DonneesText.day(end, calendar: calendar)) \(year), \(left).",
                         basis: weeks >= 2 ? "Encore \(weeks) semaines\(days % 7 == 0 ? "" : " et \(DonneesText.plural(days % 7, "jour", "jours"))")." : nil, understood: true)
    }
}
