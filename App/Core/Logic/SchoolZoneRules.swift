import Foundation

/// Zone de vacances (A, B, C) d'après le code postal d'une adresse. Pur : Foundation seulement.
/// Académies de chaque zone : https://www.education.gouv.fr/calendrier-scolaire. La Corse et l'outre-mer ont leur propre calendrier.
enum SchoolZoneRules {
    private static let departments: [SchoolZone: Set<String>] = [
        // Besançon, Bordeaux, Clermont-Ferrand, Dijon, Grenoble, Limoges, Lyon, Poitiers.
        .a: ["25", "39", "70", "90", "24", "33", "40", "47", "64", "03", "15", "43", "63", "21", "58", "71", "89",
             "07", "26", "38", "73", "74", "19", "23", "87", "01", "42", "69", "16", "17", "79", "86"],
        // Aix-Marseille, Amiens, Lille, Nancy-Metz, Nantes, Nice, Normandie, Orléans-Tours, Reims, Rennes, Strasbourg.
        .b: ["04", "05", "13", "84", "02", "60", "80", "59", "62", "54", "55", "57", "88", "44", "49", "53", "72", "85",
             "06", "83", "14", "27", "50", "61", "76", "18", "28", "36", "37", "41", "45", "08", "10", "51", "52",
             "22", "29", "35", "56", "67", "68"],
        // Créteil, Montpellier, Paris, Toulouse, Versailles.
        .c: ["77", "93", "94", "11", "30", "34", "48", "66", "75", "09", "12", "31", "32", "46", "65", "81", "82",
             "78", "91", "92", "95"]
    ]

    static func zone(postalCode: String) -> SchoolZone? {
        guard postalCode.count == 5, postalCode.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        let department: String = String(postalCode.prefix(2))
        return departments.first(where: { $0.value.contains(department) })?.key
    }

    /// Le code postal est le dernier nombre à cinq chiffres : un numéro de rue peut en avoir autant.
    static func zone(address: String) -> SchoolZone? {
        let numbers: [Substring] = address.split(whereSeparator: { !($0.isASCII && $0.isNumber) })
        guard let code = numbers.last(where: { $0.count == 5 }) else { return nil }
        return zone(postalCode: String(code))
    }

    /// L'école décide, sinon la maison. Deux écoles dans deux zones : on ne devine pas.
    static func zone(schools: [String], homes: [String]) -> SchoolZone? {
        let found: Set<SchoolZone> = Set(schools.compactMap { zone(address: $0) })
        if found.count > 1 { return nil }
        return found.first ?? homes.compactMap { zone(address: $0) }.first
    }
}
