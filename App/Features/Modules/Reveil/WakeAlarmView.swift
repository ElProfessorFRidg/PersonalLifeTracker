import SwiftUI

/// Réveil réglé d'après le planning et l'emploi du temps : le prochain en grand, les jours en dessous.
struct WakeAlarmView: View {
    var body: some View {
        FactsReader { facts in
            WakeAlarmContent(facts: facts)
        }
    }
}

private struct WakeAlarmContent: View {
    @Environment(\.scenePhase) private var scenePhase
    let facts: AppFacts

    @State private var settings: WakeAlarmSettings = WakeAlarmService.store.load(defaultValue: WakeAlarmSettings())
    @State private var access: WakeAlarmAccess? = nil
    @State private var hasAsked: Bool = false
    /// Le réveil sous le doigt : rien ne s'enregistre avant de le lâcher.
    @State private var heldPrep: Int? = nil

    private let travel: TravelSettingsStore = TravelSettingsStore.shared

    private var calendar: Calendar { return Calendar.current }

    private var shown: WakeAlarmSettings {
        var result: WakeAlarmSettings = settings
        if let prep = heldPrep { result.prepMinutes = prep }
        return result
    }

    private func hold(_ prep: Int?) {
        if prep == nil, let last = heldPrep { settings.prepMinutes = last }
        heldPrep = prep
    }

    private var marginBinding: Binding<Int> {
        return Binding<Int>(
            get: { return travel.settings.marginMinutes },
            set: { (v: Int) in travel.update { (s: inout TravelSettings) in s.marginMinutes = v } }
        )
    }

    var body: some View {
        // Lu pour recalculer les heures quand Plans répond.
        let _: Int = HomeTravelService.shared.updates
        let alarms: [WakeAlarm] = WakeAlarmService.alarms(facts: facts, settings: shown)
        PLTHeroScreen(title: "Réveil") {
            if let next = alarms.first(where: { $0.isOn }) {
                PLTHeroCaption(dayName(next.date))
                PLTHeroFigure(Formatting.clock(next.date, calendar: calendar))
                WakeMorningView(prep: shown.prepMinutes, travel: next.travelMinutes,
                                traveller: (next.first.placeID.map { travel.settings.mode(for: $0) } ?? travel.settings.defaultMode).symbolName,
                                destination: next.first.activity.symbolName, onMove: { hold($0) })
                PLTHeroCaption(detail(next))
            } else {
                SleepingClock()
                ToolHeadline("Aucun réveil cette semaine")
            }
        } content: {
            accessBanner
            if !alarms.isEmpty {
                PLTListGroup {
                    ForEach(alarms) { (alarm: WakeAlarm) in
                        row(alarm, isLast: alarm.id == alarms.last?.id)
                    }
                }
            } else if facts.shifts.isEmpty {
                NavigationLink {
                    PlanningImportView(week: Date())
                } label: {
                    Text("Importer un planning")
                }
                .buttonStyle(.pltPrimary)
            }
            tripCards(alarms)
            AddHomeButton(places: facts.places)
            settingsCard
        }
        .task(id: scenePhase) {
            access = await WakeAlarmService.access()
            // Ouvrir l'écran du réveil, c'est vouloir qu'il sonne : la fenêtre d'iOS vient tout de suite, une seule fois.
            if access == .notAsked, !hasAsked, !UITestLaunch.isOn, ModuleFlag.isEnabled(WakeAlarmService.moduleID) {
                hasAsked = true
                ask()
            } else {
                await WakeAlarmService.sync(facts: facts)
            }
        }
        .onChange(of: travel.settings) {
            Task { await WakeAlarmService.sync(facts: facts) }
        }
        .onChange(of: settings) {
            WakeAlarmService.store.save(settings)
            Task { await WakeAlarmService.sync(facts: facts) }
        }
    }

    private func tripCards(_ alarms: [WakeAlarm]) -> some View {
        ForEach(firstByPlace(alarms)) { (alarm: WakeAlarm) in
            if let place = alarm.first.placeID.flatMap({ facts.place($0) }) {
                PLTCard {
                    HomeTripRow(placeUID: place.id, placeName: place.name, arrival: alarm.first.start, places: facts.places)
                }
            }
        }
    }

    private var settingsCard: some View {
        PLTCard {
            PLTStepperRow("Pour me préparer", valueText: Formatting.duration(minutes: shown.prepMinutes),
                          value: $settings.prepMinutes, in: 10...180, step: 5)
            PLTStepperRow("Marge", valueText: Formatting.duration(minutes: travel.settings.marginMinutes),
                          value: marginBinding, in: 0...TravelDepartureRules.maxMarginMinutes, step: 5)
            PLTStepperRow("Seulement si je commence avant", valueText: "\(settings.limitHour) h",
                          value: $settings.limitHour, in: 6...20)
            Toggle("Sonner encore 10 min après", isOn: $settings.ringsTwice)
                .frame(minHeight: 44)
        }
    }

    /// Avant iOS 26, une app ne peut pas poser de vrai réveil : il faut le dire, sinon tu compterais dessus.
    @ViewBuilder
    private var accessBanner: some View {
        switch access {
        case .notAsked:
            PLTBanner(kind: .warning, title: "Le réveil ne sonnera pas", actionTitle: "Autoriser le réveil", action: { ask() })
        case .refused:
            PLTBanner(kind: .warning, title: "Le réveil ne sonnera pas", actionTitle: "Réglages de l'iPhone", action: { ask() })
        case .notification:
            PLTBanner(kind: .warning, title: "Sans iOS 26, c'est une notification : rien ne sonne en silencieux.")
        case .alarm, nil:
            EmptyView()
        }
    }

    private func ask() {
        Task { @MainActor in
            access = await WakeAlarmService.requestAccess()
            await WakeAlarmService.sync(facts: facts)
        }
    }

    private func row(_ alarm: WakeAlarm, isLast: Bool) -> some View {
        let isOn: Binding<Bool> = Binding<Bool>(get: { alarm.isOn }, set: { (on: Bool) in
            settings = WakeAlarmRules.toggled(alarm.dayKey, on: on, settings: settings, now: Date(), calendar: calendar)
        })
        return Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(dayName(alarm.date)), \(Formatting.clock(alarm.date, calendar: calendar))").font(.body.monospacedDigit())
                Text(detail(alarm)).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.vertical, Theme.Spacing.s)
        .frame(minHeight: 44)
        .overlay(alignment: .bottom) { if !isLast { DODivider() } }
    }

    private func detail(_ alarm: WakeAlarm) -> String {
        let reason: String = WakeAlarmRules.reason(alarm, calendar: calendar)
        guard let place = alarm.first.placeID, let trip = WakeAlarmService.trip(to: alarm.first, facts: facts) else { return reason }
        return "\(reason), \(HomeTravel.detail(trip, mode: travel.settings.mode(for: place), marginMinutes: travel.settings.marginMinutes))"
    }

    /// Le premier réveil de chaque lieu : un réglage de trajet par lieu.
    private func firstByPlace(_ alarms: [WakeAlarm]) -> [WakeAlarm] {
        var seen: Set<UUID> = []
        return alarms.filter { (a: WakeAlarm) -> Bool in
            guard let place = a.first.placeID, facts.place(place)?.type != .domicile else { return false }
            return seen.insert(place).inserted
        }
    }

    private func dayName(_ date: Date) -> String {
        if calendar.isDateInToday(date) { return "Aujourd'hui" }
        if calendar.isDateInTomorrow(date) { return "Demain" }
        return DonneesText.capitalized(DonneesText.dayTitle(date, calendar: calendar))
    }
}
