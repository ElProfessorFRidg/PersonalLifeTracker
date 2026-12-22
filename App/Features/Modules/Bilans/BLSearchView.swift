import SwiftUI
import SwiftData

struct BLSearchView: View {
    @Query private var sessions: [WorkSession]
    @Query private var places: [Place]
    @State private var query: String = ""
    @AppStorage("plt.search.recent") private var recentRaw: String = ""

    var body: some View {
        PLTScreen(title: "Recherche") {
            TextField("Lieu, jour, note, employeur, outil", text: $query)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .frame(minHeight: 44)
                .onSubmit { remember() }
            if query.trimmingCharacters(in: .whitespaces).isEmpty {
                recents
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
        if recentList.isEmpty {
            CTNote(text: "Essaie « samedi courses », un nom de lieu ou un mot de tes notes.")
        } else {
            PLTSectionHeader(title: "Récentes", actionTitle: "Effacer") { recentRaw = "" }
            PLTListGroup {
                ForEach(recentList, id: \.self) { q in
                    PLTRow(symbol: "clock", tone: .neutral, title: q) { query = q }
                }
            }
        }
    }

    private func modules() -> [BLSearchItem] {
        return ModuleRegistry.all.filter { $0.isAvailable && !$0.isMandatory }.map { (m: ModuleDefinition) -> BLSearchItem in
            return BLSearchItem(id: "m-\(m.id)", kind: .module(m.id), title: m.title, subtitle: m.summary, extra: "outil")
        }
    }

    @ViewBuilder
    private func results(_ facts: AppFacts) -> some View {
        let all: [BLSearchItem] = BilansSearch.items(facts: facts, now: Date(), calendar: Calendar.current) + modules()
        let found: [BLSearchItem] = BilansSearch.search(query: query, items: all)
        if found.isEmpty {
            PLTEmptyState(symbol: "magnifyingglass", title: "Rien trouvé", message: "Essaie un mot plus court ou un autre jour.")
        }
        ForEach(found) { item in
            link(item)
        }
    }

    @ViewBuilder
    private func link(_ item: BLSearchItem) -> some View {
        NavigationLink {
            destination(item)
        } label: {
            PLTListGroup {
                PLTRow(symbol: symbol(item.kind), title: item.title, subtitle: item.subtitle, showsChevron: true, showsSeparator: false)
            }
        }
        .buttonStyle(.plain)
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
