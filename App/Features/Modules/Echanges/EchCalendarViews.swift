import EventKit
import SwiftUI

/// Lecture seule du calendrier iOS. Rien n'y est écrit, aucun titre n'est gardé.
enum EchCalendarReader {
    static var isAuthorized: Bool { return EKEventStore.authorizationStatus(for: .event) == .fullAccess }

    static func events(in store: EKEventStore, now: Date = Date()) -> [EKEvent] {
        let calendar: Calendar = Calendar.current
        let start: Date = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now)) ?? now
        let end: Date = calendar.date(byAdding: .day, value: 35, to: start) ?? now
        return store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: nil))
    }

    /// Relit le calendrier et met le cache (plages horaires seulement) à jour. Sans autorisation, vide le cache.
    static func refresh() {
        var state: EchCalendarState = EchStores.calendar.load(defaultValue: EchCalendarState())
        if isAuthorized {
            let store: EKEventStore = EKEventStore()
            let times: [EchEventTime] = events(in: store).map { (e: EKEvent) -> EchEventTime in
                return EchEventTime(calendarID: e.calendar.calendarIdentifier, start: e.startDate, end: e.endDate,
                                    isAllDay: e.isAllDay, isBirthday: e.calendar.type == .birthday)
            }
            state.busy = EchCalendarRules.busy(times, state: state)
        } else {
            state.busy = []
        }
        EchStores.calendar.save(state)
    }
}

private struct EchCalendarName: Identifiable {
    let id: String
    let title: String
}

private struct EchLiveEvent: Identifiable {
    let id: Int
    let title: String
    let start: Date
    let end: Date
    let isAllDay: Bool
}

struct EchCalendarView<Top: View>: View {
    @Environment(ModuleStore.self) private var modules
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @State private var state: EchCalendarState = EchCalendarState()
    @State private var names: [EchCalendarName] = []
    @State private var upcoming: [EchLiveEvent] = []
    @State private var authorized: Bool = false
    @State private var refused: Bool = false
    @State private var blocks: [HorBlock] = []
    @Environment(\.scenePhase) private var scenePhase
    private let top: Top

    /// `top` : le choix de la page, au-dessus du titre.
    init(@ViewBuilder top: () -> Top) { self.top = top() }

    /// Lu par l'app : autorisé par l'iPhone et voulu ici.
    private var isCounted: Bool { return modules.isActive("calendar_constraints") }

    var body: some View {
        Group {
            if authorized && isCounted {
                agenda.toolSettings("Calendriers") { calendarsCard }
            } else {
                request
            }
        }
        .onAppear { reload() }
        // Au retour des Réglages iOS, l'autorisation a pu changer.
        .onChange(of: scenePhase) { (_: ScenePhase, phase: ScenePhase) in
            if phase == .active { reload() }
        }
    }

    private var request: some View {
        PLTHeroScreen(title: "Périodes bloquées") {
            top
            ToolHeadline(refused ? "Accès refusé" : "Agenda pas relié")
            PLTHeroCaption(refused ? "Il me faut l'accès complet au calendrier." : "Lecture seule : je garde les heures, jamais les titres.")
        } content: {
            EmptyView()
        } bar: {
            if authorized {
                Button("Compter mon agenda") {
                    modules.setEnabled("calendar_constraints", true)
                    reload()
                }
                .buttonStyle(.pltPrimary)
            } else if refused, let url = URL(string: "app-settings:") {
                Link("Réglages de l'iPhone", destination: url).buttonStyle(.pltPrimary)
            } else {
                Button("Autoriser la lecture du calendrier") { ask() }.buttonStyle(.pltPrimary)
            }
        }
    }

    private var agenda: some View {
        FactsReader { (facts: AppFacts) in
            let items: [AgendaItem] = upcoming.map { item($0, facts: facts) }
            let clashes: Int = items.filter { $0.clash != nil }.count
            PLTHeroScreen(title: "Périodes bloquées") {
                top
                if let next = upcoming.first {
                    PLTHeroCaption("Prochain rendez-vous")
                    PLTHeroFigure(next.isAllDay ? "Toute la journée" : Formatting.clock(next.start, calendar: Calendar.current))
                    PLTHeroCaption("\(DonneesText.capitalized(DonneesText.nearDay(next.start, calendar: Calendar.current))), \(next.title)")
                } else {
                    ToolHeadline("Aucun rendez-vous dans les 5 prochaines semaines")
                }
            } content: {
                if clashes > 0 {
                    PLTBanner(kind: .warning, title: DonneesText.plural(clashes, "rendez-vous pendant ton taf", "rendez-vous pendant ton taf"))
                }
                AgendaDays(items: items) { (chosen: AgendaItem) in
                    if let event = upcoming.first(where: { $0.id == chosen.id }) { block(event) }
                }
            }
        }
    }

