import SwiftUI

/// Un widget a-t-il déjà lu les données ? La réponse passe par le trousseau, lent : une seule lecture par lancement, en arrière-plan.
@MainActor
enum WidgetPresence {
    private static let key: String = "plt.widget.seen"
    private static var isAbsent: Bool = false
    private static var isAsked: Bool = false

    /// Vrai tant qu'on ne sait pas : proposer un widget déjà posé serait pire qu'attendre.
    static func isLikely(defaults: UserDefaults) -> Bool {
        if defaults.bool(forKey: key) { return true }
        if !isAsked {
            isAsked = true
            Task {
                let isSeen: Bool = await Task.detached(priority: .utility) { () -> Bool in WidgetReceipt.last() != nil }.value
                isAbsent = !isSeen
                if isSeen { UserDefaults.standard.set(true, forKey: key) }
            }
        }
        return !isAbsent
    }
}

/// Ce que « Pour toi » propose, lu pareil par les écrans et par le widget.
@MainActor
enum SmartPicksReader {
    static let dismissedKey: String = "plt.nudges.dismissed"

    static func active(_ defaults: UserDefaults) -> Set<String> {
        return Set(ModuleRegistry.all.map { $0.id }.filter { ModuleStore.isActive($0, in: defaults) })
    }

    static func picks(spot: SmartSpot, facts: AppFacts, active: Set<String>, said: Set<String> = [], now: Date, calendar: Calendar,
                      defaults: UserDefaults = UserDefaults.standard) -> [SmartPick] {
        let hidden: [String] = (defaults.string(forKey: dismissedKey) ?? "").split(separator: "\n").map { String($0) }
        let period: ExamPeriod? = ExamModeStore().period()
        // Le soir seulement : le trajet se lit alors une fois par minute, jamais en journée.
        let isEvening: Bool = calendar.component(.hour, from: now) >= SmartMoment.bedFromHour
        let night: NightPlan? = isEvening && spot == .home && active.contains("short_night") ? WakeAlarmService.night(facts: facts, now: now, calendar: calendar) : nil
        let context: SmartContext = SmartContext(active: active, exam: period?.next(after: now), habits: ToolHabits.decode(defaults.string(forKey: ToolHabits.key) ?? ""),
                                                 needsCourses: SchoolTimetableStore.shared.timetable.courses.isEmpty, hidden: Set(hidden),
                                                 ignored: spot == .home ? IgnoredPicks.tired(defaults.string(forKey: IgnoredPicks.key) ?? "", now: now, calendar: calendar) : [],
                                                 refusedModules: spot == .home ? RefusedPicks.modules(defaults.string(forKey: RefusedPicks.key) ?? "", now: now, calendar: calendar) : [],
                                                 refusedShifts: Set(PlannedWorkDismissals.decode(defaults.data(forKey: PlannedWorkDismissals.key) ?? Data()).keys),
                                                 notedOverruns: notedOverruns(facts, now: now), filledSlips: filledSlips(now: now, calendar: calendar),
                                                 night: night,
                                                 leaveIdeas: spot == .home && active.contains("leave") ? LeaveIdeasReader.upcoming(facts: facts, now: now, calendar: calendar) : [],
                                                 hasWidget: spot != .home || WidgetPresence.isLikely(defaults: defaults),
                                                 closingDay: active.contains("pay_period") ? ArgentPeriodData.load().closingDay(ArgentJob.from(facts: facts, now: now, calendar: calendar).employerKey) : 0,
                                                 refusedPattern: defaults.integer(forKey: "plt.pattern_detection.rejected"))
        let nudges: [ModuleNudge] = nudges(facts: facts, active: active.subtracting(said), now: now, calendar: calendar)
        return SmartPicks.list(spot: spot, facts: facts, nudges: nudges, context: context, now: now, calendar: calendar)
            .filter { !said.contains($0.moduleID) || $0.id.hasPrefix(ClosedHolidays.nudgePrefix) }
    }

    /// Lu seulement quand un taf vient de finir.
    private static func notedOverruns(_ facts: AppFacts, now: Date) -> Set<UUID> {
        guard let end = facts.sessions.last(where: { $0.activity == .work && $0.end != nil })?.end, now.timeIntervalSince(end) < 6 * 3600 else { return [] }
        return Set(CTExtraTimeView.store.load(defaultValue: []).compactMap { $0.sessionID })
    }

