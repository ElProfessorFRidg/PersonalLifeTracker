import XCTest
@testable import PersonalLifeTracker

/// Lundi 16 novembre 2026 en UTC. Les valeurs attendues sont comptées à la main.
final class LexiqueTests: XCTestCase {
    private let cal: Calendar = TestCalendar.utc

    private func at(_ offset: Int, _ hour: Double) -> Date {
        return nov16(0, 0).addingTimeInterval(Double(offset) * 86_400 + hour * 3600)
    }

    private func weekday(_ offset: Int) -> Int { return cal.component(.weekday, from: at(offset, 12)) }

    private func taf(_ offset: Int, _ from: Double, _ to: Double, _ activity: ActivityType = .work) -> SessionFact {
        return SessionFact(activity: activity, start: at(offset, from), end: at(offset, to))
    }

    private func shift(_ offset: Int, _ from: Double, _ to: Double) -> ShiftFact { return ShiftFact(start: at(offset, from), end: at(offset, to)) }

    private func plain(_ text: String) -> String { return text.replacingOccurrences(of: "\u{00A0}", with: " ") }

    private func fact(_ id: String, _ facts: AppFacts, now: Date) -> Fait? {
        return Habitudes(facts: facts, now: now, calendar: cal).flatMap { (h: Habitudes) -> Fait? in Lexique.themes.first(where: { $0.id == id })?.fact(h) }
    }

    /// Treize semaines, du 17 août au 15 novembre : un samedi soir sur deux et un dimanche sur quatre.
    private var weekender: AppFacts {
        var sessions: [SessionFact] = []
        for week in 0..<13 {
            let monday: Int = (week - 13) * 7
            sessions.append(taf(monday + 1, 9, 12))
            if week % 2 == 0 { sessions.append(taf(monday + 5, 17, 22)) }
            if week % 4 == 0 { sessions.append(taf(monday + 6, 10, 14)) }
        }
        return AppFacts(sessions: sessions, base: .exact)
    }

    // MARK: Chiffres

    /// Semaines 0, 2, 4, 6, 8, 10, 12 : 7 samedis soir sur 13, 54 %. Semaines 0, 4, 8, 12 : 4 dimanches sur 13, 31 %.
    func testWeekendSharesAreCounted() {
        guard let h = Habitudes(facts: weekender, now: at(5, 15), calendar: cal) else { return XCTFail("pas d'habitudes") }
        // Samedi 21 : la semaine en cours a cinq jours de plus, sans samedi. Le 17 août et les quatre jours suivants sont sortis des trois mois.
        XCTAssertEqual(h.evenings(7), Part(count: 7, total: 13))
        XCTAssertEqual(h.evenings(7).percent, 54)
        XCTAssertEqual(h.evenings(7).rest, 46)
        XCTAssertEqual(h.share(1), Part(count: 4, total: 13))
        XCTAssertEqual(h.share(1).percent, 31)
        // Un week-end est complet quand ni le samedi ni le dimanche n'ont de taf : les six semaines impaires.
        XCTAssertEqual(h.weekends, Part(count: 6, total: 13))
        XCTAssertEqual(fact("samediSoir", weekender, now: at(5, 15))?.values["p"], "54")
        XCTAssertEqual(fact("samediSoir", weekender, now: at(5, 15))?.moment, .week)
        XCTAssertEqual(fact("samediSoir", weekender, now: at(2, 15))?.moment, .off)
    }

    /// Le samedi, ce qui sort en premier parle du samedi.
    func testSaturdayTalksAboutSaturday() {
        let lines: [String] = Lexique.lines(facts: weekender, now: at(5, 15), calendar: cal).map { plain($0) }
        XCTAssertTrue(lines.contains("54 % de tes samedis soir, t'as pas pu sortir."), lines.joined(separator: "\n"))
        for day in [5, 12, 19] {
            var facts: AppFacts = weekender
            facts.sessions += (0..<20).filter { $0 % 7 == 1 && $0 < day }.map { taf($0, 9, 12) }
            for hour in [8.0, 15, 22] {
                let first: String = Lexique.lines(facts: facts, now: at(day, hour), calendar: cal).first ?? ""
                XCTAssertTrue(first.lowercased().contains("samedi") || first.lowercased().contains("week-end"), first)
            }
        }
    }

