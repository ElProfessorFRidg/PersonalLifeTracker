import XCTest
@testable import PersonalLifeTracker

final class DrivingTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    /// Mardi 12 janvier 2027, 10 h.
    private var now: Date { return makeDate(cal, 2027, 1, 12, 10, 0) }

    private func shift(_ day: Int, _ from: Int, _ to: Int, _ activity: ActivityType = .work) -> ShiftFact {
        return ShiftFact(start: makeDate(cal, 2027, 1, day, from, 0), end: makeDate(cal, 2027, 1, day, to, 0), activity: activity)
    }

    private func lesson(_ day: Int, _ hour: Int, minutes: Int = 60) -> DrivingLesson {
        return DrivingLesson(id: "\(day)", start: makeDate(cal, 2027, 1, day, hour, 0), minutes: minutes)
    }

    func testPastLessonsCountAlone() {
        var data = DrivingData(earlierMinutes: 5 * 60, lessons: [lesson(5, 14, minutes: 120), lesson(12, 14)])
        XCTAssertEqual(Driving.goalMinutes(data), 20 * 60)
        XCTAssertEqual(Driving.doneMinutes(data, now: now), 7 * 60)
        XCTAssertEqual(Driving.plannedMinutes(data, now: now), 60)
        XCTAssertEqual(Driving.leftMinutes(data, now: now), 13 * 60)
        data.isAutomatic = true
        XCTAssertEqual(Driving.leftMinutes(data, now: now), 6 * 60)
        data.goalHours = 8
        XCTAssertEqual(Driving.goalMinutes(data), 13 * 60, "jamais sous le minimum")
        data.goalHours = 30
        XCTAssertEqual(Driving.goalMinutes(data), 30 * 60)
        data.hourCents = 5_500
        XCTAssertEqual(Driving.leftCents(data, now: now), 23 * 5_500)
    }

    func testOpeningsLeaveTimeForTheRoad() {
        var facts = AppFacts()
        // Mercredi : cours le matin, taf à 15 h. Rien ne tient. Jeudi : cours jusqu'à 14 h.
        facts.shifts = [shift(13, 8, 13, .education), shift(13, 15, 21), shift(14, 8, 14, .education)]
        let found = Driving.openings(DrivingData(), minutes: 60, facts: facts, now: now, calendar: cal)
        XCTAssertEqual(found, [makeDate(cal, 2027, 1, 14, 15, 0), makeDate(cal, 2027, 1, 15, 14, 0), makeDate(cal, 2027, 1, 16, 14, 0)])
        // Un jour qui a déjà sa leçon ne se propose plus, le dimanche non plus.
        let more = Driving.openings(DrivingData(lessons: [lesson(15, 14)]), minutes: 120, facts: facts, now: now, calendar: cal)
        XCTAssertEqual(more.map { cal.component(.day, from: $0) }, [14, 16, 18])
    }

    func testAShiftOnALessonIsSaidFirst() {
        var facts = AppFacts()
        facts.shifts = [shift(20, 13, 18)]
        let data = DrivingData(lessons: [lesson(13, 14), lesson(20, 14)])
        let nudge = Driving.nudge(data, facts: facts, now: now, calendar: cal)
        XCTAssertEqual(nudge?.title, "Ton taf tombe sur ta conduite")
        // Congé posé ce jour-là : plus rien ne gêne, la leçon de demain passe devant.
        facts.leaves = [LeaveFact(startDay: makeDate(cal, 2027, 1, 20, 0, 0), endDay: makeDate(cal, 2027, 1, 20, 0, 0), kind: "paid")]
        XCTAssertEqual(Driving.nudge(data, facts: facts, now: now, calendar: cal)?.title, "Conduite demain")
        XCTAssertEqual(Driving.reminders(data, now: now, calendar: cal).map { $0.date }, [makeDate(cal, 2027, 1, 12, 18, 0), makeDate(cal, 2027, 1, 19, 18, 0)])
    }

    func testFinishFollowsTheLessons() {
        // Tout est déjà réservé : le jour de la dernière.
        let booked = DrivingData(earlierMinutes: 18 * 60, lessons: [lesson(20, 14), lesson(27, 14)])
        XCTAssertEqual(Driving.finish(booked, now: now, calendar: cal), makeDate(cal, 2027, 1, 27, 0, 0))
        XCTAssertNil(Driving.finish(DrivingData(earlierMinutes: 60), now: now, calendar: cal), "sans rythme, rien d'inventé")
        XCTAssertNil(Driving.finish(DrivingData(earlierMinutes: 21 * 60), now: now, calendar: cal))
        // 2 h par semaine, 8 h à faire : quatre semaines.
        let steady = DrivingData(earlierMinutes: 8 * 60, lessons: [lesson(4, 14, minutes: 120), lesson(11, 14, minutes: 120)])
        XCTAssertEqual(Driving.finish(steady, now: now, calendar: cal), makeDate(cal, 2027, 2, 9, 0, 0))
    }

    func testHoursToBookBeforeTheExam() {
        var data = DrivingData(earlierMinutes: 15 * 60, lessons: [lesson(14, 14, minutes: 120), lesson(29, 14)], examDay: makeDate(cal, 2027, 1, 25, 0, 0))
        XCTAssertEqual(Driving.missingBeforeExam(data, now: now, calendar: cal), 3 * 60)
        data.examDay = makeDate(cal, 2027, 1, 4, 0, 0)
        XCTAssertEqual(Driving.missingBeforeExam(data, now: now, calendar: cal), 0)
    }

    /// Avant, « conduite mardi 14h 15h » partait au planning comme un créneau de taf.
    func testLessonsAreReadFromALine() {
        func read(_ line: String) -> String {
            guard case .driving(let lesson)? = QuickWish.read(line, categories: [], isRunning: false, now: now, calendar: cal) else { return "rien" }
            let c = cal.dateComponents([.day, .hour, .minute], from: lesson.start)
            return "\(c.day ?? 0) \(c.hour ?? 0):\(c.minute ?? 0) \(lesson.minutes)"
        }
        XCTAssertEqual(read("conduite jeudi à 14h"), "14 14:0 60")
        XCTAssertEqual(read("Leçon de conduite demain 10h30"), "13 10:30 60")
        XCTAssertEqual(read("conduite samedi 9h 11h"), "16 9:0 120")
        XCTAssertEqual(read("2h de conduite vendredi 16h"), "15 16:0 120")
        XCTAssertEqual(read("auto-école le 20/01 à 17h"), "20 17:0 60")
        XCTAssertEqual(read("note une heure de conduite mercredi 15h"), "13 15:0 60")
        for line in ["permis le 14/02", "conduite accompagnée", "la conduite c'est quand ?", "jeudi 14h 18h", "conduite"] { XCTAssertEqual(read(line), "rien", line) }
    }

    func testTheNextLessonShowsEverywhere() {
        let data = DrivingData(lessons: [lesson(14, 14), lesson(20, 14)])
        XCTAssertEqual(OutilsValues.driving(data, now: now, calendar: cal), OutilsValue(text: "2 jours", caption: "conduite à 14:00", activity: nil))
        XCTAssertEqual(QuoBriefRules.special(day: makeDate(cal, 2027, 1, 14, 0, 0), homework: [], bigDays: [], lessons: data.lessons, calendar: cal), "Conduite de 14:00 à 15:00.")
        func ask(_ text: String) -> String {
            return AskRules.answer(text, facts: AppFacts(), now: now, calendar: cal, bigDays: Driving.asBigDays(data, now: now, calendar: cal), driving: data, money: { "\($0)" }).text
        }
        XCTAssertEqual(ask("combien d'heures de conduite j'ai faites ?"), "La route commence. Prochaine leçon jeudi 14 janvier à 14:00.")
        XCTAssertTrue(ask("la conduite c'est quand ?").hasPrefix("Conduite à 14:00 : jeudi 14 janvier, dans 2 jours."))
        XCTAssertEqual(Driving.answer(DrivingData(earlierMinutes: 720), now: now, calendar: cal), "12 h de conduite, encore 8 h.")
        XCTAssertEqual(Driving.asBigDays(data, now: now, calendar: cal).map { $0.name }, ["Conduite à 14:00"])
    }

    func testCodeAndAccompaniedDates() {
        let data = DrivingData(codeDay: makeDate(cal, 2022, 3, 1, 0, 0), accompaniedFrom: makeDate(cal, 2026, 6, 10, 0, 0))
        XCTAssertEqual(Driving.codeEnd(data, calendar: cal), makeDate(cal, 2027, 3, 1, 0, 0))
        XCTAssertEqual(Driving.accompaniedEnd(data, calendar: cal), makeDate(cal, 2027, 6, 10, 0, 0))
        XCTAssertEqual(Driving.nudge(data, facts: AppFacts(), now: now, calendar: cal)?.title, "Ton code expire bientôt")
    }
}
