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

    private var calendar: Calendar { return Calendar.current }

    var body: some View {
        let alarms: [WakeAlarm] = WakeAlarmService.alarms(facts: facts, settings: settings)
        PLTHeroScreen(title: "Réveil") {
            if let next = alarms.first(where: { $0.isOn }) {
                PLTHeroCaption(dayName(next.date))
                PLTHeroFigure(Formatting.clock(next.date, calendar: calendar))
                PLTHeroCaption(detail(next))
            } else {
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
            PLTCard {
                PLTStepperRow("Pour me préparer", valueText: Formatting.duration(minutes: settings.prepMinutes),
                              value: $settings.prepMinutes, in: 10...180, step: 5)
                PLTStepperRow("Seulement si je commence avant", valueText: "\(settings.limitHour) h",
                              value: $settings.limitHour, in: 6...20)
                Toggle("Sonner encore 10 min après", isOn: $settings.ringsTwice)
                    .frame(minHeight: 44)
            }
        }
        .task(id: scenePhase) {
            access = await WakeAlarmService.access()
            // Ouvrir l'écran du réveil, c'est vouloir qu'il sonne : la fenêtre d'iOS vient tout de suite, une seule fois.
            if access == .notAsked, !hasAsked, !UITestLaunch.isOn, ModuleFlag.isEnabled(WakeAlarmService.moduleID) {
                hasAsked = true
                ask()
            }
        }
        .onChange(of: settings) {
            WakeAlarmService.store.save(settings)
            Task { await WakeAlarmService.sync(facts: facts) }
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
        return alarm.travelMinutes > 0 ? "\(reason), \(alarm.travelMinutes) min pour y aller" : reason
    }

    private func dayName(_ date: Date) -> String {
        if calendar.isDateInToday(date) { return "Aujourd'hui" }
        if calendar.isDateInTomorrow(date) { return "Demain" }
        return DonneesText.capitalized(DonneesText.dayTitle(date, calendar: calendar))
    }
}
