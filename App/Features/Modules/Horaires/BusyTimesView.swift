import SwiftUI

/// Quand tu n'es pas libre : les périodes que tu bloques, et ton agenda perso. Mes dispos lit les deux.
struct BusyTimesView: View {
    enum Page: String, CaseIterable, Identifiable {
        case blocks
        case agenda

        var id: String { return rawValue }
        var title: String { return self == .blocks ? "Mes périodes" : "Agenda perso" }
    }

    @State private var page: Page
    /// Revenir de l'agenda ne rouvre pas la saisie du jour.
    @State private var hasLeft: Bool = false
    private let day: Date?

    /// `day` : jour à bloquer quand on vient du Planning.
    init(page: Page = .blocks, day: Date? = nil) {
        self.day = day
        _page = State(initialValue: page)
    }

    var body: some View {
        if page == .blocks {
            HorBlockedView(day: hasLeft ? nil : day) { picker }
        } else {
            EchCalendarView { picker }
                .onAppear { hasLeft = true }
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
