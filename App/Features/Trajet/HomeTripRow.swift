import SwiftUI

/// Transport et durée depuis le domicile pour un lieu, dans Trajet et dans Réveil.
/// Une durée calculée s'affiche en grisé ; la toucher la règle à la main.
struct HomeTripRow: View {
    @Environment(\.palette) private var palette

    let placeUID: UUID
    let placeName: String
    /// Le prochain créneau à ce lieu : Plans dépend de l'heure.
    let arrival: Date
    let places: [PlaceFact]

    private let store: TravelSettingsStore = TravelSettingsStore.shared
    private let service: HomeTravelService = HomeTravelService.shared

    init(placeUID: UUID, placeName: String, arrival: Date, places: [PlaceFact]) {
        self.placeUID = placeUID
        self.placeName = placeName
        self.arrival = arrival
        self.places = places
    }

    private var modeBinding: Binding<TravelMode> {
        return Binding<TravelMode>(
            get: { return store.settings.mode(for: placeUID) },
            set: { (newValue: TravelMode) in
                store.update { (s: inout TravelSettings) in s.setMode(newValue, for: placeUID) }
            }
        )
    }

    private func minutesBinding(_ current: Int) -> Binding<Int> {
        return Binding<Int>(
            get: { return current },
            set: { (v: Int) in store.update { (s: inout TravelSettings) in s.setMinutes(v, for: placeUID) } }
        )
    }

    private var isHome: Bool {
        return places.first(where: { $0.id == placeUID })?.type == .domicile
    }

    var body: some View {
        // Lu pour se redessiner quand Plans répond.
        let _: Int = service.updates
        let estimate: TravelEstimate = HomeTravel.estimate(to: placeUID, arrival: arrival, places: places, settings: store.settings)
        let minutes: Int = TravelDepartureRules.minutesCeil(estimate.seconds)
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(placeName)
                .font(.body.weight(.semibold))
                .foregroundStyle(palette.textPrimary)
            Picker("Transport pour \(placeName)", selection: modeBinding) {
                ForEach(TravelMode.allCases) { (mode: TravelMode) in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .frame(minHeight: 44)
            if !isHome {
                PLTStepperRow("Trajet, \(estimate.source.title)", valueText: Formatting.duration(minutes: minutes),
                              value: minutesBinding(minutes), in: 1...TravelDepartureRules.maxFallbackTravelMinutes,
                              isKnown: estimate.source != .manual)
                if estimate.source == .manual {
                    Button("Recalculer le trajet") {
                        store.update { (s: inout TravelSettings) in s.setMinutes(nil, for: placeUID) }
                    }
                    .buttonStyle(.pltText)
                }
            }
        }
    }
}
