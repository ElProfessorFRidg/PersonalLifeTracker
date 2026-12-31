import Foundation

/// Ce qu'on peut faire directement depuis la recherche : « samedi 14h 18h », « frais 12 », « sombre ». Pur : rien n'est fait ici.
enum QuickWish: Equatable {
    /// Horaires lus. Ils se relisent dans l'import avant d'aller au planning.
    case slots([DateInterval])
    /// Catégorie nil : non précisée. `day` : un jour passé, midi. Nil : maintenant.
    case expense(cents: Int, category: String?, day: Date? = nil)
    /// « pourboire 14 ».
    case tip(cents: Int, day: Date? = nil)
    /// « 120 € » : combien d'heures de taf.
    case price(cents: Int)
    /// « maths ex 12 pour jeudi ». Date nil : le prochain cours de la matière.
    case homework(subject: String, text: String, due: Date?)
    /// « 14 en maths », « maths 14, anglais 12 ».
    case grades([Grade])
    /// « mitose = division d'une cellule ».
    case flashcard(front: String, back: String)
    /// « acheter du lait et du pain ».
    case groceries([GroceryItem])
    /// « concert le 12 mars ».
    case bigDay(name: String, date: Date)
    /// « conduite mardi 14h ».
    case driving(DrivingLesson)
    /// « dentiste jeudi 15h ».
    case moment(PersonalMoment)
    /// « 2h de sport jeudi » : l'app cherche le trou.
    case time(TimeWish)
    /// « rappelle-moi de rendre les clés vendredi ».
    case todo(Todo)
    /// « j'ai rendu les clés », « annule la conduite de mardi ».
    case noted(NotedChange)
    /// « Paul me doit 15 € », « Paul m'a remboursé ».
    case debt(DebtWish)
    /// « Spotify 5,99 par mois », « j'ai résilié la salle ».
    case subscription(SubscriptionWish)
    /// « Il me reste 140 € sur mon compte ».
    case balance(cents: Int)
    /// « annule mon taf de samedi », « décale le dentiste à 16h ».
    case plan(PlanChange)
    /// « congé du 10 au 15 février ».
    case leave(LeaveWish)
    /// « Mets 50 de côté pour la moto ».
    case saving(cents: Int, goal: String)
    /// « Focus 25 min ».
    case focus(minutes: Int)
    /// « En retard de 10 min » : le message au taf.
    case late(minutes: Int)
    /// « Virement reçu 612,40 ».
    case paid(cents: Int)
    /// « Je gagne 12,50 de l'heure ».
    case hourly(cents: Int)
    /// « Ma paie va du 21 au 20 ».
    case payPeriod(closingDay: Int)
    /// « Mon contrat finit le 28 février ».
    case contractEnd(Date)
    /// « Mon contrat passe à 20h à partir de lundi ».
    case contractHours(HoursChange)
    /// « Ma période d'essai finit le 15 février ».
    case trialEnd(Date)
    /// « Ma paie tombe le 5 ». 0 : le dernier jour du mois.
    case payDay(Int)
    /// « Je m'appelle Sam ».
    case firstName(String)
    /// « Objectif 500 € pour le permis ».
    case goal(GoalWish)
    /// « Mon chef s'appelle Karim », « j'ai postulé chez Fnac ».
    case person(PersonWish)
    /// « Code du casier 4512 ».
    case memo(String)
    case theme(ThemeChoice)
    case amounts
    /// La semaine en paysage.
    case wallpaper
    case animations
    case start
    case stop
    /// « Je suis en pause », « fin de pause ».
    case pause(isOver: Bool)

