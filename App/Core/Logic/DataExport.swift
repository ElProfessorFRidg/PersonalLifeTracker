import Foundation

/// Export JSON de toutes les données de l'app. Pur : des structures Codable construites à partir de valeurs simples,
/// sans SwiftData. Dates en ISO 8601 (UTC, à la seconde). Le passage des modèles vers ces structures est dans la vue.
struct ExportedPlace: Codable, Equatable {
    var uid: String
    var name: String
    var type: String
    var latitude: Double
    var longitude: Double
    var radius: Double
    var address: String
    var alsoWorksHere: Bool
    var createdAt: Date
}

struct ExportedSession: Codable, Equatable {
    var uid: String
    var activity: String
    var start: Date
    /// Nil : session en cours au moment de l'export.
    var end: Date?
    var chosenStart: Date?
    var chosenEnd: Date?
    var source: String
    var isConfirmed: Bool
    var note: String
    var timeZoneID: String
    var createdAt: Date
    /// Identifiant du lieu (champ uid des lieux exportés), nil si la session n'a pas de lieu.
    var placeUID: String?
}

struct ExportedEmployer: Codable, Equatable {
    var uid: String
    var name: String
    var colorHex: String?
    var conventionID: String?
    var createdAt: Date
}

struct ExportedContract: Codable, Equatable {
    var uid: String
    var kind: String
    var start: Date
    var end: Date?
    var weeklyHours: Double
    var hourlyGross: Double?
    var trialEnd: Date?
    var employerUID: String?
    var placeUIDs: [String]
    var createdAt: Date
}

struct ExportedRate: Codable, Equatable {
    var uid: String
    var contractUID: String
    var effective: Date
    var hourlyGross: Double
    var note: String
}

struct ExportedShift: Codable, Equatable {
    var uid: String
    var start: Date
    var end: Date
    var activity: String
    var placeUID: String?
    var employerUID: String?
    var source: String
    var note: String
    var createdAt: Date
}

struct ExportedLeave: Codable, Equatable {
    var uid: String
    var startDay: Date
    var endDay: Date
    var kind: String
    var note: String
    var employerUID: String?
    var createdAt: Date
}

/// Une ligne du journal de détection.
struct ExportedEvent: Codable, Equatable {
    var uid: String
    var date: Date
    var kind: String
    var placeName: String?
    var placeUID: String?
    var detail: String
    var accuracy: Double?
}

/// Une mesure de calibration d'un lieu.
struct ExportedSample: Codable, Equatable {
    var uid: String
    var placeUID: String
    var date: Date
    var latitude: Double
    var longitude: Double
    var accuracy: Double
    var kind: String
}

/// Format 1 : lieux et sessions. Format 2 : tout le reste, en champs facultatifs (nil = absent du fichier, donc jamais effacé
/// par une restauration). Un fichier au format 1 reste lisible tel quel.
struct ExportDocument: Codable, Equatable {
    var app: String
    var formatVersion: Int
    var exportedAt: Date
    var places: [ExportedPlace]
    var sessions: [ExportedSession]
    var employers: [ExportedEmployer]? = nil
    var contracts: [ExportedContract]? = nil
    var rates: [ExportedRate]? = nil
    var shifts: [ExportedShift]? = nil
    var leaves: [ExportedLeave]? = nil
    var events: [ExportedEvent]? = nil
    var samples: [ExportedSample]? = nil
    /// Petits fichiers JSON des modules (notes, pauses...) : nom du fichier vers son texte.
    var moduleFiles: [String: String]? = nil
    /// Réglages de l'app (property list), sans ce qui touche au verrouillage ni à l'état du téléphone.
    var preferences: Data? = nil

    /// Rien d'utile à garder (les réglages seuls ne comptent pas).
    var isEmpty: Bool {
        return places.isEmpty && sessions.isEmpty && (employers ?? []).isEmpty && (contracts ?? []).isEmpty
            && (shifts ?? []).isEmpty && (leaves ?? []).isEmpty && (moduleFiles ?? [:]).isEmpty
    }
}

enum DataImportError: Error, Equatable {
    case notOurs
    case tooRecent
    case unreadable

    var message: String {
        switch self {
        case .notOurs: return "Ce fichier ne vient pas de Life Tracker."
        case .tooRecent: return "Ce fichier vient d'une version plus récente de l'app. Mets l'app à jour puis réessaie."
        case .unreadable: return "Je n'arrive pas à lire ce fichier. Il est peut-être abîmé ou pas encore téléchargé."
        }
    }
}

enum DataExport {
    static let appName: String = "PersonalLifeTracker"
    /// Lieux et sessions seulement.
    static let baseFormatVersion: Int = 1
    /// Le plus récent que cette version sait lire et écrire.
    static let currentFormatVersion: Int = 2
    static let fileName: String = "PersonalLifeTracker-export.json"

    static func makeDocument(places: [ExportedPlace], sessions: [ExportedSession], exportedAt: Date) -> ExportDocument {
        return ExportDocument(app: appName, formatVersion: baseFormatVersion, exportedAt: exportedAt,
                              places: places, sessions: sessions)
    }

    /// JSON lisible, clés triées (sortie stable), dates ISO 8601.
    static func encode(_ document: ExportDocument) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(document)
    }

    static func decode(_ data: Data) throws -> ExportDocument {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(ExportDocument.self, from: data)
    }

    /// Lecture d'un fichier choisi par l'utilisateur : refuse ce qui n'est pas à nous ou trop récent.
    static func importDocument(_ data: Data) throws -> ExportDocument {
        guard let document = try? decode(data) else { throw DataImportError.unreadable }
        if document.app != appName { throw DataImportError.notOurs }
        if document.formatVersion > currentFormatVersion { throw DataImportError.tooRecent }
        return document
    }

    /// Écrit le JSON dans un fichier temporaire et renvoie son adresse (pour le partage).
    static func writeTemporaryFile(_ document: ExportDocument) throws -> URL {
        let data: Data = try encode(document)
        let url: URL = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        try data.write(to: url, options: [.atomic])
        return url
    }
}
