import Foundation
import CryptoKit

/// Noms, échéance et ménage des sauvegardes dans un dossier (section 135).
enum FolderBackupRules {
    static let prefix: String = "LifeTracker-"
    /// Les plus récentes gardées, puis une par mois.
    static let keepRecent: Int = 14
    static let keepMonths: Int = 12

    /// "LifeTracker-2026-11-16-183005.json"
    static func fileName(_ date: Date, calendar: Calendar) -> String {
        let c: DateComponents = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return prefix + String(format: "%04d-%02d-%02d-%02d%02d%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0,
                               c.hour ?? 0, c.minute ?? 0, c.second ?? 0) + ".json"
    }

    /// Date écrite dans le nom, nil si le fichier n'est pas une de nos sauvegardes (il ne sera jamais supprimé).
    static func date(fromFileName name: String, calendar: Calendar) -> Date? {
        let pattern: String = "^LifeTracker-(\\d{4})-(\\d{2})-(\\d{2})-(\\d{2})(\\d{2})(\\d{2})\\.json$"
        guard let m = DonneesText.matches(pattern, in: name).first else { return nil }
        var c: DateComponents = DateComponents()
        c.year = Int(m[1])
        c.month = Int(m[2])
        c.day = Int(m[3])
        c.hour = Int(m[4])
        c.minute = Int(m[5])
        c.second = Int(m[6])
        return calendar.date(from: c)
    }

    /// iCloud peut remplacer un fichier non téléchargé par « .nom.icloud ».
    static func realName(_ name: String) -> String {
        guard name.hasPrefix("."), name.hasSuffix(".icloud") else { return name }
        return String(name.dropFirst().dropLast(7))
    }

    /// Une sauvegarde automatique par jour au plus.
    static func isDue(last: Date?, now: Date, calendar: Calendar) -> Bool {
        guard let last = last else { return true }
        return !calendar.isDate(last, inSameDayAs: now)
    }

    static func toDelete(_ names: [String], calendar: Calendar) -> [String] {
        let dated: [(name: String, date: Date)] = names
            .compactMap { (n: String) -> (name: String, date: Date)? in
                return date(fromFileName: n, calendar: calendar).map { (name: n, date: $0) }
            }
            .sorted { $0.date > $1.date }
        var months: Set<String> = []
        var doomed: [String] = []
        for (i, item) in dated.enumerated() {
            let c: DateComponents = calendar.dateComponents([.year, .month], from: item.date)
            let month: String = "\(c.year ?? 0)-\(c.month ?? 0)"
            let isFirstOfMonth: Bool = !months.contains(month) && months.count < keepMonths
            if isFirstOfMonth { months.insert(month) }
            if i >= keepRecent && !isFirstOfMonth { doomed.append(item.name) }
        }
        return doomed
    }

    /// "aujourd'hui", "hier", "il y a 3 jours".
    static func age(_ date: Date, now: Date, calendar: Calendar) -> String {
        let days: Int = SnapshotPlan.ageInDays(of: date, now: now, calendar: calendar)
        if days <= 0 { return "aujourd'hui" }
        return days == 1 ? "hier" : "il y a \(days) jours"
    }
}

/// Verrouillage : quand redemander Face ID.
enum LockPolicy {
    static let delays: [Int] = [0, 60, 300, 900]

    static func title(delay: Int) -> String {
        return delay <= 0 ? "Tout de suite" : "Après \(delay / 60) min"
    }

    /// `leftAt` nil : premier affichage depuis le lancement. Une horloge reculée verrouille aussi.
    static func shouldLock(isOn: Bool, leftAt: Date?, now: Date, delay: Int) -> Bool {
        if !isOn { return false }
        guard let leftAt = leftAt else { return true }
        let away: TimeInterval = now.timeIntervalSince(leftAt)
        return away < 0 || away >= TimeInterval(delay)
    }
}

/// Signaux envoyés par Raccourcis (Wi-Fi, CarPlay, chargeur, tag NFC).
enum SignalRules {
    /// Un Wi-Fi peut sauter juste après l'arrivée : un départ si tôt est ignoré.
    static let minimumStaySeconds: TimeInterval = 5 * 60

    static func acceptsDeparture(start: Date, now: Date) -> Bool {
        return now.timeIntervalSince(start) >= minimumStaySeconds
    }

    static func note(signal: String?) -> String {
        let name: String = (signal ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "Signal de Raccourcis" : "Signal : \(String(name.prefix(60)))"
    }
}

enum DonneesHash {
    static func sha256(_ text: String) -> String {
        let digits: [UInt8] = Array("0123456789abcdef".utf8)
        var hex: [UInt8] = []
        hex.reserveCapacity(64)
        for byte in SHA256.hash(data: Data(text.utf8)) {
            hex.append(digits[Int(byte >> 4)])
            hex.append(digits[Int(byte & 15)])
        }
        return String(decoding: hex, as: UTF8.self)
    }

