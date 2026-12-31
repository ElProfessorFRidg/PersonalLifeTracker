import Foundation

/// Ton ancien taf : le contrat est fini et t'y as rien refait depuis. Y passer n'est plus une journée de travail. Pur.
enum FormerJob {
    /// Le contrat de ce lieu, ou un contrat sans lieu noté : il peut être ici.
    struct Deal: Equatable {
        let end: Date?
        let placeIDs: [UUID]
    }

    /// À partir de quand ce lieu n'est plus ton taf : le surlendemain du dernier jour, une fermeture tardive finit après minuit.
    /// Nil : un contrat continue, ou aucun ne parle de ce lieu.
    static func over(place: UUID, deals: [Deal], calendar: Calendar) -> Date? {
        let here: [Deal] = deals.filter { $0.placeIDs.isEmpty || $0.placeIDs.contains(place) }
        if here.contains(where: { $0.end == nil }) { return nil }
        return here.compactMap { $0.end }.max().flatMap { calendar.date(byAdding: .day, value: 2, to: calendar.startOfDay(for: $0)) }
    }

    /// `lastWork` : ta dernière session confirmée ici. `lastShift` : le dernier créneau à ton planning, passé ou à venir.
    /// Une des deux après la fin : ça a été prolongé, tu y bosses toujours.
    static func isFormer(place: UUID, deals: [Deal], lastWork: Date?, lastShift: Date?, now: Date, calendar: Calendar) -> Bool {
        guard let limit = over(place: place, deals: deals, calendar: calendar), now >= limit else { return false }
        return !([lastWork, lastShift].compactMap { $0 }.contains { $0 >= limit })
    }
}
