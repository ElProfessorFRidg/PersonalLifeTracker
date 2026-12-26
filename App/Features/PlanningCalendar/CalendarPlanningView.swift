import SwiftData
import SwiftUI
import UIKit

/// Choisir les calendriers de l'iPhone qui remplissent le planning. La fenêtre d'iOS s'ouvre au toucher du bouton.
struct CalendarPlanningView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @Environment(\.palette) private var palette
    @Query(sort: \Place.name) private var places: [Place]
    @Query(filter: #Predicate<PlannedShift> { $0.sourceRaw == "calendar" }, sort: \PlannedShift.start) private var shifts: [PlannedShift]
    @State private var entries: [CalendarPlanningSync.Entry] = []
    @State private var state: CalendarPlanningState = CalendarPlanningState()
    @State private var isAuthorized: Bool = CalendarPlanningSync.isAuthorized
    @State private var isRefused: Bool = false

    var body: some View {
        let coming: [PlannedShift] = shifts.filter { $0.end > Date() }
        return PLTHeroScreen(title: "Calendrier de l'iPhone") {
            if !isAuthorized {
                ToolHeadline(isRefused ? "Accès au calendrier refusé" : "Tes horaires sont dans Calendrier ?")
            } else if state.sources.isEmpty {
                ToolHeadline(entries.isEmpty ? "Aucun calendrier sur cet iPhone" : "Lequel contient tes horaires ?")
            } else {
                PLTHeroFigure("\(coming.count)", suffix: coming.count > 1 ? "créneaux à venir" : "créneau à venir")
                if let next = coming.first {
                    PLTHeroCaption("\(DonneesText.capitalized(DonneesText.nearDay(next.start, calendar: Calendar.current))), \(HorText.span(next.start, next.end))")
                }
            }
        } content: {
            if isAuthorized {
                ForEach(entries) { entry in card(entry) }
            }
        } bar: {
            if !isAuthorized {
                Button(isRefused ? "Réglages de l'iPhone" : "Autoriser la lecture") { isRefused ? openSettings() : ask() }
                    .buttonStyle(.pltPrimary)
            }
        }
        .onAppear { reload() }
        .onChange(of: scenePhase) { (_: ScenePhase, phase: ScenePhase) in
            if phase == .active { reload() }
        }
    }

    private func card(_ entry: CalendarPlanningSync.Entry) -> some View {
        let source: CalendarPlanningSource? = state.sources[entry.id]
        let choices: [Place] = places.filter { source?.activity == .education ? $0.type == .cours : ($0.type == .taf || $0.alsoWorksHere) }
        return PLTCard {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title).font(.headline)
                Text(entry.next.map { nextText($0) } ?? "Rien à venir")
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(2)
            }
            .accessibilityElement(children: .combine)
            Picker("Rôle de \(entry.title)", selection: role(entry.id)) {
                Text("Ignoré").tag(ActivityType?.none)
                Text("Taf").tag(ActivityType?.some(.work))
                Text("Cours").tag(ActivityType?.some(.education))
            }
            .pickerStyle(.segmented)
            if let source = source {
                KeywordField(keyword: source.keyword) { (word: String) in
                    var next: CalendarPlanningSource = source
                    next.keyword = word
                    apply(next, entry.id)
                }
                if choices.count > 1 {
                    PLTPickerRow("Lieu", selection: place(entry.id, source)) {
                        Text("Tous").tag(UUID?.none)
                        ForEach(choices) { (p: Place) in Text(p.name).tag(UUID?.some(p.uid)) }
                    }
                }
            }
        }
    }

    private func nextText(_ event: CalendarPlanningEvent) -> String {
        let title: String = event.title.isEmpty ? "Sans titre" : event.title
        return "\(DonneesText.dayTitle(event.start, calendar: Calendar.current)), \(HorText.span(event.start, event.end)), \(title)"
    }

    private func role(_ id: String) -> Binding<ActivityType?> {
        return Binding<ActivityType?>(get: { state.sources[id]?.activity }, set: { (activity: ActivityType?) in
            apply(activity.map { CalendarPlanningSource(activityRaw: $0.rawValue, keyword: state.sources[id]?.keyword ?? "") }, id)
        })
    }

    private func place(_ id: String, _ source: CalendarPlanningSource) -> Binding<UUID?> {
        return Binding<UUID?>(get: { source.placeUID }, set: { (uid: UUID?) in
            var next: CalendarPlanningSource = source
            next.placeUID = uid
            apply(next, id)
        })
    }

    private func apply(_ source: CalendarPlanningSource?, _ id: String) {
        if source == state.sources[id] { return }
        CalendarPlanningSync.set(source, for: id, context: context)
        state = CalendarPlanningSync.state
    }

    private func ask() {
        Task { @MainActor in
            isRefused = await CalendarPlanningSync.requestAccess() == false
            reload()
        }
    }

    private func reload() {
        isAuthorized = CalendarPlanningSync.isAuthorized
        if !isAuthorized && !CalendarPlanningSync.isUnasked { isRefused = true }
        guard isAuthorized else { return }
        CalendarPlanningSync.run(context: context)
        state = CalendarPlanningSync.state
        entries = CalendarPlanningSync.entries()
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
    }
}

/// Filtre facultatif, pour un calendrier qui mélange tout. Appliqué à la validation, pas à chaque lettre.
private struct KeywordField: View {
    let keyword: String
    let onCommit: (String) -> Void
    @State private var text: String = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        PLTTextField("Tous les événements", text: $text)
            .textFieldStyle(.plt)
            .focused($isFocused)
            .submitLabel(.done)
            .accessibilityLabel("Seulement si le titre contient")
            .onAppear { text = keyword }
            .onSubmit { onCommit(text) }
            .onChange(of: isFocused) { (_: Bool, focused: Bool) in
                if !focused { onCommit(text) }
            }
    }
}