    /// Les 16 premiers caractères, par groupes de 4, pour comparer à l'oeil.
    static func short(_ hash: String) -> String {
        let head: [Character] = Array(hash.prefix(16))
        return stride(from: 0, to: head.count, by: 4).map { String(head[$0..<min($0 + 4, head.count)]) }.joined(separator: " ")
    }
}

/// Une ligne du journal scellé : son empreinte dépend de la précédente.
struct TamperEntry: Codable, Equatable {
    enum Kind: String, Codable {
        case session
        case correction
        case removal
    }

    var index: Int
    /// Secondes depuis 1970, selon l'horloge du téléphone.
    var recordedAt: Int
    var kind: Kind
    var sessionID: String
    var payload: String
    var previous: String
    var hash: String
}

struct TamperLog: Codable, Equatable {
    var entries: [TamperEntry] = []
}

enum TamperCheck: Equatable {
    case empty
    case intact(count: Int)
    /// Numéro (à partir de 1) de la première ligne qui ne colle plus.
    case broken(line: Int)
}

/// Chaîne d'empreintes SHA-256 des sessions confirmées (section 98).
enum TamperChain {
    static let genesis: String = "life-tracker-v1"

    static func payload(_ s: SessionFact) -> String {
        let parts: [String] = [s.id.uuidString, s.activity.rawValue, seconds(s.start), seconds(s.end), seconds(s.chosenStart),
                               seconds(s.chosenEnd), s.source.rawValue, s.placeID?.uuidString ?? "-"]
        return parts.joined(separator: "|")
    }

    private static func seconds(_ date: Date?) -> String {
        guard let date = date else { return "-" }
        return String(Int(date.timeIntervalSince1970.rounded(.down)))
    }

    static func hash(index: Int, recordedAt: Int, kind: TamperEntry.Kind, sessionID: String, payload: String, previous: String) -> String {
        return DonneesHash.sha256("\(index)|\(recordedAt)|\(kind.rawValue)|\(sessionID)|\(payload)|\(previous)")
    }

    /// Ajoute ce qui a changé depuis le dernier scellé. Une correction est une nouvelle ligne, jamais une réécriture.
    static func sealed(_ log: TamperLog, sessions: [SessionFact], now: Date) -> TamperLog {
        var result: TamperLog = log
        var latest: [String: TamperEntry] = [:]
        for e in log.entries { latest[e.sessionID] = e }
        let existing: Set<String> = Set(sessions.map { $0.id.uuidString })
        for s in sessions.filter({ $0.isConfirmed && $0.end != nil }).sorted(by: { $0.start < $1.start }) {
            let text: String = payload(s)
            let id: String = s.id.uuidString
            if let last = latest[id] {
                if last.kind != .removal && last.payload == text { continue }
                append(.correction, id: id, payload: text, to: &result, now: now)
            } else {
                append(.session, id: id, payload: text, to: &result, now: now)
            }
        }
        for id in latest.keys.sorted() where !existing.contains(id) && latest[id]?.kind != .removal {
            append(.removal, id: id, payload: "-", to: &result, now: now)
        }
        return result
    }

    private static func append(_ kind: TamperEntry.Kind, id: String, payload: String, to log: inout TamperLog, now: Date) {
        let index: Int = log.entries.count
        let previous: String = log.entries.last?.hash ?? genesis
        let at: Int = Int(now.timeIntervalSince1970)
        log.entries.append(TamperEntry(index: index, recordedAt: at, kind: kind, sessionID: id, payload: payload, previous: previous,
                                       hash: hash(index: index, recordedAt: at, kind: kind, sessionID: id, payload: payload, previous: previous)))
    }

    static func verify(_ log: TamperLog) -> TamperCheck {
        if log.entries.isEmpty { return .empty }
        var previous: String = genesis
        for (i, e) in log.entries.enumerated() {
            let expected: String = hash(index: i, recordedAt: e.recordedAt, kind: e.kind, sessionID: e.sessionID,
                                        payload: e.payload, previous: previous)
            if e.index != i || e.previous != previous || e.hash != expected { return .broken(line: i + 1) }
            previous = e.hash
        }
        return .intact(count: log.entries.count)
    }

    /// Une empreinte notée ailleurs se trouve-t-elle encore dans la chaîne ?
    static func contains(_ log: TamperLog, fingerprint: String) -> Bool {
        let wanted: String = fingerprint.lowercased().filter { $0.isHexDigit }
        return wanted.count >= 16 && log.entries.contains(where: { $0.hash.hasPrefix(wanted) })
    }
}
