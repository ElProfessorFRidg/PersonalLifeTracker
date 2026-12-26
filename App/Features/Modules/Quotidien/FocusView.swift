import SwiftUI

/// Module focus (section 43) : minuteur dont la fin est une date stockée, il survit donc à la fermeture de l'app.
/// Une plante pousse pendant la séance, puis rejoint le jardin.
struct FocusTimerView: View {
    @Environment(\.openURL) private var openURL
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    /// Ouvert depuis un devoir : sa durée, son nom, et « C'est fait » au bout.
    var homework: Homework? = nil
    /// « Focus 40 min », écrit dans la recherche.
    var asked: Int? = nil
    /// Le devoir de la séance lancée, gardé quand l'app se ferme.
    @AppStorage("plt.focus.homework") private var workedID: String = ""
    @AppStorage("plt.focus.endAt") private var endAt: Double = 0
    @AppStorage("plt.focus.minutes") private var minutes: Int = 25
    @AppStorage("plt.focus.species") private var species: Int = 0
    @State private var isRunning: Bool = false
    @State private var plants: [FocusPlant] = QuoStores.garden.load(defaultValue: [])
    @State private var showsAll: Bool = false
    /// Monte à chaque séance menée au bout.
    @State private var wins: Int = 0

    private static let choices: [Int] = [15, 25, 45, 60, 90]
    private static let firstPlants: Int = 12

    private var kind: FocusSpecies { return FocusSpecies(rawValue: species) ?? .sunflower }
    /// La plante qui vient de finir reste en grand jusqu'à la suivante.
    private var worked: Homework? { return workedID.isEmpty ? homework : Homeworks.open(HomeworkData.load()).first(where: { $0.id == workedID }) }
    private var justGrown: FocusPlant? { return endAt > 0 ? plants.first(where: { $0.id == Int(endAt) }) : nil }

    var body: some View {
        PLTHeroScreen(title: "Concentration") {
            if isRunning {
                // Seuls la plante et le temps se redessinent chaque seconde.
                TimelineView(.periodic(from: Date(), by: 1)) { timeline in
                    running(now: timeline.date)
                }
            } else {
                idle
            }
        } content: {
            if isRunning { NotificationAccessBanner(title: "La fin ne sonnera pas", onGranted: { schedule() }) }
            garden
            PLTListGroup {
                PLTRow(symbol: "moon.fill", title: "Couper les notifications avec Raccourcis", showsChevron: true, showsSeparator: false, action: {
                    if let url = URL(string: "shortcuts://") { openURL(url) }
                })
            }
            CTInfoButton(title: "Comment faire", text: "iOS interdit à une app d'activer un mode Concentration. Dans Raccourcis, crée une automatisation « Quand j'arrive » sur ton lieu, avec l'action « Définir un mode de concentration ».")
        } bar: {
            if isRunning {
                Button("Arrêter") { stop() }
                    .buttonStyle(.pltSecondary)
            } else {
                Button(endAt > 0 ? "Relancer" : "C'est parti") { start() }
                    .buttonStyle(.pltPrimary)
            }
        }
        .sensoryFeedback(.success, trigger: wins)
        .task(id: endAt) { await follow() }
        .onAppear {
            if let length = homework?.minutes ?? asked, endAt <= Date().timeIntervalSince1970 { minutes = length }
        }
    }

    // MARK: En haut

