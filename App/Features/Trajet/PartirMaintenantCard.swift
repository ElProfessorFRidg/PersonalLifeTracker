import SwiftUI
import SwiftData

/// Prochain trajet "Pars à HH:MM" (section 35), affiché en tête de l'écran Trajet.
struct PartirMaintenantCard: View {
    let facts: AppFacts
    let shifts: [TravelShift]

    private let settingsStore: TravelSettingsStore = TravelSettingsStore.shared

    init(facts: AppFacts, shifts: [TravelShift]) {
        self.facts = facts
        self.shifts = shifts
    }

    var body: some View {
        TimelineView(.periodic(from: Date(), by: 60)) { timeline in
            cardIfAny(now: timeline.date)
        }
    }

    @ViewBuilder
    private func cardIfAny(now: Date) -> some View {
        let next: TravelShift? = TravelDepartureRules.nextShift(shifts: shifts, now: now)
        if let shift = next, let place = facts.place(shift.placeUID) {
            PartirMaintenantContent(facts: facts, shifts: shifts, shift: shift, placeName: place.name,
                                    placeLatitude: place.latitude, placeLongitude: place.longitude,
                                    placeRadius: place.radius, mode: settingsStore.settings.mode(for: place.id), now: now)
        } else {
            PLTBanner(kind: .info,
                      title: "Aucun créneau avec un lieu bientôt",
                      message: "Il faut un créneau ou un cours dans les \(TravelDepartureRules.horizonHours) prochaines heures, rattaché à un lieu.")
        }
    }
}

/// Résultat d'un calcul de trajet gardé en mémoire (cache de la carte).
private struct ComputedTravel: Equatable {
    let estimate: TravelEstimate
    let distanceMeters: Double?
    let fetchedAt: Date
}

/// Contenu de la carte : position, MKDirections (une requête, jamais de polling), repli, notification locale.
private struct PartirMaintenantContent: View {
    @Environment(\.palette) private var palette
    @Environment(ModuleStore.self) private var modules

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

    var body: some View {
        let settings: TravelSettings = settingsStore.settings
        let estimate: TravelEstimate = computed?.estimate
            ?? TravelEstimate(seconds: settings.fallbackMinutes * 60, source: .fallback)
        let departure: Date = TravelDepartureRules.departure(shiftStart: shift.start, travelSeconds: estimate.seconds,
                                                             marginMinutes: settings.marginMinutes)
        let onSite: Bool = TravelDepartureRules.isOnSite(distanceMeters: computed?.distanceMeters, radius: placeRadius)
        let late: Int = TravelDepartureRules.lateMinutes(now: now, travelSeconds: estimate.seconds, shiftStart: shift.start)
        let leaveNow: Bool = now >= departure
        return Group {
            if onSite {
                PLTBanner(kind: .info, title: "Tu es déjà sur place")
            } else {
                card(estimate: estimate, departure: departure, late: late, leaveNow: leaveNow, margin: settings.marginMinutes)
            }
        }
        .task(id: shift.start) {
            await refresh(force: false)
        }
    }

    private func card(estimate: TravelEstimate, departure: Date, late: Int, leaveNow: Bool, margin: Int) -> some View {
        let title: String = leaveNow ? "Pars maintenant" : TravelDepartureRules.headline(departure: departure, calendar: calendar)
        let noun: String = shift.activity == .education ? "ton cours" : "ton poste"
        let arrival: Date = TravelDepartureRules.arrival(now: now, travelSeconds: estimate.seconds)
        return PLTCard(isNow: leaveNow) {
            HStack(spacing: Theme.Spacing.s) {
                PLTChip(mode.title, kind: .neutral)
                PLTChip(estimate.source.title, kind: .neutral)
            }
            Text(title)
                .font(.title2.weight(.semibold))
                .foregroundStyle(palette.textPrimary)
            Text("Tu prends \(noun) à \(Formatting.clock(shift.start, calendar: calendar)), \(placeName). "
                 + "Trajet : \(TravelDepartureRules.minutesCeil(estimate.seconds)) min, marge de \(margin) min.")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(palette.textSecondary)
            if late > 0 && leaveNow {
                Text(TravelDepartureRules.lateText(arrival: arrival, calendar: calendar))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.danger)
            }
            Text("Estimation, sans garantie : le trafic peut changer.")
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
            Button {
                Task { await refresh(force: true) }
            } label: {
                Label(isRefreshing ? "Calcul en cours" : "Recalculer", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.pltSecondary)
            .disabled(isRefreshing)
        }
        .accessibilityElement(children: .contain)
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
        if !force && !TravelDepartureRules.shouldRefresh(lastFetch: computed?.fetchedAt, now: started) { return }
        isRefreshing = true
        locator.request()
        var attempts: Int = 0
        while !locationIsFinished() && attempts < 20 {
            try? await Task.sleep(nanoseconds: 500_000_000)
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
        computed = ComputedTravel(estimate: estimate, distanceMeters: meters, fetchedAt: Date())
        isRefreshing = false
        let onSite: Bool = TravelDepartureRules.isOnSite(distanceMeters: meters, radius: placeRadius)
        // Sur place : le créneau en cours de calcul sort de la liste des rappels.
        let kept: [TravelShift] = onSite ? shifts.filter { $0.start != shift.start } : shifts
        await TravelReminderSync.run(facts: facts, shifts: kept, known: [shift.start: estimate.seconds],
                                     active: ecoleActiveIDs(modules))
    }
}

/// Reprogramme les rappels de départ.
enum TravelReminderSync {
    @MainActor
    static func run(facts: AppFacts, shifts: [TravelShift], known: [Date: Int], active: Set<String>) async {
        let reminders: [ModuleReminder] = EcoleReminders.travel(shifts: shifts, places: facts.places, known: known,
                                                                snapshot: EcoleSnapshotLoader.load(), active: active,
                                                                now: Date(), calendar: Calendar.current)
        await ModuleReminderScheduler.replace(moduleID: "travel_departure", with: reminders)
    }
}