    /// Un congé et un jour prévu sans réponse ne sont ni du repos ni du taf.
    func testLeaveAndUnansweredDaysAreLeftOut() {
        var facts: AppFacts = weekender
        facts.leaves = [LeaveFact(startDay: at(-3, 0), endDay: at(-2, 0), kind: "paid")]
        facts.shifts = [shift(-4, 9, 12)]
        guard let h = Habitudes(facts: facts, now: at(0, 10), calendar: cal) else { return XCTFail("pas d'habitudes") }
        XCTAssertEqual(h.days.suffix(4).map { $0.kind }, [.unknown, .unknown, .taf, .taf])
        // Du 1er au 15 novembre : taf le 3, le 10, le 14 au soir et le 15, congé le 13, le 12 sans réponse. Le 14 était posé mais il y a eu du taf : c'est du taf. Le 1er est un dimanche sans taf.
        XCTAssertEqual(h.rests(since: makeDate(cal, 2026, 11, 1, 0, 0)), 15 - 4 - 2)
    }

    func testNothingIsSaidWithoutEnoughData() {
        XCTAssertEqual(Lexique.lines(facts: AppFacts(), now: at(0, 10), calendar: cal), [])
        let few: AppFacts = AppFacts(sessions: (1...8).map { taf(-$0, 9, 12) }, base: .exact)
        XCTAssertEqual(Lexique.lines(facts: few, now: at(0, 10), calendar: cal), [])
    }

    /// Sans planning, un samedi vide veut peut-être dire « pas rempli » : pas de « samedi soir de libre ».
    func testAFreeEveningNeedsAPlanning() {
        XCTAssertNil(fact("samediSoirLibre", weekender, now: at(5, 15)))
        var facts: AppFacts = weekender
        facts.shifts = [shift(8, 9, 12)]
        XCTAssertEqual(fact("samediSoirLibre", facts, now: at(5, 15))?.values["q"], "46")
        facts.shifts = [shift(5, 17, 22), shift(8, 9, 12)]
        XCTAssertNil(fact("samediSoirLibre", facts, now: at(5, 15)))
    }

    /// Cinq jours de suite avant aujourd'hui, et du taf aujourd'hui : six.
    func testStreakCountsTodayOnlyWhenItIsTaken() {
        var facts: AppFacts = weekender
        facts.sessions = (facts.sessions.filter { $0.start < at(-6, 0) } + (1...5).map { taf(-$0, 9, 12) }).sorted { $0.start < $1.start }
        XCTAssertNil(fact("suite", facts, now: at(0, 8)))
        facts.shifts = [shift(0, 18, 21)]
        XCTAssertEqual(fact("suite", facts, now: at(0, 8))?.values["n"], "6")
    }

    /// Bosser de nuit, ce n'est ni une grasse mat ni un dîner raté.
    func testNightsAreNotLieIns() {
        let facts: AppFacts = AppFacts(sessions: (-60..<0).filter { weekday($0) >= 4 }.map { taf($0, 21, 29) }, base: .exact)
        XCTAssertNil(fact("grasseMat", facts, now: at(0, 15)))
        XCTAssertNil(fact("soirs", facts, now: at(0, 15)))
        XCTAssertNotNil(fact("nuits", facts, now: at(0, 15)))
    }

    // MARK: Phrases

    func testThereAreBetween150And200Phrases() {
        let all: [String] = Lexique.themes.flatMap { $0.phrases }
        XCTAssertEqual(all.count, Lexique.count)
        XCTAssertEqual(Set(all).count, all.count, "une phrase est écrite deux fois")
        XCTAssertEqual(Set(Lexique.themes.map { $0.id }).count, Lexique.themes.count)
        XCTAssertGreaterThanOrEqual(all.count, 150)
        XCTAssertLessThanOrEqual(all.count, 200)
    }

