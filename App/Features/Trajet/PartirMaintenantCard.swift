import SwiftUI
import SwiftData
import MapKit

/// Prochain trajet "Pars à HH:MM" (section 35), en grand dans la tête de l'écran Trajet.
struct PartirMaintenantCard: View {
    let facts: AppFacts
    let shifts: [TravelShift]

    private let settingsStore: TravelSettingsStore = TravelSettingsStore.shared

    @State private var showPlanning: Bool = false

    init(facts: AppFacts, shifts: [TravelShift]) {
        self.facts = facts
        self.shifts = shifts
    }

    var body: some View {
        TimelineView(.periodic(from: Date(), by: 60)) { timeline in
            cardIfAny(now: timeline.date)
        }
        .navigationDestination(isPresented: $showPlanning) {
            PlanningJourView(day: Date())
        }
    }

    @ViewBuilder
    private func cardIfAny(now: Date) -> some View {
        let next: TravelShift? = TravelDepartureRules.nextShift(shifts: shifts, now: now)
        if let shift = next, let place = facts.place(shift.placeUID) {
            PartirMaintenantContent(facts: facts, shifts: shifts, shift: shift, placeName: place.name,
                                    placeLatitude: place.latitude, placeLongitude: place.longitude,
                                    placeRadius: place.radius, mode: settingsStore.settings.mode(for: place.id), now: now)
        } else if let shift = TravelDepartureRules.nextShift(shifts: shifts, now: now, hours: TravelDepartureRules.laterHours), let place = facts.place(shift.placeUID) {
            later(shift, place: place, now: now)
        } else {
            PLTEmptyState(symbol: "figure.walk", title: "Aucun départ cette semaine",
                          actionTitle: "Voir le planning", action: { showPlanning = true })
        }
    }

