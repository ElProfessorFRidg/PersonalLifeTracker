import SwiftUI

/// Module focus (section 43) : minuteur dont la fin est une date stockée, il survit donc à la fermeture de l'app.
struct FocusTimerView: View {
    @Environment(\.openURL) private var openURL
    @AppStorage("plt.focus.endAt") private var endAt: Double = 0
    @AppStorage("plt.focus.minutes") private var minutes: Int = 25
    @State private var isRunning: Bool = false

    private static let choices: [Int] = [15, 25, 45, 60, 90]

    var body: some View {
        PLTHeroScreen(title: "Concentration") {
            if isRunning {
                // Seule la jauge se redessine chaque seconde.
                TimelineView(.periodic(from: Date(), by: 1)) { timeline in
                    gauge(now: timeline.date)
                }
            } else {
                PLTHeroCaption(endAt > 0 ? "C'est fini, fais une pause" : "Combien de temps ?")
                PLTHeroFigure("\(minutes)", suffix: "min")
                Picker("Durée", selection: $minutes) {
                    ForEach(FocusTimerView.choices, id: \.self) { (m: Int) in
                        Text("\(m)").tag(m)
                    }
                }
                .pickerStyle(.segmented)
            }
        } content: {
            if isRunning { NotificationAccessBanner(title: "La fin ne sonnera pas", onGranted: { schedule() }) }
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
        .task(id: endAt) { await follow() }
    }

    /// Passe à « fini » à l'heure de fin, sans surveiller chaque seconde.
    private func follow() async {
        let left: Double = endAt - Date().timeIntervalSince1970
        isRunning = left > 0
        if left <= 0 { return }
        try? await Task.sleep(for: .seconds(left))
        if !Task.isCancelled { isRunning = false }
    }

    private func gauge(now: Date) -> some View {
        let left: Int = max(0, Int((endAt - now.timeIntervalSince1970).rounded(.up)))
        let total: Int = max(1, minutes * 60)
        return PLTArcGauge(done: Double(max(0, total - left)), target: Double(total), tone: .neutral,
                           summary: "Temps restant, \(Formatting.duration(minutes: (left + 59) / 60))") {
            VStack(spacing: Theme.Spacing.xs) {
                PLTHeroFigure(Formatting.timer(seconds: left))
                    .accessibilityHidden(true)
                PLTHeroCaption("Fin à \(Formatting.clock(Date(timeIntervalSince1970: endAt), calendar: Calendar.current))")
            }
        }
    }

    private func start() {
        let end: Date = Date().addingTimeInterval(Double(minutes) * 60)
        endAt = end.timeIntervalSince1970
        Task { @MainActor in
            // La demande part de ce bouton, pas de l'ouverture de l'écran.
            if await NotificationGate.status() == .notDetermined { _ = await NotificationGate.repair() }
            schedule()
        }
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

    private func stop() {
        endAt = 0
        NotificationCoordinator.cancel(moduleID: "focus", key: "fin")
    }
}

/// Module rough_day (section 83). Aucun diagnostic, aucune interprétation.
struct RoughDayView: View {
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @AppStorage(RoughDayStore.lastDayKey) private var lastDay: Double = 0
    @AppStorage("plt.rough_day.showsCount") private var showsCount: Bool = false
    @State private var days: [RoughDay] = QuoStores.roughDays.load(defaultValue: [])

    private var todayIndex: Int? {
        return days.firstIndex(where: { Calendar.current.isDateInToday($0.date) })
    }

    var body: some View {
        PLTHeroScreen(title: "Journée difficile") {
            ToolHeadline(todayIndex == nil ? "Journée compliquée ?" : RoughDayStore.word(for: Date(), calendar: Calendar.current))
        } content: {
            if let index = todayIndex { markedCard(index) }
            PLTCard {
                Toggle("Compter ces journées", isOn: $showsCount)
                    .frame(minHeight: 44)
                if showsCount {
                    ToolFigure("\(RoughDayStore.count(days, inMonthOf: Date(), calendar: Calendar.current))", unit: "ce mois-ci")
                }
            }
        } bar: {
            if let index = todayIndex {
                Button("Finalement non") { unmark(index) }
                    .buttonStyle(.pltSecondary)
            } else {
                Button("C'était dur aujourd'hui") { mark() }
                    .buttonStyle(.pltPrimary)
            }
        }
        .onChange(of: days) { (_: [RoughDay], value: [RoughDay]) in
            QuoStores.roughDays.save(value)
        }
    }

    private func markedCard(_ index: Int) -> some View {
        PLTCard {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Theme.Spacing.s) {
                    ForEach(RoughDayStore.tags, id: \.self) { (tag: String) in
                        tagButton(tag, index: index)
                    }
                }
            }
            PLTTextField("Un mot, si tu veux", text: noteBinding, axis: .vertical)
                .textFieldStyle(.plt)
                .lineLimit(1...5)
        }
    }

