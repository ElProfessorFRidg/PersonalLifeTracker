import SwiftUI

/// Semaines types : celle qui se répète, ou des semaines A et B qui tournent. Les deux remplissent le planning.
struct TypicalWeeksView: View {
    enum Page: String, CaseIterable, Identifiable {
        case habit
        case cycle

        var id: String { return rawValue }
        var title: String { return self == .habit ? "Mon habitude" : "Semaines A et B" }
    }

    @State private var page: Page

    init(page: Page? = nil) {
        let hasCycle: Bool = !HorStores.rotation.load(defaultValue: HorRotation(anchor: Date(), weeks: [])).weeks.isEmpty
        _page = State(initialValue: page ?? (hasCycle ? .cycle : .habit))
    }

    var body: some View {
        if page == .habit {
            HorPatternView { picker }
        } else {
            HorRotationView { picker }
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
