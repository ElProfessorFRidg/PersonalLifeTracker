import SwiftUI
import SwiftData

/// Créneau commencé mais pas démarré : la feuille propose son heure, bornée par la dernière session et maintenant.
struct DemarrerRequest: Identifiable {
    let id: UUID = UUID()
    var activity: ActivityType? = nil
    var placeUID: UUID? = nil
    var start: Date? = nil
    var earliest: Date = Date.distantPast
}

/// Feuille "Démarrer" : activité (Taf ou Cours), lieu facultatif et heure de début, puis démarrage manuel.
/// Porte sa propre NavigationStack et un bouton Fermer.
struct DemarrerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \Place.name) private var places: [Place]

    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?

    @State private var activity: ActivityType
    @State private var placeUID: UUID?
    @State private var start: Date
    /// Heure de début touchée ou proposée. Faux : c'est l'instant du toucher sur Démarrer.
    @State private var isStartChosen: Bool
    @State private var hasPrefilled: Bool = false
    @State private var errorMessage: String?

    private let request: DemarrerRequest
    /// Heure d'ouverture : dernière heure de début possible.
    private let opened: Date = Date()

    init(request: DemarrerRequest = DemarrerRequest()) {
        self.request = request
        if let planned = request.activity, DemarrerSheet.choices.contains(planned) {
            _activity = State(initialValue: planned)
            _placeUID = State(initialValue: request.placeUID)
        } else {
            _activity = State(initialValue: DemarrerSheet.initialActivity())
            _placeUID = State(initialValue: DemarrerSheet.initialPlaceUID())
        }
        _start = State(initialValue: request.start ?? Date())
        _isStartChosen = State(initialValue: request.start != nil)
    }

    private static let choices: [ActivityType] = [.work, .education]

    /// Dernière activité retenue si elle fait partie des choix, sinon Taf.
    private static func initialActivity() -> ActivityType {
        if let last = LastStartStore().activity, choices.contains(last) { return last }
        return .work
    }

    private static func initialPlaceUID() -> UUID? {
        if LastStartStore().activity == nil { return nil }
        return LastStartStore().placeUID
    }

    /// Dernier démarrage encore valable : activité connue et lieu (s'il y en avait un) toujours présent.
    private var lastStart: (activity: ActivityType, place: Place?)? {
        let store: LastStartStore = LastStartStore()
        guard let last = store.activity, DemarrerSheet.choices.contains(last) else { return nil }
        guard let uid = store.placeUID else { return (last, nil) }
        for place in places where place.uid == uid {
            return (last, place)
        }
        return (last, nil)
    }

    private var matchingPlaces: [Place] {
        return places.filter { (p: Place) -> Bool in
            StartRules.accepts(type: p.type, alsoWorksHere: p.alsoWorksHere, activity: activity)
        }
    }

    /// Lieu proposé pour l'activité choisie : le dernier utilisé s'il existe encore, sinon le seul possible.
    private func suggestPlace() {
        placeUID = StartRules.place(last: placeUID ?? LastStartStore().placeUID, candidates: matchingPlaces.map { $0.uid })
    }

    private var startBinding: Binding<Date> {
        return Binding<Date>(get: { return start }, set: { (date: Date) in
            start = date
            isStartChosen = true
        })
    }

    var body: some View {
        NavigationStack {
            PLTScreen(title: "Démarrer") {
                if request.start == nil, let last = lastStart {
                    PLTListGroup {
                        PLTRow(symbol: "arrow.counterclockwise",
                               title: LastStartStore.rowTitle(activity: last.activity, placeName: last.place?.name),
                               showsSeparator: false,
                               action: { begin(activity: last.activity, place: last.place) })
                    }
                }
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    PLTSectionHeader(title: "Tu fais quoi ?")
                    Picker("Activité", selection: $activity) {
                        ForEach(DemarrerSheet.choices) { choice in
                            Text(choice.title).tag(choice)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                if !matchingPlaces.isEmpty { placeSection }

                PLTCard {
                    DatePicker("Début", selection: startBinding, in: min(request.earliest, opened)...opened,
                               displayedComponents: [.date, .hourAndMinute])
                        .frame(minHeight: 44)
                }

                if let message = errorMessage {
                    PLTBanner(kind: .error, title: message)
                }

                Button {
                    startSession()
                } label: {
                    Label("Démarrer", systemImage: "play.fill")
                }
                .buttonStyle(.pltPrimary)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
            .onChange(of: activity) { suggestPlace() }
            .onAppear {
                if hasPrefilled { return }
                hasPrefilled = true
                // « Aucun lieu » choisi la dernière fois reste « Aucun lieu ».
                let wasWithoutPlace: Bool = request.activity == nil && LastStartStore().activity == activity && LastStartStore().placeUID == nil
                if !wasWithoutPlace { suggestPlace() }
            }
        }
        .presentationDetents([.medium, .large])
    }

    /// Un ou deux lieux : tout est visible. Au-delà, un menu.
    private var placeSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Où ?")
            if matchingPlaces.count <= 2 {
                PLTListGroup {
                    ForEach(matchingPlaces) { place in
                        placeRow(place.name, uid: place.uid, isLast: false)
                    }
                    placeRow("Aucun lieu", uid: nil, isLast: true)
                }
            } else {
                PLTCard {
                    PLTPickerRow("Lieu", selection: $placeUID) {
                        Text("Aucun lieu").tag(Optional<UUID>.none)
                        ForEach(matchingPlaces) { place in
                            Text(place.name).tag(Optional<UUID>.some(place.uid))
                        }
                    }
                }
            }
        }
    }

    private func placeRow(_ name: String, uid: UUID?, isLast: Bool) -> some View {
        let isOn: Bool = placeUID == uid
        return PLTRow(title: name, value: isOn ? "✓" : nil, showsSeparator: !isLast) { placeUID = uid }
            .accessibilityLabel(name)
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func startSession() {
        var chosen: Place? = nil
        for place in matchingPlaces where place.uid == placeUID {
            chosen = place
        }
        begin(activity: activity, place: chosen)
    }

    private func begin(activity: ActivityType, place: Place?) {
        guard SessionControls.acceptsTap() else { return }
        let date: Date = isStartChosen ? min(start, Date()) : Date()
        SessionControls.start(activity: activity, place: place, at: date, context: context, undo: undoCenter) { (message: String?) in
            errorMessage = message
            if message == nil { dismiss() }
        }
    }
}
