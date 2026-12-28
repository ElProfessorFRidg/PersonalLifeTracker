import Foundation

// Données propres aux modules Argent : un fichier JSON par module (module_<id>.json). Montants en centimes.

enum ArgentStore {
    static func file<T: Codable>(_ id: String, directory: URL? = nil) -> JSONFileStore<T> {
        return JSONFileStore<T>(fileName: "module_" + id + ".json", directory: directory)
    }
}

/// Module pay_period : réglage par employeur.
struct ArgentPeriodData: Codable, Equatable {
    /// Clé employeur vers jour de clôture (0 = dernier jour du mois).
    var closingDays: [String: Int] = [:]
    var reminder: Bool = false

    func closingDay(_ employerKey: String) -> Int { return closingDays[employerKey] ?? 0 }

    static func load() -> ArgentPeriodData {
        let store: JSONFileStore<ArgentPeriodData> = ArgentStore.file("pay_period")
        return store.load(defaultValue: ArgentPeriodData())
    }
}

/// Module pay_date.
struct ArgentPayDayRule: Codable, Equatable {
    /// Jour habituel du virement (0 = dernier jour du mois).
    var day: Int = 0
    /// 0 : le mois de la clôture ; 1 : le mois suivant.
    var monthOffset: Int = 0
    var shift: ArgentPayShift = .previous
}

enum ArgentPayShift: String, Codable, CaseIterable {
    case previous
    case next
    case none

    var title: String {
        switch self {
        case .previous: return "Jour ouvré avant"
        case .next: return "Jour ouvré après"
        case .none: return "Ne pas décaler"
        }
    }
}

struct ArgentPayDateData: Codable, Equatable {
    var rules: [String: ArgentPayDayRule] = [:]
    /// "employeur|AAAA-MM" vers montant net reçu.
    var received: [String: Int] = [:]
    var reminder: Bool = false

    static func load() -> ArgentPayDateData {
        let store: JSONFileStore<ArgentPayDateData> = ArgentStore.file("pay_date")
        return store.load(defaultValue: ArgentPayDateData())
    }

    /// Fonction coupée : ses règles ne comptent plus, les montants reçus restent vrais.
    static func known(isActive: Bool) -> ArgentPayDateData {
        let all: ArgentPayDateData = load()
        return isActive ? all : ArgentPayDateData(received: all.received)
    }
}

/// Module savings.
struct ArgentGoal: Codable, Equatable, Identifiable {
    var id: String = UUID().uuidString
    var name: String
    var targetCents: Int
    var savedCents: Int = 0
    /// Mise de côté mensuelle prévue (0 = pas de rythme saisi).
    var monthlyCents: Int = 0
    var targetDate: Date? = nil
    var symbol: String = "target"

    var remainingCents: Int { return max(0, targetCents - savedCents) }
    var isReached: Bool { return targetCents > 0 && savedCents >= targetCents }
}

struct ArgentSavingsData: Codable, Equatable {
    var goals: [ArgentGoal] = []

    static func load() -> ArgentSavingsData {
        let store: JSONFileStore<ArgentSavingsData> = ArgentStore.file("savings")
        return store.load(defaultValue: ArgentSavingsData())
    }
}

/// Module expenses.
struct ArgentExpense: Codable, Equatable, Identifiable {
    var id: String = UUID().uuidString
    var date: Date
    var cents: Int
    var category: String
    var reimbursable: Bool = false
    var reimbursedCents: Int = 0
    var note: String = ""

    /// Ce qui reste à ta charge.
    var ownCents: Int { return max(0, cents - reimbursedCents) }
}

struct ArgentExpensesData: Codable, Equatable {
    static let defaultCategories: [String] = ["Repas", "Transport", "Parking", "Tenue", "Matériel", "Fournitures"]

    var expenses: [ArgentExpense] = []
    var categories: [String] = ArgentExpensesData.defaultCategories