    private var noteBinding: Binding<String> {
        return Binding<String>(get: { todayIndex.map { days[$0].note } ?? "" },
                               set: { (text: String) in if let i = todayIndex { days[i].note = text } })
    }

    private func tagButton(_ tag: String, index: Int) -> some View {
        let isOn: Bool = days.indices.contains(index) && days[index].tags.contains(tag)
        return Button {
            guard days.indices.contains(index) else { return }
            if isOn { days[index].tags.removeAll(where: { $0 == tag }) } else { days[index].tags.append(tag) }
        } label: {
            PLTChip(isOn ? "✓ \(tag)" : tag, kind: isOn ? .work : .neutral)
                .frame(minHeight: 44)
        }
        .buttonStyle(.pltTap)
        .accessibilityLabel(tag)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func mark() {
        days.append(RoughDay(date: Date()))
        lastDay = Date().timeIntervalSince1970
    }

    private func unmark(_ index: Int) {
        guard days.indices.contains(index) else { return }
        let removed: RoughDay = days.remove(at: index)
        lastDay = 0
        undoCenter?.register(message: "Journée démarquée.") {
            days.append(removed)
            lastDay = removed.date.timeIntervalSince1970
        }
    }
}

/// Module badge_reminder (section 75).
struct BadgeReminderView: View {
    @State private var data: QuoBadgeData = QuoStores.badge.load(defaultValue: QuoBadgeData())

    var body: some View {
        FactsReader { facts in
            BadgeReminderContent(facts: facts, data: $data)
        }
    }
}

private struct BadgeReminderContent: View {
    @Environment(\.palette) private var palette
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    let facts: AppFacts
    @Binding var data: QuoBadgeData
    @State private var day: Date = Date()
    /// Saisie en cours, nil tant que l'utilisateur n'a rien changé.
    @State private var typed: Int? = nil

    private var calendar: Calendar { return Calendar.current }
    private var dayStart: Date { return calendar.startOfDay(for: day) }
    private var appMinutes: Int { return QuoBadgeRules.appMinutes(day: day, facts: facts, now: Date(), calendar: calendar) }
    /// Rien à comparer tant que ce jour n'a pas de pointage.
    private var hasEntry: Bool {
        return typed != nil || data.entries.contains(where: { $0.day == dayStart })
    }
    private var employerMinutes: Int {
        return typed ?? data.entries.first(where: { $0.day == dayStart })?.minutes ?? appMinutes
    }

    var body: some View {
        PLTHeroScreen(title: "Badgeuse") {
            PLTHeroCaption(QuoText.sentenceCase(Formatting.dayTitle(dayStart, calendar: calendar)))
            PLTHeroFigure(Formatting.duration(minutes: appMinutes), suffix: "dans l'app")
            if hasEntry { PLTHeroCaption(QuoBadgeRules.comparison(app: appMinutes, employer: employerMinutes)) }
        } content: {
            if let gap = recurringGap { gapBanner(gap) }
            compareCard
            if !data.entries.isEmpty { historySection }
        } bar: {
            Button(isSaved ? "Pointage enregistré" : "Enregistrer ce pointage") {
                data.set(day: dayStart, minutes: employerMinutes)
                typed = nil
            }
            .buttonStyle(.pltPrimary)
            .disabled(isSaved)
        }
        .toolSettings("Rappels") { remindersCard }
        .onChange(of: data) { (_: QuoBadgeData, value: QuoBadgeData) in
            QuoStores.badge.save(value)
            Task { await QuotidienReminders.sync("badge_reminder", facts: facts) }
        }
        // Le sélecteur réécrit l'heure du même jour : seule une autre date efface la saisie.
        .onChange(of: dayStart) { (_: Date, _: Date) in typed = nil }
    }

    /// Le chiffre affiché est déjà celui noté pour ce jour.
    private var isSaved: Bool {
        return data.entries.first(where: { $0.day == dayStart })?.minutes == employerMinutes
    }

