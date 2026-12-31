import XCTest
@testable import PersonalLifeTracker

final class GradesTests: XCTestCase {
    private let now: Date = Date(timeIntervalSince1970: 1_800_000_000)
    private let known: [String] = ["Maths", "Anglais", "Physique-chimie", "Philo", "Histoire-géo", "2I2D"]

    private func grade(_ subject: String, _ value: Double, over: Int = 20, weight: Double = 1) -> Grade {
        return Grade(subject: subject, value: Int((value * 100).rounded()), outOf: over * 100, weight: Int((weight * 100).rounded()), date: now)
    }

    func testReads() {
        func read(_ line: String) -> String? {
            return Grades.typed(line, subjects: known, now: now).map { "\($0.subject) \($0.value)/\($0.outOf) x\($0.weight)" }
        }
        let expected: [(String, String)] = [
            ("14 en maths", "Maths 1400/2000 x100"), ("j'ai eu 12,5 en anglais", "Anglais 1250/2000 x100"), ("15/20 en physique coef 2", "Physique-chimie 1500/2000 x200"),
            ("7,5/10 philo", "Philo 750/1000 x100"), ("J'ai eu 14.25 au DS de maths", "Maths 1425/2000 x100"), ("18 sur 20 en histoire", "Histoire-géo 1800/2000 x100"), ("note : 9 en philo coef 0,5", "Philo 900/2000 x50"), ("13 en 2i2d coef 3", "2I2D 1300/2000 x300")
        ]
        for (line, text) in expected { XCTAssertEqual(read(line), text, line) }
        for line in ["maths ex 12", "maths ex 12 pour jeudi", "14h maths", "maths 14h 16h", "14 euros en maths", "14 en maths ?", "25 en maths", "samedi 14 18", "12 en physique jeudi", "frais 12", "maths 14", "j'ai eu 14 en pâtisserie"] {
            XCTAssertNil(read(line), line)
        }
        // Sur son écran, une matière nouvelle se crée.
        XCTAssertEqual(Grades.read("14 pâtisserie", subjects: known)?.subject, "Pâtisserie")
        XCTAssertNil(Grades.read("14", subjects: known)?.subject)
        XCTAssertEqual(Grades.read("14", subjects: known)?.value, 1400)
    }

    func testSearchAndQuestions() {
        func wish(_ line: String) -> QuickWish? { return QuickWish.read(line, categories: ["Repas"], isRunning: false, now: now, calendar: TestCalendar.paris) }
        guard case .grades(let marks)? = wish("14 en maths"), let mark = marks.first, case .homework? = wish("maths ex 12 pour jeudi"), case .expense? = wish("repas 14") else { return XCTFail("Une phrase part au mauvais endroit") }
        XCTAssertEqual(mark.on20, 14)
        var data: GradesData = GradesData()
        data.items = [grade("Maths", 12), grade("Anglais", 16)]
        let answer: AskAnswer = AskRules.answer("ma moyenne en anglais ?", facts: AppFacts(), now: now, calendar: TestCalendar.paris, marks: data, money: { _ in "" })
        XCTAssertEqual(answer.moduleID, Grades.moduleID)
        XCTAssertEqual(OutilsValues.grades(data)?.text, "14")
        data.term = 2
        XCTAssertNil(OutilsValues.grades(data))
        XCTAssertEqual(SaidNote.read("j'ai eu 7,5 sur 10 en philo", facts: AppFacts(), categories: [], subjects: [], now: now, calendar: TestCalendar.paris)?.question(facts: AppFacts(), calendar: TestCalendar.paris),
                       "7,5 sur 10 en Philo. Je la note ?")
    }

    /// Après un contrôle noté dans Devoirs, l'app demande la note, une fois.
    func testAsksAfterATest() {
        let cal: Calendar = TestCalendar.paris
        func item(_ text: String, _ days: Int) -> Homework { return Homework(subject: "Maths", text: text, due: cal.startOfDay(for: now.addingTimeInterval(Double(-days) * 86_400))) }
        XCTAssertEqual(Grades.nudge(homework: [item("contrôle chapitre 4", 5)], data: GradesData(), now: now, calendar: cal)?.title, "T'as eu combien en Maths ?")
        XCTAssertNil(Grades.nudge(homework: [item("ex 12", 5)], data: GradesData(), now: now, calendar: cal))
        XCTAssertNil(Grades.nudge(homework: [item("contrôle chapitre 4", 1)], data: GradesData(), now: now, calendar: cal))
        XCTAssertNil(Grades.nudge(homework: [item("contrôle chapitre 4", 5)], data: GradesData(items: [grade("Maths", 12)]), now: now, calendar: cal))
    }

