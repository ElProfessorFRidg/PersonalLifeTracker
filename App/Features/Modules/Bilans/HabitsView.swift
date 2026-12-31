import SwiftUI

/// Régularité : tes jours et tes heures d'habitude, ou tes dernières semaines comparées à celles d'avant.
struct HabitsView: View {
    enum Page: String, CaseIterable, Identifiable {
        case days
        case before

        var id: String { return rawValue }
        var title: String { return self == .days ? "Mes jours" : "Avant et maintenant" }
    }

    @State private var page: Page

    init(page: Page = .days) { _page = State(initialValue: page) }

    var body: some View {
        if page == .days {
            BLRegularityView { picker }
        } else {
            BLSelfCompareView { picker }
        }
    }

    private var picker: some View {
        Picker("Page", selection: $page) {
            ForEach(Page.allCases) { (one: Page) in Text(one.title).tag(one) }
        }
        .pickerStyle(.segmented)
        .padding(.bottom, Theme.Spacing.s)
    }
}
