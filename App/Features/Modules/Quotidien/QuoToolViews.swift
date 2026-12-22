import SwiftUI

/// Module focus (section 43) : minuteur dont la fin est une date stockée, il survit donc à la fermeture de l'app.
struct FocusTimerView: View {
    @Environment(\.palette) private var palette
    @Environment(\.openURL) private var openURL
    @AppStorage("plt.focus.endAt") private var endAt: Double = 0
    @AppStorage("plt.focus.minutes") private var minutes: Int = 25

    private static let choices: [Int] = [15, 25, 45, 60, 90]

    var body: some View {
        PLTScreen(title: "Concentration") {
            TimelineView(.periodic(from: Date(), by: 1)) { timeline in
                timerCard(now: timeline.date)
            }
            PLTCard {
                Text("Couper les notifications")
                    .font(.headline)
                Text("iOS interdit à une app d'activer un mode Concentration. Dans Raccourcis, crée une automatisation « Quand j'arrive » sur ton lieu, avec l'action « Définir un mode de concentration ».")
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
                Button("Ouvrir Raccourcis") {
                    if let url = URL(string: "shortcuts://") { openURL(url) }
                }
                .frame(minHeight: 44)
            }
        }
    }

    @ViewBuilder
    private func timerCard(now: Date) -> some View {
        let left: Int = Int((endAt - now.timeIntervalSince1970).rounded(.up))
        if endAt > 0 && left > 0 {
            runningCard(left: left)
        } else {
            PLTCard {
                Text(endAt > 0 ? "C'est fini, fais une pause." : "Combien de temps ?")
                    .font(.title3.weight(.semibold))
                Picker("Durée", selection: $minutes) {
                    ForEach(FocusTimerView.choices, id: \.self) { (m: Int) in
                        Text("\(m) min").tag(m)
                    }
                }
                .pickerStyle(.segmented)
                Button(endAt > 0 ? "Relancer" : "C'est parti") { start() }
                    .buttonStyle(.pltPrimary)
            }
        }
    }

    private func runningCard(left: Int) -> some View {
        PLTCard {
            Text(Formatting.timer(seconds: left))
                .font(.system(size: 56, weight: .semibold).monospacedDigit())
                .frame(maxWidth: .infinity)
                .accessibilityLabel("Temps restant")
                .accessibilityValue(Formatting.duration(minutes: (left + 59) / 60))
            Text("Fin à \(Formatting.clock(Date(timeIntervalSince1970: endAt), calendar: Calendar.current)). Tu peux fermer l'app, je te préviens.")
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
            Button("Arrêter") { stop() }
                .buttonStyle(.pltSecondary)
        }
    }