    private var accessBanner: some View {
        NotificationAccessBanner(onGranted: { syncReminders() })
    }

    private func syncReminders() {
        Task { await QuotidienReminders.sync("badge_reminder", facts: facts) }
    }

    private var recurringGap: Int? {
        let gaps: [Int] = data.entries.map { (e: QuoEmployerHours) -> Int in
            QuoBadgeRules.appMinutes(day: e.day, facts: facts, now: Date(), calendar: calendar) - e.minutes
        }
        return QuoBadgeRules.recurringGap(gaps)
    }

    private func gapBanner(_ gap: Int) -> some View {
        PLTBanner(kind: .info, title: "Un écart revient souvent",
                  message: "\(gap > 0 ? "L'app compte plus" : "Ton employeur compte plus") : ≈ \(Formatting.duration(minutes: abs(gap))) par jour concerné. Le pointage officiel fait foi.")
    }

    private var compareCard: some View {
        PLTCard {
            DatePicker("Jour", selection: $day, in: ...Date(), displayedComponents: .date)
                .frame(minHeight: 44)
            PLTStepperRow("Pointage", valueText: Formatting.duration(minutes: employerMinutes),
                          value: Binding<Int>(get: { employerMinutes }, set: { (m: Int) in typed = m }), in: 0...1440, step: 5)
                .opacity(hasEntry ? 1 : 0.6)
        }
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            PLTSectionHeader(title: "Pointages notés")
            PLTListGroup {
                ForEach(Array(data.entries.prefix(10))) { (entry: QuoEmployerHours) in
                    HStack(spacing: 0) {
                        PLTRow(title: QuoText.sentenceCase(Formatting.dayTitle(entry.day, calendar: calendar)),
                               value: Formatting.duration(minutes: entry.minutes))
                        Button { remove(entry) } label: {
                            Image(systemName: "trash")
                                .foregroundStyle(palette.textSecondary)
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.pltTap)
                        .accessibilityLabel("Supprimer ce pointage")
                    }
                }
            }
        }
    }

    private func remove(_ entry: QuoEmployerHours) {
        data.entries.removeAll(where: { $0.day == entry.day })
        undoCenter?.register(message: "Pointage supprimé.") {
            data.set(day: entry.day, minutes: entry.minutes)
        }
    }

    private var remindersCard: some View {
        PLTCard {
            ReminderToggle("Me rappeler à l'arrivée", isOn: $data.remindsArrival, showsBanner: false, onGranted: { syncReminders() })
            if data.remindsArrival {
                PLTStepperRow("Après l'arrivée", valueText: Formatting.duration(minutes: data.delayMinutes),
                              value: $data.delayMinutes, in: 10...60, step: 5)
            }
            ReminderToggle("Me rappeler au départ", isOn: $data.remindsDeparture, showsBanner: false, onGranted: { syncReminders() })
            if data.remindsDeparture {
                CTNote(text: "Seulement après un départ détecté, avec quelques minutes de retard.")
            }
            if data.remindsArrival || data.remindsDeparture { accessBanner }
        }
    }
}

/// Module going_home (section 37) : un message prêt, jamais envoyé tout seul.
struct GoingHomeView: View {
    var body: some View {
        FactsReader { facts in
            GoingHomeContent(facts: facts)
        }
    }
}

private struct GoingHomeContent: View {
    let facts: AppFacts
    /// Dernière durée réglée à la main, utilisée quand je ne peux rien estimer.
    @AppStorage("plt.going_home.minutes") private var savedMinutes: Int = 20
    @State private var typedMinutes: Int? = nil
    @State private var mapMinutes: Int? = nil
    @State private var editedText: String? = nil
    @State private var addsHome: Bool = false

    private var home: PlaceFact? { return QuoTravelRules.home(facts: facts) }
    private var origin: PlaceFact? {
        guard let place = QuoTravelRules.currentPlace(facts: facts, now: Date()), place.id != home?.id else { return nil }
        return place
    }
    private var mode: TravelMode {
        guard let home = home else { return TravelSettingsStore.shared.settings.defaultMode }
        return TravelSettingsStore.shared.settings.mode(for: home.id)
    }
    private var lineMinutes: Int? {
        guard let from = origin, let to = home else { return nil }
        return QuoTravelRules.straightLineMinutes(from: from, to: to, mode: mode)
    }
    private var minutes: Int { return typedMinutes ?? mapMinutes ?? lineMinutes ?? savedMinutes }

