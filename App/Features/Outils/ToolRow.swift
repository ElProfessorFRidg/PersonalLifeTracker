import SwiftUI

/// Une fonction d'Outils posée là où elle sert. Un toucher l'ouvre, l'activer avant n'est jamais demandé.
/// Celles qui sonnent ou changent un calcul montrent leur interrupteur tant qu'elles sont coupées.
struct ToolRow<Screen: View>: View {
    @Environment(\.palette) private var palette
    @Environment(ModuleStore.self) private var modules

    let id: String
    let title: String
    let value: String?
    let isLast: Bool
    let screen: () -> Screen

    init(_ id: String, title: String? = nil, value: String? = nil, isLast: Bool = false, @ViewBuilder screen: @escaping () -> Screen) {
        self.id = id
        self.title = title ?? ModuleRegistry.definition(for: id).map { ModuleIcons.shortTitle(for: $0) } ?? id
        self.value = value
        self.isLast = isLast
        self.screen = screen
    }

    private var isOn: Bool { return modules.isActive(id) }

    var body: some View {
        if isOn || !ToolSpots.switched.contains(id) {
            NavigationLink {
                screen().modifier(ToolOpening(id: id))
            } label: {
                PLTRow(symbol: ModuleIcons.symbol(for: id), title: title, value: value, showsChevron: true, showsSeparator: !isLast)
            }
            .buttonStyle(.plain)
        } else {
            Button(action: turnOn) {
                HStack(spacing: 0) {
                    PLTRow(symbol: ModuleIcons.symbol(for: id), title: title, value: value, showsSeparator: !isLast)
                    PLTSwitch(isOn: false, tint: palette.toggleOn)
                        .padding(.trailing, Theme.Spacing.m)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityRepresentation {
                Toggle(title, isOn: Binding<Bool>(get: { return false }, set: { (_: Bool) in turnOn() }))
            }
        }
    }

    private func turnOn() {
        modules.setEnabled(id, true)
        ModulePermissions.ask(for: id)
    }
}

extension ToolRow where Screen == ModuleScreenHost {
    init(_ id: String, title: String? = nil, value: String? = nil, isLast: Bool = false) {
        self.init(id, title: title, value: value, isLast: isLast) { ModuleScreenHost(moduleID: id) }
    }
}

/// Ouvrir une fonction sans effet de bord l'active : elle apparaît ensuite dans Outils.
struct ToolOpening: ViewModifier {
    @Environment(ModuleStore.self) private var modules
    let id: String

    func body(content: Content) -> some View {
        content.onAppear {
            if !modules.isActive(id) && !ToolSpots.switched.contains(id) { modules.setEnabled(id, true) }
        }
    }
}

/// Les fonctions d'un endroit, en un groupe. `screens` : celles qui s'ouvrent sur ce qui est affiché (ce jour, ce lieu).
struct ToolGroup: View {
    let spot: ToolSpot
    var title: String? = nil
    var names: [String: String] = [:]
    var screens: [String: @MainActor () -> AnyView] = [:]

    var body: some View {
        let ids: [String] = spot.toolIDs
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            if let title = title { PLTSectionHeader(title: title) }
            PLTListGroup {
                ForEach(ids, id: \.self) { (id: String) in
                    ToolRow(id, title: names[id], isLast: id == ids.last) {
                        if let screen = screens[id] {
                            screen()
                        } else {
                            ModuleScreenHost(moduleID: id)
                        }
                    }
                }
            }
        }
    }
}

/// Réveil et départ calculés pour un créneau à venir.
struct ShiftPrep: Equatable {
    var wake: Date? = nil
    var departure: Date? = nil

    var isEmpty: Bool { return wake == nil && departure == nil }

    @MainActor
    static func of(_ shiftID: UUID, facts: AppFacts, now: Date, calendar: Calendar) -> ShiftPrep {
        guard let shift = facts.shifts.first(where: { $0.id == shiftID }), shift.start > now else { return ShiftPrep() }
        let settings: WakeAlarmSettings = WakeAlarmService.store.load(defaultValue: WakeAlarmSettings())
        let alarm: WakeAlarm? = WakeAlarmService.alarms(facts: facts, settings: settings, now: now, calendar: calendar)
            .first(where: { $0.first.id == shiftID && $0.isOn })
        let minutes: Int = WakeAlarmService.minutes(to: shift, facts: facts)
        let leaves: Date = shift.start.addingTimeInterval(TimeInterval(-minutes * 60))
        return ShiftPrep(wake: alarm?.date, departure: minutes > 0 && leaves > now ? leaves : nil)
    }
}

/// Quand se lever et quand partir pour ce créneau. Rien si aucune des deux heures n'est connue.
struct ShiftPrepGroup: View {
    let prep: ShiftPrep
    let calendar: Calendar

    var body: some View {
        if !prep.isEmpty {
            PLTListGroup {
                if let wake = prep.wake {
                    ToolRow("wake_alarm", title: "Réveil", value: Formatting.clock(wake, calendar: calendar), isLast: prep.departure == nil)
                }
                if let departure = prep.departure {
                    ToolRow("travel_departure", title: "Partir à", value: Formatting.clock(departure, calendar: calendar), isLast: true)
                }
            }
        }
    }
}