    /// `categories` : celles des frais, dans l'ordre de l'app. `isRunning` : une session tourne.
    /// `subjects` : les matières de l'emploi du temps, en plus des plus courantes.
    static func read(_ typed: String, categories: [String], subjects: [String] = [], facts: AppFacts = AppFacts(), noted: NotedThings = NotedThings(), isRunning: Bool, now: Date, calendar: Calendar) -> QuickWish? {
        // « Dentiste lundi en 8 à 15h » : la date de ce lundi-là.
        let typed: String = PlanningLines.nextWeekDay(PlanningLines.inEight(typed, now: now, calendar: calendar), now: now, calendar: calendar)
        // « Note que je bosse pas samedi » dit la même chose sans « note que ». Le reste devient un mémo, mot pour mot.
        if let said = JobSaying.afterNote(typed) {
            // « Note que j'ai oublié ma pause » : Demande-moi sait quoi en faire.
            let isDeed: Bool = DonneesText.words(said).prefix(2) == ["j", "ai"]
            return read(said, categories: categories, subjects: subjects, facts: facts, noted: noted, isRunning: isRunning, now: now, calendar: calendar) ?? (isDeed ? nil : .memo(DonneesText.capitalized(said)))
        }
        // « Mets une note samedi : prendre la clé » : un rappel ce jour-là.
        if let found = DonneesText.matches("(?i)^(?:mets|ajoute|note)(?:[ -]moi)? (?:une? )?(?:note|rappel|m[ée]mo) (?:pour |le )?(demain|aujourd['\u{2019}]hui|lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche)\\s*:\\s*(.{3,80})$", in: typed).first, found.count > 2,
           let todo = Todos.read("rappelle-moi \(found[1]) de \(found[2])", now: now, calendar: calendar) { return .todo(todo) }
        let query: String = DuringShift.said(QuickTyping.fixed(typed), facts: facts, now: now, calendar: calendar)
        let clean: String = ModuleCatalog.normalize(query).replacingOccurrences(of: "\u{2019}", with: "'")
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "!?.")))
        if clean.count < 2 || clean.count > 200 { return nil }
        if let wish = named(clean, isRunning: isRunning) { return wish }
        // « Vendredi 14h fermeture » : ton heure de fermeture habituelle.
        if !query.contains("?"), clean.contains("ferm") || clean.contains("close") || clean.contains("ouv") {
            let known: [DateInterval] = LivedShifts.intervals(facts, now: now, calendar: calendar)
            let habit: ClosingHours.Filled = ClosingHours.filled(query, known: known, calendar: calendar)
            if !habit.isEmpty, let wish = slots(habit.text, now: now, calendar: calendar) { return wish }
        }
        if let person = PersonWish.read(typed) { return .person(person) }
        if let goal = GoalWish.read(typed, now: now, calendar: calendar) ?? GoalWish.read(query, now: now, calendar: calendar) { return .goal(goal) }
        if let code = TillCodes.typed(query) { return .noted(.code(code)) }
        if let one = Resolutions.read(query, now: now, calendar: calendar) { return .noted(.resolution(one)) }
        // Un cours d'abord : « annule maths jeudi » ne touche pas au taf de jeudi.
        if let change = NotedChange.skipped(query, in: noted, now: now, calendar: calendar) { return .noted(change) }
        if let change = PlanChange.read(query, facts: facts, now: now, calendar: calendar) { return .plan(change) }
        if let same = sameWeek(query, facts: facts, now: now, calendar: calendar) { return .slots(same) }
        if let usual = usualDays(query, facts: facts, now: now, calendar: calendar) ?? UsualPart.read(query, facts: facts, now: now, calendar: calendar) { return .slots(usual) }
        if let debt = Debts.read(query, in: noted.debts, now: now) { return .debt(debt) }
        if let cents = UntilPayday.read(query) { return .balance(cents: cents) }
        // « Loyer 420 le 5 » : un loyer tombe chaque mois.
        let monthly: String = query.replacingOccurrences(of: "(?i)^(?:(?:mon |le )?loyer (?:de |: ?)?(\\d{2,4})(?: ?(?:€|euros?))? (?:tous les |le )\\d{1,2}(?: (?:du|de chaque|chaque) mois)?|mon loyer (?:est de |est à |c['\u{2019}]est )(\\d{2,4})(?: ?(?:€|euros?))?)$", with: "loyer $1$2 par mois", options: .regularExpression)
        if let own = Subscriptions.read(monthly, in: noted.subscriptions, now: now, calendar: calendar) { return .subscription(own) }
        if let wish = short(clean) { return wish }
        if let day = HoursToSend.closingDay(clean) { return .payPeriod(closingDay: day) }
        if let end = JobSaying.contractEnd(query, contract: facts.contract(on: now, calendar: calendar), now: now, calendar: calendar) { return .contractEnd(end) }
        if let change = HoursChange.read(query, contract: facts.contract(on: now, calendar: calendar), now: now, calendar: calendar) { return .contractHours(change) }
        if let end = HoursChange.trialEnd(query, contract: facts.contract(on: now, calendar: calendar), now: now, calendar: calendar) { return .trialEnd(end) }
        if let cents = JobSaying.hourly(clean), !query.contains("?") { return .hourly(cents: cents) }
        if let day = JobSaying.payDay(clean), !query.contains("?") { return .payDay(day) }
        if let name = FirstName.said(typed) { return .firstName(name) }
        if let cents = JobSaying.paid(clean), !query.contains("?") { return .paid(cents: cents) }
        if let text = JobSaying.memo(query) { return .memo(text) }
        if let time = TimeWish.read(query, jobs: facts.jobNames, now: now, calendar: calendar) { return .time(time) }
        if let slot = QuickTyping.workStart(query, facts: facts, now: now, calendar: calendar) { return .slots([slot]) }
        let todo: Todo? = Todos.typed(query, now: now, calendar: calendar)
        // « Rappelle-moi d'annuler mon abonnement » se note, « annule la conduite » s'enlève.
        if todo == nil || PlanChange.isCancel(query) && !Todos.isAsked(query, hasMoment: false),
           let change = NotedChange.read(query, in: noted, now: now, calendar: calendar) { return .noted(change) }
        // « Je vais pas bosser demain, je suis malade » : l'arrêt passe avant.
        if let sick = LeaveWish.read(query, now: now, calendar: calendar), sick.kind == .sick { return .leave(sick) }
        if PlanChange.isCancel(query) { return Todos.isAsked(query, hasMoment: false) ? todo.map { .todo($0) } : nil }
        if let grades = Grades.typedList(query, subjects: subjects + usualSubjects, now: now) { return .grades(grades) }
        if let lesson = Driving.read(query, now: now, calendar: calendar) { return .driving(lesson) }
        if let leave = LeaveWish.read(query, now: now, calendar: calendar) { return .leave(leave) }
        if let wish = flashcard(query) { return wish }
        if let items = Groceries.typed(query) ?? Groceries.typed(bare(query)) { return .groceries(items) }
        if !query.contains("?"), let wish = homework(settled(bare(query)), subjects: subjects, now: now, calendar: calendar) { return wish }
        // « Rapport de stage à rendre le 5 mars » : à rendre, ce jour-là.
        if todo == nil, !query.contains("?"), let found = DonneesText.matches("(?i)^(?:le |la |mon |ma |un |une )?(.{3,40}?) à rendre (?:pour |avant )?(.{3,24})$", in: query).first, found.count > 2,
           var due = Todos.typed("rendre \(found[1]) \(found[2])", now: now, calendar: calendar) {
            due.text = DonneesText.capitalized(found[1]) + " à rendre"
            return .todo(due)
        }
        if let todo = todo {
            // « Aller chez le dentiste jeudi 15h » est un rendez-vous.
            if let moment = PersonalMoment.read(query, jobs: facts.jobNames, subjects: subjects, now: now, calendar: calendar), PersonalMoment.isSure(moment.name) { return .moment(moment) }
            return .todo(todo)
        }
        if clean.rangeOfCharacter(from: CharacterSet.decimalDigits) == nil {
            if !DonneesText.fold(query).hasPrefix("je peux "), let big = BigDays.near(query, now: now, calendar: calendar) { return .bigDay(name: big.name, date: big.date) }
            return PersonalMoment.read(query, jobs: facts.jobNames, subjects: subjects, now: now, calendar: calendar).map { .moment($0) }
        }
        if let wish = expense(clean, categories: categories) { return wish }
        if let wish = pastExpense(clean, categories: categories, now: now, calendar: calendar) { return wish }
        // Deux heures sans mot connu : un créneau de taf, s'il se lit comme tel.
        if let moment = PersonalMoment.read(query, jobs: facts.jobNames, subjects: subjects, now: now, calendar: calendar),
           moment.isGuessedEnd || PersonalMoment.isSure(moment.name) || hours(query, now: now, calendar: calendar) == nil { return .moment(moment) }
        if !query.contains("?"), let big = BigDays.read(query, now: now, calendar: calendar) { return .bigDay(name: big.name, date: big.date) }
        // « Samedi 18h 23h au Zinc ».
        return slots(AskJobs.said(query, facts: facts), now: now, calendar: calendar)
    }

    /// La même phrase, pour la feuille « Ajouter » du Planning : ce qui se pose sur un jour, et rien d'autre.
    static func forPlanning(_ query: String, facts: AppFacts, now: Date, calendar: Calendar) -> QuickWish? {
        guard let wish = read(query, categories: [], facts: facts, isRunning: facts.running != nil, now: now, calendar: calendar) else { return nil }
        switch wish {
        case .slots, .plan, .moment, .time, .driving, .leave, .bigDay: return wish
        case .todo(let todo): return todo.day == nil ? nil : wish
        default: return nil
        }
    }

    // MARK: Une fiche

    /// Le « = » seul : « 14h : 18h » et « maths : ex 12 » parlent d'autre chose.
    private static func flashcard(_ query: String) -> QuickWish? {
        guard query.contains("=") else { return nil }
        let text: String = query.replacingOccurrences(of: "^\\s*fiche\\s*:?\\s+", with: "", options: [.regularExpression, .caseInsensitive])
        let reading: Flashcards.Reading = Flashcards.read(text)
        guard reading.pairs.count == 1, reading.left.isEmpty, let pair = reading.pairs.first else { return nil }
        return .flashcard(front: pair.front, back: pair.back)
    }

    // MARK: Un devoir

    static let usualSubjects: [String] = ["Maths", "Français", "Anglais", "Espagnol", "Allemand", "Italien", "Histoire", "Géographie", "Physique", "Chimie",
                                                  "SVT", "SES", "Philo", "EPS", "Sport", "Techno", "Musique", "Latin", "Droit", "Économie", "Gestion", "Informatique"]
    private static let tasks: Set<String> = ["ex", "exo", "exos", "exercice", "exercices", "dm", "devoir", "lire", "apprendre", "reviser", "revoir", "rendre", "finir", "faire",
                                             "fiche", "fiches", "chapitre", "chap", "page", "pages", "p", "lecon", "redaction", "expose", "vocabulaire", "vocab", "controle", "ds",
                                             "interro", "tp", "td", "compte", "commentaire", "dissertation", "dissert",
                                             "exam", "examen", "partiel", "oral", "eval", "evaluation"]

    /// « Rappelle-moi le contrôle de maths jeudi » : la demande s'enlève, le devoir reste.
    static func bare(_ query: String) -> String {
        return query.replacingOccurrences(of: "^\\s*(?:rappelle[- ]moi|note|noter|ajoute)\\s+(?:que j'ai\\s+|qu'il y a\\s+|de\\s+|d')?(?:un devoir (?:de|en|d')\\s*|une?\\s+|le\\s+|la\\s+)?", with: "", options: [.regularExpression, .caseInsensitive])
    }

    /// La ligne ouvre sur une matière ou une tâche, et dit quoi faire : « maths demain » seul parle du cours, pas d'un devoir.
    /// « Le contrôle de maths est reporté à mardi » : le contrôle de maths, mardi.
    private static func settled(_ line: String) -> String {
        return line.replacingOccurrences(of: "(?i)^\\s*(?:le |la |l['\u{2019}]|mon |ma )?(.+?) (?:est|a été|a ete) (?:reporté|reporte|décalé|decale|repoussé|repousse|déplacé|deplace|avancé|avance)e? (?:à |a |au |pour )?(.+)$", with: "$1 $2", options: .regularExpression)
    }

    private static func homework(_ typed: String, subjects: [String], now: Date, calendar: Calendar) -> QuickWish? {
        // « J'ai un contrôle de maths vendredi » : le contrôle.
        let query: String = typed.replacingOccurrences(of: "^\\s*(?:j['\u{2019} ]?ai|on a|(?:il )?y a) (?:(?:un|une|des|mon|ma) |(?=(?:dm|ds|tp|contr[ôo]le|interro|expos[ée]|oral|exam|partiel|[ée]val|devoir|exo|exercice)))", with: "", options: [.regularExpression, .caseInsensitive])
        let known: [String] = subjects + usualSubjects
        let words: [String] = ModuleCatalog.normalize(query).split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map { String($0) }
        guard words.count >= 2, let first = words.first else { return nil }
        // « TD de droit mardi 10h 12h » est un cours, pas un devoir.
        if ["td", "tp", "amphi", "cours"].contains(first), DonneesText.matches("\\b\\d{1,2}\\s?h", in: query).count > 1 { return nil }
        let opens: Bool = tasks.contains(first) || Homeworks.subject(first, among: known) != nil
        guard opens, words.contains(where: { tasks.contains($0) }) else { return nil }
        let reading: Homeworks.Reading = Homeworks.read(query, subjects: known, now: now, calendar: calendar)
        guard let subject = reading.subject, !reading.text.isEmpty else { return nil }
        return .homework(subject: subject, text: reading.text, due: reading.due)
    }

    // MARK: Un mot, un réglage

    private static let themes: [(words: [String], choice: ThemeChoice)] = [
        (["sombre", "dark", "nuit"], .dark), (["clair", "light", "jour"], .light), (["noir", "noir pur", "amoled"], .amoled), (["auto", "automatique"], .auto)
    ]

    /// Le texte entier, jamais un bout : « nuit courte » cherche la fonction.
    private static func named(_ whole: String, isRunning: Bool) -> QuickWish? {
        // « Mets le thème sombre » : le verbe ne change rien.
        let text: String = whole.replacingOccurrences(of: "^(?:mets?|met|passe|active|activer|remets)(?: l'app)?(?: moi)?(?: en)?(?: le| au)? (?=(?:mode|theme) )", with: "", options: .regularExpression)
            .replacingOccurrences(of: "^(?:mets?|met|passe|remets) (?:l'app |l'appli |tout |moi )?en (?=(?:sombre|dark|clair|noir|light)$)", with: "", options: .regularExpression)
        for theme in themes {
            for word in theme.words {
                if ["mode \(word)", "theme \(word)"].contains(text) { return .theme(theme.choice) }
                // « nuit », « jour » et « auto » seuls cherchent autre chose.
                if text == word && !["nuit", "jour", "auto", "automatique"].contains(word) { return .theme(theme.choice) }
            }
        }
        switch text {
        case "masquer", "masquer les montants", "cacher les montants", "montants", "afficher les montants": return .amounts
        case "fond d'ecran", "fond ecran", "fonds d'ecran", "wallpaper", "fond": return .wallpaper
        case "animation", "animations", "reduire les animations": return .animations
        case "demarrer", "demarre", "commencer", "commence", "go", "je commence", "j'arrive", "start", "pointer", "je commence le taf", "je commence a bosser", "je suis au taf", "je suis arrive", "je suis arrivee", "je suis arrive au taf", "je suis arrivee au taf", "je suis arrive au boulot", "je suis arrivee au boulot", "je suis arrive au travail", "je suis arrivee au travail", "lance une session",
             "lancer une session", "demarre une session", "demarrer une session", "c'est parti", "je commence maintenant", "je viens de commencer", "je viens d'arriver", "je viens d'arriver au taf", "lance le taf", "lance la session", "demarre le taf", "je pointe",
             "je prends mon poste", "j'embauche", "je suis au boulot", "je suis au travail", "je commence le boulot", "je commence le travail": return isRunning ? nil : .start
        case "arreter", "arrete", "stop", "fin", "termine", "j'ai termine", "je finis", "j'ai fini", "je pars", "fini", "j'ai fini le taf", "j'ai fini de bosser", "je sors du taf", "je pars du taf", "arrete la session", "arreter la session", "je termine", "je viens de finir", "je viens de terminer", "je debauche", "j'ai fini le boulot", "j'ai fini le travail",
             "je sors du boulot", "je pars du boulot", "stop le taf", "arrete le taf", "je m'en vais", "je me casse", "je me tire", "je me barre", "je file", "je decolle", "je bouge", "je quitte le taf": return isRunning ? .stop : nil
        case "pause", "en pause", "je suis en pause", "je pars en pause", "je prends ma pause", "je vais en pause", "debut de pause", "je mange", "pause clope", "pause dej", "pause dejeuner", "je fais une pause":
            // Sans session, « pause » cherche la fonction.
            return isRunning ? .pause(isOver: false) : nil
        case "fin de pause", "fin de la pause", "pause finie", "ma pause est finie", "j'ai fini ma pause", "je reprends", "je reprends le taf", "je reviens de pause", "retour de pause": return isRunning ? .pause(isOver: true) : nil
        default: return nil
        }
    }

    // MARK: Trois phrases courtes

    /// Un nombre et un seul : minutes de concentration, minutes de retard, euros mis de côté.
    private static func short(_ text: String) -> QuickWish? {
        if text.contains("?") || text.contains("combien") { return nil }
        if ["pomodoro", "lance le minuteur", "lance un minuteur", "lance le chrono", "demarre le minuteur"].contains(text) { return .focus(minutes: 25) }
        if let found = DonneesText.matches("^(?:lance |mets |demarre |fais |je )?(?:un |une )?(?:focus|minuteur|timer|concentration|pomodoro|revise|reviser|revision)(?: de| pendant)? (\\d{1,3}) ?(min|mn|minutes?|h|heures?)?$", in: text).first, found.count > 1, let number = Int(found[1]) {
            let minutes: Int = found.count > 2 && found[2].hasPrefix("h") ? number * 60 : number
            return (5...240).contains(minutes) ? .focus(minutes: minutes) : nil
        }
        let words: Set<String> = Set(DonneesText.words(text))
        if words.contains("retard"), words.count <= 12, words.isDisjoint(with: ["train", "bus", "metro", "rer", "tram", "hier", "etais", "avait", "avais", "cours", "si"]),
           let found = DonneesText.matches("(\\d{1,3}) ?(?:min|mn|minutes?)\\b", in: text).first, found.count > 1, let minutes = Int(found[1]), (1...180).contains(minutes) {
            return .late(minutes: minutes)
        }
        if text.contains("de cote") || text.contains("mon epargne") || text.contains("compte epargne") || text.contains("sur mon livret") || text.contains("sur le livret") || text.contains("dans ma tirelire"), !words.isDisjoint(with: ["mets", "mis", "mettre", "met", "vire", "verse", "ajoute"]),
           let found = DonneesText.matches("^[^\\d]*?(\\d{1,5}(?:[.,]\\d{1,2})?) ?(?:€|e|euros?|balles?)?\\b[^\\d]*$", in: text).first, found.count > 1, let cents = ArgentParse.cents(found[1]), cents > 0 {
            let goal: String = text.components(separatedBy: " pour ").dropFirst().last ?? ""
            return .saving(cents: cents, goal: goal)
        }
        return nil
    }

    /// Le bocal nommé, sinon le premier qui n'est pas plein.
    static func goal(_ name: String, in data: ArgentSavingsData) -> ArgentGoal? {
        let open: [ArgentGoal] = data.goals.filter { !$0.isReached }
        let said: Set<String> = Set(DonneesText.words(name).filter { $0.count > 2 && $0 != "les" && $0 != "mon" && $0 != "mes" })
        if said.isEmpty { return open.first }
        return open.first { !said.isDisjoint(with: DonneesText.words($0.name)) }
    }

    // MARK: Un frais

    private static let expenseWords: Set<String> = ["frais", "depense"]
    private static let tipWords: Set<String> = ["pourboire", "pourboires", "tip", "tips"]
    private static let tipGivers: Set<String> = ["client", "cliente", "clients", "patron", "patronne", "chef", "table", "monsieur", "dame"]
    private static let linkWords: Set<String> = ["un", "une", "de", "d", "du", "pour", "le", "la", "note", "noter", "ajoute", "ajouter", "rajoute", "rajouter", "mets", "euro", "euros", "e", "a"]

    /// Ce qu'on raconte autour d'un montant : « j'ai eu 15 € de tips », « j'ai payé 12 € de kebab ».
    private static let toldWords: Set<String> = ["j", "ai", "eu", "recu", "touche", "gagne", "fait", "pris", "paye", "achete", "mis", "on", "m", "file", "laisse", "donne", "claque", "lache", "crame", "mon", "ma", "mes", "des", "au", "en", "aujourd", "hui"]
    /// Ce qu'on achète, rangé dans une catégorie de l'app.
    /// « Bouffe » : Repas, « métro » : Transport.
    static func category(naming word: String) -> String? { return bought.first { $0.words.contains(word) }?.category }

    private static let bought: [(category: String, words: Set<String>)] = [
        ("Repas", ["resto", "restaurant", "kebab", "sandwich", "burger", "mcdo", "tacos", "pizza", "cafe", "dejeuner", "midi", "manger", "mange", "bouffe", "cantine", "boulangerie", "grec", "sushi", "sushis", "snack", "crepe", "boisson", "gouter", "macdo", "kfc", "panini", "wrap", "salade", "glace", "biere", "verre"]),
        ("Transport", ["uber", "taxi", "bus", "train", "metro", "tram", "ticket", "essence", "gasoil", "bolt", "trottinette", "navigo", "plein", "covoiturage", "covoit", "blablacar", "tgv", "ter", "velib", "peage"]),
        ("Tenue", ["pantalon", "chaussures", "chemise", "tablier"]),
        ("Courses", ["courses", "carrefour", "lidl", "leclerc", "auchan", "monoprix", "intermarche", "aldi", "franprix", "supermarche"]),
        ("Sorties", ["cinema", "cine", "bar", "boite", "soiree", "concert", "bowling", "billard", "laser", "escape", "musee"]),
        ("Santé", ["pharmacie", "medecin", "medicament", "medicaments", "doliprane", "ordonnance"]),
        ("Vêtements", ["vetements", "vetement", "jean", "baskets", "sweat", "veste", "vinted", "zara"]),
        ("Cadeau", ["cadeau", "cadeaux"]), ("Loyer", ["loyer"]), ("Coiffeur", ["coiffeur", "coiffeuse"])
    ]

    /// « Essence 45 », « courses 32 » : devant ces mots, un nombre est toujours un prix. « Ciné 20 » peut être une heure.
    private static let paidWords: Set<String> = ["essence", "plein", "gasoil", "courses", "carrefour", "lidl", "leclerc", "auchan", "aldi", "intermarche", "kebab", "mcdo", "macdo", "kfc", "pizza", "grec", "pharmacie", "vinted", "zara", "uber"]

    /// « Kebab », « 2 pizzas », « cadeau maman » : la chose achetée, et au plus un mot pour dire pour qui.
    private static func isOne(_ things: [String], of words: Set<String>) -> Bool {
        func knows(_ word: String) -> Bool { return words.contains(word) || word.hasSuffix("s") && words.contains(String(word.dropLast())) }
        if words.contains("cadeau"), things.count == 2, let first = things.first { return knows(first) }
        return things.allSatisfy(knows)
    }

    /// « 120 € », « 120 euros en heures » : la devise est écrite, et rien d'autre ne l'accompagne.
    private static let priceWords: Set<String> = ["combien", "heure", "heures", "taf", "travail", "boulot", "c", "est", "ca", "fait", "en", "prix", "coute", "vaut", "achat", "acheter"]

    /// « Taxi 18,50 hier », « pourboire 20 samedi » : le même frais, au bon jour. Un samedi seul est celui qui vient de passer.
    private static func pastExpense(_ text: String, categories: [String], now: Date, calendar: Calendar) -> QuickWish? {
        guard let pattern = try? NSRegularExpression(pattern: "(?:^|\\s)(avant[- ]hier|hier|lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche)(?:\\s+(?:dernier|matin|midi|soir|aprem))?(?=\\s|$)") else { return nil }
        let found: [NSTextCheckingResult] = pattern.matches(in: text, range: NSRange(text.startIndex..., in: text))
        guard found.count == 1, let one = found.first, let whole = Range(one.range, in: text), let name = Range(one.range(at: 1), in: text) else { return nil }
        let said: String = String(text[name])
        let rest: String = text.replacingCharacters(in: whole, with: " ").trimmingCharacters(in: .whitespaces)
        // « Resto samedi 20 » peut être ce soir-là à 20 h : il faut un vrai prix.
        let words: [String] = rest.split(separator: " ").map { String($0) }
        let isPrice: Bool = rest.contains("€") || rest.contains("euro") || rest.range(of: "\\d[.,]\\d{2}(?!\\d)", options: .regularExpression) != nil
            || words.contains { paidWords.contains($0) || tipWords.contains($0) || expenseWords.contains($0) }
        guard isPrice, let wish = expense(rest, categories: categories) else { return nil }
        var back: Int = said == "hier" ? 1 : 2
        if let index = ["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"].firstIndex(of: said) {
            back = ((calendar.component(.weekday, from: now) + 5) % 7 - index + 7) % 7
        }
        guard let date = calendar.date(byAdding: .day, value: -back, to: now), let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: date) else { return nil }
        let day: Date? = back == 0 ? nil : noon
        switch wish {
        case .expense(let cents, let category, _): return .expense(cents: cents, category: category, day: day)
        case .tip(let cents, _): return .tip(cents: cents, day: day)
        default: return nil
        }
    }

    /// Un seul montant, et rien d'autre que « frais », une catégorie et des petits mots : « repas 8,50 », « frais parking 3 € ».
    private static func expense(_ text: String, categories: [String]) -> QuickWish? {
        // « 3 pourboires de 5 € » : quinze euros.
        if let found = DonneesText.matches("^(\\d{1,2}) (?:pourboires|tips) (?:de|a) (\\d{1,3}(?:[.,]\\d{1,2})?) ?(?:€|e|euros?|balles)?(?: chacun)?$", in: text).first, found.count > 2,
           let count = Int(found[1]), let each = ArgentParse.cents(found[2]), count > 0, each > 0 { return .tip(cents: count * each) }
        // « Resto 18 € avec Tom » : la compagnie ne change pas le prix.
        let alone: String = text.replacingOccurrences(of: "(\\d ?(?:€|e|euros?|balles?)?) avec (?:mon |ma |mes |la |le |les |des )?[a-z-]+(?: et (?:mon |ma |mes )?[a-z-]+)?$", with: "$1", options: .regularExpression)
            // « Covoiturage avec Tom 5 € ».
            .replacingOccurrences(of: "^([a-z]+) avec [a-z-]+ (?=\\d[\\d.,]* ?(?:€|euros?|balles?)$)", with: "$1 ", options: .regularExpression)
        // « 8€50 » et « 25 balles » sont des euros.
        let spaced: String = alone.replacingOccurrences(of: "(\\d)\\s*(?:€|euros?)\\s*(\\d{2})(?!\\d)", with: "$1,$2€", options: .regularExpression)
            .replacingOccurrences(of: "\\bballes?\\b", with: "€", options: .regularExpression).replacingOccurrences(of: "€", with: " € ")
            // « 2 pizzas 24 € » : le nombre d'avant compte les pizzas.
            .replacingOccurrences(of: "^\\s*\\d{1,2}\\s+(?=[a-z]{3,}.*\\d)", with: "", options: .regularExpression)
        guard let pattern = try? NSRegularExpression(pattern: "(?<![\\d.,])(\\d{1,4}(?:[.,]\\d{1,2})?)(?=\\s*(?:€|e|euros?)?(?:\\s|$))"),
              let found = pattern.matches(in: spaced, range: NSRange(spaced.startIndex..., in: spaced)).first,
              let range = Range(found.range(at: 1), in: spaced),
              let cents = ArgentParse.cents(String(spaced[range])), cents > 0 else { return nil }
        let rest: String = spaced.replacingCharacters(in: range, with: " ").replacingOccurrences(of: "€", with: " ")
        if rest.rangeOfCharacter(from: CharacterSet.decimalDigits) != nil { return nil }
        var words: [String] = rest.split(whereSeparator: { $0 == " " || $0 == "'" }).map { String($0) }
        let isNamed: Bool = words.contains { expenseWords.contains($0) }
        let category: String? = categories.first { (name: String) -> Bool in
            let parts: [String] = ModuleCatalog.normalize(name).split(separator: " ").map { String($0) }
            return !parts.isEmpty && parts.allSatisfy { words.contains($0) }
        }
        if words.contains(where: { tipWords.contains($0) }), words.allSatisfy({ tipWords.contains($0) || linkWords.contains($0) || toldWords.contains($0) || tipGivers.contains($0) }) { return .tip(cents: cents) }
        let known: Set<String> = category.map { Set(ModuleCatalog.normalize($0).split(separator: " ").map { String($0) }) } ?? []
        words.removeAll { expenseWords.contains($0) || linkWords.contains($0) || known.contains($0) }
        if words.isEmpty && (isNamed || category != nil) { return .expense(cents: cents, category: category) }
        // « J'ai payé 12 € de parking ».
        if category != nil, Set(words).isSubset(of: ["j", "ai", "paye", "depense", "mis", "claque", "lache", "aujourd", "hui"]), spaced.contains("€") || spaced.contains("euro") || words.contains("paye") {
            return .expense(cents: cents, category: category)
        }
        // « J'ai dépensé 12 euros » : la catégorie se choisit après.
        if isNamed, category == nil, Set(words).isSubset(of: ["j", "ai", "aujourd", "hui"]) { return .expense(cents: cents, category: nil) }
        let isMoney: Bool = spaced.contains("€") || spaced.contains("euro")
        let things: [String] = words.filter { !toldWords.contains($0) }
        // « Mcdo 11,50 » : des centimes disent assez que c'est un prix.
        let isSurelyPaid: Bool = things.count == 1 && !paidWords.isDisjoint(with: things)
        // « Resto 15 » est un prix, « resto 20 » peut être ce soir à 20 h.
        let isEarly: Bool = things.count == 1 && !["resto", "restaurant", "cine", "cinema"].filter({ things.contains($0) }).isEmpty && cents != 1200 && !(17...23).contains(cents / 100)
        if isMoney || isSurelyPaid || isEarly || cents % 100 != 0 && spaced.contains(where: { $0 == "," || $0 == "." }), category == nil, !things.isEmpty, !words.contains("combien"),
           let kind = bought.first(where: { (item: (category: String, words: Set<String>)) -> Bool in isOne(things, of: item.words) })?.category {
            return .expense(cents: cents, category: kind)
        }
        // « J'ai acheté une lampe 25 € » : une chose inconnue reste un achat, sa catégorie se choisit après.
        if isMoney || cents % 100 != 0, category == nil, words.contains("achete") || words.contains("paye"), words.first == "j", (1...3).contains(things.count), Set(things).isDisjoint(with: ["combien", "heure", "heures", "salaire", "paie", "taf", "pas", "me", "m", "on", "ete", "etais"]) {
            return .expense(cents: cents, category: nil)
        }
        return isMoney && !isNamed && category == nil && words.allSatisfy({ priceWords.contains($0) }) ? .price(cents: cents) : nil
    }

    // MARK: Des horaires

    private static func slots(_ query: String, now: Date, calendar: Calendar) -> QuickWish? {
        // « J'ai fait 14h-18h samedi » raconte samedi dernier. « J'ai fait ton planning, lundi 9h-13h » donne lundi.
        let told: String = " " + DonneesText.words(query).joined(separator: " ") + " "
        let isPast: Bool = [" j ai fait ", " j ai bosse ", " j ai travaille ", " j ai taffe "].contains { told.contains($0) }
        if isPast, ![" planning ", " horaires ", " demain ", " prochain ", " prochaine "].contains(where: { told.contains($0) }) { return nil }
        return hours(query, now: now, calendar: calendar).map { .slots($0) }
    }

    /// « samedi 14h 18h » en vraies dates, à venir seulement. Nil dès qu'un bout ne se lit pas.
    static func hours(_ query: String, now: Date, calendar: Calendar) -> [DateInterval]? {
        // « Combien si je bosse dimanche de 9h à 13h » demande un montant.
        if !Set(DonneesText.words(query)).isDisjoint(with: ["dernier", "combien", "accepter"]) { return nil }
        let read: PlanningMessageParser.Result = PlanningMessageParser.read(query, week: now, calendar: calendar, now: now, guessesWeek: true)
        func intervals(_ entry: PlanningMessageParser.Entry, on day: Date) -> [DateInterval] {
            return entry.ranges.map { (range: ShiftTimeRange) -> DateInterval in
                let start: Date = ScheduleTextParser.date(day: day, minutes: range.startMinutes, calendar: calendar)
                return DateInterval(start: start, end: max(start, ScheduleTextParser.date(day: day, minutes: range.endMinutes, calendar: calendar)))
            }
        }
        var found: [DateInterval] = read.entries.flatMap { intervals($0, on: $0.day) }
        // « Lundi mardi jeudi 9h 12h » dit un mercredi : les jours nommés se suivent, à partir d'aujourd'hui. Aucun ne se perd.
        let words: [String] = DonneesText.words(query)
        if found.contains(where: { $0.end > now }), found.contains(where: { $0.end <= now }), Set(words).isDisjoint(with: ["au", "cette", "semaine", "week", "weekend", "tous", "toute"]) {
            func rank(_ entry: PlanningMessageParser.Entry) -> Int? {
                let name: String = DonneesText.weekdays[calendar.component(.weekday, from: entry.day) - 1]
                return words.firstIndex { $0 == name || ($0.count == 3 && name.hasPrefix($0)) }
            }
            let ranks: [Int] = read.entries.compactMap { rank($0) }
            if ranks.count == read.entries.count, Set(ranks).count > 1 {
                found = []
                var last: Date? = nil
                for (_, entry) in zip(ranks, read.entries).sorted(by: { $0.0 < $1.0 }) {
                    var day: Date = entry.day
                    while intervals(entry, on: day).allSatisfy({ $0.end <= now }) || (last.map { day < $0 } ?? false) {
                        guard let later = calendar.date(byAdding: .day, value: 7, to: day) else { return nil }
                        day = later
                    }
                    last = day
                    found += intervals(entry, on: day)
                }
            }
        }
        // Une date passée, c'est une session qu'on cherche. « Du lundi au vendredi » dit un mardi : les jours qui restent.
        var ahead: [DateInterval] = found.filter { $0.end > now }.sorted { $0.start < $1.start }
        // « Lundi mardi mercredi 9h 17h » dit mercredi soir : tout est passé, c'est la semaine d'après.
        if ahead.isEmpty, Set(DonneesText.weekdays.filter { words.contains($0) }).count > 1, Set(words).isDisjoint(with: ["cette", "hier", "ai", "etais"]),
           DonneesText.matches("(?i)(?:di|dimanche|du|le|au)\\s+\\d{1,2}(?!\\s?(?:h|:|\\d))", in: query).isEmpty, !query.contains("/"),
           let later = calendar.date(byAdding: .day, value: 7, to: now) {
            ahead = PlanningMessageParser.read(query, week: later, calendar: calendar, now: now).entries.flatMap { intervals($0, on: $0.day) }
                .filter { $0.end > now }.sorted { $0.start < $1.start }
        }
        return read.skippedLines.isEmpty && !ahead.isEmpty ? ahead : nil
    }

    /// « Mêmes horaires que la semaine dernière », « copie cette semaine sur la prochaine », « samedi pareil que la semaine dernière ».
    /// Le taf d'une semaine, décalé. Ce qui est passé ou déjà posé n'est pas repris.
    static func sameWeek(_ query: String, facts: AppFacts, now: Date, calendar: Calendar) -> [DateInterval]? {
        if query.contains("?") || query.rangeOfCharacter(from: .decimalDigits) != nil { return nil }
        let words: [String] = DonneesText.words(query)
        let text: String = " " + words.joined(separator: " ") + " "
        guard DonneesText.hasStem(words, ["copie", "recopie", "pareil", "meme", "duplique"]), text.contains(" semaine") else { return nil }
        let isFromLast: Bool = text.contains(" derniere ") || text.contains(" passee ") || text.contains(" d avant ")
        let isToNext: Bool = text.contains(" prochaine ") || text.contains(" suivante ") || text.contains(" d apres ")
        guard isFromLast || isToNext else { return nil }
        let day: Int? = DonneesText.weekdays.firstIndex { words.contains($0) }.map { $0 + 1 }
        let source: DateInterval = FactPeriods.week(now, calendar: calendar, offset: isFromLast ? -1 : 0)
        func taf(_ week: DateInterval) -> [ShiftFact] {
            return facts.shifts.filter { $0.activity == .work && $0.start >= week.start && $0.start < week.end && (day == nil || calendar.component(.weekday, from: $0.start) == day) }
        }
        var model: [DateInterval] = taf(source).map { DateInterval(start: $0.start, end: $0.end) }
        // Rien de posé cette semaine-là : ce que t'as vraiment fait, au quart d'heure.
        if model.isEmpty {
            let quarter: TimeInterval = 15 * 60
            func round(_ date: Date) -> Date { return Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / quarter).rounded() * quarter) }
            model = facts.sessions(in: source, activity: .work, now: now).filter { day == nil || calendar.component(.weekday, from: $0.start) == day }
                .compactMap { (s: SessionFact) -> DateInterval? in s.end.flatMap { round($0) > round(s.start) ? DateInterval(start: round(s.start), end: round($0)) : nil } }
        }
        func moved(_ weeks: Int) -> [DateInterval] {
            return model.compactMap { (one: DateInterval) -> DateInterval? in
                guard let start = calendar.date(byAdding: .weekOfYear, value: weeks, to: one.start), let end = calendar.date(byAdding: .weekOfYear, value: weeks, to: one.end), end > now,
                      !facts.shifts.contains(where: { $0.activity == .work && $0.start < end && $0.end > start }) else { return nil }
                return DateInterval(start: start, end: end)
            }
        }
        // Semaine déjà remplie : la suivante.
        let first: [DateInterval] = moved(isFromLast && isToNext ? 2 : 1)
        let found: [DateInterval] = first.isEmpty && isFromLast && !isToNext && day == nil ? moved(2) : first
        return found.isEmpty ? nil : found.sorted { $0.start < $1.start }
    }

    /// « Je bosse comme d'habitude ce week-end », « horaires habituels la semaine prochaine sauf samedi » : tes créneaux d'habitude pas encore posés.
    static func usualDays(_ query: String, facts: AppFacts, now: Date, calendar: Calendar) -> [DateInterval]? {
        if query.contains("?") || query.rangeOfCharacter(from: .decimalDigits) != nil { return nil }
        let words: [String] = DonneesText.words(query)
        let text: String = " " + words.joined(separator: " ") + " "
        guard words.count <= 12, ["comme d habitude", "comme d hab", "horaires habituels", "horaires d habitude", "comme toujours"].contains(where: { text.contains(" \($0) ") }),
              Set(words).isDisjoint(with: ["pas", "hier", "derniere", "dernier", "ai", "etais", "cours", "si", "retard", "ferme", "fermee"]) else { return nil }
        let halves: [String] = text.components(separatedBy: " sauf ")
        let asked: [String] = DonneesText.words(halves[0])
        let isBare: Bool = ["comme d habitude", "comme d hab", "horaires habituels"].contains(text.trimmingCharacters(in: .whitespaces))
        let period: DateInterval? = AskContext.nextDay(asked, now: now, calendar: calendar).map { FactPeriods.day($0, calendar: calendar) } ?? AskRules.period(asked, now: now, calendar: calendar)?.interval
        guard isBare || period != nil || DonneesText.hasStem(asked, ["boss", "travail", "taf", "boulot", "horaire", "planning"]) else { return nil }
        let except: Set<Int> = Set(DonneesText.weekdays.indices.filter { halves.dropFirst().joined(separator: " ").contains(DonneesText.weekdays[$0]) }.map { $0 + 1 })
        let from: Date = max(period?.start ?? now, now)
        let to: Date = period?.end ?? from.addingTimeInterval(7 * 86_400)
        let days: Int = min(31, max(1, (calendar.dateComponents([.day], from: from, to: to).day ?? 6) + 1))
        let found: [DateInterval] = PlanningHabits.upcoming(shifts: LivedShifts.habits(facts, now: now, calendar: calendar), leaves: facts.leaves, from: from, days: days, now: now, calendar: calendar)
            .filter { $0.start < to && !except.contains(calendar.component(.weekday, from: $0.start)) && facts.isHired(on: $0.start, now: now, calendar: calendar) }
            .map { DateInterval(start: $0.start, end: $0.end) }
        return found.isEmpty ? nil : found
    }

    /// Ce que l'import relit : la phrase, ou les créneaux écrits en clair quand elle ne dit pas les heures.
    static func message(_ query: String, slots: [DateInterval], now: Date = Date(), calendar: Calendar) -> String {
        if query.rangeOfCharacter(from: .decimalDigits) != nil, QuickTyping.fixed(query) == query, !QuickTyping.isStartOnly(query) {
            // L'import relirait d'autres jours : les créneaux annoncés s'écrivent en clair.
            let entries: [PlanningMessageParser.Entry] = PlanningMessageParser.read(query, week: now, calendar: calendar, now: now, guessesWeek: true).entries
            let starts: Set<Date> = Set(entries.flatMap { (entry: PlanningMessageParser.Entry) -> [Date] in
                entry.ranges.map { ScheduleTextParser.date(day: entry.day, minutes: $0.startMinutes, calendar: calendar) }
            })
            if slots.allSatisfy({ starts.contains($0.start) }) { return query }
        }
        let day: DateFormatter = Formatting.formatter("dd/MM/yyyy", calendar: calendar)
        return slots.map { "\(day.string(from: $0.start)) \(Formatting.clock($0.start, calendar: calendar)) - \(Formatting.clock($0.end, calendar: calendar))" }.joined(separator: "\n")
    }

    /// Tous déjà notés en taf, à la même heure.
    static func isPlanned(_ slots: [DateInterval], shifts: [ShiftFact]) -> Bool {
        return slots.allSatisfy { (slot: DateInterval) -> Bool in shifts.contains { $0.activity == .work && $0.start == slot.start && $0.end == slot.end } }
    }

    // MARK: Textes

    static func title(_ slots: [DateInterval], calendar: Calendar) -> String {
        if slots.count == 1, let one = slots.first {
            return "\(DonneesText.capitalized(DonneesText.dayTitle(one.start, calendar: calendar))), \(Formatting.clock(one.start, calendar: calendar)) à \(Formatting.clock(one.end, calendar: calendar))"
        }
        return "\(slots.count) créneaux, \(ContractHoursText.hours(Int(slots.reduce(0) { $0 + $1.duration }) / 60))"
    }
}