    private func item(_ event: EchLiveEvent, facts: AppFacts) -> AgendaItem {
        let shift: ShiftFact? = AgendaItem.clash(start: event.start, end: event.end, isAllDay: event.isAllDay, shifts: facts.shifts)
        return AgendaItem(id: event.id, title: event.title, start: event.start, end: event.end, isAllDay: event.isAllDay,
                          clash: shift.map { HorText.span($0.start, $0.end) },
                          isBlocked: modules.isActive("blocked_periods") ? EchCalendarRules.isBlocked(block(for: event), in: blocks) : nil)
    }

    private func block(for event: EchLiveEvent) -> HorBlock {
        return EchCalendarRules.block(start: event.start, end: event.end, isAllDay: event.isAllDay, calendar: Calendar.current)
    }

    private var calendarsCard: some View {
        PLTCard {
            Toggle("Compter mon agenda", isOn: Binding(get: { isCounted }, set: { modules.setEnabled("calendar_constraints", $0) }))
            Toggle("Compter les journées entières", isOn: Binding(get: { state.includesAllDay }, set: { state.includesAllDay = $0; persist() }))
            ForEach(names) { item in
                Text(item.title).font(.subheadline.weight(.semibold)).accessibilityHidden(true)
                Picker(item.title, selection: level(item.id)) {
                    Text("Bloque").tag(0)
                    Text("À éviter").tag(1)
                    Text("Ignoré").tag(2)
                }
                .pickerStyle(.segmented)
            }
        }
    }

    private func level(_ id: String) -> Binding<Int> {
        return Binding(get: { state.excluded.contains(id) ? 2 : (state.soft.contains(id) ? 1 : 0) }, set: { value in
            state.excluded.removeAll { $0 == id }
            state.soft.removeAll { $0 == id }
            if value == 1 { state.soft.append(id) }
            if value == 2 { state.excluded.append(id) }
            persist()
        })
    }

    private func ask() {
        Task { @MainActor in
            let granted: Bool = (try? await EKEventStore().requestFullAccessToEvents()) ?? false
            refused = !granted
            if granted { modules.setEnabled("calendar_constraints", true) }
            reload()
        }
    }

    private func persist() {
        EchStores.calendar.save(state)
        reload()
    }

    private func reload() {
        EchCalendarReader.refresh()
        state = EchStores.calendar.load(defaultValue: EchCalendarState())
        authorized = EchCalendarReader.isAuthorized
        blocks = HorStores.blocks.load(defaultValue: [])
        let status: EKAuthorizationStatus = EKEventStore.authorizationStatus(for: .event)
        if status == .denied || status == .restricted || status == .writeOnly { refused = true }
        guard authorized else { return }
        let store: EKEventStore = EKEventStore()
        names = store.calendars(for: .event).filter { $0.type != .birthday }
            .map { EchCalendarName(id: $0.calendarIdentifier, title: $0.title) }
        let kept: [EKEvent] = EchCalendarReader.events(in: store).filter { (e: EKEvent) -> Bool in
            return e.endDate > Date() && e.calendar.type != .birthday && !state.excluded.contains(e.calendar.calendarIdentifier)
                && (state.includesAllDay || !e.isAllDay)
        }
        upcoming = Array(kept.sorted { $0.startDate < $1.startDate }.prefix(10)).enumerated().map {
            EchLiveEvent(id: $0.offset, title: $0.element.title ?? "Sans titre", start: $0.element.startDate,
                         end: $0.element.endDate, isAllDay: $0.element.isAllDay)
        }
    }

    private func block(_ event: EchLiveEvent) {
        let added: HorBlock = block(for: event)
        var all: [HorBlock] = HorStores.blocks.load(defaultValue: [])
        if EchCalendarRules.isBlocked(added, in: all) { return }
        all.append(added)
        HorStores.blocks.save(all)
        blocks = all
        let id: UUID = added.id
        undoCenter?.register(message: "Période bloquée") {
            var current: [HorBlock] = HorStores.blocks.load(defaultValue: [])
            current.removeAll { $0.id == id }
            HorStores.blocks.save(current)
            blocks = current
        }
    }
}
