import SwiftUI

/// Cadran de la journée. Le dessin suit le passage de 30 s ; seul le chrono du centre bat la seconde.
struct AccueilDial: View {
    static let rest: String = "C'est fini pour aujourd'hui, repose-toi."

    let data: AccueilData
    let running: WorkSession?
    /// Pause en cours, nil sinon.
    let pause: BreakRecord?
    let hidesMoney: Bool
    /// Mode journée difficile : un mot court à la place des heures sous le total.
    let isRough: Bool

    @Environment(AppSettings.self) private var settings
    @Environment(\.palette) private var palette

    var body: some View {
        PLTDayDial(segments: data.segments, nowHour: data.nowHour, summary: data.summary, read: data.reading(hour:)) {
            VStack(spacing: Theme.Spacing.xs) {
                if let session = running {
                    runningCenter(session)
                } else {
                    idleCenter
                }
            }
        }
    }

    // MARK: Session en cours

    @ViewBuilder
    private func runningCenter(_ session: WorkSession) -> some View {
        let name: String = SessionDisplay.title(session)
        NavigationLink {
            SessionDetailView(session: session)
        } label: {
            HStack(spacing: Theme.Spacing.xs) {
                Text(pause == nil ? name : "En pause, \(name)")
                    .font(.system(.headline, design: .rounded))
                    .lineLimit(2)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.bold))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(ink(pause == nil ? session.activity : nil))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pltTap)
        .accessibilityHint("Corriger la session")
        if let current = pause {
            SessionChrono(label: "Durée de la pause", size: 56) { (date: Date) -> Int in
                return Int(date.timeIntervalSince(current.start))
            }
            PLTHeroCaption("\(session.activity.title.lowercased()) \(DonneesText.glued(workedText(session)))")
        } else {
            SessionChrono(label: "\(session.activity.title) en cours", size: 56) { (date: Date) -> Int in
                return session.worked(base: data.facts.base, now: date).seconds
            }
            PLTHeroCaption(runningCaption(session))
        }
    }

    private func workedText(_ session: WorkSession) -> String {
        return Formatting.duration(seconds: session.worked(base: data.facts.base, now: data.now).seconds)
    }

    /// La fin dépassée passe avant le gain : c'est elle qui demande un geste.
    private func runningCaption(_ session: WorkSession) -> String {
        let end: Date? = DaySummary.plannedEnd(sessionStart: session.startDate, activity: session.activity, shifts: data.planned, now: data.now)
        if DaySummary.looksFinished(start: session.startDate, plannedEnd: end, now: data.now) {
            guard let planned = end else { return "T'as fini ?" }
            return "Fini à \(Formatting.clock(planned, calendar: data.calendar)) ?"
        }
        if session.activity == .work, let cents = data.liveNetCents {
            return hidesMoney ? "••••" : "≈ \(settings.formatMoney(PayMath.units(fromCents: cents))) net"
        }
        return "depuis \(Formatting.clock(session.startDate, calendar: session.calendar))"
    }

    // MARK: Rien en cours

    @ViewBuilder
    private var idleCenter: some View {
        switch data.idle {
        case .missed(let slot, _):
            slotLink((title: "\(slot.activity.title) prévu, pas démarré", figure: Formatting.clock(slot.start, calendar: data.calendar),
                      caption: "\(data.name(slot)), jusqu'à \(Formatting.clock(slot.end, calendar: data.calendar))"), slot: slot)
        case .inClass(let slot):
            slotLink((title: slot.label.isEmpty ? "Cours en ce moment" : slot.label, figure: Formatting.clock(slot.end, calendar: data.calendar), caption: "fin du cours"), slot: slot)
        case .next(let slot):
            slotLink(AccueilRules.centerText(slot, name: data.name(slot), now: data.now, calendar: data.calendar), slot: slot)
        case .total(let activity, let seconds):
            let isNight: Bool = activity == .work && data.nightSeconds != nil
            idleTitle("\(activity.title) \(isNight ? "cette nuit" : "aujourd'hui")", activity: activity)
            PLTHeroFigure(Formatting.duration(seconds: seconds))
            PLTHeroCaption(isRough ? AccueilDial.rest : lastRange(activity))
            if !isRough, !hidesMoney, !isNight, activity == .work, let cents = data.todayNetCents, cents > 0 {
                PLTHeroCaption("≈ \(settings.formatMoney(PayMath.units(fromCents: cents))) net")
            }
        case .nothing:
            idleTitle("Aujourd'hui", activity: nil)
            PLTHeroFigure("0 h")
            PLTHeroCaption(isRough ? AccueilDial.rest : usualToday)
        }
    }

    private var usualToday: String {
        guard let usual = data.usual, data.calendar.isDate(usual.start, inSameDayAs: data.now) else { return "Rien de prévu" }
        return "D'habitude à \(Formatting.clock(usual.start, calendar: data.calendar))"
    }

    /// Le créneau au centre ouvre sa journée dans le planning.
    private func slotLink(_ text: (title: String, figure: String, caption: String), slot: AccueilSlot) -> some View {
        NavigationLink {
            PlanningJourView(day: slot.start)
        } label: {
            VStack(spacing: Theme.Spacing.xs) {
                idleTitle(text.title, activity: slot.activity)
                PLTHeroFigure(text.figure)
                PLTHeroCaption(text.caption)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.pltTap)
        .accessibilityHint("Voir la journée")
    }

    private func idleTitle(_ text: String, activity: ActivityType?) -> some View {
        Text(text)
            .font(.system(.headline, design: .rounded))
            .foregroundStyle(ink(activity))
            .accessibilityAddTraits(.isHeader)
    }

    private func lastRange(_ activity: ActivityType) -> String {
        guard let last = data.facts.sessions.last(where: { $0.activity == activity && $0.isConfirmed && $0.end != nil }), let end = last.end else { return "" }
        return "\(Formatting.clock(last.start, calendar: data.calendar)) à \(Formatting.clock(end, calendar: data.calendar))"
    }

    private func ink(_ activity: ActivityType?) -> Color {
        guard let activity = activity else { return palette.heroOn }
        return PLTHeroColors(tone: activity.tone, palette: palette).fill
    }
}

/// Un jour sans rien : le prochain rendez-vous, comme en haut du Planning. Un cadran vide prendrait la moitié de l'écran.
struct AccueilRestHero: View {
    let data: AccueilData
    /// Mode journée difficile : un mot court en plus.
    let isRough: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            if let usual = data.usual {
                let slot: AccueilSlot = AccueilSlot(start: usual.start, end: usual.end, activity: usual.activity, placeID: usual.placeID)
                NavigationLink {
                    PlanningJourView(day: slot.start)
                } label: {
                    NextSlotHeadline(title: PlanningRows.nextDay(slot.start, now: data.now, calendar: data.calendar), note: "d'habitude",
                                     start: slot.start, end: slot.end, activity: slot.activity, detail: detail(slot), calendar: data.calendar)
                }
                .buttonStyle(.pltTap)
                .accessibilityHint("Voir la journée")
            } else if case .next(let slot) = data.idle {
                let shown: AccueilSlot = wholeDay(slot)
                NavigationLink {
                    PlanningJourView(day: shown.start)
                } label: {
                    NextSlotHeadline(title: PlanningRows.nextDay(shown.start, now: data.now, calendar: data.calendar),
                                     note: PlanningRows.countdown(to: shown.start, now: data.now, calendar: data.calendar),
                                     start: shown.start, end: shown.end, activity: shown.activity, detail: detail(shown), calendar: data.calendar)
                }
                .buttonStyle(.pltTap)
                .accessibilityHint("Voir la journée")
            } else {
                PLTHeroFigure("Rien de prévu")
            }
            if isRough { PLTHeroCaption(AccueilDial.rest) }
        }
        .padding(.vertical, Theme.Spacing.m)
    }

    /// Toute la journée de cours, pas seulement le premier.
    private func wholeDay(_ slot: AccueilSlot) -> AccueilSlot {
        guard slot.activity == .education, let day = data.nextSchoolDay, day.start == slot.start else { return slot }
        return day
    }

    private func detail(_ slot: AccueilSlot) -> String {
        if slot.activity == .education { return slot.label.isEmpty ? data.name(slot) : "\(slot.label) en premier" }
        let text: String = "\(data.name(slot)), \(PlanningText.hours(Int(slot.end.timeIntervalSince(slot.start)) / 60))"
        return data.isHoliday(slot) ? "\(text), férié" : text
    }
}

