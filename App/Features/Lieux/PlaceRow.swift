import SwiftUI
import SwiftData

/// Ce que la liste des lieux et la fiche lisent d'un lieu, de la même façon.
enum PlacePassageReader {
    static let kinds: [String] = [DetectionEventKind.visitNoted, .regionEntered, .regionExited].map { (k: DetectionEventKind) -> String in return k.rawValue }

    /// `events` : journal de ce lieu.
    @MainActor
    static func all(_ place: Place, events: [DetectionEvent], discovery: PlaceDiscovery?, now: Date) -> [PlacePassage] {
        func dates(_ kind: DetectionEventKind) -> [Date] {
            return events.filter { (e: DetectionEvent) -> Bool in return e.kind == kind }.map { (e: DetectionEvent) -> Date in return e.date }
        }
        // Les anciennes versions notaient la visite dans le texte du journal.
        let older: [Date] = events.filter { (e: DetectionEvent) -> Bool in
            return e.kind != .visitNoted && (e.detail.hasPrefix("Visite notée") || e.detail.hasPrefix("Lieu de courses : visite notée"))
        }.map { (e: DetectionEvent) -> Date in return e.date }
        return PlacePassages.all(visits: discovery?.visits(at: place) ?? place.snapshot.visits, noted: dates(.visitNoted) + older,
                                 entries: dates(.regionEntered), exits: dates(.regionExited), now: now)
    }

    @MainActor
    static func last(_ place: Place, events: [DetectionEvent], discovery: PlaceDiscovery?, now: Date) -> PlacePassage? {
        return all(place, events: events, discovery: discovery, now: now).last
    }
}

extension Place {
    /// Mêmes sessions et même calcul que Stats : une session à confirmer n'est pas comptée.
    @MainActor
    func countedMonth(base: CalculationBase, now: Date) -> PlaceViewRules.MonthTotal {
        // Seulement les sessions qui touchent le mois : l'écran se redessine souvent.
        let since: Date = Calendar.current.dateInterval(of: .month, for: now)?.start ?? now
        let inputs: [DaySessionInput] = sessions.filter { $0.isConfirmed && ($0.endDate ?? now) > since }.map { (s: WorkSession) -> DaySessionInput in
            return DaySessionInput(id: s.uid, start: s.startDate, end: s.endDate, activity: s.activity,
                                   chosenStart: s.chosenStart, chosenEnd: s.chosenEnd, unpaid: UnpaidBreaks.intervals(for: s.uid))
        }
        return PlaceViewRules.countedMonth(inputs: inputs, base: base, now: now, calendar: Calendar.current)
    }
}

/// Un lieu dans la liste : ton dernier passage, et tes heures du mois.
struct PlaceRow: View {
    let place: Place
    let passage: PlacePassage?
    /// Vrai si ta position vient d'être lue dans ce lieu.
    let isHere: Bool
    /// Heure tirée des positions lues, quand aucun passage n'est noté.
    let presence: String?
    let monthSeconds: Int
    let isLast: Bool

    private var status: String {
        let text: String = PlacePassages.text(passage, isHere: isHere, now: Date(), calendar: Calendar.current)
        return isHere && text == PlacePassages.hereText ? presence ?? text : text
    }

    var body: some View {
        NavigationLink {
            LieuDetailView(place: place)
        } label: {
            PLTRow(place: place.icon, family: place.iconFamily, title: place.name,
                   subtitle: status,
                   value: monthSeconds > 0 ? Formatting.duration(seconds: monthSeconds) : nil,
                   showsChevron: true, showsSeparator: !isLast)
        }
        .buttonStyle(.plain)
        .accessibilityValue(place.type.title)
    }
}