    private func running(now: Date) -> some View {
        let left: Int = max(0, Int((endAt - now.timeIntervalSince1970).rounded(.up)))
        return VStack(spacing: Theme.Spacing.xs) {
            PLTPlant(species: kind, seed: Int(endAt), growth: FocusGarden.progress(endAt: endAt, minutes: minutes, now: now))
                .frame(height: 260)
            PLTHeroFigure(Formatting.timer(seconds: left))
                .accessibilityLabel("Temps restant, \(Formatting.duration(minutes: (left + 59) / 60))")
            PLTHeroCaption("\(worked.map { $0.title + ", fin" } ?? "Fin") à \(Formatting.clock(Date(timeIntervalSince1970: endAt), calendar: Calendar.current))")
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var idle: some View {
        let shown: FocusSpecies = justGrown?.kind ?? kind
        PLTGrow { (share: Double) in
            PLTPlant(species: shown, seed: Int(endAt), growth: share * (justGrown?.growth ?? 1))
        }
        .id("\(shown.rawValue)-\(Int(endAt))")
        .frame(height: 220)
        .frame(maxWidth: .infinity)
        if justGrown == nil {
            // Une autre graine d'un toucher.
            Button {
                withAnimation(.snappy) {
                    endAt = 0
                    species = kind.next.rawValue
                }
            } label: {
                Label(kind.name, systemImage: "arrow.triangle.2.circlepath")
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.pltTap)
            .frame(maxWidth: .infinity)
            .accessibilityHint("Change de plante")
        } else {
            PLTHeroCaption("C'est fini, fais une pause").frame(maxWidth: .infinity)
            if let item = worked, !workedID.isEmpty {
                Button("Devoir fait : \(item.title)") { finish(item) }
                    .buttonStyle(.pltSecondary)
                    .transition(.opacity)
            }
        }
        PLTHeroFigure("\(minutes)", suffix: "min")
        Picker("Durée", selection: $minutes) {
            ForEach(FocusTimerView.choices.contains(minutes) ? FocusTimerView.choices : (FocusTimerView.choices + [minutes]).sorted(), id: \.self) { (m: Int) in
                Text("\(m)").tag(m)
            }
        }
        .pickerStyle(.segmented)
    }

    // MARK: Jardin

    @ViewBuilder
    private var garden: some View {
        if !plants.isEmpty {
            let week: Int = FocusGarden.minutes(plants, in: FactPeriods.week(Date(), calendar: Calendar.current))
            PLTSectionHeader(title: "Ton jardin", value: week > 0 ? "\(Formatting.duration(minutes: week)) cette semaine" : nil)
            PLTCard {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 68), spacing: Theme.Spacing.s)], spacing: Theme.Spacing.m) {
                    ForEach(Array(plants.reversed().prefix(showsAll ? plants.count : FocusTimerView.firstPlants))) { (plant: FocusPlant) in
                        cell(plant)
                    }
                }
                if plants.count > FocusTimerView.firstPlants && !showsAll {
                    Button("Tout voir (\(plants.count))") { withAnimation(.snappy) { showsAll = true } }
                        .buttonStyle(.pltText)
                }
            }
        }
    }

    private func cell(_ plant: FocusPlant) -> some View {
        let day: String = DonneesText.dayTitle(plant.date, calendar: Calendar.current)
        return VStack(spacing: 2) {
            PLTPlant(species: plant.kind, seed: plant.id, growth: plant.growth).frame(height: 92)
            Text(Formatting.duration(minutes: plant.minutes)).font(.caption.weight(.semibold).monospacedDigit())
        }
        .contextMenu {
            Section(DonneesText.capitalized(day)) {
                Button("Supprimer", systemImage: "trash", role: .destructive) { remove(plant) }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(plant.kind.name), \(Formatting.duration(minutes: plant.minutes)), \(day)")
        .accessibilityAction(named: "Supprimer") { remove(plant) }
    }

    private func remove(_ plant: FocusPlant) {
        // Sinon la dernière séance se replanterait à la prochaine ouverture.
        if !isRunning && plant.id == Int(endAt) { endAt = 0 }
        withAnimation(.snappy) { keep(plants.filter { $0.id != plant.id }) }
        undoCenter?.register(message: "Plante supprimée") {
            keep((QuoStores.garden.load(defaultValue: []) + [plant]).sorted { $0.date < $1.date })
        }
    }

    private func keep(_ value: [FocusPlant]) {
        plants = value
        QuoStores.garden.save(value)
    }

    // MARK: Minuteur

    /// Passe à « fini » à l'heure de fin, sans surveiller chaque seconde. Une séance finie app fermée se plante à l'ouverture.
    private func follow() async {
        let left: Double = endAt - Date().timeIntervalSince1970
        isRunning = left > 0
        if left > 0 {
            try? await Task.sleep(for: .seconds(left))
            if Task.isCancelled { return }
        }
        plant(at: Date())
        FocusActivity.end()
        withAnimation(.snappy) { isRunning = false }
    }

    private func plant(at now: Date) {
        guard let grown = FocusGarden.harvest(endAt: endAt, minutes: minutes, species: species, now: now) else { return }
        let next: [FocusPlant] = FocusGarden.adding(grown, to: plants)
        if next == plants { return }
        withAnimation(.snappy) { keep(next) }
        if grown.growth >= 1 { wins += 1 }
        // La prochaine graine n'est jamais la même.
        species = kind.next.rawValue
    }

    private func start() {
        let end: Date = Date().addingTimeInterval(Double(minutes) * 60)
        // Relancer dans l'heure continue le même devoir.
        workedID = homework?.id ?? (Date().timeIntervalSince1970 - endAt < 3600 ? workedID : "")
        endAt = end.timeIntervalSince1970.rounded()
        FocusActivity.start(end: end, minutes: minutes, species: species)
        Task { @MainActor in
            // La demande part de ce bouton, pas de l'ouverture de l'écran.
            if await NotificationGate.status() == .notDetermined { _ = await NotificationGate.repair() }
            schedule()
        }
    }

    private func finish(_ item: Homework) {
        withAnimation(.snappy) { workedID = "" }
        Homeworks.mark(item.id, done: Date())
        undoCenter?.register(message: "Devoir fait") { Homeworks.mark(item.id, done: nil) }
    }

    private func schedule() {
        if endAt <= Date().timeIntervalSince1970 { return }
        let end: Date = Date(timeIntervalSince1970: endAt)
        let duration: String = Formatting.duration(minutes: minutes)
        Task {
            await NotificationCoordinator.scheduleExact(moduleID: "focus", key: "fin", at: end, title: "C'est fini",
                                                        body: "\(duration) de concentration. Fais une pause.")
        }
    }

    /// Arrêtée avant la fin, la plante garde la taille qu'elle a.
    private func stop() {
        plant(at: Date())
        FocusActivity.end()
        endAt = 0
        NotificationCoordinator.cancel(moduleID: "focus", key: "fin")
    }
}
