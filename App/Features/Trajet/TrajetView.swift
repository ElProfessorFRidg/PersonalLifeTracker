import SwiftUI
import SwiftData

/// Écran `trajet` (section 35) : quand partir, puis mode de transport, marge et notifications par lieu.
struct TrajetView: View {
    @Environment(\.palette) private var palette
    @Environment(ModuleStore.self) private var modules
    @Query(sort: \Place.name) private var places: [Place]

    private let store: TravelSettingsStore = TravelSettingsStore.shared

    @State private var notificationsRefused: Bool = false
    @State private var showAddPlace: Bool = false
    /// Change quand les notifications viennent d'être autorisées : les rappels sont alors posés.
    @State private var permissionVersion: Int = 0

    private var modeBinding: Binding<TravelMode> {
        return Binding<TravelMode>(
            get: { return store.settings.defaultMode },
            set: { (newValue: TravelMode) in
                store.update { (s: inout TravelSettings) in s.defaultModeRaw = newValue.rawValue }
            }
        )
    }

    private var marginBinding: Binding<Int> {
        return Binding<Int>(
            get: { return store.settings.marginMinutes },
            set: { (v: Int) in store.update { (s: inout TravelSettings) in s.marginMinutes = v } }
        )
    }

    private var windowBinding: Binding<Int> {
        return Binding<Int>(
            get: { return store.settings.windowMinutes },
            set: { (v: Int) in store.update { (s: inout TravelSettings) in s.windowMinutes = v } }
        )
    }

    private var fallbackBinding: Binding<Int> {
        return Binding<Int>(
            get: { return store.settings.fallbackMinutes },
            set: { (v: Int) in store.update { (s: inout TravelSettings) in s.fallbackMinutes = v } }
        )
    }

    private var notifyBinding: Binding<Bool> {
        return Binding<Bool>(
            get: { return store.settings.notifyByDefault },
            set: { (v: Bool) in
                store.update { (s: inout TravelSettings) in s.notifyByDefault = v }
                if v { askNotificationPermission() }
            }
        )
    }

    var body: some View {
        FactsReader { (facts: AppFacts) in
            content(facts: facts)
        }
    }

    private func travelShifts(_ facts: AppFacts) -> [TravelShift] {
        let classes: [ClassSlot] = EcoleClasses.slots(facts: facts, snapshot: EcoleSnapshotLoader.load(),
                                                      active: ecoleActiveIDs(modules), from: Date(), days: 7,
                                                      calendar: Calendar.current)
        return EcoleClasses.travelShifts(facts: facts, classes: classes)
    }

    private func content(facts: AppFacts) -> some View {
        let shifts: [TravelShift] = travelShifts(facts)
        return PLTHeroScreen(title: "Pars maintenant") {
            PartirMaintenantCard(facts: facts, shifts: shifts)
        } content: {
            if notificationsRefused && wantsNotifications {
                PLTBanner(kind: .warning,
                          title: "Les notifications sont refusées",
                          actionTitle: "Réglages de l'iPhone",
                          action: { SystemSettings.open() })
            }

            defaults
            placesSection(facts: facts, shifts: shifts)
            if facts.places.count > 1 { MeasuredTripsSection(facts: facts).id("travel_calibration") }
        }
        .task(id: reminderKey(shifts)) {
            await TravelReminderSync.run(facts: facts, shifts: shifts, known: [:], active: ecoleActiveIDs(modules))
            let seen: Int = HomeTravelService.shared.updates
            await HomeTravelService.shared.refresh(shifts.map { ($0.placeUID, $0.start) }, places: facts.places)
            if HomeTravelService.shared.updates != seen && !Task.isCancelled {
                await TravelReminderSync.run(facts: facts, shifts: shifts, known: [:], active: ecoleActiveIDs(modules))
            }
        }
        .modifier(NotificationRefusal(isRefused: $notificationsRefused))
        .sheet(isPresented: $showAddPlace) {
            LieuAjoutView()
        }
    }

    private var wantsNotifications: Bool {
        return store.settings.notifyByDefault || store.settings.places.values.contains(where: { $0.notify })
    }

