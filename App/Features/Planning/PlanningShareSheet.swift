import SwiftUI

/// La semaine en image, telle qu'elle sera envoyée, puis deux façons de la partager.
struct PlanningShareSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    let facts: AppFacts
    let weekStart: Date

    @State private var withClasses: Bool = true
    @State private var image: Image? = nil
    @State private var file: URL? = nil

    private var calendar: Calendar { return PlanningSupport.calendar }

    private var everything: [ShiftFact] {
        let end: Date = PlanningRules.shiftWeek(weekStart, by: 1, calendar: calendar)
        return ClassDayReader.planned(facts: facts, from: weekStart, days: 7, calendar: calendar)
            .filter { $0.start >= weekStart && $0.start < end && !PlanningWeekRules.isOnLeave($0, leaves: facts.leaves, calendar: calendar) }
    }

    private var hasClasses: Bool { return everything.contains(where: { $0.activity == .education }) }
    private var shown: [ShiftFact] { return withClasses ? everything : everything.filter { $0.activity != .education } }

    private var title: String { return DonneesText.weekTitle(weekStart, calendar: calendar) }

    var body: some View {
        NavigationStack {
            PLTScreen(title: "Partager la semaine") {
                card
                if hasClasses {
                    PLTCard { Toggle("Avec les cours", isOn: $withClasses).frame(minHeight: 44) }
                }
                if let image {
                    ShareLink(item: image, preview: SharePreview(title, image: image)) {
                        Label("Envoyer l'image", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.pltPrimary)
                }
                if let file {
                    ShareLink(item: file) {
                        Label("Ajouter à un agenda", systemImage: "calendar.badge.plus")
                    }
                    .buttonStyle(.pltSecondary)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
        }
        .task(id: withClasses) { prepare() }
    }

    private var card: some View {
        PlanningShareCard(title: title, days: WeekShareRules.days(shown, weekStart: weekStart, calendar: calendar),
                          workMinutes: WeekShareRules.workMinutes(shown), palette: palette)
    }

    @MainActor
    private func prepare() {
        let renderer = ImageRenderer(content: card.frame(width: 380).padding(Theme.Spacing.m).background(palette.background))
        renderer.scale = 3
        image = renderer.uiImage.map { Image(uiImage: $0) }
        let facts: AppFacts = self.facts
        let text: String = WeekShareRules.ics(shown, placeName: { (id: UUID?) -> String? in facts.place(id)?.name }, now: Date())
        let url: URL = FileManager.default.temporaryDirectory.appendingPathComponent("Planning.ics")
        file = (try? Data(text.utf8).write(to: url, options: .atomic)) == nil ? nil : url
    }
}

/// Sept lignes, un jour par ligne. Reçoit sa palette : le rendu en image n'a pas l'environnement de l'écran.
private struct PlanningShareCard: View {
    let title: String
    let days: [WeekShareDay]
    let workMinutes: Int
    let palette: Palette

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.system(.title3, design: .rounded).weight(.bold))
                Spacer(minLength: Theme.Spacing.s)
                if workMinutes > 0 {
                    Text(Formatting.duration(minutes: workMinutes)).font(.headline.monospacedDigit())
                }
            }
            .foregroundStyle(palette.textPrimary)
            .padding(.bottom, Theme.Spacing.s)
            ForEach(days) { (day: WeekShareDay) in
                HStack(alignment: .top, spacing: Theme.Spacing.m) {
                    Text(PlanningSupport.dayShort(day.day))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(day.spans.isEmpty ? palette.textSecondary : palette.textPrimary)
                        .frame(width: 96, alignment: .leading)
                    VStack(alignment: .leading, spacing: 4) {
                        if day.spans.isEmpty { Text("Repos").foregroundStyle(palette.textSecondary) }
                        ForEach(Array(day.spans.enumerated()), id: \.offset) { (index: Int, span: String) in
                            HStack(spacing: Theme.Spacing.s) {
                                Circle().fill(day.activities[index].tone.color(palette)).frame(width: 8, height: 8)
                                Text("\(day.activities[index].title) \(span)").foregroundStyle(palette.textPrimary)
                            }
                        }
                    }
                    .font(.subheadline.monospacedDigit())
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 10)
                .overlay(alignment: .top) { Rectangle().fill(palette.separator).frame(height: 1) }
            }
        }
        .padding(Theme.Spacing.m)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}