    /// Des vies très différentes, regardées à toute heure : chaque thème finit par être vrai, et chaque phrase se lit bien.
    private var lives: [AppFacts] {
        func life(_ day: (Int, Int) -> [SessionFact], shifts: [ShiftFact] = []) -> AppFacts {
            return AppFacts(sessions: (-400..<14).flatMap { day($0, weekday($0)) }.sorted { $0.start < $1.start }, shifts: shifts, base: .exact)
        }
        let ahead: [ShiftFact] = [0, 1, 2, 3, 4, 7, 8, 14, 16, 21].map { shift($0, 18, 22) }
        return [
            // Lycée la semaine, resto le week-end jusqu'à tard.
            life({ (d: Int, w: Int) -> [SessionFact] in
                (w >= 2 && w <= 5 ? [self.taf(d, 8, 12, .education)] : []) + (w == 6 || w == 7 || w == 1 || w == 4 ? [self.taf(d, 18, w == 7 ? 23.5 : 22.5)] : [])
            }, shifts: ahead),
            // Lève-tôt, du lundi au vendredi, avec une fermeture de temps en temps.
            life({ (d: Int, w: Int) -> [SessionFact] in w >= 2 && w <= 6 ? [d % 6 == 0 ? self.taf(d, 13, 21) : self.taf(d, d % 7 == 0 ? 5.5 : 6, 14)] : [] }, shifts: ahead),
            // Presque tous les jours, longues journées.
            life({ (d: Int, w: Int) -> [SessionFact] in w == 2 && d % 5 != 0 ? [] : [self.taf(d, d % 3 == 0 ? 8.5 : 11, d % 3 == 0 ? 18.5 : 21.5)] }),
            // Nuits du jeudi au samedi.
            life({ (d: Int, w: Int) -> [SessionFact] in w >= 5 ? [self.taf(d, 19, 25)] : [] }, shifts: [shift(1, 9, 12), shift(20, 9, 12)]),
            // Vraies nuits, finies au petit matin.
            life({ (d: Int, w: Int) -> [SessionFact] in w >= 4 ? [self.taf(d, 21, 29)] : [] }, shifts: ahead),
            // Horaires en zigzag, deux ou trois jours par semaine, moins ces derniers temps.
            life({ (d: Int, w: Int) -> [SessionFact] in
                (w == 3 || w == 4 || (w == 7 && d % 4 == 0)) && (d < -17 || w == 3) ? [self.taf(d, 9 + Double(abs(d) % 9), 13 + Double(abs(d) % 9))] : []
            }, shifts: [shift(4, 9, 12), shift(20, 9, 12)]),
            // Une vie calme : deux après-midi, et une longue coupure.
            life({ (d: Int, w: Int) -> [SessionFact] in
                (w == 3 || w == 5) && !(d > -40 && d < -20) || d == -31 || d == 4 ? [self.taf(d, 14, 17)] : []
            }, shifts: [shift(1, 14, 17), shift(4, 14, 17), shift(30, 14, 17)]),
            // Plus de taf ce mois-ci, un samedi soir et un vendredi soir sur deux.
            life({ (d: Int, w: Int) -> [SessionFact] in
                (w == 6 || w == 7) && (abs(d) / 7 % 2 == 0 || d > -16) || (d > -16 && w == 2) ? [self.taf(d, 17, 22)] : []
            }, shifts: [shift(20, 9, 12)])
        ]
    }

    /// Du lundi au vendredi en journée : « 100 % de tes mardis au taf » et « 28 soirs libres » n'apprennent rien.
    func testAnOfficeWeekIsNotNews() throws {
        let sessions: [SessionFact] = (-80..<0).flatMap { (d: Int) -> [SessionFact] in (2...6).contains(weekday(d)) ? [taf(d, 9, 16)] : [] }
        let shifts: [ShiftFact] = (0..<14).compactMap { (d: Int) -> ShiftFact? in (2...6).contains(weekday(d)) ? shift(d, 9, 16) : nil }
        let facts: AppFacts = AppFacts(sessions: sessions, shifts: shifts, base: .exact)
        for offset in 0..<7 {
            for id in ["jourPris", "soirsLibres", "finTot"] { XCTAssertNil(fact(id, facts, now: at(offset, 18.5)), "\(id) à J+\(offset)") }
        }
    }

    /// Que des nuits de week-end : lui dire de réclamer un week-end, ou de faire la sieste dimanche, tomberait à côté.
    func testAWeekendNightJobIsNotTold() throws {
        let sessions: [SessionFact] = (-80..<0).flatMap { (d: Int) -> [SessionFact] in weekday(d) == 6 || weekday(d) == 7 ? [taf(d, 22, 30)] : [] }
        let shifts: [ShiftFact] = (0..<14).compactMap { (d: Int) -> ShiftFact? in weekday(d) == 6 || weekday(d) == 7 ? shift(d, 22, 30) : nil }
        let facts: AppFacts = AppFacts(sessions: sessions, shifts: shifts, base: .exact)
        for offset in 0..<7 {
            for id in ["weekendJamais", "dimancheLibre"] { XCTAssertNil(fact(id, facts, now: at(offset, 18.5)), "\(id) à J+\(offset)") }
        }
    }

    /// Un mois à 8 h pile, badge à 7 h 56 : ni « avant 8 h », ni « record », ni « en 3 mois ».
    func testASeasonOfSameMorningsHasNoRecord() throws {
        let sessions: [SessionFact] = (-27..<0).flatMap { (d: Int) -> [SessionFact] in weekday(d) == 5 || weekday(d) == 1 ? [] : [taf(d, 7.93, 12), taf(d, 16.5, 20.4)] }
        let facts: AppFacts = AppFacts(sessions: sessions, base: .exact)
        for id in ["matins", "plusTot", "plusTard"] { XCTAssertNil(fact(id, facts, now: at(0, 9)), id) }
        let h: Habitudes = try XCTUnwrap(Habitudes(facts: facts, now: at(0, 9), calendar: cal))
        XCTAssertEqual(h.spanText, "4 semaines")
        XCTAssertFalse(Lexique.lines(h).contains { $0.contains("3 mois") })
    }