    private func start() {
        let end: Date = Date().addingTimeInterval(Double(minutes) * 60)
        endAt = end.timeIntervalSince1970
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
    @Environment(\.palette) private var palette
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @AppStorage(RoughDayStore.lastDayKey) private var lastDay: Double = 0
    @AppStorage("plt.rough_day.showsCount") private var showsCount: Bool = false
    @State private var days: [RoughDay] = QuoStores.roughDays.load(defaultValue: [])

    private var todayIndex: Int? {
        return days.firstIndex(where: { Calendar.current.isDateInToday($0.date) })
    }

    var body: some View {
        PLTScreen(title: "Journée difficile") {
            if let index = todayIndex {
                markedCard(index)
            } else {
                PLTCard {
                    Text("Journée compliquée ?")
                        .font(.title3.weight(.semibold))
                    Text("Marque-la en un tap. Ça reste sur ton tel, et ça n'apparaît dans aucun bilan.")
                        .font(.subheadline)
                        .foregroundStyle(palette.textSecondary)
                    Button("C'était dur aujourd'hui") { mark() }
                        .buttonStyle(.pltPrimary)
                }
            }
            PLTCard {
                Toggle("Compter ces journées", isOn: $showsCount)
                    .frame(minHeight: 44)
                if showsCount {
                    Text("Ce mois-ci : \(RoughDayStore.count(days, inMonthOf: Date(), calendar: Calendar.current))")
                        .font(.body.monospacedDigit())
                }
            }
        }
        .onChange(of: days) { (_: [RoughDay], value: [RoughDay]) in
            QuoStores.roughDays.save(value)
        }
    }

    private func markedCard(_ index: Int) -> some View {
        PLTCard {
            Text(RoughDayStore.word(for: Date(), calendar: Calendar.current))
                .font(.title3.weight(.semibold))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Theme.Spacing.s) {
                    ForEach(RoughDayStore.tags, id: \.self) { (tag: String) in
                        tagButton(tag, index: index)
                    }
                }
            }
            TextField("Un mot, si tu veux", text: noteBinding, axis: .vertical)
                .lineLimit(1...5)
                .frame(minHeight: 44)
            Button("Finalement non") { unmark(index) }
                .frame(minHeight: 44)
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
        .buttonStyle(.plain)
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
        PLTScreen(title: "Badgeuse") {
            FactsReader { facts in
                BadgeReminderContent(facts: facts, data: $data)
            }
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
    private var employerMinutes: Int {
        return typed ?? data.entries.first(where: { $0.day == dayStart })?.minutes ?? appMinutes
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            if let gap = recurringGap { gapBanner(gap) }
            compareCard
            if !data.entries.isEmpty { historySection }
            remindersCard
        }
        .onChange(of: data) { (_: QuoBadgeData, value: QuoBadgeData) in
            QuoStores.badge.save(value)
            Task { await QuotidienReminders.sync("badge_reminder", facts: facts) }
        }
        .onChange(of: day) { (_: Date, _: Date) in typed = nil }
    }

    private var recurringGap: Int? {
        let gaps: [Int] = data.entries.map { (e: QuoEmployerHours) -> Int in
            QuoBadgeRules.appMinutes(day: e.day, facts: facts, now: Date(), calendar: calendar) - e.minutes
        }
        return QuoBadgeRules.recurringGap(gaps)
    }

    private func gapBanner(_ gap: Int) -> some View {
        PLTBanner(kind: .info, title: "Un écart revient souvent",
                  message: "\(gap > 0 ? "L'app compte plus" : "Ton employeur compte plus") : environ \(Formatting.duration(minutes: abs(gap))) par jour concerné. Le pointage officiel reste la référence, mais ça vaut le coup de demander.")
    }

    private var compareCard: some View {
        PLTCard {
            Text(QuoBadgeRules.comparison(app: appMinutes, employer: employerMinutes))
                .font(.title3.weight(.semibold))
            DatePicker("Jour", selection: $day, in: ...Date(), displayedComponents: .date)
                .frame(minHeight: 44)
            Stepper(value: Binding<Int>(get: { employerMinutes }, set: { (m: Int) in typed = m }), in: 0...1440, step: 5) {
                Text("Pointage : \(Formatting.duration(minutes: employerMinutes))")
                    .monospacedDigit()
            }
            .frame(minHeight: 44)
            Button("Enregistrer ce pointage") {
                data.set(day: dayStart, minutes: employerMinutes)
                typed = nil
            }
            .buttonStyle(.pltPrimary)
            Text("Durée exacte dans l'app, sans arrondi. Je ne suis connecté à aucune badgeuse.")
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
        }
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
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
                        .buttonStyle(.plain)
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
            Toggle("Me rappeler à l'arrivée", isOn: $data.remindsArrival)
                .frame(minHeight: 44)
            if data.remindsArrival {
                Stepper("\(data.delayMinutes) min après l'arrivée", value: $data.delayMinutes, in: 10...60, step: 5)
            }
            Toggle("Me rappeler au départ", isOn: $data.remindsDeparture)
                .frame(minHeight: 44)
            Text("Le rappel de départ marche pour les départs détectés, avec quelques minutes de retard.")
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
        }
    }
}

/// Module going_home (section 37) : un message prêt, jamais envoyé tout seul.
struct GoingHomeView: View {
    var body: some View {
        PLTScreen(title: "Je rentre") {
            FactsReader { facts in
                GoingHomeContent(facts: facts)
            }
        }
    }
}

private struct GoingHomeContent: View {
    @Environment(\.palette) private var palette
    let facts: AppFacts
    /// Dernière durée réglée à la main, utilisée quand je ne peux rien estimer.
    @AppStorage("plt.going_home.minutes") private var savedMinutes: Int = 20
    @State private var typedMinutes: Int? = nil
    @State private var mapMinutes: Int? = nil
    @State private var editedText: String? = nil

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
        if lineMinutes != nil, let from = origin { return "Estimation à vol d'oiseau depuis \(from.name) (\(way)), à la louche." }
        if home == nil { return "Ajoute ton domicile dans Lieux pour que je calcule le trajet." }
        return "Je ne sais pas d'où tu pars : règle la durée à la main."
    }