    /// Un contrôle noté dans Devoirs connaît la note à viser, et la moyenne connaît son jour.
    func testGoesWithHomework() {
        let cal: Calendar = TestCalendar.paris
        let test: Homework = Homework(subject: "Maths", text: "contrôle chapitre 4", due: cal.startOfDay(for: now.addingTimeInterval(2 * 86_400)))
        let data: GradesData = GradesData(items: [grade("Maths", 12)])
        XCTAssertEqual(Grades.goalText(test, data: data), "Un 14 pour avoir 13")
        XCTAssertNil(Grades.goalText(Homework(subject: "Maths", text: "ex 12", due: now), data: data))
        XCTAssertNil(Grades.goalText(Homework(subject: "Anglais", text: "contrôle", due: now), data: data))
        XCTAssertEqual(Grades.nextTest("Maths", homework: [Homework(subject: "Maths", text: "ex 12", due: now), test], now: now, calendar: cal)?.id, test.id)
        XCTAssertEqual(Grades.needText(.one(16), target: 1400, isShort: true, when: "jeudi"), "Un 16 jeudi pour avoir 14")
        XCTAssertEqual(Homeworks.guessedMinutes("contrôle de maths jeudi"), 60)
        XCTAssertEqual(Homeworks.guessedMinutes("maths ex 12"), Homeworks.usualMinutes)
    }

    /// Les mots de tous les jours, pour noter et pour demander.
    func testEverydayWords() {
        func note(_ line: String) -> String? {
            guard case .grades(let list)? = QuickWish.read(line, categories: ["Repas"], isRunning: false, now: now, calendar: TestCalendar.paris), let one = list.first else { return nil }
            return "\(one.subject) \(Grades.text(one))"
        }
        XCTAssertEqual(note("18 au ds de maths"), "Maths 18")
        XCTAssertEqual(note("zéro en philo"), "Philo 0")
        XCTAssertEqual(note("le prof a rendu les copies j'ai 13 en svt"), "SVT 13")
        XCTAssertEqual(Grades.typedList("Maths 14, anglais 12 et philo 8/10", subjects: QuickWish.usualSubjects, now: now).map { Grades.title($0) }, "14 en Maths, 12 en Anglais, 8/10 en Philo")
        XCTAssertEqual(Grades.typedList("maths 14,5\nSVT 9", subjects: QuickWish.usualSubjects, now: now)?.map { $0.on20 }, [14.5, 9])
        XCTAssertEqual(Grades.typedList("maths 14,5 SVT 9 Physique 12/20", subjects: QuickWish.usualSubjects, now: now)?.map { $0.on20 }, [14.5, 9, 12])
        XCTAssertNil(Grades.typedList("lait 2, pain 1", subjects: QuickWish.usualSubjects, now: now))
        for other in ["maths 14h", "12 et 15 en maths", "14 maths", "j'ai eu 25 en maths", "3h de maths demain"] { XCTAssertNil(note(other), other) }
        let data: GradesData = GradesData(items: [grade("Maths", 12), grade("Maths", 9), grade("Anglais", 16), grade("Philo", 8)])
        func ask(_ line: String) -> String? { return Grades.answer(DonneesText.words(line), data: data) }
        XCTAssertEqual(ask("si j'ai 15 en maths ça fait combien"), "12 en Maths au lieu de 10,5, et 12 de moyenne générale.")
        XCTAssertEqual(ask("combien je dois avoir en philo pour avoir la moyenne"), "8 en Philo. 12 au prochain pour avoir 10.")
        XCTAssertEqual(ask("ma meilleure matière"), "Anglais, 16 de moyenne.")
        XCTAssertEqual(ask("ma pire matière"), "Philo, 8. 10 au prochain pour avoir 9.")
        XCTAssertNil(ask("combien d'heures de maths cette semaine"))
    }