    /// Lu seulement la première moitié du mois, quand la fiche se vérifie.
    private static func filledSlips(now: Date, calendar: Calendar) -> Set<String> {
        if calendar.component(.day, from: now) > 15 { return [] }
        return Set(ArgentPayslipData.load().slips.filter { !$0.value.isEmpty }.keys)
    }

    private struct NudgeKey: Equatable {
        let facts: AppFacts
        let calendar: Calendar
        let revision: Int
        let minute: Int
    }

    /// Les mêmes messages servent à chaque écran : une lecture par minute, refaite dès qu'une donnée ou un réglage change.
    private static var shelf: (key: NudgeKey, lists: [Set<String>: [ModuleNudge]])? = nil

    private static func nudges(facts: AppFacts, active: Set<String>, now: Date, calendar: Calendar) -> [ModuleNudge] {
        let key: NudgeKey = NudgeKey(facts: facts, calendar: calendar, revision: DataRevision.shared.current, minute: Int(now.timeIntervalSinceReferenceDate / 60))
        var lists: [Set<String>: [ModuleNudge]] = [:]
        if let shelf = shelf, shelf.key == key { lists = shelf.lists }
        if let known = lists[active] { return known }
        let fresh: [ModuleNudge] = ModuleScreens.nudges(facts: facts, active: active, now: now, calendar: calendar)
        lists[active] = fresh
        shelf = (key: key, lists: lists)
        return fresh
    }
}

/// Tout ce dont dépendent les propositions.
private struct StripKey: Equatable {
    let facts: AppFacts
    let active: Set<String>
    let said: Set<String>
    let dismissed: String
    let answered: String
    let answeredAt: Double
    let revision: Int
    let minute: Int
}

/// « Pour toi » : les fonctions qui servent maintenant, avec le fait qui le dit. Une carte se touche, se garde ou se masque.
/// Rien à proposer : rien à l'écran.
struct SmartStrip: View {
    let spot: SmartSpot
    var title: String = "Pour toi"
    /// Fonctions dont l'écran dit déjà la même chose.
    var saidModules: Set<String> = []
    /// Propose aussi, en dernier, d'allumer une fonction coupée.
    var offers: Bool = false

    @AppStorage(SmartPicksReader.dismissedKey) private var dismissedRaw: String = ""
    @AppStorage(RefusedPicks.key) private var refusedRaw: String = ""
    @AppStorage("plt.features.answered") private var answeredRaw: String = ""
    @AppStorage("plt.features.answeredAt") private var answeredAt: Double = 0
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(ModuleStore.self) private var modules
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Environment(GeofenceService.self) private var geofence: GeofenceService?
    @Environment(\.palette) private var palette
    /// Cartes lues : retirées au retour, pas pendant l'ouverture (l'écran ouvert se refermerait).
    @State private var opened: [String] = []
    @Namespace private var zoom
    /// Fonction allumée pendant cette visite : sa carte ouvre son écran.
    @State private var activated: FeatureSuggestion?

    @State private var pickMemo: Memo<StripKey, [SmartPick]> = Memo()
    @State private var offerMemo: Memo<StripKey, FeatureSuggestion?> = Memo()

    /// Au-delà, les plus anciens identifiants masqués sont oubliés.
    static let memory: Int = 200

    var body: some View {
        FactsReader { (facts: AppFacts) in
            // Un minuteur vide prend quand même sa place dans la page : rien à proposer, rien du tout.
            let isEmpty: Bool = picks(facts, now: Date()).isEmpty && offer(facts, now: Date()) == nil
            if !isEmpty {
                TimelineView(.periodic(from: Date(), by: 60)) { timeline in
                    strip(facts: facts, now: max(timeline.date, Date()))
                }
            }
        }
    }

    private var dismissed: [String] {
        return dismissedRaw.split(separator: "\n").map { String($0) }
    }

    private func key(_ facts: AppFacts, now: Date) -> StripKey {
        return StripKey(facts: facts, active: Set(ModuleRegistry.all.map { $0.id }.filter { modules.isActive($0) }), said: saidModules,
                        dismissed: dismissedRaw, answered: answeredRaw, answeredAt: answeredAt, revision: DataRevision.shared.current,
                        minute: Int(now.timeIntervalSinceReferenceDate / 60))
    }