/// Ce que les boutons sous le cadran peuvent déclencher.
struct AccueilIdleActions {
    var start: (ActivityType, UUID?, Date?) -> Void
    var openSheet: (AccueilSlot?) -> Void
    var skip: (AccueilSlot) -> Void
}

/// Boutons sous le cadran quand rien ne tourne. L'action principale est toujours à gauche ou en haut.
struct AccueilIdleButtons: View {
    let data: AccueilData
    let actions: AccueilIdleActions

    @Environment(\.dynamicTypeSize) private var typeSize

    private var isOptional: Bool {
        switch data.idle {
        case .inClass: return true
        case .next: return data.isRestDay
        case .total: return AccueilRules.isDayDone(data.facts, now: data.now, calendar: data.calendar)
        case .missed, .nothing: return false
        }
    }

    var body: some View {
        if case .missed(let slot, let from) = data.idle {
            VStack(spacing: 12) {
                Button {
                    actions.start(slot.activity, slot.placeID, from)
                } label: {
                    Label("Démarrer à \(Formatting.clock(from, calendar: data.calendar))", systemImage: "play.fill")
                }
                .buttonStyle(PLTHeroButtonStyle(tone: .neutral, isPrimary: true))
                SessionButtonPair {
                    Button("Autre heure") { actions.openSheet(slot) }
                    if slot.shiftID != nil {
                        Button("Pas venu") { actions.skip(slot) }
                    }
                }
            }
        } else if isOptional {
            // Pas de taf aujourd'hui : démarrer reste possible, sans être l'action du jour. La feuille propose la dernière fois.
            Button {
                actions.openSheet(nil)
            } label: {
                Label("Démarrer", systemImage: "play.fill")
            }
        } else if let last = suggestion {
            SessionButtonPair {
                Button {
                    actions.start(last.activity, last.place?.id, nil)
                } label: {
                    Label(AccueilRules.startTitle(last.activity, placeName: last.place?.name, isOnlyPlace: data.isOnlyPlace(last.place)), systemImage: "play.fill")
                }
                .buttonStyle(PLTHeroButtonStyle(tone: .neutral, isPrimary: true))
                Button("Autre") { actions.openSheet(nil) }
                    .frame(maxWidth: typeSize.isAccessibilitySize ? CGFloat.infinity : 104)
            }
        } else {
            Button {
                actions.openSheet(nil)
            } label: {
                Label("Démarrer", systemImage: "play.fill")
            }
            .buttonStyle(PLTHeroButtonStyle(tone: .neutral, isPrimary: true))
        }
    }

