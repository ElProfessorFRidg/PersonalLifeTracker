import Foundation

/// Un examen national et ses épreuves écrites, à l'heure de Paris.
/// Session 2027 : Bulletin officiel spécial n° 2 du 25 août 2026, annexes I, III, IV, V et IX, lu le 25 décembre 2026.
struct OfficialExam: Equatable, Identifiable {
    struct Paper: Equatable {
        let title: String
        let month: Int
        let day: Int
        let hour: Int
    }

    let id: String
    let title: String
    let papers: [Paper]
    /// Dernier jour possible, oraux compris.
    let lastMonth: Int
    let lastDay: Int
    /// Séries du bac techno : chacune a ses spécialités.
    var series: [OfficialExam] = []
}

enum OfficialExams {
    static let year: Int = 2027
    static let sourceName: String = "Bulletin officiel, 25 août 2026"
    static let sourceURL: String = "https://www.education.gouv.fr/bo/2026/Special2/MENE2622686N"

    static let all: [OfficialExam] = [
        // Deux spécialités, une par jour : c'est la convocation qui dit laquelle passe en premier.
        OfficialExam(id: "general", title: "Bac général", papers: [philosophy, paper("Spécialité, premier jour", 6, 16), paper("Spécialité, deuxième jour", 6, 17)],
                     lastMonth: 7, lastDay: 2),
        OfficialExam(id: "techno", title: "Bac techno", papers: [], lastMonth: 7, lastDay: 2, series: [
            techno("STI2D", "Physique-chimie et maths", "2I2D"),
            techno("STMG", "Management et gestion", "Droit et économie"),
            techno("ST2S", "Chimie, biologie", "Sciences sanitaires et sociales"),
            techno("STL", "Physique-chimie et maths", "Spécialité de laboratoire"),
            techno("STD2A", "Analyse et méthodes en design", "Création en design"),
            techno("STHR", "Économie, gestion hôtelière", nil),
            techno("S2TMD", "Culture et sciences artistiques", nil)
        ]),
        OfficialExam(id: "pro", title: "Bac pro", papers: [
            paper("Langue A", 6, 3), paper("Langue B", 6, 4), paper("Arts appliqués", 6, 7), paper("Français", 6, 8),
            paper("Histoire-géo, EMC", 6, 9), paper("Prévention, santé, environnement", 6, 14), paper("Économie", 6, 15)
        ], lastMonth: 6, lastDay: 25),
        OfficialExam(id: "premiere", title: "Français et maths, en première", papers: [paper("Français, écrit", 6, 15), paper("Maths", 6, 21)],
                     lastMonth: 7, lastDay: 9),
        OfficialExam(id: "brevet", title: "Brevet", papers: [
            paper("Français", 6, 24), paper("Histoire-géo, EMC", 6, 25), paper("Sciences", 6, 28), paper("Maths", 6, 28, hour: 10)
        ], lastMonth: 6, lastDay: 28),
        OfficialExam(id: "cap", title: "CAP", papers: [
            paper("Langue", 5, 31), paper("Prévention, santé, environnement", 6, 1), paper("Français", 6, 1, hour: 10), paper("Maths, physique-chimie", 6, 2)
        ], lastMonth: 6, lastDay: 2)
    ]

    /// Ce qui se passe encore cette année : rien une fois les dates passées.
    static func upcoming(now: Date, calendar: Calendar) -> [OfficialExam] {
        return all.filter { (exam: OfficialExam) -> Bool in
            guard let last = date(exam.lastMonth, exam.lastDay, 0, calendar: calendar), let start = first(exam, calendar: calendar) else { return false }
            // Un an avant, l'examen n'est pas encore celui qu'on prépare.
            return now < last && start.timeIntervalSince(now) < 330 * 86_400
        }
    }

    static func period(_ exam: OfficialExam, calendar: Calendar) -> ExamPeriod? {
        let entries: [ExamEntry] = exam.papers.compactMap { (paper: OfficialExam.Paper) -> ExamEntry? in
            date(paper.month, paper.day, paper.hour, calendar: calendar).map { ExamEntry(title: paper.title, start: $0) }
        }
        guard let start = entries.map({ $0.start }).min(), let end = date(exam.lastMonth, exam.lastDay, 0, calendar: calendar) else { return nil }
        return ExamPeriod(title: exam.title, startDay: calendar.startOfDay(for: start), endDay: end, exams: entries)
    }

    /// Vrai si la période vient d'ici : elle garde alors sa source et « à vérifier ».
    static func isOfficial(_ period: ExamPeriod) -> Bool {
        return all.contains { $0.title == period.title || $0.series.contains { $0.title == period.title } }
    }

    private static func first(_ exam: OfficialExam, calendar: Calendar) -> Date? {
        let papers: [OfficialExam.Paper] = exam.papers + exam.series.flatMap { $0.papers }
        return papers.compactMap { date($0.month, $0.day, $0.hour, calendar: calendar) }.min()
    }

    private static func date(_ month: Int, _ day: Int, _ hour: Int, calendar: Calendar) -> Date? {
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))
    }

    private static let philosophy: OfficialExam.Paper = paper("Philosophie", 6, 14)

    private static func paper(_ title: String, _ month: Int, _ day: Int, hour: Int = 8) -> OfficialExam.Paper {
        return OfficialExam.Paper(title: title, month: month, day: day, hour: hour)
    }

    private static func techno(_ name: String, _ first: String, _ second: String?) -> OfficialExam {
        let papers: [OfficialExam.Paper] = [philosophy, paper(first, 6, 16)] + (second.map { [paper($0, 6, 17)] } ?? [])
        return OfficialExam(id: name.lowercased(), title: "Bac \(name)", papers: papers, lastMonth: 7, lastDay: 2)
    }
}

/// Un jour du chemin jusqu'aux épreuves.
enum ExamPathDay: Equatable {
    /// Case vide pour caler le premier jour sur sa ligne (lundi en haut).
    case none
    case free
    case holiday
    case work
    case exam
}

enum ExamPath {
    /// Au-delà, les cases seraient trop petites pour se lire.
    static let longest: Int = 34 * 7

    /// Une case par jour, d'aujourd'hui à la dernière épreuve, en colonnes de sept. Vide si c'est passé ou trop loin.
    static func days(_ period: ExamPeriod, facts: AppFacts, isBreak: (Date) -> Bool, now: Date, calendar: Calendar) -> [ExamPathDay] {
        let today: Date = calendar.startOfDay(for: now)
        let papers: Set<Date> = Set(period.exams.map { calendar.startOfDay(for: $0.start) })
        let last: Date = papers.max() ?? calendar.startOfDay(for: period.startDay)
        let count: Int = (calendar.dateComponents([.day], from: today, to: last).day ?? -1) + 1
        if count < 1 || count > longest { return [] }
        let work: Set<Date> = Set(facts.shifts.filter { $0.activity == .work && $0.end > now }.map { calendar.startOfDay(for: $0.start) })
        let lead: Int = (calendar.component(.weekday, from: today) + 5) % 7
        var result: [ExamPathDay] = Array(repeating: .none, count: lead)
        for offset in 0..<count {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
            if papers.contains(day) || (papers.isEmpty && day == last) {
                result.append(.exam)
            } else if work.contains(day) {
                result.append(.work)
            } else {
                result.append(isBreak(day) ? .holiday : .free)
            }
        }
        return result
    }
}