    private func picks(_ facts: AppFacts, now: Date) -> [SmartPick] {
        let wanted: StripKey = key(facts, now: now)
        return pickMemo(wanted) {
            SmartPicksReader.picks(spot: spot, facts: facts, active: wanted.active, said: saidModules, now: now, calendar: Calendar.current)
        }
    }

    private func offer(_ facts: AppFacts, now: Date) -> FeatureSuggestion? {
        if !offers { return nil }
        if let done = activated { return done }
        let calendar: Calendar = Calendar.current
        return offerMemo(key(facts, now: now)) {
            let period: ExamPeriod? = ExamModeStore().period()
            return FeatureSuggestionRules.next(facts: facts.withClassDays(from: now, days: 7, calendar: calendar),
                                               active: Set(ModuleRegistry.all.filter { modules.isActive($0.id) || !$0.isAvailable }.map { $0.id }),
                                        answered: Set(answeredRaw.split(separator: "\n").map { String($0) }),
                                        lastAnswer: answeredAt > 0 ? Date(timeIntervalSince1970: answeredAt) : nil,
                                        isBac: BacRules.isBac(period), exam: period?.next(after: now), payday: payday(facts, now: now), now: now, calendar: calendar)
        }
    }

    /// Nil tant que le jour de paie n'est pas réglé.
    private func payday(_ facts: AppFacts, now: Date) -> Date? {
        let calendar: Calendar = Calendar.current
        return NotedActions.paydayRule(facts: facts, now: now, calendar: calendar).map { UntilPayday.payday(rule: $0, now: now, calendar: calendar) }
    }

