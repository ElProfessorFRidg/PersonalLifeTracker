import SwiftUI
import SwiftData
import Observation

/// Lit la base et donne une photographie `AppFacts` à son contenu. À utiliser dans tous les écrans de modules.
struct FactsReader<Content: View>: View {
    @Environment(AppSettings.self) private var settings
    @Query(sort: \WorkSession.startDate) private var sessions: [WorkSession]
    @Query private var places: [Place]
    @Query(sort: \PlannedShift.start) private var shifts: [PlannedShift]
    @Query private var employers: [Employer]
    @Query private var contracts: [Contract]
    @Query private var rates: [PayRate]
    @Query(sort: \LeaveEntry.startDay) private var leaves: [LeaveEntry]
    /// La photographie est gardée tant que la base ne change pas : taper dans un champ ne relit pas tout l'historique.
    @State private var cache: FactsCache = FactsCache()
    private let content: (AppFacts) -> Content

    init(@ViewBuilder content: @escaping (AppFacts) -> Content) {
        self.content = content
    }

    var body: some View {
        content(cache.facts(key: cacheKey, build: { buildFacts() }))
    }

    /// Change dès qu'un objet est ajouté ou supprimé, ou que la base de calcul change. Les modifications d'un objet passent par l'observation.
    private var cacheKey: Int {
        var h: Hasher = Hasher()
        h.combine(settings.calculationBase)
        for s in sessions { h.combine(s.persistentModelID) }
        for p in places { h.combine(p.persistentModelID) }
        for s in shifts { h.combine(s.persistentModelID) }
        for e in employers { h.combine(e.persistentModelID) }
        for c in contracts { h.combine(c.persistentModelID) }
        for r in rates { h.combine(r.persistentModelID) }
        for l in leaves { h.combine(l.persistentModelID) }
        return h.finalize()
    }

    private func buildFacts() -> AppFacts {
        return FactsBuilder.build(base: settings.calculationBase, sessions: sessions, places: places, shifts: shifts,
                                  employers: employers, contracts: contracts, rates: rates, leaves: leaves)
    }
}

/// Garde la dernière photographie. `revision` est observée : la modifier redessine l'écran.
@MainActor
@Observable
final class FactsCache {
    private var revision: Int = 0
    @ObservationIgnored private var stored: AppFacts? = nil
    @ObservationIgnored private var storedKey: Int? = nil

    func facts(key: Int, build: () -> AppFacts) -> AppFacts {
        _ = revision
        if let known = stored, storedKey == key { return known }
        let fresh: AppFacts = withObservationTracking {
            return build()
        } onChange: { [weak self] in
            // Appelé juste avant la modification : on relit au tour suivant, une fois la nouvelle valeur en place.
            Task { @MainActor in self?.invalidate() }
        }
        stored = fresh
        storedKey = key
        return fresh
    }

    private func invalidate() {
        stored = nil
        revision += 1
    }
}
