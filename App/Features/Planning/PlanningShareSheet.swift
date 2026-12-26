import SwiftUI

/// L'affiche dans sa feuille, ouverte depuis le Planning.
struct PlanningShareSheet: View {
    @Environment(\.dismiss) private var dismiss
    let facts: AppFacts
    let weekStart: Date

    var body: some View {
        NavigationStack {
            WeekSharePage(facts: facts, weekStart: weekStart)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Fermer") { dismiss() }
                    }
                }
        }
    }
}

/// La semaine en affiche, telle qu'elle sera envoyée : glisse pour changer de dessin, touche pour la remonter.
struct WeekSharePage: View {
    @Environment(\.accessibilityReduceMotion) private var systemReducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    let facts: AppFacts
    let weekStart: Date

    @AppStorage("plt.planning.poster") private var savedStyle: String = WeekPosterStyle.station.rawValue
    @State private var shownStyle: WeekPosterStyle? = nil
    @State private var progress: Double = 0
    @State private var withClasses: Bool = true
    @State private var image: Image? = nil
    @State private var file: URL? = nil

    private var reduceMotion: Bool { return systemReducesMotion || reducesAnimations }
    private var calendar: Calendar { return PlanningSupport.calendar }

    private var everything: [ShiftFact] {
        let end: Date = PlanningRules.shiftWeek(weekStart, by: 1, calendar: calendar)
        return ClassDayReader.planned(facts: facts, from: weekStart, days: 7, calendar: calendar)
            .filter { $0.start >= weekStart && $0.start < end && !PlanningWeekRules.isOnLeave($0, leaves: facts.leaves, calendar: calendar) }
    }

    private var hasClasses: Bool { return everything.contains(where: { $0.activity == .education }) }
    private var shown: [ShiftFact] { return withClasses ? everything : everything.filter { $0.activity != .education } }

    private var poster: WeekPoster { return WeekPoster(shifts: shown, weekStart: weekStart, calendar: calendar) }
    private var style: WeekPosterStyle { return shownStyle ?? WeekPosterStyle(rawValue: savedStyle) ?? .station }

    private var title: String { return DonneesText.weekTitle(weekStart, calendar: calendar) }

    var body: some View {
        Group {
            PLTScreen(title: "Partager la semaine") {
                posters
                Picker("Dessin", selection: Binding<WeekPosterStyle>(get: { style }, set: { (new: WeekPosterStyle) in
                    withAnimation(reduceMotion ? nil : .smooth(duration: 0.35)) { shownStyle = new }
                })) {
                    ForEach(WeekPosterStyle.allCases) { (s: WeekPosterStyle) in Text(s.title).tag(s) }
                }
                .pickerStyle(.segmented)
                if hasClasses {
                    PLTCard { Toggle("Avec les cours", isOn: $withClasses).frame(minHeight: 44) }
                }
                if let image {
                    ShareLink(item: image, preview: SharePreview(title, image: image)) {
                        Label("Envoyer l'image", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.pltPrimary)
                }
                NavigationLink { WeekWallpaperView(relief: WeekRelief(poster: poster)) } label: { Label("En fond d'écran", systemImage: "mountain.2.fill") }
                    .buttonStyle(.pltSecondary)
                if let file {
                    ShareLink(item: file) {
                        Label("Ajouter à un agenda", systemImage: "calendar.badge.plus")
                    }
                    .buttonStyle(.pltSecondary)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .task(id: "\(style.rawValue)-\(withClasses)") {
            savedStyle = style.rawValue
            prepare()
            await play()
        }
    }

    private var posters: some View {
        let poster: WeekPoster = self.poster
        return GeometryReader { (geo: GeometryProxy) in
            let scale: CGFloat = geo.size.width / WeekPosterView.size.width
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: Theme.Spacing.m) {
                    ForEach(WeekPosterStyle.allCases) { (s: WeekPosterStyle) in
                        // Seule l'affiche regardée bouge, les voisines sont déjà montées.
                        WeekPosterView(poster: poster, style: s, progress: s == style ? progress : 1)
                            .scaleEffect(scale, anchor: .topLeading)
                            .frame(width: geo.size.width, height: WeekPosterView.size.height * scale, alignment: .topLeading)
                            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                            .onTapGesture { Task { await play() } }
                            .id(s)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: Binding<WeekPosterStyle?>(get: { style }, set: { (new: WeekPosterStyle?) in if let new = new { shownStyle = new } }))
        }
        .aspectRatio(WeekPosterView.size.width / WeekPosterView.size.height, contentMode: .fit)
    }

    @MainActor
    private func play() async {
        if reduceMotion {
            progress = 1
            return
        }
        var still: Transaction = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { progress = 0 }
        try? await Task.sleep(nanoseconds: 60_000_000)
        if Task.isCancelled { return }
        withAnimation(.linear(duration: style == .station ? 1.8 : 1.2)) { progress = 1 }
    }

    @MainActor
    private func prepare() {
        let renderer = ImageRenderer(content: WeekPosterView(poster: poster, style: style))
        renderer.scale = 3
        image = renderer.uiImage.map { Image(uiImage: $0) }
        let facts: AppFacts = self.facts
        let text: String = WeekShareRules.ics(shown, placeName: { (id: UUID?) -> String? in facts.place(id)?.name }, now: Date())
        let url: URL = FileManager.default.temporaryDirectory.appendingPathComponent("Planning.ics")
        file = (try? Data(text.utf8).write(to: url, options: .atomic)) == nil ? nil : url
    }
}