    static func load() -> ArgentExpensesData {
        let store: JSONFileStore<ArgentExpensesData> = ArgentStore.file("expenses")
        return store.load(defaultValue: ArgentExpensesData())
    }
}

/// Module travel_cost.
enum ArgentTravelMode: String, Codable, CaseIterable {
    case car
    case transit
    case bike
    case walk

    var title: String {
        switch self {
        case .car: return "Voiture"
        case .transit: return "Transports"
        case .bike: return "Vélo"
        case .walk: return "À pied"
        }
    }
}

struct ArgentTravelData: Codable, Equatable {
    var mode: ArgentTravelMode = .car
    var oneWayKm: Double = 0
    var costPerKm: Double = 0
    var passCents: Int = 0
    var refundCents: Int = 0
    var oneWayMinutes: Int = 0

    static func load() -> ArgentTravelData {
        let store: JSONFileStore<ArgentTravelData> = ArgentStore.file("travel_cost")
        return store.load(defaultValue: ArgentTravelData())
    }
}

/// Module payslip_check : les lignes recopiées d'une fiche. nil = pas saisi.
struct ArgentPayslip: Codable, Equatable {
    var paidMinutes: Int? = nil
    var rate: Double? = nil
    var baseCents: Int? = nil
    var majorationCents: Int? = nil
    var premiumCents: Int? = nil
    var grossCents: Int? = nil
    var netCents: Int? = nil

    var isEmpty: Bool { return self == ArgentPayslip() }
}

struct ArgentPayslipData: Codable, Equatable {
    /// "employeur|AAAA-MM".
    var slips: [String: ArgentPayslip] = [:]

    static func load() -> ArgentPayslipData {
        let store: JSONFileStore<ArgentPayslipData> = ArgentStore.file("payslip_check")
        return store.load(defaultValue: ArgentPayslipData())
    }
}

/// Module tax_threshold.
struct ArgentTaxData: Codable, Equatable {
    /// Salaires de l'année que l'app ne voit pas (autre employeur), par année.
    var otherCents: [String: Int] = [:]
    /// Seuil saisi par l'utilisateur, par année.
    var thresholdCents: [String: Int] = [:]

    static func load() -> ArgentTaxData {
        let store: JSONFileStore<ArgentTaxData> = ArgentStore.file("tax_threshold")
        return store.load(defaultValue: ArgentTaxData())
    }
}

/// Module simulator : créneaux imaginés, jamais écrits dans les sessions.
struct ArgentSimSlot: Codable, Equatable, Identifiable {
    var id: String = UUID().uuidString
    /// 0 = lundi.
    var weekday: Int
    var startHour: Int
    var hours: Int
    /// Minutes en plus de l'heure ronde. Absents dans les scénarios d'avant.
    var startExtra: Int? = nil
    var lengthExtra: Int? = nil

    var startMinutes: Int { return startHour * 60 + (startExtra ?? 0) }
    var lengthMinutes: Int { return hours * 60 + (lengthExtra ?? 0) }

    /// « 18:00 à 21:30 ».
    var label: String {
        let end: Int = (startMinutes + lengthMinutes) % (24 * 60)
        return String(format: "%02d:%02d à %02d:%02d", startMinutes / 60, startMinutes % 60, end / 60, end % 60)
    }

    func isSameTime(as other: ArgentSimSlot) -> Bool {
        return weekday == other.weekday && startMinutes == other.startMinutes && lengthMinutes == other.lengthMinutes
    }
}

struct ArgentScenario: Codable, Equatable, Identifiable {
    var id: String = UUID().uuidString
    var name: String
    var slots: [ArgentSimSlot]
    /// nil = ton taux actuel.
    var rate: Double? = nil
}

struct ArgentSimulatorData: Codable, Equatable {
    var scenarios: [ArgentScenario] = []

    static func load() -> ArgentSimulatorData {
        let store: JSONFileStore<ArgentSimulatorData> = ArgentStore.file("simulator")
        return store.load(defaultValue: ArgentSimulatorData())
    }
}
