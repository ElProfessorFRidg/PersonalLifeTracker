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
}

struct EchCalendarView: View {
    @Environment(ModuleStore.self) private var modules
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @State private var state: EchCalendarState = EchCalendarState()
    @State private var names: [EchCalendarName] = []
    @State private var upcoming: [EchLiveEvent] = []
    @State private var authorized: Bool = false
    @State private var refused: Bool = false

    var body: some View {
        Group {
            if authorized {
                agenda.toolSettings("Calendriers") { calendarsCard }
            } else {
                request
            }
        }
        .onAppear { reload() }
    }

    private var request: some View {
        PLTHeroScreen(title: "Agenda comme contrainte") {
            ToolHeadline(refused ? "Accès refusé" : "Agenda pas relié")
            PLTHeroCaption(refused ? "Il me faut l'accès complet au calendrier." : "Lecture seule : je garde les heures, jamais les titres.")
        } content: {
            EmptyView()
        } bar: {
            if refused, let url = URL(string: "app-settings:") {
                Link("Ouvrir les réglages", destination: url).buttonStyle(.pltPrimary)
            } else {
                Button("Autoriser la lecture du calendrier") { ask() }.buttonStyle(.pltPrimary)
            }
        }
    }

    private var agenda: some View {
        PLTHeroScreen(title: "Agenda comme contrainte") {
            if let next = upcoming.first {
                PLTHeroCaption("Prochain rendez-vous")
                PLTHeroFigure(Formatting.clock(next.start, calendar: Calendar.current))
                PLTHeroCaption("\(DonneesText.dayTitle(next.start, calendar: Calendar.current)), \(next.title)")
            } else {
                ToolHeadline("Aucun rendez-vous dans les 5 prochaines semaines")
            }
        } content: {
            if !upcoming.isEmpty { eventsList }
        }
    }

    private var eventsList: some View {
        PLTListGroup {
            ForEach(upcoming) { event in
                PLTRow(symbol: "calendar", tone: .neutral, title: event.title,
                       subtitle: "\(DonneesText.dayTitle(event.start, calendar: Calendar.current)), \(HorText.span(event.start, event.end))",
                       value: modules.isActive("blocked_periods") ? "Bloquer" : nil,
                       showsSeparator: event.id != upcoming.last?.id,
                       action: blockAction(event))
            }
        }
    }

    private func blockAction(_ event: EchLiveEvent) -> (() -> Void)? {
        if !modules.isActive("blocked_periods") { return nil }
        return { block(event) }
    }

    private var calendarsCard: some View {
        PLTCard {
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
            EchLiveEvent(id: $0.offset, title: $0.element.title ?? "Sans titre", start: $0.element.startDate, end: $0.element.endDate)
        }
    }

    private func block(_ event: EchLiveEvent) {
        let calendar: Calendar = Calendar.current
        let a: DateComponents = calendar.dateComponents([.hour, .minute], from: event.start)
        let b: DateComponents = calendar.dateComponents([.hour, .minute], from: event.end)
        let day: Date = calendar.startOfDay(for: event.start)
        var block: HorBlock = HorBlock(startDay: day, endDay: day)
        if calendar.isDate(event.start, inSameDayAs: event.end) {
            block.startMinute = (a.hour ?? 0) * 60 + (a.minute ?? 0)
            block.endMinute = (b.hour ?? 0) * 60 + (b.minute ?? 0)
        } else {
            block.endDay = calendar.startOfDay(for: event.end.addingTimeInterval(-1))
        }
        var all: [HorBlock] = HorStores.blocks.load(defaultValue: [])
        all.append(block)
        HorStores.blocks.save(all)
        let id: UUID = block.id
        undoCenter?.register(message: "Période bloquée") {
            var current: [HorBlock] = HorStores.blocks.load(defaultValue: [])
            current.removeAll { $0.id == id }
            HorStores.blocks.save(current)
        }
    }
}
