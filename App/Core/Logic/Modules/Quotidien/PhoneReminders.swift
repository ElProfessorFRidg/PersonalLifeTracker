import Foundation

/// Un rappel de l'app Rappels de l'iPhone, tel qu'on l'a vu la dernière fois.
struct PhoneReminder: Codable, Equatable, Sendable {
    var id: String
    var title: String
    /// Début du jour.
    var day: Date? = nil
    var minutes: Int? = nil
    var isDone: Bool = false
    /// L'iPhone sonne déjà à cette heure-là.
    var rings: Bool = false
}

/// La liste « Life Tracker » de Rappels et « À faire » disent la même chose. Pur.
/// Ce qui a bougé dans Rappels depuis la dernière fois gagne. Sinon, ce qui a bougé dans l'app part dans Rappels.
enum PhoneReminders {
    static let listName: String = "Life Tracker"

    struct Change: Equatable {
        var data: TodosData
        /// Ce que Rappels doit devenir.
        var edits: [PhoneReminder] = []
    }

    static func merge(_ phone: [PhoneReminder], into data: TodosData, now: Date, calendar: Calendar) -> Change {
        guard let seen = data.phone else { return Change(data: data) }
        var change: Change = Change(data: data)
        for one in phone {
            let isSame: Bool = seen[one.id] == one
            if let index = change.data.items.firstIndex(where: { $0.phoneID == one.id }) {
                if isSame {
                    let wanted: PhoneReminder = reminder(change.data.items[index], from: one)
                    if wanted != one { change.edits.append(wanted) }
                } else {
                    change.data = applied(one, at: index, in: change.data, now: now, calendar: calendar)
                }
            } else if one.isDone {
                continue
            } else if isSame {
                // Supprimée dans l'app : cochée dans Rappels, où elle reste retrouvable.
                var gone: PhoneReminder = one
                gone.isDone = true
                change.edits.append(gone)
            } else {
                change.data.items.append(Todo(text: one.title, day: one.day, minutes: one.minutes, made: now, phoneID: one.id, phoneRings: one.rings))
            }
        }
        // Supprimée dans Rappels.
        let here: Set<String> = Set(phone.map { $0.id })
        change.data.items.removeAll { (item: Todo) in
            guard let id = item.phoneID, item.doneAt == nil else { return false }
            return seen[id] != nil && !here.contains(id)
        }
        change.data.phone = Dictionary(phone.map { ($0.id, $0) }, uniquingKeysWith: { (first: PhoneReminder, _: PhoneReminder) in first })
        return change
    }

    /// L'iPhone sonne à sa place : l'app ne sonne pas une deuxième fois.
    static func ringsAlready(_ item: Todo, in data: TodosData) -> Bool {
        return data.phone != nil && item.phoneRings == true && item.minutes != nil && item.cue == nil
    }

    private static func reminder(_ item: Todo, from one: PhoneReminder) -> PhoneReminder {
        return PhoneReminder(id: one.id, title: item.text, day: item.day, minutes: item.day == nil ? nil : item.minutes, isDone: item.doneAt != nil, rings: one.rings)
    }

    private static func applied(_ one: PhoneReminder, at index: Int, in data: TodosData, now: Date, calendar: Calendar) -> TodosData {
        var result: TodosData = data
        result.items[index].text = one.title
        result.items[index].day = one.day
        result.items[index].minutes = one.minutes
        result.items[index].phoneRings = one.rings
        if one.day != nil { result.items[index].cue = nil }
        if !one.isDone {
            result.items[index].doneAt = nil
        } else if result.items[index].doneAt == nil {
            return Todos.finish(result.items[index].id, in: result, now: now, calendar: calendar)
        }
        return result
    }
}