    var body: some View {
        TimelineView(.periodic(from: Date(), by: 30)) { timeline in
            content(now: timeline.date)
        }
        .task(id: "\(origin?.id.uuidString ?? "")-\(home?.id.uuidString ?? "")") { await estimate() }
    }

    private func content(now: Date) -> some View {
        let text: String = editedText ?? QuoTravelRules.homeMessage(minutes: minutes, now: now, calendar: Calendar.current)
        let binding: Binding<String> = Binding<String>(get: { text }, set: { (t: String) in editedText = t })
        return VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            PLTCard {
                TextField("Message", text: binding, axis: .vertical)
                    .font(.title3.weight(.semibold))
                    .lineLimit(1...5)
                    .frame(minHeight: 44)
                ShareLink(item: text) {
                    Label("Envoyer à quelqu'un", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.pltPrimary)
                if editedText != nil {
                    Button("Revenir au message automatique") { editedText = nil }
                        .frame(minHeight: 44)
                }
            }
            PLTCard {
                Stepper(value: Binding<Int>(get: { minutes }, set: { (m: Int) in setMinutes(m) }), in: 1...180) {
                    Text("Trajet : \(Formatting.duration(minutes: minutes))")
                        .monospacedDigit()
                }
                .frame(minHeight: 44)
                Text(sourceText)
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
                Text("Rien ne part sans toi, et ta position n'est jamais dans le message.")
                    .font(.footnote)
                    .foregroundStyle(palette.textSecondary)
            }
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
        PLTScreen(title: "Trace de retard") {
            FactsReader { facts in
                DelayLogContent(facts: facts, delays: $delays)
            }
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
    @State private var cause: String = ""
    @State private var knowsArrival: Bool = false
    @State private var arrivalMinutes: Int = 15
    @State private var justSaved: Bool = false

    private var arrival: Date? {
        return knowsArrival ? Date().addingTimeInterval(Double(arrivalMinutes) * 60) : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            formCard
            if delays.isEmpty {
                Text("Tes retards notés s'afficheront ici. C'est une note perso datée, pas une preuve de la cause.")
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
            } else {
                historySection
            }
        }
    }

    private var formCard: some View {
        PLTCard {
            Text(headline)
                .font(.title3.weight(.semibold))
            Picker("Cause", selection: $cause) {
                Text("Sans cause").tag("")
                ForEach(QuoDelayRules.causes, id: \.self) { (c: String) in
                    Text(c).tag(c)
                }
            }
            .frame(minHeight: 44)
            Toggle("Je sais quand j'arrive", isOn: $knowsArrival)
                .frame(minHeight: 44)
            if knowsArrival {
                Stepper("Dans \(Formatting.duration(minutes: arrivalMinutes))", value: $arrivalMinutes, in: 5...180, step: 5)
            }
            Button(justSaved ? "Noté" : "Noter le retard") { save() }
                .buttonStyle(.pltPrimary)
                .disabled(justSaved)
            ShareLink(item: QuoDelayRules.message(cause: cause, arrival: arrival, calendar: Calendar.current)) {
                Label("Prévenir mon responsable", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.pltSecondary)
        }
    }

    private var headline: String {
        guard let shift = QuoDelayRules.shift(facts: facts, now: Date()) else { return "En retard ?" }
        return "\(shift.activity.title) prévu à \(Formatting.clock(shift.start, calendar: Calendar.current))"
    }

    private func save() {
        let now: Date = Date()
        delays.insert(QuoDelay(date: now, cause: cause, expectedArrival: arrival,
                               shiftStart: QuoDelayRules.shift(facts: facts, now: now)?.start), at: 0)
        justSaved = true
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: delays.count == 1 ? "1 retard noté" : "\(delays.count) retards notés")
            PLTListGroup {
                ForEach(delays) { (delay: QuoDelay) in
                    HStack(spacing: 0) {
                        PLTRow(symbol: "clock.badge.exclamationmark", title: rowTitle(delay), subtitle: rowSubtitle(delay))
                        Button { remove(delay) } label: {
                            Image(systemName: "trash")
                                .foregroundStyle(palette.textSecondary)
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain)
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
        PLTScreen(title: "Tes vrais trajets") {
            FactsReader { facts in
                TravelCalibrationContent(facts: facts)
            }
        }
    }
}

private struct TravelCalibrationContent: View {
    @Environment(\.palette) private var palette
    let facts: AppFacts
    /// Estimation de Plans par trajet, en minutes. -1 : pas de réponse.
    @State private var estimates: [String: Int] = [:]
    @State private var loading: String? = nil

    var body: some View {
        let routes: [QuoRoute] = QuoTravelRules.routes(facts: facts).filter { facts.place($0.fromID) != nil && facts.place($0.toID) != nil }
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            if routes.isEmpty {
                PLTEmptyState(symbol: "arrow.left.arrow.right", title: "Pas encore de trajet mesuré.",
                              message: "Je mesure le temps entre la fin d'une session et le début de la suivante dans un autre lieu, par exemple des cours au taf.")
            } else {
                ForEach(routes) { route in
                    routeCard(route)
                }
            }
            Text("Une pause en chemin compte dans la durée. Au-delà de \(QuoTravelRules.maxTripMinutes) min, j'ignore. Les trajets depuis chez toi ne sont pas mesurés : je ne crée pas de session au domicile.")
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
        }
    }

    private func routeCard(_ route: QuoRoute) -> some View {
        let from: String = facts.place(route.fromID)?.name ?? ""
        let to: String = facts.place(route.toID)?.name ?? ""
        let count: Int = route.minutes.count
        return PLTCard {
            Text("\(from) vers \(to)")
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
            Text(Formatting.duration(minutes: route.median))
                .font(.title.weight(.bold).monospacedDigit())
            Text(count == 1 ? "1 seul trajet mesuré, à prendre avec des pincettes."
                            : "\(count) trajets mesurés, de \(route.shortest) à \(route.longest) min.")
                .font(.subheadline)
            comparison(route)
        }
    }

    @ViewBuilder
    private func comparison(_ route: QuoRoute) -> some View {
        if let estimate = estimates[route.id] {
            if estimate < 0 {
                Text("Plans n'a pas répondu. Réessaie avec du réseau.")
                    .font(.footnote)
                Button("Réessayer") { compare(route) }
                    .frame(minHeight: 44)
            } else {
                Text(differenceText(route.median - estimate, estimate: estimate))
                    .font(.subheadline)
                marginProposal(route, estimate: estimate)
            }
        } else {
            Button(loading == route.id ? "Je demande à Plans" : "Comparer avec Plans") { compare(route) }
                .frame(minHeight: 44)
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
