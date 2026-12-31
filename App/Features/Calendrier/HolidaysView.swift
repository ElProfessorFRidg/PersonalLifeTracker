import SwiftUI

/// Vacances et fériés : un écran, deux onglets. Sans cours ni zone choisie, les fériés d'abord.
struct HolidaysView: View {
    enum Page: String, CaseIterable, Identifiable {
        case feasts
        case school

        var id: String { return rawValue }
        var title: String { return self == .feasts ? "Fériés" : "Vacances" }
    }

    @Environment(\.pltOpenedPart) private var openedPart
    @State private var chosen: Page?

    init(page: Page? = nil) {
        _chosen = State(initialValue: page)
    }

    var body: some View {
        FactsReader { (facts: AppFacts) in
            let page: Page = chosen ?? first(facts)
            if page == .feasts {
                BLHolidayView { picker(page) }
            } else {
                CalendrierScolaireView { picker(page) }
            }
        }
    }

    private func first(_ facts: AppFacts) -> Page {
        if openedPart == "holiday_outlook" { return .feasts }
        let studies: Bool = SchoolCalendarStore().zone != nil || facts.sessions.contains { $0.activity == .education } || facts.shifts.contains { $0.activity == .education }
        return studies ? .school : .feasts
    }

    private func picker(_ page: Page) -> some View {
        Picker("Page", selection: Binding<Page>(get: { page }, set: { chosen = $0 })) {
            ForEach(Page.allCases) { (one: Page) in Text(one.title).tag(one) }
        }
        .pickerStyle(.segmented)
        .padding(.bottom, Theme.Spacing.s)
    }
}