    /// Pas pour tout de suite : l'heure depuis chez toi, sans demander ta position.
    private func later(_ shift: TravelShift, place: PlaceFact, now: Date) -> some View {
        let calendar: Calendar = Calendar.current
        let settings: TravelSettings = settingsStore.settings
        let mode: TravelMode = settings.mode(for: place.id)
        let estimate: TravelEstimate = HomeTravel.estimate(to: place.id, arrival: shift.start, places: facts.places, settings: settings, calendar: calendar)
        let departure: Date = TravelDepartureRules.departure(shiftStart: shift.start, travelSeconds: estimate.seconds, marginMinutes: settings.marginMinutes)
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTHeroCaption("\(Homeworks.dueText(departure, now: now, calendar: calendar)), pars vers")
            PLTHeroFigure(Formatting.clock(departure, calendar: calendar))
            Text("\(shift.activity == .education ? "Cours" : "Poste") à \(Formatting.clock(shift.start, calendar: calendar)), \(place.name)")
                .font(.headline.monospacedDigit())
            PLTRoute(start: Formatting.clock(departure, calendar: calendar), end: Formatting.clock(shift.start, calendar: calendar),
                     travelMinutes: TravelDepartureRules.minutesCeil(estimate.seconds), marginMinutes: settings.marginMinutes,
                     progress: 0, isLate: false, traveller: mode.symbolName, destination: shift.activity.symbolName)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Résultat d'un calcul de trajet gardé en mémoire (cache de la carte).
private struct ComputedTravel: Equatable {
    let key: String
    let estimate: TravelEstimate
    let distanceMeters: Double?
    let fetchedAt: Date
}

/// Contenu de la carte : position, MKDirections (une requête, jamais de polling), repli, notification locale.
private struct PartirMaintenantContent: View {
    @Environment(\.palette) private var palette
    @Environment(\.scenePhase) private var scenePhase
    @Environment(ModuleStore.self) private var modules

    /// Le même message, et le même ton, que dans Message au taf.
    @AppStorage("plt.work_messages.formal") private var isFormal: Bool = true
    @AppStorage(FirstName.key) private var firstName: String = ""
    @AppStorage(FirstName.planningKey) private var planningNames: String = ""
    let facts: AppFacts
    let shifts: [TravelShift]
    let shift: TravelShift
    let placeName: String
    let placeLatitude: Double
    let placeLongitude: Double
    let placeRadius: Double
    let mode: TravelMode
    let now: Date

    private let settingsStore: TravelSettingsStore = TravelSettingsStore.shared

    @StateObject private var locator: LocationOnce = LocationOnce()
    @State private var computed: ComputedTravel? = nil
    @State private var isRefreshing: Bool = false

    private var calendar: Calendar { return Calendar.current }

    init(facts: AppFacts, shifts: [TravelShift], shift: TravelShift, placeName: String, placeLatitude: Double,
         placeLongitude: Double, placeRadius: Double, mode: TravelMode, now: Date) {
        self.facts = facts
        self.shifts = shifts
        self.shift = shift
        self.placeName = placeName
        self.placeLatitude = placeLatitude
        self.placeLongitude = placeLongitude
        self.placeRadius = placeRadius
        self.mode = mode
        self.now = now
    }

    /// Un autre créneau, lieu ou transport : l'ancienne durée ne vaut plus rien.
    private var travelKey: String {
        return "\(Int(shift.start.timeIntervalSince1970))-\(shift.placeUID.uuidString)-\(mode.rawValue)"
    }

    private var current: ComputedTravel? {
        return computed?.key == travelKey ? computed : nil
    }

    var body: some View {
        let settings: TravelSettings = settingsStore.settings
        let known: TravelEstimate? = current?.estimate.source == .fallback ? nil : current?.estimate
        let estimate: TravelEstimate = known ?? TravelEstimate(seconds: settings.fallbackMinutes * 60, source: .fallback)
        let departure: Date = TravelDepartureRules.departure(shiftStart: shift.start, travelSeconds: estimate.seconds,
                                                             marginMinutes: settings.marginMinutes)
        let onSite: Bool = TravelDepartureRules.isOnSite(distanceMeters: current?.distanceMeters, radius: placeRadius)
        let late: Int = TravelDepartureRules.lateMinutes(now: now, travelSeconds: estimate.seconds, shiftStart: shift.start)
        let leaveNow: Bool = now >= departure
        return Group {
            if onSite {
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    Text("Tu es déjà sur place")
                        .font(.system(.largeTitle, design: .rounded).weight(.bold))
                        .foregroundStyle(palette.heroOn)
                    refreshButton
                }
            } else {
                card(estimate: estimate, departure: departure, late: late, leaveNow: leaveNow, margin: settings.marginMinutes)
            }
        }
        .task(id: travelKey) {
            await refresh(force: false)
        }
        .onChange(of: scenePhase) { (_: ScenePhase, phase: ScenePhase) in
            if phase != .active { return }
            // Position autorisée depuis les réglages iOS : on n'attend pas dix minutes pour s'en servir.
            let isAllowedNow: Bool = locator.state == .denied && !LocationOnce.isDenied()
            Task { @MainActor in await refresh(force: isAllowedNow) }
        }
    }

    private var refreshButton: some View {
        Button {
            Task { @MainActor in await refresh(force: true) }
        } label: {
            Label(isRefreshing ? "Calcul en cours" : "Recalculer", systemImage: "arrow.clockwise")
        }
        .disabled(isRefreshing)
    }

    /// Plans s'ouvre avec le trajet prêt à démarrer.
    private func openRoute() {
        let coordinate: CLLocationCoordinate2D = CLLocationCoordinate2D(latitude: placeLatitude, longitude: placeLongitude)
        let item: MKMapItem = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        item.name = placeName
        let directions: String
        switch mode {
        case .walking: directions = MKLaunchOptionsDirectionsModeWalking
        case .driving: directions = MKLaunchOptionsDirectionsModeDriving
        case .transit: directions = MKLaunchOptionsDirectionsModeTransit
        }
        _ = item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: directions])
    }

    private func card(estimate: TravelEstimate, departure: Date, late: Int, leaveNow: Bool, margin: Int) -> some View {
        let noun: String = shift.activity == .education ? "Cours" : "Poste"
        let arrival: Date = TravelDepartureRules.arrival(now: now, travelSeconds: estimate.seconds)
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            if leaveNow {
                Text("Pars maintenant")
                    .font(.system(.largeTitle, design: .rounded).weight(.bold))
                    .foregroundStyle(palette.heroOn)
            } else {
                PLTHeroCaption(calendar.isDate(departure, inSameDayAs: now) ? "Pars à" : "\(DonneesText.capitalized(DonneesText.nearDay(departure, calendar: calendar))), pars à")
                PLTHeroFigure(Formatting.clock(departure, calendar: calendar))
            }
            if late > 0 && leaveNow {
                Text(TravelDepartureRules.lateText(arrival: arrival, activity: shift.activity, calendar: calendar))
                    .font(.headline)
                    .foregroundStyle(palette.heroOver)
            }
            Text("\(noun) à \(Formatting.clock(shift.start, calendar: calendar)), \(placeName)")
                .font(.headline.monospacedDigit())
                .foregroundStyle(palette.heroOn)
            PLTRoute(start: Formatting.clock(departure, calendar: calendar), end: Formatting.clock(shift.start, calendar: calendar),
                     travelMinutes: TravelDepartureRules.minutesCeil(estimate.seconds), marginMinutes: margin,
                     progress: now.timeIntervalSince(departure) / max(60, shift.start.timeIntervalSince(departure)), isLate: late > 0,
                     traveller: mode.symbolName, destination: shift.activity.symbolName)
            PLTHeroCaption("\(mode.title), \(estimate.source.title)")
            SessionButtonPair {
                Button {
                    openRoute()
                } label: {
                    Label("Itinéraire", systemImage: "arrow.triangle.turn.up.right.diamond")
                }
                if locator.state == .denied {
                    Button("Autoriser la position") { SystemSettings.open() }
                } else {
                    refreshButton
                }
            }
            if late > 0 && leaveNow && shift.activity == .work { warnButton(late: late) }
        }
        .accessibilityElement(children: .contain)
    }

    /// Message de retard prêt à envoyer : à ton responsable s'il est dans les contacts du taf, sinon à qui tu veux.
    @ViewBuilder
    private func warnButton(late: Int) -> some View {
        let person: CTContact? = ContratDocs.managerToWarn(CTContactsView.store.load(defaultValue: []))
        let text: String = WorkMessage.text(.late, facts: WorkMessageFacts.make(facts: facts, boss: person?.name.split(separator: " ").first.map { String($0) } ?? "",
                                                                                me: FirstName.shown(typed: firstName, planning: planningNames) ?? "", now: Date(), calendar: calendar),
                                            formal: isFormal, delay: late, day: Date(), now: Date(), calendar: calendar)
        if let person, let url = ContratDocs.messageURL(phone: person.phone, text: text) {
            Link(destination: url) { Label("Prévenir \(person.name)", systemImage: "message.fill") }
        } else {
            ShareLink(item: text) { Label("Prévenir du retard", systemImage: "message.fill") }
        }
    }

    // MARK: Calcul

    private func locationIsFinished() -> Bool {
        switch locator.state {
        case .idle, .locating:
            return false
        case .denied, .failed, .located:
            return true
        }
    }

    @MainActor
    private func refresh(force: Bool) async {
        let started: Date = Date()
        let key: String = travelKey
        if !force && !TravelDepartureRules.shouldRefresh(lastFetch: current?.fetchedAt, now: started) { return }
        isRefreshing = true
        defer { isRefreshing = false }
        // À l'affichage, jamais de fenêtre iOS : elle s'ouvre seulement avec « Recalculer ».
        let canLocate: Bool = force || !LocationOnce.isUnasked()
        if canLocate { locator.request() }
        var attempts: Int = 0
        while canLocate && !locationIsFinished() && attempts < 20 {
            try? await Task.sleep(nanoseconds: 500_000_000)
            if Task.isCancelled { return }
            attempts += 1
        }
        var meters: Double? = nil
        var mapKitSeconds: Int? = nil
        if case .located(let lat, let lon) = locator.state {
            let distance: Double = TravelDepartureRules.straightLineMeters(fromLatitude: lat, fromLongitude: lon,
                                                                           toLatitude: placeLatitude, toLongitude: placeLongitude)
            meters = distance
            if !TravelDepartureRules.isOnSite(distanceMeters: distance, radius: placeRadius) {
                mapKitSeconds = await TravelETAService.expectedTravelSeconds(fromLatitude: lat, fromLongitude: lon,
                                                                             toLatitude: placeLatitude, toLongitude: placeLongitude,
                                                                             mode: mode)
            }
        }
        let settings: TravelSettings = settingsStore.settings
        let estimate: TravelEstimate = TravelDepartureRules.resolve(mapKitSeconds: mapKitSeconds, distanceMeters: meters,
                                                                    mode: mode, fallbackMinutes: settings.fallbackMinutes)
        if Task.isCancelled { return }
        computed = ComputedTravel(key: key, estimate: estimate, distanceMeters: meters, fetchedAt: Date())
        let onSite: Bool = TravelDepartureRules.isOnSite(distanceMeters: meters, radius: placeRadius)
        // Sur place : le créneau en cours de calcul sort de la liste des rappels.
        let kept: [TravelShift] = onSite ? shifts.filter { $0.start != shift.start } : shifts
        if !onSite && estimate.source != .fallback {
            TravelETAMemory().remember(seconds: estimate.seconds, for: shift, mode: mode, now: Date())
        }
        await TravelReminderSync.run(facts: facts, shifts: kept, known: [:], active: ecoleActiveIDs(modules))
    }
}

/// Reprogramme les rappels de départ.
enum TravelReminderSync {
    @MainActor
    static func run(facts: AppFacts, shifts: [TravelShift], known: [Date: Int], active: Set<String>) async {
        let snapshot: EcoleSnapshot = EcoleSnapshotLoader.load()
        // Une durée calculée depuis ta position reste meilleure que l'estimation faite sans elle.
        let remembered: [Date: Int] = TravelETAMemory().known(for: shifts, mode: { (uid: UUID) -> TravelMode in snapshot.travel.mode(for: uid) })
        let merged: [Date: Int] = remembered.merging(known, uniquingKeysWith: { (_: Int, given: Int) -> Int in given })
        let reminders: [ModuleReminder] = EcoleReminders.travel(shifts: shifts, places: facts.places, known: merged,
                                                                snapshot: snapshot, active: active,
                                                                now: Date(), calendar: Calendar.current)
        await ModuleReminderScheduler.replace(moduleID: "travel_departure", with: reminders)
    }
}
