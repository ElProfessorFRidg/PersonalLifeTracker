import SwiftUI

/// Codes d'horaires retenus (« M », « S1 ») : rien tant qu'aucun planning n'en a eu besoin.
struct SavedCodesSection: View {
    @State private var codes: [String: [ShiftTimeRange]] = ShiftCodes.saved()

    var body: some View {
        if !codes.isEmpty {
            PLTSectionHeader(title: "Codes d'horaires")
            PLTListGroup {
                ForEach(codes.keys.sorted(), id: \.self) { (code: String) in
                    DOMenuRow(title: code, subtitle: SavedCodesSection.hours(codes[code] ?? [])) {
                        Button("Oublier ce code", role: .destructive) { forget(code) }
                    }
                }
            }
        }
    }

    private func forget(_ code: String) {
        codes[code] = nil
        ShiftCodes.save(codes)
    }

    private static func hours(_ ranges: [ShiftTimeRange]) -> String {
        return ranges.map { "\(Formatting.clock(minutesFromMidnight: $0.startMinutes % 1440)) à \(Formatting.clock(minutesFromMidnight: $0.endMinutes % 1440))" }
            .joined(separator: ", ")
    }
}
