import SwiftUI
import SwiftData
import Observation

/// Donne une photographie `AppFacts` de la base à son contenu. À utiliser dans tous les écrans de modules.
/// Dans l'app, elle vient de la racine (`sharesFacts`) : ouvrir un écran ne relit rien.
struct FactsReader<Content: View>: View {
    @Environment(\.sharedFacts) private var shared
    @Environment(\.modelContext) private var context
    private let content: (AppFacts) -> Content

    init(@ViewBuilder content: @escaping (AppFacts) -> Content) {
        self.content = content
    }

    var body: some View {
        // Le mode démo a sa propre base : il lit la sienne.
        if let shared = shared, shared.container === context.container {
            content(shared.facts)
        } else {
            FactsQueries { (read: SharedFacts) in content(read.facts) }
        }
    }
}

/// Une photographie et la base d'où elle vient. Le même objet tant que rien ne change.
final class SharedFacts {
    let facts: AppFacts
    let container: ModelContainer

    init(facts: AppFacts, container: ModelContainer) {
        self.facts = facts
        self.container = container
    }
}

private struct SharedFactsKey: EnvironmentKey {
    static let defaultValue: SharedFacts? = nil
}

extension EnvironmentValues {
    var sharedFacts: SharedFacts? {
        get { return self[SharedFactsKey.self] }
        set { self[SharedFactsKey.self] = newValue }
    }
}

private struct FactsSharing: ViewModifier {
    func body(content: Content) -> some View {
        FactsQueries { (read: SharedFacts) in content.environment(\.sharedFacts, read) }
    }
}

extension View {
    /// Une seule lecture de la base pour tout ce qui est dessous, feuilles comprises. À poser une fois, à la racine.
    func sharesFacts() -> some View {
        return modifier(FactsSharing())
    }
}

/// La lecture elle-même : suit la base et refait la photographie quand elle change.
private struct FactsQueries<Content: View>: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.modelContext) private var context
    @Query(sort: \WorkSession.startDate) private var sessions: [WorkSession]
    @Query private var places: [Place]
    @Query(sort: \PlannedShift.start) private var shifts: [PlannedShift]
    @Query private var employers: [Employer]
    @Query private var contracts: [Contract]
    @Query private var rates: [PayRate]
    @Query(sort: \LeaveEntry.startDay) private var leaves: [LeaveEntry]
    private let content: (SharedFacts) -> Content

    init(@ViewBuilder content: @escaping (SharedFacts) -> Content) {
        self.content = content
    }

    var body: some View {
        content(FactsCache.shared.facts(key: cacheKey, container: context.container, build: { buildFacts() }))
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

/// Garde la dernière photographie, la même pour toute l'app : ouvrir un écran ne relit pas l'historique, et plusieurs cartes
/// du même écran le partagent. `revision` est observée : la modifier redessine ce qui la lit.
@MainActor
@Observable
final class FactsCache {
    static let shared: FactsCache = FactsCache()

    private var revision: Int = 0
    /// Gardée avec sa base : deux bases ne se confondent jamais.
    @ObservationIgnored private var stored: SharedFacts? = nil
    @ObservationIgnored private var storedKey: Int? = nil
    @ObservationIgnored private var round: Int = 0

    func facts(key: Int, container: ModelContainer, build: () -> AppFacts) -> SharedFacts {
        _ = revision
        if let known = stored, storedKey == key, known.container === container { return known }
        round += 1
        let mine: Int = round
        let facts: AppFacts = withObservationTracking {
            return build()
        } onChange: { [weak self] in
            // Appelé juste avant la modification : on relit au tour suivant, une fois la nouvelle valeur en place.
            Task { @MainActor in self?.invalidate(mine) }
        }
        let fresh: SharedFacts = SharedFacts(facts: facts, container: container)
        stored = fresh
        storedKey = key
        return fresh
    }

    /// Une vieille lecture déjà remplacée ne redessine rien.
    private func invalidate(_ old: Int) {
        guard old == round else { return }
        stored = nil
        revision += 1
    }
}
