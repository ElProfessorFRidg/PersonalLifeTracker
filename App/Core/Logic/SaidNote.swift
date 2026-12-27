import Foundation

/// Une phrase dite à Siri qui note quelque chose : un créneau, un congé, tes vraies heures, un devoir, des courses. Pur.
enum SaidNote: Equatable {
    case change(VoiceChange)
    /// Deux lectures possibles : la question à trancher.
    case unsure(String)
    case slots([DateInterval])
    case leave(LeaveWish)
    case expense(cents: Int, category: String, day: Date? = nil)
    case tip(cents: Int, day: Date? = nil)
    case groceries([GroceryItem])
    /// La phrase, sans « rappelle-moi ».
    case homework(String)
    case bigDay(name: String, date: Date)
    case driving(DrivingLesson)
    case moment(PersonalMoment)
    case plan(PlanChange)
    case todo(Todo)
    case grades([Grade])
    case noted(NotedChange)
    case debt(DebtWish)
    case subscription(SubscriptionWish)
    case balance(cents: Int)
    case saving(cents: Int, goal: String)
    case paid(cents: Int)
    case memo(String)
    case flashcard(front: String, back: String)
    case start
    case stop
    case pause(isOver: Bool)

    /// Même ordre que la recherche : la correction, puis ce qui se note. Nil : une question, ou rien de lisible.
    static func read(_ line: String, facts: AppFacts, categories: [String], subjects: [String], noted: NotedThings = NotedThings(), now: Date, calendar: Calendar) -> SaidNote? {
        if line.contains("?") || AskReading.asks(line) { return nil }
        switch AskReading.correction(line, facts: facts, now: now, calendar: calendar) {
        case .change(let change): return .change(change)
        case .choose(let text, _): return .unsure(text)
        case .failure, nil: break
        }
        switch QuickWish.read(line, categories: categories, subjects: subjects, facts: facts, noted: noted, isRunning: facts.running != nil, now: now, calendar: calendar) {
        case .slots(let slots): return .slots(slots)
        case .expense(let cents, let category, let day): return .expense(cents: cents, category: category ?? categories.first ?? "Repas", day: day)
        case .tip(let cents, let day): return .tip(cents: cents, day: day)
        case .homework: return .homework(QuickWish.bare(line))
        case .flashcard(let front, let back): return .flashcard(front: front, back: back)
        case .groceries(let items): return .groceries(items)
        case .bigDay(let name, let date): return .bigDay(name: name, date: date)
        case .leave(let leave): return .leave(leave)
        case .driving(let lesson): return .driving(lesson)
        case .moment(let moment): return .moment(moment)
        case .time(let time):
            return time.options(facts: facts, now: now, calendar: calendar).first.map { .moment(time.moment(at: $0)) } ?? .unsure("J'ai pas trouvé de trou assez long.")
        case .plan(let change): return .plan(change)
        case .todo(let todo): return .todo(todo)
        case .grades(let grades): return .grades(grades)
        case .noted(let change): return .noted(change)
        case .debt(let debt): return .debt(debt)
        case .subscription(let own): return .subscription(own)
        case .balance(let cents): return .balance(cents: cents)
        case .start: return .start
        case .stop: return .stop
        case .pause(let isOver): return .pause(isOver: isOver)
        case .saving(let cents, let goal): return .saving(cents: cents, goal: goal)
        case .paid(let cents): return .paid(cents: cents)
        case .memo(let text): return .memo(text)
        case .price, .hourly, .payPeriod, .contractEnd, .contractHours, .trialEnd, .payDay, .firstName, .person, .goal, .focus, .late, .theme, .amounts, .wallpaper, .animations, nil: break
        }
        return QuickWish.hours(line, now: now, calendar: calendar).map { SaidNote.slots($0) }
    }

    /// Ce que Siri relit avant d'écrire. Nil : rien à relire, c'est noté tout de suite.
    func question(facts: AppFacts, calendar: Calendar) -> String? {
        switch self {
        case .change(let change):
            return change.summary
        case .plan(let change):
            return change.question(calendar: calendar)
        case .slots(let slots):
            let clash: ShiftFact? = facts.shifts.first { (shift: ShiftFact) -> Bool in slots.contains { $0.start < shift.end && shift.start < $0.end } }
            return IntentDialogs.askShifts(slots, clash: clash, calendar: calendar)
        case .leave(let leave):
            return "\(leave.title(calendar: calendar)). Je le note ?"
        case .expense(let cents, let category, let day):
            return "\(category), \(JobPerks.euros(cents))\(day.map { ", " + DonneesText.day($0, calendar: calendar) } ?? ""). Je le note ?"
        case .tip(let cents, let day):
            return "\(JobPerks.euros(cents)) de pourboires\(day.map { ", " + DonneesText.day($0, calendar: calendar) } ?? ""). Je les note ?"
        case .bigDay(let name, let date):
            return "\(name), \(DonneesText.day(date, calendar: calendar)). Je le note ?"
        case .driving(let lesson):
            return "Conduite, \(DonneesText.day(lesson.start, calendar: calendar)), \(Driving.lessonText(lesson, calendar: calendar)). Je la note ?"
        case .moment(let moment):
            let times: String = moment.repeatText(calendar: calendar).map { ", \($0)" } ?? ""
            return "\(moment.title(calendar: calendar)), \(Formatting.clock(moment.start, calendar: calendar))\(times). Je le note ?"
        case .grades(let grades):
            guard grades.count == 1, let grade = grades.first else { return "\(Grades.title(grades)). Je les note ?" }
            return "\(Grades.text(Double(grade.value) / 100)) sur \(grade.outOf / 100) en \(grade.subject). Je la note ?"
        case .saving(let cents, _):
            return "\(JobPerks.euros(cents)) de côté. Je le note ?"
        case .paid(let cents):
            return "\(JobPerks.euros(cents)) de paie reçus. Je le note ?"
        case .memo(let text):
            return "\(text). Je le garde ?"
        case .debt(let debt):
            return "\(Debts.title(debt) { JobPerks.euros($0) }). Je le note ?"
        case .balance(let cents):
            return "\(JobPerks.euros(cents)) sur ton compte. Je le note ?"
        case .subscription(let own):
            return "\(Subscriptions.title(own) { JobPerks.euros($0) }). Je le note ?"
        case .noted(let change):
            return change.question(calendar: calendar)
        case .todo(let todo):
            return "\(todo.text). \(Todos.summary(todo, facts: facts, now: Date(), calendar: calendar)). Je le note ?"
        case .unsure, .groceries, .homework, .flashcard, .start, .stop, .pause:
            return nil
        }
    }

    /// Déjà dans l'app : le dire, sans rien ajouter.
    func isKnown(facts: AppFacts, calendar: Calendar) -> Bool {
        switch self {
        case .slots(let slots): return QuickWish.isPlanned(slots, shifts: facts.shifts)
        case .leave(let leave): return facts.isDayOff(leave.first, calendar: calendar) && facts.isDayOff(leave.last, calendar: calendar)
        default: return false
        }
    }
}
