import SwiftUI

/// Cadran de la journée. Le dessin suit le passage de 30 s ; seul le chrono du centre bat la seconde.
struct AccueilDial: View {
    private static let rest: String = "C'est fini pour aujourd'hui, repose-toi."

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
        PLTDayDial(segments: data.segments, nowHour: data.nowHour, summary: data.summary) {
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
        .buttonStyle(.plain)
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
            slotLink("\(slot.activity.title) prévu, pas démarré", slot: slot)
        case .next(let slot):
            slotLink("\(slot.activity.title) \(dayText(slot.start))", slot: slot)
        case .total(let activity, let seconds):
            idleTitle("\(activity.title) aujourd'hui", activity: activity)
            PLTHeroFigure(Formatting.duration(seconds: seconds))
            PLTHeroCaption(isRough ? AccueilDial.rest : lastRange(activity))
        case .nothing:
            idleTitle("Aujourd'hui", activity: nil)
            PLTHeroFigure("0 h")
            PLTHeroCaption(isRough ? AccueilDial.rest : "Rien de prévu")
        }
    }

    /// Le créneau au centre ouvre sa journée dans le planning.
    private func slotLink(_ title: String, slot: AccueilSlot) -> some View {
        NavigationLink {
            PlanningJourView(day: slot.start)
        } label: {
            VStack(spacing: Theme.Spacing.xs) {
                idleTitle(title, activity: slot.activity)
                PLTHeroFigure(Formatting.clock(slot.start, calendar: data.calendar))
                PLTHeroCaption("\(data.name(slot)), jusqu'à \(Formatting.clock(slot.end, calendar: data.calendar))")
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Voir la journée")
    }

    private func idleTitle(_ text: String, activity: ActivityType?) -> some View {
        Text(text)
            .font(.system(.headline, design: .rounded))
            .foregroundStyle(ink(activity))
            .accessibilityAddTraits(.isHeader)
    }

    /// « demain », « ven. 25 déc. » : en minuscules, après le type d'activité.
    private func dayText(_ date: Date) -> String {
        return AccueilRules.dayName(date, now: data.now, calendar: data.calendar).lowercased()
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
        } else if let last = suggestion {
            SessionButtonPair {
                Button {
                    actions.start(last.activity, last.place?.id, nil)
                } label: {
                    Label("Démarrer, \(last.place?.name ?? last.activity.title)", systemImage: "play.fill")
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