    /// Dernier démarrage encore valable, sinon le seul lieu de taf. Nil : c'est la feuille qui demande.
    private var suggestion: (activity: ActivityType, place: PlaceFact?)? {
        let store: LastStartStore = LastStartStore()
        let isOver: Bool = data.facts.lastDay().map { Date().timeIntervalSince($0) > 2 * 86_400 } ?? false
        if isOver, store.activity != .education { return nil }
        if let activity = store.activity, activity == .work || activity == .education {
            guard let uid = store.placeUID else { return (activity: activity, place: nil) }
            if let place = data.facts.place(uid) { return (activity: activity, place: place) }
        }
        let tafs: [PlaceFact] = data.facts.places.filter { $0.type == .taf }
        guard tafs.count == 1, let only = tafs.first else { return nil }
        return (activity: ActivityType.work, place: only)
    }
}

/// Premier jour : ce qui reste à régler, avec la première étape en action principale.
struct AccueilFirstDayHero: View {
    let setup: SetupSnapshot
    let start: () -> Void

    var body: some View {
        let progress: SetupProgress = setup.progress
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            PLTHeroFigure("\(progress.done) sur \(progress.total)", suffix: progress.done > 1 ? "réglés" : "réglé")
            PLTSegmentBar(done: progress.done, total: progress.total)
            if let step = setup.next {
                Button(SetupSnapshot.actionTitle(step)) { setup.perform(step) }
                    .buttonStyle(PLTHeroButtonStyle(tone: .neutral, isPrimary: true))
            }
            Button("Démarrer sans attendre", action: start)
                .buttonStyle(.pltText)
                .frame(maxWidth: .infinity)
        }
    }
}
