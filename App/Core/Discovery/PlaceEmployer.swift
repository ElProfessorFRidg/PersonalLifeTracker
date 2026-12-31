import Foundation

/// Employeur d'un lieu : celui du contrat rattaché, sinon le seul que tu as.
enum PlaceEmployer {
    static func name(for uid: UUID?, contracts: [Contract], now: Date = Date()) -> String? {
        if let linked = contracts.first(where: { (c: Contract) -> Bool in return uid.map { c.placeUIDs.contains($0) } ?? false }) { return linked.employer?.name }
        let names: Set<String> = Set(contracts.filter { ($0.endDate ?? .distantFuture) >= now }.compactMap { $0.employer?.name })
        return names.count == 1 ? names.first : nil
    }
}