    private var defaults: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Réglages")
            PLTCard {
                Text("Transport par défaut")
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
                Picker("Mode de transport", selection: modeBinding) {
                    ForEach(TravelMode.allCases) { (mode: TravelMode) in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(minHeight: 44)
                PLTStepperRow("Marge de sécurité", valueText: "\(store.settings.marginMinutes) min", value: marginBinding,
                              in: 0...TravelDepartureRules.maxMarginMinutes, step: 5)
                Toggle("Notifications", isOn: notifyBinding)
                    .frame(minHeight: 44)
                if store.settings.notifyByDefault {
                    DOMention(text: "5 prochains départs programmés à chaque ouverture.",
                              detail: "Rouvre cet écran pour programmer les suivants. La durée vient de Plans avec du réseau, sinon d'un calcul à vol d'oiseau, sinon de ton réglage.")
                }
                DisclosureGroup("Plus de réglages") {
                    VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                        PLTStepperRow("Sur l'Accueil avant le départ", valueText: "\(store.settings.windowMinutes) min", value: windowBinding,
                                      in: 15...TravelDepartureRules.maxWindowMinutes, step: 15)
                        PLTStepperRow("Trajet si position inconnue", valueText: "\(store.settings.fallbackMinutes) min", value: fallbackBinding,
                                      in: 5...TravelDepartureRules.maxFallbackTravelMinutes, step: 5)
                    }
                    .padding(.top, Theme.Spacing.s)
                }
                .frame(minHeight: 44)
            }
        }
    }

    private func placesSection(facts: AppFacts, shifts: [TravelShift]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Par lieu")
            if places.isEmpty {
                PLTEmptyState(symbol: "mappin.and.ellipse",
                              title: "Aucun lieu",
                              actionTitle: "Ajouter un lieu",
                              action: { showAddPlace = true })
            } else {
                PLTListGroup {
                    ForEach(places) { (place: Place) in
                        TrajetPlaceRow(placeUID: place.uid, placeName: place.name,
                                       arrival: shifts.first(where: { $0.placeUID == place.uid })?.start ?? Date(),
                                       places: facts.places, onNotifyOn: { askNotificationPermission() })
                        if place.uid != places.last?.uid { DODivider() }
                    }
                }
            }
        }
    }

    private func reminderKey(_ shifts: [TravelShift]) -> String {
        let s: TravelSettings = store.settings
        let times: String = shifts.map { (t: TravelShift) -> String in "\(Int(t.start.timeIntervalSince1970)):\(t.placeUID.uuidString)" }
            .joined(separator: ",")
        let places: String = s.places.sorted { $0.key < $1.key }
            .map { (entry: (key: String, value: PlaceTravelSetting)) -> String in "\(entry.key):\(entry.value.modeRaw):\(entry.value.notify):\(entry.value.minutes ?? 0)" }
            .joined(separator: ",")
        return "\(times)|\(places)|\(s.marginMinutes)|\(s.fallbackMinutes)|\(s.notifyByDefault)|\(s.defaultModeRaw)|\(permissionVersion)"
    }

    private func askNotificationPermission() {
        Task { @MainActor in
            notificationsRefused = !(await EcoleNotifications.requestAuthorization())
            permissionVersion += 1
        }
    }
}

/// Réglage d'un lieu : transport, durée et notification.
private struct TrajetPlaceRow: View {
    let placeUID: UUID
    let placeName: String
    let arrival: Date
    let places: [PlaceFact]
    let onNotifyOn: () -> Void

    private let store: TravelSettingsStore = TravelSettingsStore.shared

    init(placeUID: UUID, placeName: String, arrival: Date, places: [PlaceFact], onNotifyOn: @escaping () -> Void) {
        self.placeUID = placeUID
        self.placeName = placeName
        self.arrival = arrival
        self.places = places
        self.onNotifyOn = onNotifyOn
    }

    private var notifyBinding: Binding<Bool> {
        return Binding<Bool>(
            get: { return store.settings.notifies(for: placeUID) },
            set: { (v: Bool) in
                store.update { (s: inout TravelSettings) in s.setNotify(v, for: placeUID) }
                if v { onNotifyOn() }
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HomeTripRow(placeUID: placeUID, placeName: placeName, arrival: arrival, places: places)
            Toggle("Notifications", isOn: notifyBinding)
                .frame(minHeight: 44)
                .accessibilityLabel("Notifications pour \(placeName)")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, Theme.Spacing.m)
    }
}