    private var sourceText: String {
        if typedMinutes != nil { return "Durée réglée par toi." }
        let way: String = mode.title.lowercased()
        if mapMinutes != nil, let from = origin { return "Estimation de Plans depuis \(from.name) (\(way))." }
        if lineMinutes != nil, let from = origin { return "Estimation à vol d'oiseau depuis \(from.name) (\(way))." }
        if home == nil { return "Domicile inconnu." }
        return "Départ inconnu, règle la durée."
    }

    var body: some View {
        TimelineView(.periodic(from: Date(), by: 30)) { timeline in
            content(now: timeline.date)
        }
        .task(id: "\(origin?.id.uuidString ?? "")-\(home?.id.uuidString ?? "")") { await estimate() }
    }

    private func content(now: Date) -> some View {
        let leaving: Date? = QuoTravelRules.leaving(facts: facts.withClassDays(calendar: Calendar.current), now: now, calendar: Calendar.current)
        let text: String = editedText ?? QuoTravelRules.homeMessage(minutes: minutes, now: now, leaving: leaving, calendar: Calendar.current)
        let binding: Binding<String> = Binding<String>(get: { text }, set: { (t: String) in editedText = t })
        let arrival: Date = (leaving ?? now).addingTimeInterval(Double(minutes) * 60)
        return PLTHeroScreen(title: "Je rentre") {
            PLTHeroCaption(leaving.map { "Fin prévue \(Formatting.clock($0, calendar: Calendar.current)), arrivée estimée" } ?? "Arrivée estimée")
            PLTHeroFigure("≈ \(Formatting.clock(arrival, calendar: Calendar.current))")
            PLTHeroCaption(sourceText)
        } content: {
            if home == nil {
                Button("Ajouter mon domicile") { addsHome = true }
                    .buttonStyle(.pltSecondary)
                    .sheet(isPresented: $addsHome) { LieuAjoutView(initialType: .domicile) }
            }
            PLTCard {
                PLTStepperRow("Trajet", valueText: Formatting.duration(minutes: minutes),
                              value: Binding<Int>(get: { minutes }, set: { (m: Int) in setMinutes(m) }), in: 1...180)
            }
            PLTCard {
                PLTTextField("Message", text: binding, axis: .vertical)
                    .textFieldStyle(.plt)
                    .lineLimit(1...5)
                if editedText != nil {
                    Button("Revenir au message automatique") { editedText = nil }
                        .buttonStyle(.pltText)
                }
            }
        } bar: {
            ShareLink(item: text) {
                Label("Envoyer à quelqu'un", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.pltPrimary)
        }
    }

    private func setMinutes(_ value: Int) {
        typedMinutes = value
        savedMinutes = value
        editedText = nil
    }

    private func estimate() async {
        mapMinutes = nil
        guard let from = origin, let to = home else { return }
        let seconds: Int? = await TravelETAService.expectedTravelSeconds(fromLatitude: from.latitude, fromLongitude: from.longitude,
                                                                         toLatitude: to.latitude, toLongitude: to.longitude, mode: mode)
        if let s = seconds, s > 0 { mapMinutes = max(1, TravelDepartureRules.minutesCeil(s)) }
    }
}

/// Module delay_log (section 105).
struct DelayLogView: View {
    @State private var delays: [QuoDelay] = QuoStores.delays.load(defaultValue: [])

    var body: some View {
        FactsReader { facts in
            DelayLogContent(facts: facts, delays: $delays)
        }
        .onChange(of: delays) { (_: [QuoDelay], value: [QuoDelay]) in
            QuoStores.delays.save(value)
        }
    }
}

private struct DelayLogContent: View {
    @Environment(\.palette) private var palette
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    let facts: AppFacts
    @Binding var delays: [QuoDelay]
    @Environment(\.openURL) private var openURL
    @State private var cause: String = ""
    /// Rien touché : ton trajet habituel vers ce lieu, s'il est connu.
    @State private var hasChosen: Bool = false
    @State private var chosenMinutes: Int? = nil
    @State private var justSaved: Bool = false
    /// Ton responsable, s'il est dans les contacts du taf avec un numéro.
    @State private var manager: CTContact? = nil

    private var arrivalMinutes: Int? { return hasChosen ? chosenMinutes : QuoDelayRules.usualMinutes(facts: facts, now: Date()) }

    private var arrival: Date? {
        return arrivalMinutes.map { Date().addingTimeInterval(Double($0) * 60) }
    }

