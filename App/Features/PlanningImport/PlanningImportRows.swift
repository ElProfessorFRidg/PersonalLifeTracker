import SwiftUI

/// Textes courts du parcours d'import : jours, heures, pluriels.
enum PlanningImportFormat {
    private static func formatter(_ pattern: String) -> DateFormatter {
        return Formatting.formatter(pattern, calendar: Calendar.current)
    }

    /// "Lun. 23 nov."
    static func dayLabel(_ date: Date) -> String {
        let text = formatter("EEE d MMM").string(from: date)
        guard let first = text.first else { return text }
        return DonneesText.ordinal(String(first).uppercased() + String(text.dropFirst()))
    }

    /// "23 nov."
    static func shortDay(_ date: Date) -> String {
        return DonneesText.ordinal(formatter("d MMM").string(from: date))
    }

    /// Pour VoiceOver : "lundi 23 novembre".
    static func spokenDay(_ date: Date) -> String {
        return DonneesText.dayTitle(date, calendar: Calendar.current)
    }

    /// "18:00 à 21:00", "22:00 à 06:00 le lendemain", "Heures à saisir".
    static func timeLabel(start: Int?, end: Int?) -> String {
        guard let s = start, let e = end else { return "Heures à saisir" }
        let from = Formatting.clock(minutesFromMidnight: s % 1440)
        let to = Formatting.clock(minutesFromMidnight: e % 1440)
        if e >= 1440 {
            return "\(from) à \(to) le lendemain"
        }
        return "\(from) à \(to)"
    }

    static func shiftCount(_ n: Int) -> String {
        return n == 1 ? "1 créneau" : "\(n) créneaux"
    }

    static func ordinal(_ n: Int) -> String {
        return n == 1 ? "1re" : "\(n)e"
    }
}

/// Un créneau lu : jour, heures, fiabilité, raison du doute et actions (C'est bon, Corriger, Retirer).
struct PlanningDraftRow: View {
    @Environment(\.palette) private var palette
    let draft: PlanningShiftDraft
    /// Même créneau déjà au planning : il ne sera pas ajouté.
    let isKnown: Bool
    let onConfirmAsIs: () -> Void
    let onEdit: () -> Void
    let onRemove: () -> Void

    private var level: ReliabilityLevel {
        switch draft.level {
        case .high: return .high
        case .mid: return .mid
        case .low: return .low
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            HStack(alignment: .top, spacing: Theme.Spacing.s) {
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text(PlanningImportFormat.timeLabel(start: draft.startMinutes, end: draft.endMinutes))
                        .font(.system(.title3, design: .rounded).weight(.bold).monospacedDigit())
                        .foregroundStyle(palette.textPrimary)
                    Text(PlanningImportFormat.dayLabel(draft.day))
                        .font(.subheadline)
                        .foregroundStyle(palette.textSecondary)
                }
                Spacer(minLength: Theme.Spacing.s)
                reliability
            }
            .accessibilityElement(children: .combine)

            if let reason = draft.reason, !draft.isResolved {
                Text(reason)
                    .font(.footnote)
                    .foregroundStyle(palette.textSecondary)
            }

            DOFlowLayout {
                if draft.canConfirmAsIs {
                    Button("C'est bon", action: onConfirmAsIs)
                        .accessibilityLabel("C'est bon pour le \(PlanningImportFormat.spokenDay(draft.day))")
                }
                Button("Corriger", action: onEdit)
                    .accessibilityLabel("Corriger le \(PlanningImportFormat.spokenDay(draft.day))")
                Button("Retirer", role: .destructive, action: onRemove)
                    .accessibilityLabel("Retirer le \(PlanningImportFormat.spokenDay(draft.day))")
            }
            .buttonStyle(.pltText)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, Theme.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var reliability: some View {
        if isKnown {
            PLTChip("Déjà au planning", kind: .neutral)
        } else if draft.wasEdited {
            PLTChip("Corrigé par toi", kind: .neutral)
        } else if draft.isResolved {
            PLTChip("Vérifié", kind: .neutral)
        } else if draft.hasTimes && draft.confidence >= 1 {
            // Écrit noir sur blanc : rien à noter.
            EmptyView()
        } else if draft.hasTimes {
            VStack(alignment: .trailing, spacing: Theme.Spacing.xxs) {
                ReliabilityBadge(level)
                Text("\(ScheduleConfidence.percent(draft.confidence)) %")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(palette.textSecondary)
            }
        } else {
            ReliabilityBadge(.low)
        }
    }
}

/// Éditeur en ligne : début et fin au format 09:00.
struct PlanningShiftEditor: View {
    @Environment(\.palette) private var palette
    @Binding var startText: String
    @Binding var endText: String
    let error: String?
    let onSave: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            HStack(spacing: Theme.Spacing.m) {
                field(label: "Début", text: $startText)
                field(label: "Fin", text: $endText)
            }
            if let error = error {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(palette.danger)
            }
            HStack(spacing: Theme.Spacing.s) {
                Button("Annuler", action: onCancel)
                    .buttonStyle(.pltSecondary)
                Button("Enregistrer", action: onSave)
                    .buttonStyle(.pltPrimary)
            }
        }
    }

    private func field(label: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
            PLTTextField("09:00", text: text)
                .keyboardType(.numbersAndPunctuation)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(.title3, design: .rounded).weight(.semibold).monospacedDigit())
                .textFieldStyle(.plt)
                .accessibilityLabel(label)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
