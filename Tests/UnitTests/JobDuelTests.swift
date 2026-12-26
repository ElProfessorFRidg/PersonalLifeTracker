import XCTest
@testable import PersonalLifeTracker

/// Deux jobs face à face. 2026-11-16 est un lundi.
final class JobDuelTests: XCTestCase {
    private var cal: Calendar {
        var c: Calendar = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC") ?? .current
        c.firstWeekday = 2
        return c
    }

    private func day(_ d: Int, _ h: Int = 0) -> Date {
        return cal.date(from: DateComponents(year: 2026, month: 11, day: d, hour: h)) ?? Date(timeIntervalSince1970: 0)
    }

    private let mine: JobOffer = JobOffer(name: "Supérette", rateCents: 1200, weeklyMinutes: 780, days: 4, tripMinutes: 15, weeklyCostCents: 0)

    func testAScoreCountsTheTripAndTheCosts() {
        // 13 h à 12 € : 156 € brut, 124,80 € net par semaine, 540,80 € par mois. Avec 2 h de trajet : 8,32 € de l'heure.
        let plain: JobDuel.Score = JobDuel.score(mine, netRatio: 0.8)
        XCTAssertEqual(plain, JobDuel.Score(monthCents: 54_080, weekMinutes: 900, hourCents: 832))
        var costly: JobOffer = mine
        costly.weeklyCostCents = 1_200
        XCTAssertEqual(JobDuel.score(costly, netRatio: 0.8).monthCents, 48_880)
        XCTAssertEqual(JobDuel.score(costly, netRatio: 0.8).hourCents, 752)
        XCTAssertEqual(JobDuel.score(JobOffer(), netRatio: 0.8), JobDuel.Score(monthCents: 0, weekMinutes: 0, hourCents: 0))
    }

    func testMoreMoneyWinsButLessTimeWins() {
        let rounds: [JobDuel.Round] = JobDuel.rounds(mine: JobDuel.Score(monthCents: 50_000, weekMinutes: 900, hourCents: 800),
                                                     offer: JobDuel.Score(monthCents: 60_000, weekMinutes: 1_200, hourCents: 800))
        XCTAssertEqual(rounds.map { $0.winner }, [1, 0, -1])
        XCTAssertEqual(rounds[0].share(rounds[0].mine), 50.0 / 60, accuracy: 0.001)
        XCTAssertEqual(rounds[2].share(rounds[2].offer), 1)
        XCTAssertEqual(JobDuel.Round(kind: .month, mine: -300, offer: 0).share(-300), 0)
    }

    func testAnOfferIsBlankUntilSomethingIsTyped() {
        XCTAssertTrue(JobDuel.isBlank(JobOffer()))
        XCTAssertTrue(JobDuel.isBlank(JobOffer(name: "Boulangerie")))
        XCTAssertFalse(JobDuel.isBlank(JobOffer(rateCents: 1300)))
    }

    func testAFewCentsDoNotMakeAWinner() {
        XCTAssertEqual(JobDuel.Round(kind: .hour, mine: 846, offer: 847).winner, 0)
        XCTAssertEqual(JobDuel.Round(kind: .hour, mine: 846, offer: 851).winner, 1)
        XCTAssertEqual(JobDuel.Round(kind: .month, mine: 51_350, offer: 51_392).winner, 0)
        XCTAssertEqual(JobDuel.Round(kind: .month, mine: 51_900, offer: 51_392).winner, -1)
        XCTAssertEqual(JobDuel.Round(kind: .time, mine: 840, offer: 841).winner, -1)
    }

    func testTheTimeGapIsSaid() {
        func score(_ minutes: Int) -> JobDuel.Score { return JobDuel.Score(monthCents: 0, weekMinutes: minutes, hourCents: 0) }
        XCTAssertEqual(JobDuel.timeText(mine: score(900), offer: score(1020)), "2 h de plus par semaine, trajets compris")
        XCTAssertEqual(JobDuel.timeText(mine: score(900), offer: score(870)), "30 min de moins par semaine, trajets compris")
        XCTAssertEqual(JobDuel.timeText(mine: score(900), offer: score(900)), "Autant de temps pris par semaine")
    }

    func testOnlyATypedRateCanBeUnderTheMinimum() {
        XCTAssertFalse(JobDuel.isUnderMinimum(JobOffer(), on: day(16), calendar: cal))
        XCTAssertTrue(JobDuel.isUnderMinimum(JobOffer(rateCents: 1_230), on: day(16), calendar: cal))
        XCTAssertFalse(JobDuel.isUnderMinimum(JobOffer(rateCents: 1_231), on: day(16), calendar: cal))
    }

    func testWhatTheAppAlreadyKnowsFillsTheRest() {
        let known: JobOffer = JobDuel.known(employer: "", rateCents: nil, weeklyHours: 13, usualDays: nil, tripMinutes: nil, weeklyCostCents: nil, smicCents: 1_231)
        XCTAssertEqual(known, JobOffer(name: "Mon job", rateCents: 1_231, weeklyMinutes: 780, days: 2, tripMinutes: 20, weeklyCostCents: 0))
        let typed: JobOffer = JobOffer(rateCents: 1_400).filled(by: known)
        XCTAssertEqual(typed.rateCents, 1_400)
        XCTAssertEqual(typed.weeklyMinutes, 780)
        let list: [JobHuntData.Application] = [
            JobHuntData.Application(name: "Cinéma", sent: day(2)), JobHuntData.Application(name: "Librairie", sent: day(1), state: .yes),
            JobHuntData.Application(name: "Piscine", sent: day(3), state: .no), JobHuntData.Application(name: "Boulangerie", sent: day(4), state: .interview)
        ]
        XCTAssertEqual(JobDuel.names(list), ["Librairie", "Boulangerie", "Cinéma"])
        XCTAssertEqual(JobDuel.knownOffer(mine: mine, applications: list, smicCents: 1_231).name, "Librairie")
        XCTAssertEqual(JobDuel.knownOffer(mine: mine, applications: [], smicCents: 1_231).name, "L'offre")
        XCTAssertEqual(JobDuel.knownOffer(mine: mine, applications: [], smicCents: 1_231).days, 4)
    }

    func testUsualDaysIgnoreTheRunningWeek() {
        func work(_ d: Int) -> SessionFact { return SessionFact(activity: .work, start: day(d, 9), end: day(d, 12)) }
        let list: [SessionFact] = [work(2), work(3), work(4), work(9), work(10), work(11), work(12), work(16)]
        XCTAssertEqual(JobDuel.usualDays(sessions: list, now: day(16, 20), calendar: cal), 4)
        XCTAssertNil(JobDuel.usualDays(sessions: [work(16)], now: day(16, 20), calendar: cal))
    }
}