    private var message: String { return QuoDelayRules.message(cause: cause, arrival: arrival, calendar: Calendar.current) }

    var body: some View {
        // L'heure d'arrivée avance avec la montre.
        TimelineView(.periodic(from: Date(), by: 30)) { _ in page }
            .onChange(of: cause) { (_: String, _: String) in justSaved = false }
            .onChange(of: chosenMinutes) { (_: Int?, _: Int?) in justSaved = false }
            .onAppear { manager = ContratDocs.managerToWarn(CTContactsView.store.load(defaultValue: [])) }
    }

    private var page: some View {
        let shift: ShiftFact? = QuoDelayRules.shift(facts: facts, now: Date())
        return PLTHeroScreen(title: "Retards") {
            if let arrival = arrival {
                PLTHeroCaption(shift.map { headline($0) } ?? "Tu arrives vers")
                PLTHeroFigure(Formatting.clock(arrival, calendar: Calendar.current), suffix: QuoDelayRules.lateText(arrival: arrival, shiftStart: shift?.start))
            } else {
                ToolHeadline(shift.map { headline($0) } ?? "En retard ?")
            }
        } content: {
            formCard
            if !delays.isEmpty { historySection }
        } bar: {
            if let manager = manager {
                Button("Prévenir \(manager.name)") { warn(manager) }
                    .buttonStyle(.pltPrimary)
                noteButton
                    .buttonStyle(.pltSecondary)
            } else {
                noteButton
                    .buttonStyle(.pltPrimary)
                ShareLink(item: message) {
                    Label("Prévenir mon responsable", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.pltSecondary)
            }
        }
    }

    private var noteButton: some View {
        Button(justSaved ? "Noté" : "Noter le retard") { save() }
            .disabled(justSaved)
    }

    /// Messages s'ouvre avec le texte prêt, et le retard est noté.
    private func warn(_ person: CTContact) {
        guard let url = ContratDocs.messageURL(phone: person.phone, text: message) else { return }
        if !justSaved { save() }
        openURL(url)
    }

    private var formCard: some View {
        PLTCard {
            Text("J'arrive dans").font(.headline)
            DOFlowLayout {
                ForEach(QuoDelayRules.choices(usual: QuoDelayRules.usualMinutes(facts: facts, now: Date())), id: \.self) { (minutes: Int) in
                    DOPill(title: DonneesText.glued(Formatting.duration(minutes: minutes)), isOn: arrivalMinutes == minutes) {
                        chosenMinutes = arrivalMinutes == minutes ? nil : minutes
                        hasChosen = true
                    }
                }
            }
            Text("Cause").font(.headline)
                .padding(.top, Theme.Spacing.xs)
            DOFlowLayout {
                ForEach(QuoDelayRules.causes, id: \.self) { (c: String) in
                    DOPill(title: c, isOn: cause == c) { cause = cause == c ? "" : c }
                }
            }
        }
    }

    private func headline(_ shift: ShiftFact) -> String {
        return "\(shift.activity.title) prévu à \(Formatting.clock(shift.start, calendar: Calendar.current))"
    }

    private func save() {
        let now: Date = Date()
        delays.insert(QuoDelay(date: now, cause: cause, expectedArrival: arrival,
                               shiftStart: QuoDelayRules.shift(facts: facts, now: now)?.start), at: 0)
        justSaved = true
    }

    private var historySection: some View {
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
        return "\(QuoText.sentenceCase(Formatting.dayTitle(delay.date, calendar: cal))), \(Formatting.clock(delay.date, calendar: cal))"
    }

    private func rowSubtitle(_ delay: QuoDelay) -> String {
        let cal: Calendar = Calendar.current
        var parts: [String] = [delay.cause.isEmpty ? "Cause non précisée" : delay.cause]
        if let s = delay.shiftStart { parts.append("prévu à \(Formatting.clock(s, calendar: cal))") }
        if let a = delay.expectedArrival { parts.append("arrivée estimée \(Formatting.clock(a, calendar: cal))") }
        return parts.joined(separator: ", ")
    }

    private func remove(_ delay: QuoDelay) {
        guard let index = delays.firstIndex(where: { $0.id == delay.id }) else { return }
        delays.remove(at: index)
        undoCenter?.register(message: "Retard supprimé.") {
            delays.insert(delay, at: min(index, delays.count))
        }
    }
}

/// Module travel_calibration (section 104).
struct TravelCalibrationView: View {
    var body: some View {
        FactsReader { facts in
            TravelCalibrationContent(facts: facts)
        }
    }
}

private struct TravelCalibrationContent: View {
    @Environment(\.palette) private var palette
    let facts: AppFacts
    /// Estimation de Plans par trajet, en minutes. -1 : pas de réponse.
    @State private var estimates: [String: Int] = [:]
    @State private var loading: String? = nil
    @State private var addsPlace: Bool = false

