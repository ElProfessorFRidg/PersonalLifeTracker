import Foundation

/// Tes réponses pour un contrat. Nil : ce que l'app déduit seule.
struct LeavingChoice: Codable, Equatable {
    var lastDay: Date? = nil
    var leavesEarly: Bool = false
    /// Embauché pendant ses vacances : pas de prime de fin.
    var isHolidayJob: Bool? = nil
    var grossCents: Int? = nil
    var daysLeft: Double? = nil
}

struct LeavingData: Codable, Equatable {
    var choices: [String: LeavingChoice] = [:]

    static func load() -> LeavingData {
        let file: JSONFileStore<LeavingData> = ArgentStore.file("leaving_job")
        return file.load(defaultValue: LeavingData())
    }

    func save() {
        let file: JSONFileStore<LeavingData> = ArgentStore.file("leaving_job")
        file.save(self)
    }
}

/// Ce qui tombe avec la dernière paie. Tout en brut.
struct LeavingPay: Equatable {
    let wageCents: Int
    let bonusCents: Int
    let leaveCents: Int

    var totalCents: Int { return wageCents + bonusCents + leaveCents }
}

/// Quitter un job : ce qu'on te doit, le préavis, le message. Pur.
/// Pages lues le 25 décembre 2026 : service-public F40, F803, F24661 et F2883, article L1243-10. À vérifier avec ton contrat.
enum LeavingJob {
    static let endSource: ContratSource = ContratSource(title: "Fin d'un CDD (service-public F40)", url: "https://www.service-public.gouv.fr/particuliers/vosdroits/F40")
    static let leaveSource: ContratSource = ContratSource(title: "Congés non pris (service-public F24661)", url: "https://www.service-public.gouv.fr/particuliers/vosdroits/F24661")
    static let resignSource: ContratSource = ContratSource(title: "Démission (service-public F2883)", url: "https://www.service-public.gouv.fr/particuliers/vosdroits/F2883")

    /// Un contrat qui a une fin : partir avant change ce qui est dû.
    static func hasTerm(_ kind: ContractKind) -> Bool { return kind != .cdi && kind != .autre }

    /// CDD et intérim menés au bout. Saisonnier, alternance et stage : non.
    static func bonusPercent(kind: ContractKind, choice: LeavingChoice, isHolidayJob: Bool) -> Int {
        guard kind == .cdd || kind == .interim, !choice.leavesEarly else { return 0 }
        return kind == .cdd && isHolidayJob ? 0 : ContratLaw.cddEndPercent
    }

    /// Un contrat court posé dans l'été : sans doute un job de vacances. Se corrige d'un toucher.
    static func looksLikeHolidayJob(start: Date, end: Date, calendar: Calendar) -> Bool {
        let first: Int = calendar.component(.month, from: start)
        let last: Int = calendar.component(.month, from: end)
        let days: Int = calendar.dateComponents([.day], from: start, to: end).day ?? 999
        return days >= 0 && days <= 75 && first >= 6 && last <= 9
    }

    /// Les congés : un dixième de tout le brut, prime de fin comprise, pour la part des jours pas prise.
    static func pay(wageCents: Int, grossCents: Int, bonusPercent: Int, acquired: Double, left: Double) -> LeavingPay {
        let bonus: Int = Int((Double(grossCents * bonusPercent) / 100).rounded())
        let share: Double = acquired > 0 ? min(1, max(0, left / acquired)) : 0
        let leave: Int = Int((Double(grossCents + bonus) / 10 * share).rounded())
        return LeavingPay(wageCents: wageCents, bonusCents: bonus, leaveCents: leave)
    }

    /// Le brut du contrat entre deux dates : tes heures connues, et les heures du contrat là où l'app ne sait pas.
    static func grossCents(known: Int, unknownDays: Int, weeklyHours: Double, hourlyGross: Double) -> Int {
        return known + Int((Double(max(0, unknownDays)) / 7 * weeklyHours * hourlyGross * 100).rounded())
    }

    /// Jours d'un intervalle que l'app ne connaît pas : avant ta première session, et après maintenant.
    static func unknownDays(from: Date, to: Date, firstKnown: Date?, now: Date, calendar: Calendar) -> Int {
        func days(_ a: Date, _ b: Date) -> Int { return max(0, calendar.dateComponents([.day], from: calendar.startOfDay(for: a), to: calendar.startOfDay(for: b)).day ?? 0) }
        guard let first = firstKnown, first < to else { return days(from, to) }
        let before: Int = days(from, min(first, to))
        // Une première semaine sans taf ne manque pas : le contrat a pu commencer un lundi, et toi le samedi.
        return (before >= 7 ? before : 0) + days(max(now, from), to)
    }

    /// Jours de congé gagnés sur tout le contrat, et ceux déjà pris.
    static func leaveDays(contract: ContractFact, lastDay: Date, leaves: [LeaveFact], params: LeaveParameters, calendar: Calendar) -> (acquired: Double, left: Double) {
        let span: LeaveSpan = LeaveSpan(start: contract.start, end: lastDay)
        var acquired: Double = 0
        var day: Date = contract.start
        for _ in 0..<12 where day <= lastDay {
            let period: LeavePeriod = LeaveRules.referencePeriod(containing: day, startMonth: params.referenceStartMonth, calendar: calendar)
            acquired += LeaveRules.acquiredDays(spans: [span], period: period, asOf: lastDay, params: params, calendar: calendar)
            day = LeaveRules.addDays(1, to: period.end, calendar: calendar)
        }
        let taken: Int = leaves.reduce(0) { (sum: Int, leave: LeaveFact) -> Int in
            let kind: LeaveKindChoice = LeaveKindChoice.from(raw: leave.kind)
            if !kind.consumesBalance { return sum }
            return sum + LeaveRules.countedDays(of: LeaveRange(start: leave.startDay, end: leave.endDay, kind: kind), from: contract.start, to: lastDay,
                                                unit: params.unit, skipsHolidays: params.skipsHolidays, calendar: calendar)
        }
        return (acquired, max(0, acquired - Double(taken)))
    }

    /// CDD quitté pour un CDI : un jour ouvré par semaine de contrat, deux semaines au plus.
    static func noticeDays(start: Date, end: Date, calendar: Calendar) -> Int {
        let days: Int = (calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: end)).day ?? 0) + 1
        return min(10, max(0, days / 7))
    }

    /// Le message à envoyer, prêt. Un CDD mené au bout s'arrête tout seul : rien à écrire.
    static func letter(kind: ContractKind, choice: LeavingChoice, lastDay: Date, name: String, calendar: Calendar) -> String? {
        let day: String = DonneesText.day(lastDay, calendar: calendar)
        let end: String = name.isEmpty ? "" : "\n\(name)"
        if !hasTerm(kind) {
            return "Bonjour,\n\nJe vous informe de ma démission. Mon dernier jour de travail sera le \(day), sous réserve du préavis prévu.\n\n"
                + "Merci de me préparer mon certificat de travail, mon solde de tout compte et mon attestation France Travail.\n\nBonne journée," + end
        }
        guard kind == .cdd, choice.leavesEarly else { return nil }
        return "Bonjour,\n\nJ'ai une embauche en CDI et je souhaite mettre fin à mon CDD. Mon dernier jour de travail serait le \(day), préavis compris. "
            + "Vous trouverez le justificatif avec ce message.\n\n"
            + "Merci de me préparer mon certificat de travail, mon solde de tout compte et mon attestation France Travail.\n\nBonne journée," + end
    }
}