    @ViewBuilder
    private func strip(facts: AppFacts, now: Date) -> some View {
        let shown: [SmartPick] = Array(picks(facts, now: now).prefix(SmartPicks.limit))
        let extra: FeatureSuggestion? = offer(facts, now: now)
        if !shown.isEmpty || extra != nil {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                PLTSectionHeader(title: title)
                if typeSize.isAccessibilitySize || (shown.count == 1 && extra == nil) {
                    if !shown.isEmpty { PLTListGroup {
                        ForEach(shown) { (pick: SmartPick) in
                            link(pick) {
                                PLTRow(symbol: pick.symbol ?? ModuleIcons.symbol(for: pick.moduleID), tone: pick.tone, title: pick.title,
                                       subtitle: pick.reason, showsSeparator: pick.id != shown.last?.id)
                                    .padding(.trailing, 36)
                            }
                            .overlay(alignment: .trailing) { cross(pick) }
                        }
                    } }
                    if let extra = extra { SmartOfferCard(offer: extra, isOn: activated != nil, turnOn: { turnOn(extra, facts: facts) }, refuse: { remember(extra) }) }
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: Theme.Spacing.s + Theme.Spacing.xs) {
                            ForEach(shown) { (pick: SmartPick) in
                                link(pick) { SmartCard(pick: pick) }
                                    .overlay(alignment: .topTrailing) { cross(pick) }
                                    .modifier(SmartCardMotion())
                            }
                            if let extra = extra {
                                SmartOfferCard(offer: extra, isOn: activated != nil, turnOn: { turnOn(extra, facts: facts) }, refuse: { remember(extra) })
                                    .modifier(SmartCardMotion())
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .scrollTargetLayout()
                    }
                    .scrollTargetBehavior(.viewAligned)
                    .contentMargins(.horizontal, Theme.Spacing.m, for: .scrollContent)
                    // Les cartes passent sous le bord de l'écran, pas sous celui de la colonne.
                    .padding(.horizontal, -Theme.Spacing.m)
                    .scrollClipDisabled()
                }
            }
            .pltAnimation(.snappy(duration: 0.35), value: shown.map { $0.id })
            .task(id: shown.map { $0.id }) {
                // Les mêmes propositions dans l'appui long sur l'icône.
                if spot != .home { return }
                AppEntry.shared.suggested = shown.map { ToolDoor(moduleID: $0.moduleID, title: $0.title) }
                // Les deux premières se voient sans faire défiler.
                IgnoredPicks.record(shown.prefix(2).filter { $0.isInformative }.map { $0.id })
            }
            .onAppear {
                if opened.isEmpty { return }
                for id in opened { dismiss(id) }
                opened = []
            }
        }
    }

    private func link<Face: View>(_ pick: SmartPick, @ViewBuilder face: () -> Face) -> some View {
        NavigationLink {
            ModuleScreenHost(moduleID: pick.moduleID).modifier(ToolOpening(id: pick.moduleID)).pltZoomTarget(pick.id, in: zoom)
        } label: {
            face()
        }
        .buttonStyle(PLTPressStyle())
        .pltZoomSource(pick.id, in: zoom)
        .simultaneousGesture(TapGesture().onEnded {
            if pick.isInformative { opened.append(pick.id) }
        })
        .contextMenu {
            Button { hide(pick) } label: { Label("Masquer", systemImage: "eye.slash") }
        }
        .accessibilityAction(named: "Masquer") { hide(pick) }
    }

    /// La croix dans le coin. VoiceOver a la même action sur la carte.
    private func cross(_ pick: SmartPick) -> some View {
        Button { hide(pick) } label: {
            Image(systemName: "xmark")
                .font(.caption.weight(.bold))
                .foregroundStyle(palette.textTertiary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.pltTap)
        .accessibilityHidden(true)
    }

    /// Fermée exprès : la troisième fois, l'Accueil ne parle plus de cette fonction.
    private func hide(_ pick: SmartPick) {
        let before: (dismissed: String, refused: String) = (dismissedRaw, refusedRaw)
        dismiss(pick.id)
        refusedRaw = RefusedPicks.adding(pick.moduleID, at: Date(), calendar: Calendar.current, to: refusedRaw)
        undoCenter?.register(message: "Masqué") {
            dismissedRaw = before.dismissed
            refusedRaw = before.refused
        }
    }

    private func dismiss(_ id: String) {
        if dismissed.contains(id) { return }
        dismissedRaw = Array((dismissed + [id]).suffix(SmartStrip.memory)).joined(separator: "\n")
    }

    private func turnOn(_ offer: FeatureSuggestion, facts: AppFacts) {
        remember(offer)
        modules.setEnabled(offer.moduleID, true)
        if offer.moduleID == "vacation_mode" { pauseForLeave(facts) }
        ModulePermissions.ask(for: offer.moduleID)
        activated = offer
    }

    /// « Mettre le suivi en pause pendant ton congé ? » : la pause prend les dates du congé.
    private func pauseForLeave(_ facts: AppFacts) {
        let calendar: Calendar = Calendar.current
        let dates = QuoVacationRules.suggestion(leaves: facts.leaves, breaks: [], now: Date(), calendar: calendar)
        VacationPauseActions.apply(QuoVacationRules.pause(firstDay: dates.first, lastDay: dates.last, calendar: calendar), geofence: geofence)
        let store: ModuleStore = modules
        let service: GeofenceService? = geofence
        undoCenter?.register(message: "Pause jusqu'au \(DonneesText.day(dates.last, calendar: calendar))") {
            VacationPauseActions.apply(nil, geofence: service)
            store.setEnabled("vacation_mode", false)
            activated = nil
        }
    }

    private func remember(_ offer: FeatureSuggestion) {
        answeredRaw = (answeredRaw.split(separator: "\n").map { String($0) } + [offer.moduleID]).joined(separator: "\n")
        answeredAt = Date().timeIntervalSince1970
    }
}

/// Une carte s'enfonce un peu sous le doigt.
struct PLTPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .pltAnimation(.snappy(duration: 0.2), value: configuration.isPressed)
    }
}

/// Les cartes qui sortent de l'écran s'effacent un peu : on voit qu'il y en a d'autres.
private struct SmartCardMotion: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations

    func body(content: Content) -> some View {
        let isStill: Bool = reducesMotion || reducesAnimations
        content.scrollTransition(.interactive, axis: .horizontal) { (view: EmptyVisualEffect, phase: ScrollTransitionPhase) in
            let isIn: Bool = isStill || phase.isIdentity
            return view.scaleEffect(isIn ? 1 : 0.94, anchor: phase.value < 0 ? .trailing : .leading).opacity(isIn ? 1 : 0.6)
        }
    }
}

