import SwiftUI

/// Retenir ou non les collègues lus sur un planning (section 120). Rien n'est gardé sans un oui.
enum TeamImport {
    static let key: String = "plt.team.fromPlanning"
    static let yes: String = "yes"
    static let no: String = "no"

    /// L'équipe retenue, vide si la fonction est coupée.
    @MainActor
    static func known(_ store: ModuleStore) -> [EchMember] {
        return store.isActive("team_swaps") ? EchStores.team.load(defaultValue: []) : []
    }

    static func store(_ mates: [ScheduleTeamReader.Mate], now: Date = Date(), calendar: Calendar) {
        if mates.isEmpty { return }
        let old: Date = calendar.date(byAdding: .day, value: -60, to: now) ?? now
        var team: [EchMember] = ScheduleTeamReader.merging(EchStores.team.load(defaultValue: []), mates: mates, calendar: calendar)
        for index in team.indices {
            team[index].slots.removeAll { $0.end < old }
            team[index].weeks.removeAll { $0 < old }
            team[index].unread?.removeAll { $0 < old }
        }
        EchStores.team.save(team)
    }
}

/// Après l'enregistrement d'un planning d'équipe : une seule question, puis l'équipe suit toute seule.
struct PlanningTeamCard: View {
    let model: PlanningImportModel

    @Environment(\.palette) private var palette
    @Environment(ModuleStore.self) private var modules
    @AppStorage(TeamImport.key) private var choice: String = ""
    @State private var mates: [ScheduleTeamReader.Mate] = []
    @State private var isStored: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if isStored {
                PLTListGroup {
                    NavigationLink {
                        EchTeamView()
                    } label: {
                        PLTRow(symbol: "person.3.fill", tone: .neutral, title: "Mon équipe",
                               value: DonneesText.plural(mates.count, "personne", "personnes"), showsChevron: true, showsSeparator: false)
                    }
                    .buttonStyle(.pltRow)
                }
            } else if !mates.isEmpty && choice.isEmpty {
                PLTCard {
                    Text("Retenir ton équipe ?")
                        .font(.headline)
                        .foregroundStyle(palette.textPrimary)
                    Text("\(DonneesText.plural(mates.count, "personne", "personnes")), seulement sur cet iPhone")
                        .font(.subheadline)
                        .foregroundStyle(palette.textSecondary)
                    HStack(spacing: Theme.Spacing.s) {
                        Button("Oui") { accept() }
                        Button("Non") { choice = TeamImport.no }
                    }
                    .buttonStyle(.pltSecondary)
                }
            }
        }
        .task { await load() }
    }

    private func load() async {
        let isFollowed: Bool = choice == TeamImport.yes && modules.isActive("team_swaps")
        if !isFollowed && !choice.isEmpty { return }
        let found: [ScheduleTeamReader.Mate] = await model.mates()
        mates = found
        if isFollowed && !found.isEmpty { save() }
    }

    private func accept() {
        choice = TeamImport.yes
        modules.setEnabled("team_swaps", true)
        save()
    }

    private func save() {
        TeamImport.store(mates, calendar: PlanningSupport.calendar)
        isStored = true
    }
}
