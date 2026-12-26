import SwiftUI

/// Les rendez-vous jour par jour, chacun à côté de sa feuille de calendrier.
struct AgendaDays: View {
    @Environment(\.palette) private var palette
    let items: [AgendaItem]
    let block: (AgendaItem) -> Void

    var body: some View {
        ForEach(AgendaItem.days(items, calendar: Calendar.current)) { (group: AgendaDay) in
            HStack(alignment: .top, spacing: Theme.Spacing.m) {
                AgendaLeaf(day: group.day)
                VStack(spacing: Theme.Spacing.s) {
                    ForEach(group.items) { (item: AgendaItem) in row(item) }
                }
            }
        }
    }

    private func row(_ item: AgendaItem) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(item.title).font(.headline).foregroundStyle(palette.textPrimary)
            Text(item.isAllDay ? "Toute la journée" : HorText.span(item.start, item.end))
                .font(.subheadline.monospacedDigit()).foregroundStyle(palette.textSecondary)
            if let clash = item.clash {
                Label("Pendant ton taf, \(clash)", systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(palette.warning)
            }
            if let isBlocked = item.isBlocked {
                if isBlocked {
                    Text("Bloqué").font(.footnote.weight(.semibold)).foregroundStyle(palette.textSecondary)
                } else {
                    Button("Bloquer ce moment") { block(item) }.buttonStyle(.pltText)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.Spacing.m)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(alignment: .leading) {
            Capsule().fill(item.clash == nil ? palette.errand : palette.warning).frame(width: 4).padding(.vertical, 12)
        }
    }
}

/// La feuille du jour : la bande de couleur, le jour, le numéro.
struct AgendaLeaf: View {
    @Environment(\.palette) private var palette
    let day: Date

    var body: some View {
        VStack(spacing: 0) {
            Text(day.formatted(.dateTime.weekday(.abbreviated).locale(Locale(identifier: "fr_FR"))).replacingOccurrences(of: ".", with: ""))
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(palette.accentOn)
                .frame(maxWidth: .infinity, minHeight: 22)
                .background(palette.accent)
            Text(String(Calendar.current.component(.day, from: day)))
                .font(.system(size: 26, weight: .heavy, design: .rounded))
                .foregroundStyle(palette.textPrimary)
                .frame(maxWidth: .infinity, minHeight: 40)
        }
        .frame(width: 56)
        .background(palette.surfaceRaised)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(DonneesText.capitalized(DonneesText.dayTitle(day, calendar: Calendar.current)))
        .accessibilityAddTraits(.isHeader)
    }
}