    func testEveryPhraseIsReachedAndFollowsTheHouseRules() {
        let banned: Set<String> = ["vous", "votre", "vos", "prêt", "prête", "content", "contente", "fatigué", "fatiguée", "seul", "seule", "motivé", "motivée",
                                   "retard", "oublié", "dommage", "enfin", "série"]
        var reached: Set<String> = []
        for life in lives {
            for offset in 0..<14 {
                for hour in [6.5, 9, 12.5, 16.5, 18.5, 23] {
                    // Rien d'enregistré après l'heure regardée.
                    var facts: AppFacts = life
                    facts.sessions = life.sessions.filter { ($0.end ?? $0.start) <= at(offset, hour) }
                    guard let h = Habitudes(facts: facts, now: at(offset, hour), calendar: cal) else { return XCTFail("pas d'habitudes") }
                    for theme in Lexique.themes where theme.fact(h) != nil { reached.insert(theme.id) }
                    let lines: [String] = Lexique.lines(h)
                    XCTAssertEqual(Set(lines).count, lines.count)
                    for text in lines {
                        XCTAssertLessThanOrEqual(text.count, 76, text)
                        XCTAssertFalse(text.contains("{") || text.contains("}"), text)
                        XCTAssertTrue(text.hasSuffix(".") || text.hasSuffix("?"), text)
                        XCTAssertFalse(text.contains("\u{2014}") || text.contains("\u{2013}"), text)
                        XCTAssertNil(text.range(of: "[0-9] (%|h\\b)", options: .regularExpression), text)
                        XCTAssertNil(plain(text).range(of: "(^|[^0-9,])[01] (jours|fois|samedis|dimanches|soirs|matins|week-ends|films|nuits)\\b", options: .regularExpression), text)
                        let words: Set<String> = Set(text.lowercased().split(whereSeparator: { !$0.isLetter }).map { String($0) })
                        XCTAssertTrue(words.isDisjoint(with: banned), text)
                    }
                }
            }
        }
        XCTAssertEqual(Lexique.themes.map { $0.id }.filter { !reached.contains($0) }, [], "jamais vrai")
    }

    // MARK: Accueil

    func testHabitsTakeTurnsWithTheMoment() {
        var i: MotsInput = MotsInput(now: nov16(10, 0), calendar: cal)
        let own: [String] = AccueilMots.lines(.nothing, i)
        i.lexique = ["A.", "B."]
        // Le 16 novembre est le jour 9 450, divisible par 3 : le moment ouvre.
        XCTAssertEqual(Array(AccueilMots.lines(.nothing, i).prefix(4)), [own[0], "A.", own[1], "B."])
        XCTAssertEqual(AccueilMots.count(i), own.count + 2)
        i.now = nov17(10, 0)
        XCTAssertEqual(AccueilMots.phrase(i), "A.")
    }

    /// Rien de léger un jour d'arrêt, un jour difficile, ou quand une arrivée attend sa réponse. Et une session qui commence passe avant.
    func testHabitsStayQuietWhenItMatters() {
        var i: MotsInput = MotsInput(now: nov17(10, 0), calendar: cal)
        i.lexique = ["A."]
        i.isRough = true
        XCTAssertFalse(AccueilMots.lines(AccueilMots.moment(i), i).contains("A."))
        i.isRough = false
        i.leave = LeaveFact(startDay: nov17(0, 0), endDay: nov17(0, 0), kind: "sick")
        XCTAssertFalse(AccueilMots.lines(AccueilMots.moment(i), i).contains("A."))
        i.leave = nil
        i.running = SessionFact(start: nov17(9, 55), end: nil)
        XCTAssertNotEqual(AccueilMots.phrase(i), "A.")
    }

    /// Du vendredi 22 h au samedi 6 h : le week-end a commencé au taf. Fini à 1 h, il est entier.
    func testAFridayNightTakesTheWeekend() throws {
        func nights(_ end: Double) -> AppFacts {
            return AppFacts(sessions: (1...8).map { taf(-7 * $0 + 4, 22, end) }.sorted { $0.start < $1.start }, base: .exact)
        }
        let busy: Habitudes = try XCTUnwrap(Habitudes(facts: nights(30), now: at(2, 15), calendar: cal))
        XCTAssertEqual(busy.weekends.count, 0)
        XCTAssertNil(fact("weekendSouvent", nights(30), now: at(2, 15)))
        let free: Habitudes = try XCTUnwrap(Habitudes(facts: nights(25), now: at(2, 15), calendar: cal))
        XCTAssertEqual(free.weekends.count, free.weekends.total)
        XCTAssertGreaterThan(free.weekends.total, 0)
    }
}
