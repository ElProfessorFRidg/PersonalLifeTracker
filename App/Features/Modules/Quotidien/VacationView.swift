import SwiftUI

/// Mode vacances : le suivi en pause, ou ta liste avant de partir.
struct VacationView: View {
    enum Page: String, CaseIterable, Identifiable {
        case pause
        case list

        var id: String { return rawValue }
        var title: String { return self == .pause ? "Pause" : "Ma liste" }
    }

    @State private var page: Page

    init(page: Page = .pause) { _page = State(initialValue: page) }

    var body: some View {
        if page == .pause {
            VacationPauseView { picker }
        } else {
            VacationPrepView(onPause: { withAnimation(.smooth) { page = .pause } }, top: { picker })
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
