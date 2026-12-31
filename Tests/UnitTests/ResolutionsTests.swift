import XCTest
@testable import PersonalLifeTracker

final class ResolutionsTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    /// Mercredi 13 janvier 2027.
    private var now: Date { return makeDate(cal, 2027, 1, 13, 18, 0) }
    private var newYear: Date { return makeDate(cal, 2027, 1, 1, 0, 0) }

    private func work(_ month: Int, _ day: Int, _ from: Int = 10, _ to: Int = 14, year: Int = 2027) -> SessionFact {
        return SessionFact(activity: .work, start: makeDate(cal, year, month, day, from, 0), end: makeDate(cal, year, month, day, to, 0), placeID: nil)
    }

    private func shift(_ month: Int, _ day: Int, _ from: Int = 10, _ to: Int = 14) -> ShiftFact {
        return ShiftFact(start: makeDate(cal, 2027, month, day, from, 0), end: makeDate(cal, 2027, month, day, to, 0), activity: .work)
    }

    private func current(_ one: Resolution, _ facts: AppFacts, at date: Date? = nil) -> ResolutionPeriod {
        let when: Date = date ?? now
        return Resolutions.current(one, past: Resolutions.Past(facts: facts, now: when, calendar: cal), now: when, calendar: cal)
    }

    func testSundaysAreCountedAndThePlanningWarns() {
        var facts: AppFacts = AppFacts()
        facts.sessions = [work(1, 3), work(1, 10), work(1, 11)]
        facts.shifts = [shift(1, 17)]
        let two: Resolution = Resolution(kind: .sundays, target: 2, start: newYear)
        let period: ResolutionPeriod = current(two, facts)
        XCTAssertEqual(period.value, 2)
        XCTAssertEqual(period.planned, 1)
        XCTAssertEqual(period.state, .running)
        XCTAssertEqual(Resolutions.warning(two, period), "Ton planning en fait 3")
        XCTAssertEqual(Resolutions.status(two, period, now: now, calendar: cal), "2 sur 2 ce mois-ci")
        XCTAssertEqual(current(Resolution(kind: .sundays, target: 1, start: newYear), facts).state, .missed)
        XCTAssertEqual(Resolutions.nudge(ResolutionsData(items: [two]), facts: facts, now: now, calendar: cal)?.message, "Ton planning en fait 3")
        facts.shifts = []
        XCTAssertNil(Resolutions.nudge(ResolutionsData(items: [two]), facts: facts, now: now, calendar: cal))
    }

    func testAFreeWeekendNeedsBothDays() {
        let one: Resolution = Resolution(kind: .freeWeekends, target: 1, start: newYear)
        var facts: AppFacts = AppFacts()
        facts.sessions = [work(1, 2), work(1, 10)]
        XCTAssertEqual(current(one, facts).value, 0)
        XCTAssertEqual(current(one, facts).state, .running, "Il en reste dans le mois")
        facts.shifts = [shift(1, 16), shift(1, 24), shift(1, 30)]
        XCTAssertEqual(current(one, facts).state, .missed, "Le planning les prend tous")
        facts.sessions = [work(1, 2)]
        XCTAssertEqual(current(one, facts).state, .held)
    }

    func testHoursOfTheWeek() {
        var facts: AppFacts = AppFacts()
        facts.sessions = [work(1, 11, 8, 18)]
        facts.shifts = [shift(1, 15, 8, 18)]
        let cap: Resolution = Resolution(kind: .weeklyHours, target: 15, start: newYear)
        XCTAssertEqual(current(cap, facts).value, 600)
        XCTAssertEqual(Resolutions.warning(cap, current(cap, facts)), "Ton planning monte à \(Formatting.duration(minutes: 1200))")
    }

    func testTakenInDecemberItStartsInJanuary() {
        let december: Date = makeDate(cal, 2026, 12, 26, 11, 0)
        XCTAssertEqual(Resolutions.startDay(now: december, calendar: cal), newYear)
        XCTAssertEqual(Resolutions.startDay(now: now, calendar: cal), cal.startOfDay(for: now))
        let one: Resolution = Resolution(kind: .sundays, target: 1, start: newYear)
        let period: ResolutionPeriod = current(one, AppFacts(), at: december)
        XCTAssertEqual(period.state, .ahead)
        XCTAssertEqual(Resolutions.status(one, period, now: december, calendar: cal), "Commence le 1er janvier")
        XCTAssertEqual(Resolutions.year([one], now: december, calendar: cal), 2027)
    }

    func testAStartedWeekDoesNotCountAgainstYou() {
        // Prise un jeudi : la semaine se finit sans avoir eu ses trois fois.
        var sport: Resolution = Resolution(kind: .own, target: 3, name: "Sport", start: makeDate(cal, 2027, 1, 7, 0, 0))
        let past: Resolutions.Past = Resolutions.Past(facts: AppFacts(), now: now, calendar: cal)
        let week: DateInterval = FactPeriods.week(sport.start, calendar: cal)
        XCTAssertEqual(Resolutions.period(sport, week, past: past, now: now, calendar: cal).state, .off)
        sport.marks = [11, 12, 13].map { makeDate(cal, 2027, 1, $0, 8, 0) }
        XCTAssertEqual(current(sport, AppFacts()).state, .held)
        XCTAssertEqual(Resolutions.status(sport, current(sport, AppFacts()), now: now, calendar: cal), "3 sur 3 cette semaine, tenu")
    }

    func testTheGarlandHasTwelveBulbs() {
        var facts: AppFacts = AppFacts()
        facts.sessions = [work(1, 3), work(1, 10), work(3, 7), work(3, 14), work(3, 21)]
        let april: Date = makeDate(cal, 2027, 4, 14, 12, 0)
        let past: Resolutions.Past = Resolutions.Past(facts: facts, now: april, calendar: cal)
        let bulbs: [ResolutionBulb] = Resolutions.bulbs(Resolution(kind: .sundays, target: 2, start: newYear), year: 2027, past: past, now: april, calendar: cal)
        XCTAssertEqual(bulbs.map { $0.light }, [.lit, .lit, .dark, .running] + Array(repeating: ResolutionBulb.Light.ahead, count: 8))
        let weekly: [ResolutionBulb] = Resolutions.bulbs(Resolution(kind: .weeklyHours, target: 3, start: newYear), year: 2027, past: past, now: april, calendar: cal)
        XCTAssertEqual(weekly[1].light, .lit)
        XCTAssertEqual(weekly[1].closed, 4)
        XCTAssertEqual(weekly[2].light, .dark)
        XCTAssertEqual(weekly[3].light, .running)
    }

    func testOffersComeFromWhatYouDo() {
        var facts: AppFacts = AppFacts()
        for month in 10...12 { facts.sessions += [4, 11, 18].map { (day: Int) -> SessionFact in work(month, month == 10 ? day : (month == 11 ? day - 3 : day + 2), year: 2026) } }
        let offers: [Resolutions.Offer] = Resolutions.offers(facts: facts, past: Resolutions.Past(facts: facts, now: now, calendar: cal), now: now, calendar: cal)
        XCTAssertEqual(offers.first, Resolutions.Offer(kind: .sundays, target: 2, basis: "3 par mois en ce moment"))
        XCTAssertEqual(Set(offers.map { $0.kind }).count, offers.count, "Chaque sorte une seule fois")
        let empty: [Resolutions.Offer] = Resolutions.offers(facts: AppFacts(), past: Resolutions.Past(facts: AppFacts(), now: now, calendar: cal), now: now, calendar: cal)
        XCTAssertTrue(empty.allSatisfy { $0.basis == nil })
        XCTAssertEqual(empty.count, 5)
    }

    func testSaidInAPhrase() {
        func read(_ text: String) -> String? { return Resolutions.read(text, now: now, calendar: cal).map { "\(Resolutions.title($0)) \(Resolutions.rhythm($0.kind))" } }
        XCTAssertEqual(read("résolution : 2 dimanches par mois"), "2 dimanches de taf au plus par mois")
        XCTAssertEqual(read("Résolution plus de dimanches"), "Aucun dimanche de taf par mois")
        XCTAssertEqual(read("ma résolution un week-end libre par mois"), "1 week-end libre par mois")
        XCTAssertEqual(read("résolution sport 3 fois par semaine"), "Sport, 3 fois par semaine")
        XCTAssertEqual(read("Résolution : appeler mamie"), "Appeler mamie, 1 fois par semaine")
        XCTAssertEqual(read("résolution 20h de taf max"), "20 h de taf au plus par semaine")
        XCTAssertEqual(read("résolution finir à l'heure"), "Finir à l'heure par mois")
        XCTAssertNil(read("mes résolutions"))
        XCTAssertNil(read("je tiens mes résolutions ?"))
        XCTAssertNil(read("sport demain 18h"))
    }

    func testTickedInAPhrase() {
        let sport: Resolution = Resolution(kind: .own, target: 2, name: "Sport", start: newYear)
        let read: Resolution = Resolution(kind: .own, target: 3, name: "Lire", start: newYear)
        var noted: NotedThings = NotedThings()
        noted.resolutions = [sport, read, Resolution(kind: .sundays, target: 2, start: newYear)]
        func said(_ text: String) -> NotedChange? { return NotedChange.read(text, in: noted, now: now, calendar: cal) }
        for text in ["j'ai fait du sport", "sport fait", "coche sport"] { XCTAssertEqual(said(text), .tick(sport), text) }
        XCTAssertEqual(said("j'ai lu"), .tick(read))
        for text in ["j'ai pas fait de sport", "j'ai fait du sport hier", "sport demain 18h", "j'ai fait 4 h de taf"] { XCTAssertNil(said(text), text) }
        XCTAssertNil(NotedChange.read("sport fait", in: noted, now: makeDate(cal, 2026, 12, 28, 10, 0), calendar: cal), "Pas encore commencée")
    }

    func testTheSameOneIsNotDoubled() {
        let first: ResolutionsData = Resolutions.added(Resolution(kind: .own, target: 2, name: "Sport", start: newYear), to: ResolutionsData())
        let next: ResolutionsData = Resolutions.added(Resolution(kind: .own, target: 3, name: "sport", start: now), to: first)
        XCTAssertEqual(next.items.count, 1)
        XCTAssertEqual(next.items[0].target, 3)
        XCTAssertEqual(Resolutions.added(Resolution(kind: .own, target: 1, name: "Lire", start: now), to: next).items.count, 2)
        XCTAssertEqual(Resolutions.marked(first.items[0].id, now: now, in: first).items[0].marks, [now])
    }

    func testAWordWhenItHelps() {
        var sport: Resolution = Resolution(kind: .own, target: 2, name: "Sport", start: newYear)
        func nudge(_ items: [Resolution], _ month: Int, _ day: Int) -> ModuleNudge? {
            return Resolutions.nudge(ResolutionsData(items: items), facts: AppFacts(), now: makeDate(cal, 2027, month, day, 11, 0), calendar: cal)
        }
        XCTAssertNil(nudge([sport], 1, 16), "Rien fait : on n'insiste pas")
        sport.marks = [makeDate(cal, 2027, 1, 12, 8, 0)]
        XCTAssertEqual(nudge([sport], 1, 16)?.message, "Encore 1 fois avant lundi")
        XCTAssertNil(nudge([sport], 1, 14), "Jeudi, il reste du temps")
        let sundays: Resolution = Resolution(kind: .sundays, target: 2, start: newYear)
        XCTAssertEqual(nudge([sundays], 2, 2)?.title, "Janvier tenu")
        XCTAssertNil(nudge([sundays], 2, 5))
        XCTAssertNil(nudge([sundays], 1, 2), "Décembre n'en faisait pas partie")
    }

    func testAskedInDemandeMoi() {
        func ask(_ data: ResolutionsData) -> AskAnswer {
            return AskRules.answer("mes résolutions", facts: AppFacts(), now: now, calendar: cal, resolutions: data, money: { "\($0)" })
        }
        XCTAssertEqual(ask(ResolutionsData()).moduleID, "resolutions")
        XCTAssertEqual(ask(ResolutionsData(items: [Resolution(kind: .sundays, target: 2, start: newYear)])).text, "2 dimanches de taf au plus : 0 sur 2 ce mois-ci")
    }

    func testOfferedAroundTheNewYear() {
        var facts: AppFacts = AppFacts()
        for month in 9...11 { facts.sessions += (1...28).filter { cal.component(.weekday, from: makeDate(cal, 2026, month, $0, 12, 0)) == 1 }.map { work(month, $0, year: 2026) } }
        func offered(_ date: Date) -> FeatureSuggestion? {
            return FeatureSuggestionRules.next(facts: facts, active: [], answered: ["shopping_list", "wallet_cards", "morning_brief"], lastAnswer: nil, now: date, calendar: cal)
        }
        XCTAssertEqual(offered(makeDate(cal, 2026, 12, 27, 11, 0))?.title, "Une résolution pour 2027 ?")
        XCTAssertNotEqual(offered(makeDate(cal, 2027, 2, 3, 11, 0))?.moduleID, "resolutions")
    }
}