private struct SmartCardShell<Content: View>: View {
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    let tone: PLTTone
    let content: Content

    init(tone: PLTTone, @ViewBuilder content: () -> Content) {
        self.tone = tone
        self.content = content()
    }

    var body: some View {
        let shape: RoundedRectangle = RoundedRectangle(cornerRadius: Theme.Radius.group, style: .continuous)
        VStack(alignment: .leading, spacing: Theme.Spacing.s) { content }
            .multilineTextAlignment(.leading)
            .padding(Theme.Spacing.m)
            .frame(minHeight: 140, maxHeight: .infinity, alignment: .topLeading)
            // Deux cartes entières, et le bord de la troisième.
            .frame(width: typeSize.isAccessibilitySize ? nil : 164, alignment: .leading)
            .background(tone == .neutral || tone == .accent ? palette.surface : tone.soft(palette), in: shape)
            .overlay { shape.strokeBorder(palette.edge, lineWidth: 1).allowsHitTesting(false) }
            .contentShape(shape)
    }
}

private struct SmartCard: View {
    @Environment(\.palette) private var palette
    let pick: SmartPick

    var body: some View {
        SmartCardShell(tone: pick.tone) {
            HStack(alignment: .top, spacing: 0) {
                Image(systemName: pick.symbol ?? ModuleIcons.symbol(for: pick.moduleID))
                    .font(.headline)
                    .foregroundStyle(ink)
                    .frame(width: 36, height: 36)
                    .background(palette.surfaceRaised, in: Circle())
                    .modifier(SmartPulse(isOn: pick.score >= 90))
                Spacer(minLength: 0)
                if let glance = pick.glance { SmartGlanceView(glance: glance, ink: ink) }
                Color.clear.frame(width: 24, height: 1)
            }
            .accessibilityHidden(true)
            Spacer(minLength: 0)
            Text(pick.title)
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(palette.textPrimary)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
            Text(pick.reason)
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
                .lineLimit(3)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private var ink: Color {
        return pick.tone == .neutral || pick.tone == .accent ? palette.textPrimary : pick.tone.color(palette)
    }
}

/// Ce qui presse bat doucement.
private struct SmartPulse: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    let isOn: Bool

    func body(content: Content) -> some View {
        content.symbolEffect(.pulse, isActive: isOn && !reducesMotion && !reducesAnimations)
    }
}

/// Une fonction coupée qui servirait : l'allumer ici, ou la faire oublier pour de bon.
private struct SmartOfferCard: View {
    @Environment(\.palette) private var palette
    let offer: FeatureSuggestion
    let isOn: Bool
    let turnOn: () -> Void
    let refuse: () -> Void

    var body: some View {
        if isOn {
            NavigationLink { ModuleScreenHost(moduleID: offer.moduleID) } label: {
                SmartCardShell(tone: .work) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(palette.work)
                        .transition(.scale)
                    Spacer(minLength: 0)
                    Text(name).font(.system(.headline, design: .rounded)).foregroundStyle(palette.textPrimary)
                    Text("Activé").font(.footnote).foregroundStyle(palette.textSecondary)
                }
            }
            .buttonStyle(PLTPressStyle())
        } else {
            SmartCardShell(tone: .neutral) {
                Text(offer.title)
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(offer.reason)
                    .font(.footnote)
                    .foregroundStyle(palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                HStack(spacing: Theme.Spacing.s) {
                    pill("Activer", isMain: true, action: turnOn)
                    pill("Non", isMain: false, action: refuse)
                }
            }
        }
    }

    private var name: String {
        return ModuleRegistry.definition(for: offer.moduleID).map { ModuleIcons.shortTitle(for: $0) } ?? offer.moduleID
    }

    private func pill(_ title: String, isMain: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(isMain ? palette.accentOn : palette.accent)
                .lineLimit(1)
                .padding(.horizontal, Theme.Spacing.s + Theme.Spacing.xs)
                .frame(minHeight: 44)
                .background(isMain ? palette.accent : palette.accentSoft, in: Capsule())
        }
        .buttonStyle(PLTPressStyle())
    }
}
