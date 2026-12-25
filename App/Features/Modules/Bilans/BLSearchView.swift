import SwiftUI
import SwiftData

struct BLSearchView: View {
    @Environment(ModuleStore.self) private var moduleStore
    @Query private var sessions: [WorkSession]
    @Query private var places: [Place]
    @State private var query: String = ""
    @State private var memo: Memo<AppFacts, BLSearchIndex> = Memo()
    @AppStorage("plt.search.recent") private var recentRaw: String = ""

    var body: some View {
        PLTScreen(title: "Recherche") {
            PLTTextField("Lieu, jour, note, employeur, outil", text: $query)
                .textFieldStyle(.plt)
                .autocorrectionDisabled()
                .frame(minHeight: 44)
                .onSubmit { remember() }
            if query.trimmingCharacters(in: .whitespaces).isEmpty {
                recents
                suggestions
            } else {
                FactsReader { facts in
                    results(facts)
                }
            }
        }
    }

    private var recentList: [String] {
        return recentRaw.split(separator: "\n").map(String.init)
    }

    private func remember() {
        let q: String = query.trimmingCharacters(in: .whitespaces)
        if q.isEmpty { return }
        recentRaw = Array(([q] + recentList.filter { $0 != q }).prefix(6)).joined(separator: "\n")
    }

    @ViewBuilder
    private var recents: some View {
        if !recentList.isEmpty {
            PLTSectionHeader(title: "Récentes", actionTitle: "Effacer") { recentRaw = "" }
            PLTListGroup {
                ForEach(recentList, id: \.self) { q in
                    PLTRow(symbol: "clock", tone: .neutral, title: q) { query = q }
                }
            }
        }
    }

    /// Ce qui existe déjà chez toi, à un toucher.
    @ViewBuilder
    private var suggestions: some View {
        let known: [Place] = places.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        if !known.isEmpty {
            PLTSectionHeader(title: "Lieux")
            PLTListGroup {
                ForEach(known, id: \.uid) { (place: Place) in
                    NavigationLink {
                        LieuDetailView(place: place)
                    } label: {
                        PLTRow(symbol: place.type.symbolName, tone: place.type.tone, title: place.name,
                               showsChevron: true, showsSeparator: place.uid != known.last?.uid)
                    }
                    .buttonStyle(.pltRow)
                }
            }
        }
        let latest: [WorkSession] = Array(sessions.sorted { $0.startDate > $1.startDate }.prefix(5))
        if !latest.isEmpty {
            PLTSectionHeader(title: "Dernières sessions")
            PLTListGroup {
                ForEach(latest, id: \.uid) { (session: WorkSession) in
                    NavigationLink {
                        SessionDetailView(session: session)
                    } label: {
                        PLTRow(symbol: session.activity.symbolName, tone: session.activity.tone, title: session.place?.name ?? session.activity.title,
                               subtitle: DonneesText.capitalized(DonneesText.dayTitle(session.startDate, calendar: session.calendar)),
                               value: Formatting.clock(session.startDate, calendar: session.calendar),
                               showsChevron: true, showsSeparator: session.uid != latest.last?.uid)
                    }
                    .buttonStyle(.pltRow)
                }
            }
        }
    }

    private func modules() -> [BLSearchItem] {
        return ModuleRegistry.all.filter { !$0.isMandatory && moduleStore.isActive($0.id) }.map { (m: ModuleDefinition) -> BLSearchItem in
            return BLSearchItem(id: "m-\(m.id)", kind: .module(m.id), title: m.title, subtitle: m.summary, extra: "outil")
        }
    }

    @ViewBuilder
    private func results(_ facts: AppFacts) -> some View {
        // Rangé une fois à la première lettre, pas à chacune.
        let index: BLSearchIndex = memo(facts) { BLSearchIndex(BilansSearch.items(facts: facts, now: Date(), calendar: Calendar.current) + modules()) }
        let found: [BLSearchItem] = index.search(query)
        if found.isEmpty {
            CTEmpty(symbol: "magnifyingglass", title: "Rien trouvé")
        } else {
            PLTListGroup {
                ForEach(found) { item in
                    link(item, isLast: item.id == found.last?.id)
                }
            }
        }
    }

    private func link(_ item: BLSearchItem, isLast: Bool) -> some View {
        NavigationLink {
            // Ouvrir un résultat garde aussi la recherche, sans passer par la touche du clavier.
            destination(item)
                .onAppear { remember() }
        } label: {
            PLTRow(symbol: symbol(item.kind), title: item.title, subtitle: item.subtitle, showsChevron: true, showsSeparator: !isLast)
        }
        .buttonStyle(.pltRow)
    }

    private func symbol(_ kind: BLSearchItem.Kind) -> String {
        switch kind {
        case .session: return "clock"
        case .place: return "mappin"
        case .shift: return "calendar"
        case .employer: return "building.2"
        case .module: return "square.grid.2x2"
        }
    }

    @ViewBuilder
    private func destination(_ item: BLSearchItem) -> some View {
        switch item.kind {
        case .session(let id):
            if let session = sessions.first(where: { $0.uid == id }) {
                SessionDetailView(session: session)
            }
        case .place(let id):
            if let place = places.first(where: { $0.uid == id }) {
                LieuDetailView(place: place)
            }
        case .shift(let date):
            PlanningJourView(day: date)
        case .employer:
            EmploiView()
        case .module(let id):
            ModuleScreenHost(moduleID: id)
        }
    }
}
