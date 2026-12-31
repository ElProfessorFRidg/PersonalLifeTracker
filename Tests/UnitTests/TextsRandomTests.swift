import XCTest
@testable import PersonalLifeTracker

/// Des vies tirées au hasard (toujours les mêmes) : chaque texte que l'app en tire doit se lire sans faute.
final class TextsRandomTests: XCTestCase {

    private struct Dice: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state ^ (state >> 33)
        }
    }

    private let cal: Calendar = TestCalendar.paris

    /// Six mois de taf et de cours, des trous, des nuits, un congé, parfois un contrat court, une session en cours.
    private func life(_ dice: inout Dice) -> (facts: AppFacts, now: Date) {
        let day: Date = makeDate(cal, 2026, Int.random(in: 1...12, using: &dice), Int.random(in: 1...28, using: &dice), 0, 0)
        let now: Date = day.addingTimeInterval(Double(Int.random(in: 0..<1_440, using: &dice) * 60))
        var facts: AppFacts = AppFacts()
        facts.base = Bool.random(using: &dice) ? .fullHours : .exact
        let shop: PlaceFact = PlaceFact(name: "Supérette du Canal", type: .taf)
        let school: PlaceFact = PlaceFact(name: "Fac de lettres", type: .cours)
        let boss: EmployerFact = EmployerFact(name: "Supérette du Canal")
        facts.places = [shop, school]
        facts.employers = [boss]
        let past: Int = [1, 3, 9, 40, 180].randomElement(using: &dice)!
        func at(_ offset: Int, _ minute: Int) -> Date {
            let base: Date = cal.date(byAdding: .day, value: offset, to: day)!
            return cal.date(bySettingHour: minute / 60 % 24, minute: minute % 60, second: 0, of: base)!
        }
        if Int.random(in: 0..<6, using: &dice) > 0 {
            let kind: ContractKind = [.cdi, .cdd, .stage].randomElement(using: &dice)!
            let end: Date? = kind == .cdi ? nil : at(Int.random(in: -3...60, using: &dice), 0)
            let one: ContractFact = ContractFact(kind: kind, start: at(-past, 0), end: end, weeklyHours: [5, 10, 13.5, 20, 35].randomElement(using: &dice)!, employerID: boss.id, employerName: boss.name, placeIDs: [shop.id])
            facts.contracts = [one]
            if Bool.random(using: &dice) { facts.rates = [RateFact(contractID: one.id, effective: at(-past, 0), hourlyGross: 12.31)] }
        }
        let rhythm: Int = Int.random(in: 1...7, using: &dice)
        for offset in -past...14 where Int.random(in: 0..<7, using: &dice) < rhythm {
            let start: Date = at(offset, Int.random(in: 24...88, using: &dice) * 15)
            let end: Date = start.addingTimeInterval(Double(Int.random(in: 4...36, using: &dice) * 900))
            let isWork: Bool = Int.random(in: 0..<4, using: &dice) > 0
            let place: PlaceFact = isWork ? shop : school
            if Bool.random(using: &dice) || offset > 0 { facts.shifts.append(ShiftFact(start: start, end: end, activity: isWork ? .work : .education, placeID: place.id, employerID: isWork ? boss.id : nil)) }
            guard start < now, facts.sessions.last.map({ $0.end != nil && $0.end! <= start }) ?? true else { continue }
            facts.sessions.append(SessionFact(activity: isWork ? .work : .education, start: start, end: end <= now ? end : nil, isConfirmed: Int.random(in: 0..<9, using: &dice) > 0, placeID: place.id, placeName: place.name))
        }
        if Bool.random(using: &dice) {
            let first: Int = Int.random(in: -8...12, using: &dice)
            facts.leaves = [LeaveFact(startDay: at(first, 0), endDay: at(first + Int.random(in: 0...9, using: &dice), 0), kind: ["paid", "sick", "unpaid", "holiday", "family"].randomElement(using: &dice)!)]
        }
        facts.shifts.sort { $0.start < $1.start }
        return (facts, now)
    }

    /// Tous les textes d'une valeur, où qu'ils soient rangés.
    private func texts(_ value: Any, _ depth: Int = 0) -> [String] {
        if let text = value as? String { return [text] }
        if value is Date || value is UUID || depth > 6 { return [] }
        return Mirror(reflecting: value).children.flatMap { texts($0.value, depth + 1) }
    }

    private static let faults: [String] = [
        "\\b[01] (?:jours|heures|sessions|fois de suites|nuits|semaines|créneaux|dimanches|samedis|services|minutes)\\b", "  ", " ,", " \\.(?!\\w)", "\\.\\.(?!\\.)", ",,", "\\bde (?:août|avril|octobre)\\b",
        "\\b(?:nan|inf|nil|null)\\b", "Optional", "\\{\\w+\\}", "\u{2014}", "(?<![\\w)])-\\d", "\\b1 h 00\\b", "\\bà le\\b", "\\bde le\\b", "\\bde les\\b", "\\bque il\\b", "^\\s", "\\s$", "\\bdans 0\\b", "\\bEncore 0\\b", "(?i)\\b(?!nous|vous)(\\w{2,}) \\1\\b", "(?<![\\d,.:])\\b1 (?!fois|mois|h\\b)\\p{L}+s\\b", "\\b0 min\\b",
    ]

    private func fault(in text: String) -> String? {
        let flat: String = text.replacingOccurrences(of: "\u{00A0}", with: " ").replacingOccurrences(of: "\u{202F}", with: " ")
        return TextsRandomTests.faults.first { flat.range(of: $0, options: .regularExpression) != nil }
    }

    private let questions: [String] = [
        "combien j'ai bossé cette semaine", "combien j'ai bossé ce mois-ci", "combien j'ai bossé hier", "combien j'ai gagné ce mois-ci", "je vais gagner combien ce mois-ci", "je bosse quand", "je bosse demain",
        "je bosse samedi", "je bosse ce week-end", "je finis à quelle heure", "je finis dans combien de temps", "il me reste combien d'heures cette semaine", "il me manque combien d'heures", "combien d'heures sup ce mois-ci",
        "mon prochain jour de repos", "c'est quand mon dernier jour", "mon contrat finit quand", "ça fait combien de temps que je bosse là", "ma plus grosse semaine", "ma plus grosse journée", "je bosse combien de dimanches",
        "combien de jours j'ai bossé ce mois-ci", "j'ai bossé quels jours la semaine dernière", "plus que le mois dernier", "combien j'ai bossé en tout", "combien j'ai bossé cette année", "je me couche à quelle heure",
        "je me lève à quelle heure demain", "je suis libre quand", "mon prochain week-end libre", "combien de congés il me reste", "raconte ma journée", "raconte hier", "en moyenne je bosse combien", "c'est quoi mon planning",
        "je bosse combien la semaine prochaine", "je peux partir", "je pars quand", "combien d'heures de cours cette semaine", "c'est quand la prochaine fermeture", "combien d'heures de nuit ce mois-ci", "je finis tard cette semaine",
        "je peux bosser plus cette semaine", "combien je gagne par heure", "combien je gagne cette semaine", "j'ai combien de jours de repos cette semaine", "je bosse le 1er janvier", "j'ai bossé combien de jours d'affilée",
    ]

    func testEveryTextReadsWell() {
        var dice: Dice = Dice(state: 20_261_228)
        var found: Set<String> = []
        var count: Int = 0
        let rounds: Int = ProcessInfo.processInfo.environment["TEXTS_ROUNDS"].flatMap { Int($0) } ?? 40
        for round in 0..<rounds {
            let (facts, now) = life(&dice)
            var said: [(String, [String])] = [
                ("phrases", Lexique.lines(facts: facts, now: now, calendar: cal)),
                ("chiffre", texts(ChiffreDuJourRules.all(facts: facts, now: now, calendar: cal))),
                ("trophées", texts(Trophees.all(facts: facts, now: now, calendar: cal))),
                ("à venir", texts(UpcomingRules.events(UpcomingInput(now: now, calendar: cal, planned: facts.shifts, leaves: facts.leaves, contractEnd: facts.contracts.first?.end)).map { ($0.title, $0.detail) })),
                ("jours", UpcomingRules.days(UpcomingInput(now: now, calendar: cal, planned: facts.shifts, leaves: facts.leaves)).map { UpcomingRules.spoken($0, calendar: cal) }),
                ("rappels", texts(RetroRules.reminders(facts: facts, announcesWeek: true, now: now, calendar: cal).map { ($0.title, $0.body) })),
                ("tuiles", texts([OutilsValues.contractHours(facts: facts, now: now, calendar: cal), OutilsValues.endOfDay(facts: facts, now: now, calendar: cal), OutilsValues.nextWeekLoad(facts: facts, now: now, calendar: cal),
                                  OutilsValues.nextLeave(facts: facts, now: now, calendar: cal), OutilsValues.contractEnd(facts: facts, now: now, calendar: cal), OutilsValues.monthEnd(facts: facts, now: now, calendar: cal),
                                  OutilsValues.toConfirm(facts: facts), OutilsValues.daysInARow(facts: facts, now: now, calendar: cal), OutilsValues.experience(facts: facts, now: now, calendar: cal)])),
            ]
            for spot in SmartSpot.allCases {
                let active: Set<String> = Set(ModuleCatalog.optionalModules().map { $0.id })
                said.append(("pour toi", SmartPicks.list(spot: spot, facts: facts, nudges: [], context: SmartContext(active: active), now: now, calendar: cal).flatMap { [$0.title, $0.reason] }))
            }
            for (kind, interval) in RetroRules.offered(now: now, calendar: cal) {
                if let retro = RetroRules.make(kind, interval: interval, facts: facts, gross: nil, now: now, calendar: cal) { said.append(("récap", texts(retro.pages))) }
            }
            if let contract = facts.contracts.first, let retro = RetroRules.make(contract: contract, facts: facts, gross: nil, now: now, calendar: cal) { said.append(("récap de contrat", texts(retro.pages))) }
            let talk: WorkMessageFacts = WorkMessageFacts.make(facts: facts, boss: "Karim", me: "Léa", now: now, calendar: cal)
            for kind in WorkMessageKind.allCases {
                for formal in [true, false] {
                    said.append(("message \(kind.rawValue)", [WorkMessage.text(kind, facts: talk, formal: formal, delay: 15, day: now.addingTimeInterval(4 * 86_400), now: now, calendar: cal)]))
                }
            }
            let nudges: [ModuleNudge?] = [HoursRaise.nudge(facts, now: now, calendar: cal), SickPay.nudge(facts, now: now, calendar: cal), ClosedHolidays.nudge(facts, now: now, calendar: cal),
                                          JobPerks.nudge(facts, data: JobPerksData(), birth: nil, now: now, calendar: cal), Appointments.nudge(facts: facts, now: now, calendar: cal)]
            said.append(("propositions", nudges.compactMap { $0 }.flatMap { [$0.title, $0.message] }))
            said.append(("brief", QuoBriefRules.reminders(facts: facts, settings: QuoBriefSettings(), now: now, calendar: cal).flatMap { [$0.title, $0.body] }))
            if let story = QuoDayStory.story(day: now, facts: facts, calendar: cal) { said.append(("journée", [story])) }
            if let contract = facts.contracts.first {
                said.append(("droits", texts(JobPerks.list(contract: contract, facts: facts, birth: nil, nets: [], now: now, calendar: cal).map { ($0.value, $0.detail) })))
                for kind in JobPerkKind.allCases { said.append(("courrier", [JobPerks.message(kind, contract: contract, formal: true, name: "Léa", calendar: cal)].compactMap { $0 })) }
            }
            for question in questions {
                let answer: AskAnswer = AskRules.answer(question, facts: facts, now: now, calendar: cal, netRatio: 79, money: { "\(Int($0)) €" })
                said.append((question, [answer.text] + [answer.basis].compactMap { $0 }))
            }
            for (source, list) in said {
                for text in list {
                    count += 1
                    if let rule = fault(in: text) { found.insert("\(round) \(source) [\(rule)] : \(text)") }
                }
            }
        }
        XCTAssertGreaterThan(count, rounds * 100)
        XCTAssertEqual(found.sorted().prefix(ProcessInfo.processInfo.environment["TEXTS_ROUNDS"] == nil ? 20 : 4_000).joined(separator: "\n"), "")
    }
}