    /// La recherche lit à chaque lettre : une phrase longue ne doit jamais la figer.
    func testStaysFast() {
        let long: String = String(repeating: "rappelle moi de rendre les clés avant de partir ", count: 11)
        let start: Date = Date()
        for line in [long, long + "14", String(repeating: "a ", count: 280), String(repeating: "maths 14 x ", count: 50)] { _ = Grades.typedList(line, subjects: QuickWish.usualSubjects, now: now) }
        XCTAssertLessThan(Date().timeIntervalSince(start), 1)
    }

    func testAverages() {
        let items: [Grade] = [grade("Maths", 10), grade("Maths", 16, weight: 2), grade("Anglais", 8, over: 10)]
        XCTAssertEqual(Grades.average(Array(items.prefix(2))) ?? 0, 14, accuracy: 0.0001)
        XCTAssertEqual(Grades.overall(items, weights: [:]) ?? 0, 15, accuracy: 0.0001)
        XCTAssertEqual(Grades.overall(items, weights: ["Maths": 3]) ?? 0, 14.5, accuracy: 0.0001)
        XCTAssertEqual(Grades.change(items, weights: [:]) ?? 0, 1, accuracy: 0.0001)
        XCTAssertEqual(Grades.path(Array(items.prefix(2))), [10, 14])
        XCTAssertNil(Grades.overall([], weights: [:]))
        XCTAssertEqual(Grades.subjects(items).map { $0.name }, ["Anglais", "Maths"])
    }

    func testNeed() {
        let items: [Grade] = [grade("Maths", 12), grade("Maths", 13)]
        XCTAssertEqual(Grades.usualTarget(12.5), 1300)
        XCTAssertEqual(Grades.usualTarget(13), 1400)
        XCTAssertEqual(Grades.need(items, target: 1300), .one(14))
        XCTAssertEqual(Grades.need(items, target: 1300, weight: 200), .one(13.5))
        XCTAssertEqual(Grades.need(items, target: 1600), .several(count: 2, at: 19.5))
        XCTAssertEqual(Grades.need([grade("Maths", 18), grade("Maths", 18)], target: 1200), .reached)
        XCTAssertEqual(Grades.need([grade("Maths", 5, weight: 9)], target: 2000), .never)
        // La note annoncée suffit vraiment.
        for target in stride(from: 1000, through: 1800, by: 50) {
            if case .one(let note) = Grades.need(items, target: target) {
                XCTAssertGreaterThanOrEqual((Grades.average(items + [grade("Maths", note)]) ?? 0) + 0.0001, Double(target) / 100)
            }
        }
    }

    func testTexts() {
        XCTAssertEqual([13.45, 14, 13.5, 13.05, 9.999].map { Grades.text($0) }, ["13,45", "14", "13,5", "13,05", "10"])
        XCTAssertEqual(Grades.text(grade("Philo", 7.5, over: 10)), "7,5/10")
        XCTAssertEqual(Grades.changeText(-0.35), "-0,35 avec la dernière")
        var data: GradesData = GradesData()
        data.items = [grade("Maths", 12), grade("Maths", 13), grade("Anglais", 16)]
        XCTAssertEqual(Grades.answer(DonneesText.words("ma moyenne en maths ?"), data: data), "12,5 en Maths. 14 au prochain pour avoir 13.")
        XCTAssertEqual(Grades.answer(DonneesText.words("il me faut combien en maths pour avoir 14 ?"), data: data), "12,5 en Maths. 17 au prochain pour avoir 14.")
        XCTAssertEqual(Grades.answer(DonneesText.words("c'est quoi ma moyenne générale"), data: data), "14,25 de moyenne générale. En tête, Anglais à 16. Maths à 12,5.")
        XCTAssertNil(Grades.answer(DonneesText.words("combien d'heures en moyenne"), data: data))
        XCTAssertNil(Grades.answer(DonneesText.words("il me faut combien de moyenne pour le bac"), data: data))
        let one: Grade = grade("Maths", 20)
        XCTAssertNotEqual(Grades.comment(one, turn: 0), Grades.comment(one, turn: 1))
    }
}