    var body: some View {
        let routes: [QuoRoute] = QuoTravelRules.routes(facts: facts).filter { facts.place($0.fromID) != nil && facts.place($0.toID) != nil }
        PLTHeroScreen(title: "Temps de trajet") {
            if let main = routes.first {
                PLTHeroCaption(name(main))
                PLTHeroFigure(Formatting.duration(minutes: main.median))
                PLTHeroCaption(sample(main))
            } else {
                ToolHeadline("Pas encore de trajet mesuré")
            }
        } content: {
            if facts.places.count < 2 {
                Button("Ajouter un lieu") { addsPlace = true }
                    .buttonStyle(.pltPrimary)
                    .sheet(isPresented: $addsPlace) { LieuAjoutView() }
            } else {
                AddHomeButton(places: facts.places)
            }
            if let main = routes.first {
                PLTCard { comparison(main) }
            }
            ForEach(Array(routes.dropFirst())) { route in
                routeCard(route)
            }
        }
    }

    private func name(_ route: QuoRoute) -> String {
        return "\(facts.place(route.fromID)?.name ?? "") vers \(facts.place(route.toID)?.name ?? "")"
    }

    private func sample(_ route: QuoRoute) -> String {
        let count: Int = route.minutes.count
        return count == 1 ? "1 seul trajet mesuré" : "\(count) trajets mesurés, de \(route.shortest) à \(route.longest) min"
    }

    private func routeCard(_ route: QuoRoute) -> some View {
        PLTCard {
            Text(name(route)).font(.headline)
            ToolFigure(Formatting.duration(minutes: route.median))
            Text(sample(route))
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
            comparison(route)
        }
    }

    @ViewBuilder
    private func comparison(_ route: QuoRoute) -> some View {
        if let estimate = estimates[route.id] {
            if estimate < 0 {
                Text("Plans n'a pas répondu.")
                    .font(.footnote)
                Button("Réessayer") { compare(route) }
                    .buttonStyle(.pltText)
            } else {
                Text(differenceText(route.median - estimate, estimate: estimate))
                    .font(.subheadline)
                marginProposal(route, estimate: estimate)
            }
        } else {
            Button(loading == route.id ? "Je demande à Plans" : "Comparer avec Plans") { compare(route) }
                .buttonStyle(.pltText)
                .disabled(loading != nil)
        }
    }

    private func differenceText(_ gap: Int, estimate: Int) -> String {
        if gap == 0 { return "Plans dit pareil." }
        return "Plans annonce \(estimate) min : tu mets \(abs(gap)) min de \(gap > 0 ? "plus" : "moins")."
    }

    @ViewBuilder
    private func marginProposal(_ route: QuoRoute, estimate: Int) -> some View {
        if let margin = QuoTravelRules.suggestedMargin(route: route, estimateMinutes: estimate) {
            if TravelSettingsStore.shared.settings.marginMinutes == margin {
                Text("Ta marge de départ est déjà de \(margin) min.")
                    .font(.footnote)
            } else {
                Button("Prendre une marge de \(margin) min") {
                    TravelSettingsStore.shared.update { (s: inout TravelSettings) in s.marginMinutes = margin }
                }
                .buttonStyle(.pltSecondary)
            }
        } else {
            Text("Il me faut \(QuoTravelRules.minimumSample) trajets pour te conseiller une marge.")
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
        }
    }

    private func compare(_ route: QuoRoute) {
        guard let from = facts.place(route.fromID), let to = facts.place(route.toID) else { return }
        loading = route.id
        let mode: TravelMode = TravelSettingsStore.shared.settings.mode(for: to.id)
        Task { @MainActor in
            let seconds: Int? = await TravelETAService.expectedTravelSeconds(fromLatitude: from.latitude, fromLongitude: from.longitude,
                                                                             toLatitude: to.latitude, toLongitude: to.longitude, mode: mode)
            estimates[route.id] = seconds.map { max(1, TravelDepartureRules.minutesCeil($0)) } ?? -1
            loading = nil
        }
    }
}
