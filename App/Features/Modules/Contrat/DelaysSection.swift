import SwiftUI

/// Module delay_log (section 105), dans Message au taf : les retards déjà notés.
struct DelaysSection: View {
    @Environment(\.palette) private var palette
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Binding var delays: [QuoDelay]

    var body: some View {
        if !delays.isEmpty { history }
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: 12) {
            PLTSectionHeader(title: delays.count == 1 ? "1 retard noté" : "\(delays.count) retards notés")
            PLTListGroup {
                ForEach(delays) { (delay: QuoDelay) in
                    HStack(spacing: 0) {
                        PLTRow(title: rowTitle(delay), subtitle: rowSubtitle(delay))
                        Button { remove(delay) } label: {
                            Image(systemName: "trash")
                                .foregroundStyle(palette.textSecondary)
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.pltTap)
                        .accessibilityLabel("Supprimer ce retard")
                    }
                }
            }
        }
    }

    private func rowTitle(_ delay: QuoDelay) -> String {
        let cal: Calendar = Calendar.current
        return "\(QuoText.sentenceCase(DonneesText.nearDay(delay.date, calendar: cal))), \(Formatting.clock(delay.date, calendar: cal))"
    }

    private func rowSubtitle(_ delay: QuoDelay) -> String {
        let cal: Calendar = Calendar.current
        var parts: [String] = [delay.cause.isEmpty ? "Cause non précisée" : delay.cause]
        if let s = delay.shiftStart { parts.append("prévu à \(Formatting.clock(s, calendar: cal))") }
        if let a = delay.expectedArrival { parts.append("arrivée \(Formatting.clock(a, calendar: cal))") }
        return parts.joined(separator: ", ")
    }

    private func remove(_ delay: QuoDelay) {
        guard let index = delays.firstIndex(where: { $0.id == delay.id }) else { return }
        delays.remove(at: index)
        QuoStores.delays.save(delays)
        undoCenter?.register(message: "Retard supprimé.") {
            $delays.undo(in: QuoStores.delays) { $0.insert(delay, at: min(index, $0.count)) }
        }
    }
}
